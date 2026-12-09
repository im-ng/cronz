const std = @import("std");
const job = @import("job.zig");
const Error = @import("error.zig");
const log = @import("log.zig");

const Cronz = @This();
const Self = @This();
const Atomic = std.atomic.Value;
const Thread = std.Thread;

pub const CronError = Error.CronError;
pub const DateTime = @import("datetime.zig").DateTime;

// The 0.2 release used these names. Keeping aliases avoids breaking callers
// while the snake_case functions above follow the project style guide.
pub const createWithoutSignals = create_without_signals;
pub const AddCronJob = add_cron_job;
pub const AddCronJobWithContext = add_cron_job_with_context;
pub const Run = run;

const seconds_max: u8 = 59;
const minutes_max: u8 = 59;
const hours_max: u8 = 23;
const days_max: u8 = 31;
const months_max: u8 = 12;
const weekdays_max: u8 = 6;

const Bounds = struct {
    min: u8,
    max: u8,
};

const Range = struct {
    min: u8,
    max: u8,
};

// Signal handlers can only reach one scheduler, so the most recently created
// instance is the one that receives SIGINT and SIGTERM.
var active_scheduler: ?*Cronz = null;

io: std.Io = undefined,
allocator: std.mem.Allocator = undefined,
thread: std.Thread = undefined,
jobs: std.array_list.Managed(*job) = undefined,
mu: std.Io.Mutex = .init,
signal: Atomic(bool) = undefined,
joined: bool = false,

/// Creates a scheduler bound to the caller's `std.Io` and installs the
/// process SIGINT and SIGTERM handlers for this instance.
pub fn create(allocator: std.mem.Allocator, io: std.Io) !*Cronz {
    return create_inner(allocator, io, true);
}

/// Creates a scheduler without touching the process signal handlers. Use this
/// when the host application owns shutdown and calls `stop` itself.
pub fn create_without_signals(allocator: std.mem.Allocator, io: std.Io) !*Cronz {
    return create_inner(allocator, io, false);
}

fn create_inner(allocator: std.mem.Allocator, io: std.Io, install_signals: bool) !*Cronz {
    const cron = try allocator.create(Cronz);
    errdefer allocator.destroy(cron);

    cron.io = io;
    cron.allocator = allocator;
    cron.mu = .init;
    cron.signal = Atomic(bool).init(true);
    cron.jobs = std.array_list.Managed(*job).init(allocator);
    cron.thread = try Thread.spawn(.{}, Cronz.run_schedules, .{cron});

    active_scheduler = cron;
    if (install_signals) {
        Cronz.register_interruption();
    }

    return cron;
}

fn register_interruption() void {
    std.posix.sigaction(std.posix.SIG.INT, &.{
        .handler = .{ .handler = shutdown },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    }, null);

    std.posix.sigaction(std.posix.SIG.TERM, &.{
        .handler = .{ .handler = shutdown },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    }, null);
}

fn shutdown(_: std.c.SIG) callconv(.c) void {
    // An atomic store is the only operation that remains safe in a signal
    // handler. Joining or logging here would deadlock or read torn state.
    if (active_scheduler) |cron| {
        cron.stop();
    }
}

/// Signals the scheduler loop to stop without joining. Safe from a signal
/// handler or another thread.
pub fn stop(self: *Self) void {
    self.signal.store(false, .release);
}

/// Joins the scheduler thread. Repeated calls return immediately after the
/// first join.
pub fn run(self: *Self) void {
    if (self.joined) {
        return;
    }
    self.thread.join();
    self.joined = true;
}

/// Registers a hook with the given crontab schedule.
pub fn add_cron_job(
    self: *Self,
    schedule: []const u8,
    name: []const u8,
    hook: *const fn () anyerror!void,
) !void {
    try self.register(schedule, name, null, hook, null);
}

/// Registers a hook that receives one opaque pointer on every run. The
/// pointer is borrowed and must stay alive until `destroy`.
pub fn add_cron_job_with_context(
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
    const j = try self.parse_schedule(schedule);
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

    log.debug("{s} cron job added for execution", .{j.name});
}

/// Stops, joins, and frees the scheduler and every registered job. Call this
/// once; the scheduler pointer is invalid afterwards.
pub fn destroy(self: *Self) void {
    self.stop();
    if (!self.joined) {
        self.thread.join();
        self.joined = true;
    }

    // The job list can change concurrently, so walk it only after the
    // scheduler thread has been joined.
    for (self.jobs.items) |j| {
        j.deinit();
        self.allocator.destroy(j);
    }
    self.jobs.deinit();

    if (active_scheduler) |cron| {
        if (cron == self) {
            active_scheduler = null;
        }
    }

    self.allocator.destroy(self);
}

fn run_schedules(self: *Self) void {
    while (self.signal.load(.monotonic)) {
        std.Io.sleep(self.io, std.Io.Duration.fromSeconds(1), .awake) catch |err| {
            log.debug("scheduler tick sleep interrupted: {any}", .{err});
        };
        const now = DateTime.now(self.io);

        // add_cron holds this same mutex before appending. Without it the
        // loop could read a slice that a concurrent append has moved.
        self.mu.lockUncancelable(self.io);
        defer self.mu.unlock(self.io);

        for (self.jobs.items) |j| {
            if (j.compare(now)) {
                j.run(self.io) catch |err| {
                    log.err("cron job {s} failed: {any}", .{ j.name, err });
                };
            }
        }
    }
}

fn parse_unsigned(text: []const u8) !u8 {
    // Callers treat every parse failure as a malformed schedule so they do not
    // have to know the error set of std.fmt.parseInt.
    return std.fmt.parseInt(u8, text, 10) catch CronError.BadScheduleFormat;
}

fn expand_occurrence(
    map: *std.AutoHashMap(u8, bool),
    bounds: Bounds,
    step: u8,
) !void {
    // A zero step would loop forever. An inverted range is never valid. The
    // counter is widened so adding the step cannot overflow a u8.
    if (step == 0 or bounds.min > bounds.max) {
        return CronError.BadScheduleFormat;
    }

    var value: u16 = bounds.min;
    while (value <= bounds.max) : (value += step) {
        try map.put(@intCast(value), true);
    }
}

fn parse_range(text: []const u8, bounds: Bounds) !Range {
    const dash = std.mem.indexOfScalar(u8, text, '-') orelse {
        return CronError.BadScheduleFormat;
    };
    if (std.mem.indexOfScalar(u8, text[dash + 1 ..], '-') != null) {
        return CronError.BadScheduleFormat;
    }

    const low = try parse_unsigned(text[0..dash]);
    const high = try parse_unsigned(text[dash + 1 ..]);
    if (low < bounds.min or high > bounds.max or low > high) {
        return CronError.BadScheduleFormat;
    }

    return .{ .min = low, .max = high };
}

fn parse_item(item: []const u8, map: *std.AutoHashMap(u8, bool), bounds: Bounds) !void {
    if (std.mem.eql(u8, item, "*")) {
        return expand_occurrence(map, bounds, 1);
    }

    if (std.mem.indexOfScalar(u8, item, '/')) |slash| {
        const base = item[0..slash];
        const step_text = item[slash + 1 ..];
        if (std.mem.indexOfScalar(u8, step_text, '/') != null) {
            return CronError.BadScheduleFormat;
        }

        const step = try parse_unsigned(step_text);
        if (std.mem.eql(u8, base, "*")) {
            return expand_occurrence(map, bounds, step);
        }

        const range = try parse_range(base, bounds);
        return expand_occurrence(map, .{ .min = range.min, .max = range.max }, step);
    }

    if (std.mem.indexOfScalar(u8, item, '-') != null) {
        const range = try parse_range(item, bounds);
        return expand_occurrence(map, .{ .min = range.min, .max = range.max }, 1);
    }

    const value = try parse_unsigned(item);
    if (value < bounds.min or value > bounds.max) {
        return CronError.BadScheduleFormat;
    }
    try map.put(value, true);
}

/// Parses one cron field. Every comma-separated item must be valid, which also
/// rejects trailing garbage that a regex search would silently ignore.
fn parse_field(value: []const u8, map: *std.AutoHashMap(u8, bool), bounds: Bounds) !void {
    var items = std.mem.splitScalar(u8, value, ',');
    while (items.next()) |raw| {
        const item = std.mem.trim(u8, raw, " \t");
        if (item.len == 0) {
            return CronError.BadScheduleFormat;
        }
        try parse_item(item, map, bounds);
    }
}

fn parse_schedule(self: *Self, schedule: []const u8) !*job {
    // Five fields start at minutes. Six fields add seconds at the front.
    var parts: [6][]const u8 = undefined;
    var fields_len: usize = 0;
    var iterator = std.mem.tokenizeAny(u8, schedule, " \t");
    while (iterator.next()) |part| {
        if (fields_len < parts.len) {
            parts[fields_len] = part;
            fields_len += 1;
        } else {
            return CronError.BadScheduleFormat;
        }
    }
    if (fields_len != 5 and fields_len != 6) {
        return CronError.BadScheduleFormat;
    }

    var seconds: []const u8 = "0";
    var minutes: []const u8 = undefined;
    var hours: []const u8 = undefined;
    var days: []const u8 = undefined;
    var months: []const u8 = undefined;
    var weekdays: []const u8 = undefined;

    if (fields_len == 5) {
        minutes = parts[0];
        hours = parts[1];
        days = parts[2];
        months = parts[3];
        weekdays = parts[4];
    } else {
        seconds = parts[0];
        minutes = parts[1];
        hours = parts[2];
        days = parts[3];
        months = parts[4];
        weekdays = parts[5];
    }

    const j = try job.create(self.allocator);
    errdefer {
        j.deinit();
        self.allocator.destroy(j);
    }

    const fields = [_]struct {
        text: []const u8,
        map: *std.AutoHashMap(u8, bool),
        bounds: Bounds,
    }{
        .{ .text = seconds, .map = &j.sec, .bounds = .{ .min = 0, .max = seconds_max } },
        .{ .text = minutes, .map = &j.min, .bounds = .{ .min = 0, .max = minutes_max } },
        .{ .text = hours, .map = &j.hour, .bounds = .{ .min = 0, .max = hours_max } },
        .{ .text = days, .map = &j.day, .bounds = .{ .min = 0, .max = days_max } },
        .{ .text = months, .map = &j.month, .bounds = .{ .min = 0, .max = months_max } },
        .{ .text = weekdays, .map = &j.dayOfWeek, .bounds = .{ .min = 0, .max = weekdays_max } },
    };
    for (fields) |field| {
        try parse_field(field.text, field.map, field.bounds);
    }

    return j;
}

fn test_cronz(allocator: std.mem.Allocator) Cronz {
    return .{
        .allocator = allocator,
        .io = std.testing.io,
        .jobs = std.array_list.Managed(*job).init(allocator),
    };
}

fn destroy_test_job(j: *job) void {
    j.deinit();
    std.testing.allocator.destroy(j);
}

fn field_count(schedule: []const u8) usize {
    var iterator = std.mem.tokenizeAny(u8, schedule, " \t");
    var count: usize = 0;
    while (iterator.next() != null) {
        count += 1;
    }
    return count;
}

test "parse_schedule accepts six fields including seconds" {
    var cron = test_cronz(std.testing.allocator);
    defer cron.jobs.deinit();

    const j = try cron.parse_schedule("30 15 10 * * *");
    defer destroy_test_job(j);

    try std.testing.expectEqual(@as(usize, 1), j.sec.count());
    try std.testing.expect(j.sec.contains(30));
    try std.testing.expect(j.min.contains(15));
    try std.testing.expect(j.hour.contains(10));
}

test "parse_schedule maps five fields at second zero" {
    var cron = test_cronz(std.testing.allocator);
    defer cron.jobs.deinit();

    const j = try cron.parse_schedule("15 10 * * 3");
    defer destroy_test_job(j);

    try std.testing.expectEqual(@as(usize, 1), j.sec.count());
    try std.testing.expect(j.sec.contains(0));
    try std.testing.expectEqual(@as(usize, 1), j.min.count());
    try std.testing.expect(j.min.contains(15));
    try std.testing.expectEqual(@as(usize, 1), j.hour.count());
    try std.testing.expect(j.hour.contains(10));
    try std.testing.expectEqual(@as(usize, 1), j.dayOfWeek.count());
    try std.testing.expect(j.dayOfWeek.contains(3));
}

test "parse_schedule expands steps, ranges, and mixed lists" {
    var cron = test_cronz(std.testing.allocator);
    defer cron.jobs.deinit();

    const every_other = try cron.parse_schedule("*/2 * * * * *");
    defer destroy_test_job(every_other);
    try std.testing.expectEqual(@as(usize, 30), every_other.sec.count());
    try std.testing.expect(every_other.sec.contains(0));
    try std.testing.expect(every_other.sec.contains(58));
    try std.testing.expect(!every_other.sec.contains(1));

    const stepped_range = try cron.parse_schedule("10-20/5 * * * * *");
    defer destroy_test_job(stepped_range);
    try std.testing.expect(stepped_range.sec.contains(10));
    try std.testing.expect(stepped_range.sec.contains(15));
    try std.testing.expect(stepped_range.sec.contains(20));
    try std.testing.expect(!stepped_range.sec.contains(12));

    const mixed = try cron.parse_schedule("0,5,10-20/5,*/30 * * * * *");
    defer destroy_test_job(mixed);
    try std.testing.expectEqual(@as(usize, 6), mixed.sec.count());
    try std.testing.expect(mixed.sec.contains(0));
    try std.testing.expect(mixed.sec.contains(5));
    try std.testing.expect(mixed.sec.contains(10));
    try std.testing.expect(mixed.sec.contains(15));
    try std.testing.expect(mixed.sec.contains(20));
    try std.testing.expect(mixed.sec.contains(30));
}

test "parse_schedule accepts tab separators" {
    var cron = test_cronz(std.testing.allocator);
    defer cron.jobs.deinit();

    const j = try cron.parse_schedule("30\t15\t10\t*\t*\t*");
    defer destroy_test_job(j);
    try std.testing.expect(j.sec.contains(30));
    try std.testing.expect(j.min.contains(15));
    try std.testing.expect(j.hour.contains(10));
}

test "parse_schedule rejects malformed schedules" {
    var cron = test_cronz(std.testing.allocator);
    defer cron.jobs.deinit();

    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("60 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("20-10 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("*/0 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("1-10/0 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("5x * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("*/2,5junk * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("1-2-3 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("*/2/3 * * * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("* * * *"));
    try std.testing.expectError(CronError.BadScheduleFormat, cron.parse_schedule("* * * * * * *"));
}

test "job compare matches a datetime" {
    var cron = test_cronz(std.testing.allocator);
    defer cron.jobs.deinit();

    const j = try cron.parse_schedule("30 15 10 6 12 *");
    defer destroy_test_job(j);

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

test "parser property: random input either errors or produces a valid job" {
    // Fixed seed keeps the test reproducible while exercising many shapes of
    // malformed input. Accepted five-field jobs must still fire at second 0.
    var prng = std.Random.DefaultPrng.init(0x63726f6e7a);
    const random = prng.random();
    const alphabet = "0123456789-*/, \tabc";

    var cron = test_cronz(std.testing.allocator);
    defer cron.jobs.deinit();

    for (0..2_000) |_| {
        var buffer: [24]u8 = undefined;
        const length = random.intRangeAtMost(usize, 0, buffer.len);
        for (buffer[0..length]) |*byte| {
            byte.* = alphabet[random.intRangeAtMost(usize, 0, alphabet.len - 1)];
        }
        const schedule = buffer[0..length];

        const j = cron.parse_schedule(schedule) catch |err| {
            try std.testing.expectEqual(CronError.BadScheduleFormat, err);
            continue;
        };
        defer destroy_test_job(j);

        if (field_count(schedule) == 5) {
            try std.testing.expectEqual(@as(usize, 1), j.sec.count());
            try std.testing.expect(j.sec.contains(0));
        }
    }
}
