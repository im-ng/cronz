const std = @import("std");
const Cronz = @import("cronz");
const CronError = Cronz.CronError;

fn hook() !void {}

const HookState = struct {
    calls: usize = 0,
};

fn context_hook(userdata: ?*anyopaque) !void {
    const state: *HookState = @ptrCast(@alignCast(userdata.?));
    state.calls += 1;
}

test "public API registers valid schedules and rejects invalid ones" {
    const cronz = try Cronz.create(std.testing.allocator, std.testing.io);
    defer cronz.destroy();

    try cronz.add_cron_job("*/2 * * * * *", "every-two-seconds", hook);
    try cronz.add_cron_job("30 15 * * *", "five-field", hook);

    try std.testing.expectError(
        CronError.BadScheduleFormat,
        cronz.add_cron_job("*/0 * * * * *", "bad-step", hook),
    );
    try std.testing.expectError(
        CronError.BadScheduleFormat,
        cronz.add_cron_job("60 * * * * *", "out-of-range", hook),
    );
}

test "context hooks run and signal-free creation works" {
    var state = HookState{};
    const cronz = try Cronz.create_without_signals(std.testing.allocator, std.testing.io);
    defer cronz.destroy();

    try cronz.add_cron_job_with_context("*/2 * * * * *", "with-context", &state, context_hook);
    try std.testing.expectError(
        CronError.BadScheduleFormat,
        cronz.add_cron_job_with_context("*/0 * * * * *", "bad", &state, context_hook),
    );

    // Two ticks are enough for an every-other-second job to fire at least once.
    try std.Io.sleep(std.testing.io, std.Io.Duration.fromMilliseconds(2500), .awake);
    cronz.stop();
    cronz.run();
    try std.testing.expect(state.calls > 0);
}
