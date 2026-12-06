const std = @import("std");
const Cronz = @import("cronz");

pub fn main(init: std.process.Init) !void {
    const cronz = try Cronz.create(init.gpa, init.io);
    defer cronz.destroy();

    try cronz.AddCronJob("*/2 * * * * *", "background-task", backgroundTask);

    // Run the scheduler on its own thread while main() does other work.
    const scheduler = try std.Thread.spawn(.{}, Cronz.Run, .{cronz});

    for (1..5) |i| {
        std.debug.print("main work {d}/5\n", .{i});
        std.Io.sleep(init.io, std.Io.Duration.fromMilliseconds(500), .awake) catch {};
    }

    // stop() is safe to call from another thread; Run() then returns and the
    // join releases the scheduler thread handle.
    cronz.stop();
    scheduler.join();
}

fn backgroundTask() !void {
    std.debug.print("background cron task executed\n", .{});
}
