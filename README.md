![cronz](./docs/cronz.webp)

`cronz` schedules repeatable tasks using crontab notation. 

It targets **Zig 0.17.0 or newer** and has **no third-party dependencies** only the standard library.

- Second-level schedules are supported: `* * * * * *`.
- A schedule is parsed once when the job is added; ticking performs no allocations.
- The caller supplies a `std.Io` (available as `init.io` in a 0.17 `main`) for sleeping, clocks, and timekeeping.

The full usage guide is a single VitePress landing page in [`docs/`](./docs/index.md).
Run it locally with `bun run docs:dev` (or `npm run docs:dev`) from the repository root.

### [Basic example](./examples/basic/main.zig)

```zig
const std = @import("std");
const Cronz = @import("cronz");

pub fn main(init: std.process.Init) !void {
    const cronz = try Cronz.create(init.gpa, init.io);
    defer cronz.destroy();

    // Every 0th, 10th, 20th, 30th and 40th second of each minute.
    try cronz.add_cron_job("0,10,20,30,40 * * * * *", "task-1", task1);

    // Every two seconds.
    try cronz.add_cron_job("*/2 * * * * *", "task-2", task2);

    // Blocks until SIGINT/SIGTERM or another thread calls stop().
    cronz.run();
}

fn task1() !void {
    std.debug.print("Task 1 performed\n", .{});
}

fn task2() !void {
    std.debug.print("Task 2 performed\n", .{});
}
```

![alt](./docs/basic.webp)

## Installation

Add cronz to your `build.zig.zon` (let `zig fetch` fill in the hash):

```bash
zig fetch --save git+https://github.com/im-ng/cronz.git
```

A local checkout works too:

```zig
.{
    .name = .my_app,
    .version = "0.1.0",
    .fingerprint = 0xYOUR_FINGERPRINT,
    .minimum_zig_version = "0.17.0",
    .dependencies = .{
        .cronz = .{ .path = "../cronz" },
    },
    .paths = .{ "build.zig", "build.zig.zon", "src" },
}
```

Wire the module into your `build.zig`:

```zig
const cronz = b.dependency("cronz", .{});
exe.root_module.addImport("cronz", cronz.module("cronz"));
```

Cronz has no transitive dependencies, so consumers only declare `cronz`.

## Public API

Everything is exported from the `cronz` module root; there are no other public files.

### Types

```zig
pub const CronError = error{BadScheduleFormat};
pub const DateTime = struct {
    year: u16,
    month: u8,   // 1-12
    day: u8,     // 1-31
    hour: u8,    // 0-23
    minute: u8,  // 0-59
    second: u8,  // 0-59
    weekday: u8, // 0 = Sunday, 6 = Saturday
};
```

`DateTime.now(io)` reads the UTC wall clock; `DateTime.from_seconds(timestamp)`
converts Unix seconds. `Cronz.DateTime` and `Cronz.CronError` are re-exported so
consumers don't need to import internal files.

### Functions

```zig
pub fn create(allocator: std.mem.Allocator, io: std.Io) !*Cronz
pub fn create_without_signals(allocator: std.mem.Allocator, io: std.Io) !*Cronz
pub fn add_cron_job(
    self: *Cronz,
    schedule: []const u8,
    name: []const u8,
    hook: *const fn () anyerror!void,
) !void
pub fn add_cron_job_with_context(
    self: *Cronz,
    schedule: []const u8,
    name: []const u8,
    userdata: ?*anyopaque,
    hook: *const fn (?*anyopaque) anyerror!void,
) !void
pub fn run(self: *Cronz) void
pub fn stop(self: *Cronz) void
pub fn destroy(self: *Cronz) void
```

The 0.2 names — `AddCronJob`, `AddCronJobWithContext`, `Run`,
`createWithoutSignals` and `fromSeconds` — remain as compatibility aliases.

| Function | Behavior |
| --- | --- |
| `create` | Starts the scheduler thread immediately and returns the scheduler. `allocator` must remain valid for the scheduler's lifetime and be thread-safe; `io` must also be usable from the scheduler thread (it drives the tick sleep, elapsed-time clock, and UTC clock). Errors: out-of-memory or thread-spawn failure. SIGINT/SIGTERM handlers are installed for the most recently created instance. |
| `create_without_signals` | Same as `create`, but does not install SIGINT/SIGTERM handlers. Use it when the host application owns signal handling and calls `stop()` from its own handler or main loop. |
| `add_cron_job` | Parses `schedule` once and registers `hook`. Returns `Cronz.CronError.BadScheduleFormat` for malformed schedules, or an allocator error. A plain `fn () !void` coerces to the required `*const fn () anyerror!void`. `name` is stored as a borrowed slice — keep it alive for as long as the job is registered, or duplicate it before calling. Hook errors are logged and do not stop the scheduler. |
| `add_cron_job_with_context` | Like `add_cron_job`, but passes `userdata` to the hook on every run. The pointer is borrowed and must stay alive until `destroy`. Frameworks use it to supply a per-run context without capturing closures. |
| `run` | Joins the scheduler thread and blocks until `stop()` or a signal. Idempotent: calling it again after a join returns immediately. |
| `stop` | Sets an atomic stop flag; it does not join. Safe to call from a signal handler or another thread. The loop notices the flag after its current tick (up to roughly one second later). |
| `destroy` | Stops, joins, frees every job and the `Cronz` struct itself. Safe to call after `run()`. Call it exactly once, and do not use the pointer afterwards. |

### Logging

cronz debug messages are off by default, so using it as a dependency does not
add noise to the host application's log stream. Errors still go through the
host logger with the `cronz` scope. To see debug messages, enable the option
when depending on cronz:

```zig
const cronz = b.dependency("cronz", .{ .logs = true });
```

The examples accept the same switch: `zig build -Dlogs=true basic`.

### Notes and constraints

- Hooks run on the scheduler thread, one at a time. Do not call `add_cron_job`
  from inside a hook: the job list mutex is held while hooks run, so that would
  deadlock. Register all jobs before calling `run()` (or from a separate thread
  while no hook is executing).
- Only one `Cronz` per process should rely on signal handling: `create()`
  installs SIGINT/SIGTERM handlers targeting the most recently created
  instance, so it will override an application's own handlers for those two
  signals. Applications that manage signals themselves should use
  `create_without_signals` and call `stop()` from their handler.
- Day-of-month and day-of-week are both matched (AND), so restricting both
  requires both to match.

### Lifecycle

```zig
const cronz = try Cronz.create(alloc, io);
defer cronz.destroy();          // stop + join + free; safe after run()

// either block until a signal ...
cronz.run();

// ... or stop explicitly from another thread
// cronz.stop();
// cronz.run();
```

### Supported crontab notation

| Format | Meaning |
| --- | --- |
| `* * * * * *` | Every second (6 fields include seconds). |
| `* * * * *` | Every minute, at second zero (5 fields). |
| `1-10 * * * * *` | Seconds 1 through 10. |
| `*/2 * * * * *` | Every second second. |
| `10-20/5 * * * * *` | Seconds 10, 15, 20. |
| `0,5,10-20/5,*/30 * * * * *` | Comma-mixed singles, ranges with steps, and wildcards. |

Fields may be separated by spaces or tabs. Validation rejects out-of-range values, inverted ranges, zero steps, non-numeric text, extra fields, and trailing garbage. Day-of-month and day-of-week are both matched, so restricting both requires both to match.

## Examples

Run any example with `zig build <name>` from the `examples/` directory:

| Example | What it shows |
| --- | --- |
| [`basic`](./examples/basic/main.zig) | Minimal setup, list and step schedules, signal-driven shutdown. |
| [`thread`](./examples/thread_mode/main.zig) | Scheduler on its own thread, work on the main thread, explicit `stop()`. |
| [`schedules`](./examples/schedules/main.zig) | All supported field forms plus a finite run that stops itself. |
| [`lifecycle`](./examples/lifecycle/main.zig) | `stop()` from another thread, `run()`, and `destroy()`. |

```bash
cd examples
zig build schedules
./zig-out/bin/schedules
```

## Tests

```bash
zig build test          # from the repository root
cd examples && zig build test
```

Coverage includes field parsing (steps, ranges, lists, malformed input), five-field semantics, tab separators, UTC/weekday conversion, matching, and the public API's error handling.

## 📄 License

MIT License - see the [LICENSE](./LICENSE)
