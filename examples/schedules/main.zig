const std = @import("std");
const Cronz = @import("cronz");

/// Demonstrates every supported field form. The scheduler runs for a few
/// seconds and then stops itself, so the example is finite and easy to test.
pub fn main(init: std.process.Init) !void {
    const cronz = try Cronz.create(init.gpa, init.io);
    defer cronz.destroy();

    try cronz.AddCronJob("*/2 * * * * *", "wildcard-step", everyTwoSeconds);
    try cronz.AddCronJob("0,5,10,15,20,25,30,35,40,45,50,55 * * * * *", "list", listedSeconds);
    try cronz.AddCronJob("10-20/5 * * * * *", "range-step", steppedRange);
    // Five-field form: fires once per matching minute, at second zero.
    try cronz.AddCronJob("* * * * *", "five-fields", everyMinute);

    std.Io.sleep(init.io, std.Io.Duration.fromSeconds(5), .awake) catch {};
    cronz.stop();
    cronz.Run();
}

fn everyTwoSeconds() !void {
    std.debug.print("*/2        -> every two seconds\n", .{});
}

fn listedSeconds() !void {
    std.debug.print("0,5,...    -> listed seconds\n", .{});
}

fn steppedRange() !void {
    std.debug.print("10-20/5    -> seconds 10, 15, 20\n", .{});
}

fn everyMinute() !void {
    std.debug.print("* * * * *  -> second zero of every minute\n", .{});
}
