const std = @import("std");
const Cronz = @import("cronz");

pub fn main(init: std.process.Init) !void {
    // The caller owns the allocator and the Io. A 0.17 main provides both.
    const cronz = try Cronz.create(init.gpa, init.io);
    defer cronz.destroy();

    // Fire on the listed seconds of every minute.
    try cronz.add_cron_job("0,5,10,20,30,40 * * * * *", "listed-seconds", listed_seconds);

    // Fire every other second.
    try cronz.add_cron_job("*/2 * * * * *", "every-other-second", every_other_second);

    std.debug.print("cronz is running; press Ctrl-C to stop\n", .{});

    // Run joins the scheduler thread and returns after a signal or stop().
    cronz.run();
}

fn listed_seconds() !void {
    std.debug.print("listed seconds: task executed\n", .{});
}

fn every_other_second() !void {
    std.debug.print("every other second: task executed\n", .{});
}
