const std = @import("std");
const Cronz = @import("cronz");

/// Shows explicit lifecycle control: stop from another thread, run to join the
/// scheduler, and destroy to release every resource.
pub fn main(init: std.process.Init) !void {
    const cronz = try Cronz.create(init.gpa, init.io);
    try cronz.add_cron_job("*/2 * * * * *", "worker", worker);

    const stopper = try std.Thread.spawn(.{}, stop_after, .{ cronz, init.io });

    cronz.run();
    stopper.join();
    cronz.destroy();
}

fn stop_after(cron: *Cronz, io: std.Io) void {
    // The example only waits a few seconds, so report a canceled sleep and
    // still signal the scheduler to stop.
    std.Io.sleep(io, std.Io.Duration.fromSeconds(4), .awake) catch |err| {
        std.debug.print("stop timer interrupted: {any}\n", .{err});
    };

    cron.stop();
}

fn worker() !void {
    std.debug.print("worker executed\n", .{});
}
