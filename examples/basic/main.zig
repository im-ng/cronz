const std = @import("std");
const Cronz = @import("cronz");

pub fn main(init: std.process.Init) !void {
    // The caller owns the allocator and the Io. In a 0.17 main both are
    // provided by the standard library.
    const cronz = try Cronz.create(init.gpa, init.io);
    defer cronz.destroy();

    // Every 0th, 5th, 10th, 20th, 30th and 40th second of each minute.
    try cronz.AddCronJob("0,5,10,20,30,40 * * * * *", "listed-seconds", listedSeconds);

    // Every second minute.
    try cronz.AddCronJob("*/2 * * * * *", "every-other-second", everyOtherSecond);

    std.debug.print("cronz is running; press Ctrl-C to stop\n", .{});

    // Blocks until SIGINT/SIGTERM or another thread calls stop().
    cronz.Run();
}

fn listedSeconds() !void {
    std.debug.print("listed seconds: task executed\n", .{});
}

fn everyOtherSecond() !void {
    std.debug.print("every other second: task executed\n", .{});
}
