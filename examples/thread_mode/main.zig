const std = @import("std");
const Cronz = @import("cronz");

pub fn main(init: std.process.Init) !void {
    const cronz = try Cronz.create(init.gpa, init.io);
    defer cronz.destroy();

    try cronz.add_cron_job("*/2 * * * * *", "background-task", background_task);

    // Run the scheduler on its own thread while main does other work.
    const scheduler = try std.Thread.spawn(.{}, Cronz.run, .{cronz});

    for (1..5) |i| {
        std.debug.print("main work {d}/5\n", .{i});

        // The sleep only paces the output. Log an interruption and continue.
        std.Io.sleep(init.io, std.Io.Duration.fromMilliseconds(500), .awake) catch |err| {
            std.debug.print("example sleep interrupted: {any}\n", .{err});
        };
    }

    // stop is safe from another thread. Run returns after the join.
    cronz.stop();

    scheduler.join();
}

fn background_task() !void {
    std.debug.print("background cron task executed\n", .{});
}
