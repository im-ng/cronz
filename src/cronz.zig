const std = @import("std");
const job = @import("job.zig");
const Error = @import("error.zig");

pub const Cronz = @This();
const Self = @This();
const Atomic = std.atomic.Value;
const Thread = std.Thread;

pub const CronError = Error.CronError;
pub const DateTime = @import("datetime.zig").DateTime;

const totalDays: u8 = 31;
const totalHours: u8 = 23;
const totalMonths: u8 = 12;
const totalSeconds: u8 = 59;
const totalMinutes: u8 = 59;
const totalDaysOfWeek: u8 = 6;

// The signal handlers only have access to a single, process-wide scheduler.
// Keeping it optional means a signal received before create() is harmless.
var _cronz: ?*Cronz = null;

io: std.Io = undefined,
allocator: std.mem.Allocator = undefined,
thread: std.Thread = undefined,
jobs: std.array_list.Managed(*job) = undefined,
mu: std.Io.Mutex = .init,
signal: Atomic(bool) = undefined,
joined: bool = false,

/// Creates a scheduler bound to the caller's `std.Io`. The io is used for the
/// tick sleep, the monotonic clock, and reading the UTC wall clock.
/// This form installs SIGINT/SIGTERM handlers for the new instance.
pub fn create(allocator: std.mem.Allocator, io: std.Io) !*Cronz {
    return createInner(allocator, io, true);
}

/// Same as `create` but leaves the process signal handlers alone. Use this
/// when the host application already owns SIGINT/SIGTERM shutdown.
pub fn createWithoutSignals(allocator: std.mem.Allocator, io: std.Io) !*Cronz {
    return createInner(allocator, io, false);
}

fn createInner(allocator: std.mem.Allocator, io: std.Io, install_signals: bool) !*Cronz {
    const c = try allocator.create(Cronz);
    errdefer allocator.destroy(c);

    c.io = io;
    c.allocator = allocator;
    c.mu = .init;
    c.signal = Atomic(bool).init(true);
    c.jobs = std.array_list.Managed(*job).init(allocator);
    c.thread = try Thread.spawn(.{}, Cronz.runSchedules, .{c});

    _cronz = c;
    if (install_signals) {
        Cronz.registerInterruption();
    }

    return c;
}

fn registerInterruption() void {
    // interrupt signal
    std.posix.sigaction(std.posix.SIG.INT, &.{
        .handler = .{ .handler = shutdown },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    }, null);

    // terminate signal
    std.posix.sigaction(std.posix.SIG.TERM, &.{
        .handler = .{ .handler = shutdown },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    }, null);
}

fn shutdown(_: std.c.SIG) callconv(.c) void {
    // An atomic store is the only operation that is safe in a signal handler.
    if (_cronz) |c| c.stop();
}

/// Signals the scheduler loop to stop without joining. Safe from a signal
/// handler; `destroy` performs the join on the normal thread.
pub fn stop(self: *Self) void {
    self.signal.store(false, .release);
}

pub fn Run(self: *Self) void {
    if (self.joined) return;
    self.thread.join();
    self.joined = true;
}

pub fn AddCronJob(
    self: *Self,
    schedule: []const u8,
    name: []const u8,
    hook: *const fn () anyerror!void,
) !void {
    try self.register(schedule, name, null, hook, null);
}

/// Registers a job whose hook receives one opaque pointer. The host framework
/// uses it to hand a per-run request context to each invocation. `userdata`
/// is borrowed and must stay alive until `destroy`.
pub fn AddCronJobWithContext(
    self: *Self,
    schedule: []const u8,
    name: []const u8,
    userdata: ?*anyopaque,
    hook: *const fn (?*anyopaque) anyerror!void,
) !void {
    try self.register(schedule, name, userdata, null, hook);
}

fn register(
    self: *Self,
    schedule: []const u8,
    name: []const u8,
    userdata: ?*anyopaque,
    plain: ?*const fn () anyerror!void,
    contextual: ?*const fn (?*anyopaque) anyerror!void,
) !void {
    const j = try self.parseSchedule(schedule);
    errdefer {
        j.deinit();
        self.allocator.destroy(j);
    }

    j.name = name;
    j.userdata = userdata;
    j.exec = plain;
    j.exec_ctx = contextual;

    self.mu.lockUncancelable(self.io);
    defer self.mu.unlock(self.io);
    try self.jobs.append(j);

    std.log.debug("{s} cron job added for execution", .{j.name});
}

pub fn destroy(self: *Self) void {
    self.stop();
    if (!self.joined) {
        self.thread.join();
        self.joined = true;
    }

    // The job list can be appended to concurrently, so it is only walked
    // after the scheduler thread has been joined.
    for (self.jobs.items) |j| {
        j.deinit();
        self.allocator.destroy(j);
    }
    self.jobs.deinit();

    if (_cronz) |c| {
        if (c == self) _cronz = null;
    }

    // Free the scheduler itself last: nothing below this point may touch self.
    self.allocator.destroy(self);
}

fn runSchedules(self: *Self) void {
    while (self.signal.load(.monotonic)) {
        std.Io.sleep(self.io, std.Io.Duration.fromSeconds(1), .awake) catch {};
        const now = DateTime.now(self.io);

        // Hold the same mutex that AddCron uses before appending: otherwise
        // the slice iterated here can be moved/freed by a concurrent append.
        self.mu.lockUncancelable(self.io);
        defer self.mu.unlock(self.io);

        for (self.jobs.items) |j| {
            if (j.compare(now)) {
                j.run(self.io) catch |err| {
                    std.log.err("cron job {s} failed: {any}", .{ j.name, err });
                };
            }
        }
    }
}

const Range = struct { min: u8, max: u8 };

fn parseUnsigned(text: []const u8) !u8 {
    return std.fmt.parseInt(u8, text, 10) catch CronError.BadScheduleFormat;
}

fn expandOccurance(map: *std.AutoHashMap(u8, bool), max: u8, min: u8, step: u8) !void {
    // A zero step loops forever; an inverted range is never valid. The
    // counter is widened so `i + step` cannot overflow a u8.
    if (step == 0 or min > max) return CronError.BadScheduleFormat;

    var i: u16 = min;
    while (i <= max) : (i += step) {
        try map.put(@intCast(i), true);
    }
}

fn parseRange(text: []const u8, min: u8, max: u8) !Range {
    const dash = std.mem.indexOfScalar(u8, text, '-') orelse return CronError.BadScheduleFormat;
    if (std.mem.indexOfScalar(u8, text[dash + 1 ..], '-') != null) {
        return CronError.BadScheduleFormat;
    }

    const low = try parseUnsigned(text[0..dash]);
    const high = try parseUnsigned(text[dash + 1 ..]);
    if (low < min or high > max or low > high) return CronError.BadScheduleFormat;

    return .{ .min = low, .max = high };
}

fn parseItem(item: []const u8, map: *std.AutoHashMap(u8, bool), min: u8, max: u8) !void {
    if (std.mem.eql(u8, item, "*")) {
        return expandOccurance(map, max, min, 1);
    }

    if (std.mem.indexOfScalar(u8, item, '/')) |slash| {
        const base = item[0..slash];
        const step_text = item[slash + 1 ..];
        if (std.mem.indexOfScalar(u8, step_text, '/') != null) {
            return CronError.BadScheduleFormat;
        }

        const step = try parseUnsigned(step_text);
        if (std.mem.eql(u8, base, "*")) {
            return expandOccurance(map, max, min, step);
        }

        const range = try parseRange(base, min, max);
        return expandOccurance(map, range.max, range.min, step);
    }

    if (std.mem.indexOfScalar(u8, item, '-') != null) {
        const range = try parseRange(item, min, max);
        return expandOccurance(map, range.max, range.min, 1);
    }

    const value = try parseUnsigned(item);
    if (value < min or value > max) return CronError.BadScheduleFormat;
    try map.put(value, true);
}

/// Parses one cron field: comma-separated singles, ranges, wildcards, and
/// steps. The whole field must be valid; trailing garbage is rejected.
fn parseField(value: []const u8, map: *std.AutoHashMap(u8, bool), min: u8, max: u8) !void {
    var items = std.mem.splitScalar(u8, value, ',');
    while (items.next()) |raw| {
        const item = std.mem.trim(u8, raw, " \t");
        if (item.len == 0) return CronError.BadScheduleFormat;
        try parseItem(item, map, min, max);
    }
}

fn parseSchedule(self: *Self, schedule: []const u8) !*job {
    // A valid cron schedule has either 5 fields (minute hour day month
    // weekday) or 6 fields (with seconds first).
    var parts: [6][]const u8 = undefined;
    var count: usize = 0;
    var iterator = std.mem.tokenizeAny(u8, schedule, " \t");
    while (iterator.next()) |part| {
        if (count >= parts.len) return CronError.BadScheduleFormat;
        parts[count] = part;
        count += 1;
    }
    if (count != 5 and count != 6) return CronError.BadScheduleFormat;

    var seconds: []const u8 = "0";
    var minutes: []const u8 = undefined;
    var hours: []const u8 = undefined;
    var days: []const u8 = undefined;
    var months: []const u8 = undefined;
    var weekDay: []const u8 = undefined;

    if (count == 5) {
        minutes = parts[0];
        hours = parts[1];
        days = parts[2];
        months = parts[3];
        weekDay = parts[4];
    } else {
        seconds = parts[0];
        minutes = parts[1];
        hours = parts[2];
        days = parts[3];
        months = parts[4];
        weekDay = parts[5];
    }

    const j = try job.create(self.allocator);
    errdefer {
        j.deinit();
        self.allocator.destroy(j);
    }

    try parseField(seconds, &j.sec, 0, totalSeconds);
    try parseField(minutes, &j.min, 0, totalMinutes);
    try parseField(hours, &j.hour, 0, totalHours);
    try parseField(days, &j.day, 0, totalDays);
    try parseField(months, &j.month, 0, totalMonths);
    try parseField(weekDay, &j.dayOfWeek, 0, totalDaysOfWeek);

    return j;
}

fn testCronz(allocator: std.mem.Allocator) Cronz {
    return .{
        .allocator = allocator,
        .io = std.testing.io,
        .jobs = std.array_list.Managed(*job).init(allocator),
    };
}

fn destroyTestJob(j: *job) void {
    j.deinit();
    std.testing.allocator.destroy(j);
}

test "parseSchedule 6-field includes seconds" {
    var c = testCronz(std.testing.allocator);
    defer c.jobs.deinit();

    const j = try c.parseSchedule("30 15 10 * * *");
    defer destroyTestJob(j);

    try std.testing.expectEqual(@as(usize, 1), j.sec.count());
    try std.testing.expect(j.sec.contains(30));
    try std.testing.expect(j.min.contains(15));
    try std.testing.expect(j.hour.contains(10));
}

test "parseSchedule 5-field maps to minute/hour/day/month/weekday at second zero" {
    var c = testCronz(std.testing.allocator);
    defer c.jobs.deinit();

    const j = try c.parseSchedule("15 10 * * 3");
    defer destroyTestJob(j);

    try std.testing.expectEqual(@as(usize, 1), j.sec.count());
    try std.testing.expect(j.sec.contains(0));
    try std.testing.expectEqual(@as(usize, 1), j.min.count());
    try std.testing.expect(j.min.contains(15));
    try std.testing.expectEqual(@as(usize, 1), j.hour.count());
    try std.testing.expect(j.hour.contains(10));
    try std.testing.expectEqual(@as(usize, 1), j.dayOfWeek.count());
    try std.testing.expect(j.dayOfWeek.contains(3));
}

test "parseSchedule step, range-with-step, and mixed list" {
    var c = testCronz(std.testing.allocator);
    defer c.jobs.deinit();

    const every_other = try c.parseSchedule("*/2 * * * * *");
    defer destroyTestJob(every_other);
    try std.testing.expectEqual(@as(usize, 30), every_other.sec.count());
    try std.testing.expect(every_other.sec.contains(0));
    try std.testing.expect(every_other.sec.contains(58));
    try std.testing.expect(!every_other.sec.contains(1));

    const stepped_range = try c.parseSchedule("10-20/5 * * * * *");
    defer destroyTestJob(stepped_range);
    try std.testing.expect(stepped_range.sec.contains(10));
    try std.testing.expect(stepped_range.sec.contains(15));
    try std.testing.expect(stepped_range.sec.contains(20));
    try std.testing.expect(!stepped_range.sec.contains(12));

    const mixed = try c.parseSchedule("0,5,10-20/5,*/30 * * * * *");
    defer destroyTestJob(mixed);
    try std.testing.expectEqual(@as(usize, 6), mixed.sec.count());
    try std.testing.expect(mixed.sec.contains(0));
    try std.testing.expect(mixed.sec.contains(5));
    try std.testing.expect(mixed.sec.contains(10));
    try std.testing.expect(mixed.sec.contains(15));
    try std.testing.expect(mixed.sec.contains(20));
    try std.testing.expect(mixed.sec.contains(30));
    try std.testing.expect(!mixed.sec.contains(6));
}

test "parseSchedule accepts tab separators" {
    var c = testCronz(std.testing.allocator);
    defer c.jobs.deinit();

    const j = try c.parseSchedule("30\t15\t10\t*\t*\t*");
    defer destroyTestJob(j);
    try std.testing.expect(j.sec.contains(30));
    try std.testing.expect(j.min.contains(15));
    try std.testing.expect(j.hour.contains(10));
}

test "parseSchedule rejects malformed schedules" {
    var c = testCronz(std.testing.allocator);
    defer c.jobs.deinit();

    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("60 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("20-10 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("*/0 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("1-10/0 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("5x * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("*/2,5junk * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("1-2-3 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("*/2/3 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("* * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, c.parseSchedule("* * * * * * *"));
}

test "job compare matches a datetime" {
    var c = testCronz(std.testing.allocator);
    defer c.jobs.deinit();

    const j = try c.parseSchedule("30 15 10 6 12 *");
    defer destroyTestJob(j);

    const now = DateTime{
        .year = 2026,
        .month = 12,
        .day = 6,
        .hour = 10,
        .minute = 15,
        .second = 30,
        .weekday = 0,
    };
    try std.testing.expect(j.compare(now));

    const wrong = DateTime{
        .year = 2026,
        .month = 12,
        .day = 6,
        .hour = 10,
        .minute = 15,
        .second = 31,
        .weekday = 0,
    };
    try std.testing.expect(!j.compare(wrong));
}

test "AddCronJobWithContext passes userdata to the hook" {
    var c = testCronz(std.testing.allocator);
    defer c.jobs.deinit();

    var marker: u8 = 0;
    try c.AddCronJobWithContext("* * * * * *", "ctx", &marker, struct {
        fn hook(data: ?*anyopaque) !void {
            const value: *u8 = @ptrCast(@alignCast(data.?));
            value.* += 1;
        }
    }.hook);

    const added = c.jobs.items[0];
    defer destroyTestJob(added);
    try std.testing.expect(added.exec == null);
    try (added.exec_ctx.?)(added.userdata);
    try std.testing.expectEqual(@as(u8, 1), marker);
}
