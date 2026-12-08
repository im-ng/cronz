const std = @import("std");
const Cronz = @import("cronz");

/// Shows every supported field form. The example runs for a few seconds and
/// stops itself, so it finishes without a signal.
pub fn main(init: std.process.Init) !void {
    const cronz = try Cronz.create(init.gpa, init.io);
    defer cronz.destroy();

    try cronz.add_cron_job("*/2 * * * * *", "wildcard-step", every_two_seconds);

    try cronz.add_cron_job("0,5,10,15,20,25,30,35,40,45,50,55 * * * * *", "list", listed_seconds);

    try cronz.add_cron_job("10-20/5 * * * * *", "range-step", stepped_range);

    // The five-field form fires once per matching minute, at second zero.
    try cronz.add_cron_job("* * * * *", "five-fields", every_minute);

    try std.Io.sleep(init.io, std.Io.Duration.fromSeconds(5), .awake);
    cronz.stop();
    cronz.run();
}

fn every_two_seconds() !void {
    std.debug.print("*/2        -> every two seconds\n", .{});
}

fn listed_seconds() !void {
    std.debug.print("0,5,...    -> listed seconds\n", .{});
}

fn stepped_range() !void {
    std.debug.print("10-20/5    -> seconds 10, 15, 20\n", .{});
}

fn every_minute() !void {
    std.debug.print("* * * * *  -> second zero of every minute\n", .{});
}
