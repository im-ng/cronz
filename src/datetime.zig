const std = @import("std");
const epoch = std.time.epoch;

/// UTC calendar values derived from Zig's stdlib epoch conversion.
/// `weekday` uses cron's numbering: 0 is Sunday, 6 is Saturday.
pub const DateTime = struct {
    year: u16,
    month: u8,
    day: u8,
    hour: u8,
    minute: u8,
    second: u8,
    weekday: u8,

    pub fn now(io: std.Io) DateTime {
        return from_seconds(std.Io.Timestamp.now(io, .real).toSeconds());
    }

    // The 0.2 release used this name; keep it as an alias for existing callers.
    pub const fromSeconds = from_seconds;

    pub fn from_seconds(timestamp: i64) DateTime {
        // std.time.epoch stores seconds in an unsigned field, so dates before
        // the Unix epoch are clamped rather than represented.
        const seconds: u64 = @intCast(@max(timestamp, 0));
        const epoch_seconds = epoch.EpochSeconds{ .secs = seconds };
        const epoch_day = epoch_seconds.getEpochDay();
        const year_day = epoch_day.calculateYearDay();
        const month_day = year_day.calculateMonthDay();
        const day_seconds = epoch_seconds.getDaySeconds();

        return .{
            .year = year_day.year,
            .month = month_day.month.numeric(),
            .day = @as(u8, month_day.day_index) + 1,
            .hour = day_seconds.getHoursIntoDay(),
            .minute = day_seconds.getMinutesIntoHour(),
            .second = day_seconds.getSecondsIntoMinute(),
            // 1970-01-01 was a Thursday; cron numbers Sunday as 0.
            .weekday = @intCast((epoch_day.day + 4) % 7),
        };
    }
};

test "DateTime.now converts a known UTC timestamp" {
    // 2026-12-06 00:00:00 UTC, a Sunday (cron weekday 0).
    const dt = DateTime.from_seconds(1796515200);
    try std.testing.expectEqual(@as(u16, 2026), dt.year);
    try std.testing.expectEqual(@as(u8, 12), dt.month);
    try std.testing.expectEqual(@as(u8, 6), dt.day);
    try std.testing.expectEqual(@as(u8, 0), dt.hour);
    try std.testing.expectEqual(@as(u8, 0), dt.minute);
    try std.testing.expectEqual(@as(u8, 0), dt.second);
    try std.testing.expectEqual(@as(u8, 0), dt.weekday);
}
