const std = @import("std");
const Cronz = @import("cronz");
const CronError = Cronz.CronError;

fn hook() !void {}

test "public API registers valid schedules and rejects invalid ones" {
    const cronz = try Cronz.create(std.testing.allocator, std.testing.io);
    defer cronz.destroy();

    try cronz.AddCronJob("*/2 * * * * *", "every-two-seconds", hook);
    try cronz.AddCronJob("30 15 * * *", "five-field", hook);

    try std.testing.expectError(
        CronError.BadScheduleFormat,
        cronz.AddCronJob("*/0 * * * * *", "bad-step", hook),
    );
    try std.testing.expectError(
        CronError.BadScheduleFormat,
        cronz.AddCronJob("60 * * * * *", "out-of-range", hook),
    );
}
