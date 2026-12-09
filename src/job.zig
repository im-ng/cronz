const std = @import("std");
const DateTime = @import("datetime.zig").DateTime;
const log = @import("log.zig");
const Self = @This();
const Job = @This();

name: []const u8 = undefined,
sec: std.AutoHashMap(u8, bool) = undefined,
min: std.AutoHashMap(u8, bool) = undefined,
hour: std.AutoHashMap(u8, bool) = undefined,
day: std.AutoHashMap(u8, bool) = undefined,
month: std.AutoHashMap(u8, bool) = undefined,
dayOfWeek: std.AutoHashMap(u8, bool) = undefined,
exec: ?*const fn () anyerror!void = null,
exec_ctx: ?*const fn (?*anyopaque) anyerror!void = null,
userdata: ?*anyopaque = null,
allocator: std.mem.Allocator = undefined,

pub fn create(allocator: std.mem.Allocator) !*Job {
    const j = try allocator.create(Job);
    errdefer allocator.destroy(j);

    j.sec = std.AutoHashMap(u8, bool).init(allocator);
    j.min = std.AutoHashMap(u8, bool).init(allocator);
    j.hour = std.AutoHashMap(u8, bool).init(allocator);
    j.day = std.AutoHashMap(u8, bool).init(allocator);
    j.month = std.AutoHashMap(u8, bool).init(allocator);
    j.dayOfWeek = std.AutoHashMap(u8, bool).init(allocator);
    j.allocator = allocator;
    return j;
}

pub fn deinit(self: *Self) void {
    self.sec.deinit();
    self.min.deinit();
    self.hour.deinit();
    self.day.deinit();
    self.month.deinit();
    self.dayOfWeek.deinit();
}

pub fn run(self: *Self, io: std.Io) !void {
    const start = std.Io.Timestamp.now(io, .awake);

    if (self.exec) |hook| {
        try hook();
    } else if (self.exec_ctx) |hook| {
        try hook(self.userdata);
    } else {
        return error.MissingJobHook;
    }

    const elapsed_ms = std.Io.Timestamp.durationTo(
        start,
        std.Io.Timestamp.now(io, .awake),
    ).toMilliseconds();

    log.debug("completed cron job: {s} in {d}ms", .{ self.name, elapsed_ms });
}

/// Matches every cron field against a UTC datetime.
pub fn compare(self: *Self, t: DateTime) bool {
    if (!self.sec.contains(t.second)) {
        return false;
    }
    if (!self.min.contains(t.minute)) {
        return false;
    }
    if (!self.hour.contains(t.hour)) {
        return false;
    }
    if (!self.day.contains(t.day)) {
        return false;
    }
    if (!self.month.contains(t.month)) {
        return false;
    }
    if (!self.dayOfWeek.contains(t.weekday)) {
        return false;
    }

    return true;
}
