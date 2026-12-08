### cronz examples

All examples are standalone Zig 0.17 programs. From this directory, run
`zig build <name>` to build and execute one:

| Name | Source | What it demonstrates |
| --- | --- | --- |
| `basic` | [`basic/main.zig`](./basic/main.zig) | Minimal setup with list and step schedules; stops on SIGINT/SIGTERM. |
| `thread` | [`thread_mode/main.zig`](./thread_mode/main.zig) | Scheduler on a background thread while `main()` does other work. |
| `schedules` | [`schedules/main.zig`](./schedules/main.zig) | Every supported field form in a finite five-second run. |
| `lifecycle` | [`lifecycle/main.zig`](./lifecycle/main.zig) | `stop()` from another thread, `Run()`, and `destroy()`. |

```bash
zig build basic
./zig-out/bin/basic
```

Every example uses the 0.17 entry point and passes the standard library's `Io`
to the scheduler:

```zig
pub fn main(init: std.process.Init) !void {
    const cronz = try Cronz.create(init.gpa, init.io);
    defer cronz.destroy();

    try cronz.add_cron_job("*/2 * * * * *", "task-2", task2);
    cronz.run();
}
```

Run `zig build test` here to exercise the public API.
