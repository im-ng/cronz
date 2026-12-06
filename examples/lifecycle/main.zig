const std = @import("std");
const Cronz = @import("cronz");

/// Shows explicit lifecycle control: stop() from a different thread, Run()
/// joining the scheduler, and destroy() releasing all job resources.
pub fn main(init: std.process.Init) !void {
    const cronz = try Cronz.create(init.gpa, init.io);
    try cronz.AddCronJob("*/2 * * * * *", "worker", worker);

    const stopper = try std.Thread.spawn(.{}, stopAfter, .{ cronz, init.io });

    cronz.Run();
    stopper.join();
    cronz.destroy();
}

fn stopAfter(cron: *Cronz, io: std.Io) void {
    std.Io.sleep(io, std.Io.Duration.fromSeconds(4), .awake) catch {};
    cron.stop();
}

fn worker() !void {
    std.debug.print("worker executed\n", .{});
}
