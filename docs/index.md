<script setup>
import { computed, onMounted, onUnmounted, ref } from "vue";

const tick = ref(0);
const playing = ref(true);
let timer;

const second = computed(() => tick.value % 60);
const minute = computed(() => Math.floor(tick.value / 60) % 60);
const hour = computed(() => Math.floor(tick.value / 3600) % 24);
const weekday = computed(
  () => ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"][
    Math.floor(tick.value / 86400) % 7
  ],
);
const matched = computed(() => second.value % 2 === 0);
const clock = computed(
  () =>
    `${String(hour.value).padStart(2, "0")}:` +
    `${String(minute.value).padStart(2, "0")}:` +
    `${String(second.value).padStart(2, "0")}`,
);
const trace = ref([]);

const presets = [
  {
    label: "*/2 * * * * *",
    note: "every two seconds",
    values: Array.from({ length: 60 }, (_, i) => i).filter((i) => i % 2 === 0),
  },
  {
    label: "0,5,10,... * * * * *",
    note: "listed seconds",
    values: [0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55],
  },
  {
    label: "10-20/5 * * * * *",
    note: "seconds 10, 15 and 20",
    values: [10, 15, 20],
  },
  {
    label: "* * * * *",
    note: "five fields, second zero only",
    values: [0],
  },
];
const active = ref(0);
const selected = computed(() => presets[active.value]);
const cells = Array.from({ length: 60 }, (_, i) => i);

function advance() {
  tick.value += 1;
  const line = matched.value ? "matched */2 → task fired" : "no match → idle";
  trace.value.unshift(`${clock.value}  ${line}`);
  if (trace.value.length > 6) {
    trace.value.pop();
  }
}

function reset() {
  tick.value = 0;
  trace.value = [];
  advance();
}

onMounted(() => {
  advance();
  timer = setInterval(() => {
    if (playing.value) {
      advance();
    }
  }, 1000);
});

onUnmounted(() => {
  if (timer) {
    clearInterval(timer);
  }
});
</script>

<div class="cz-home">

<section class="cz-section cz-hero" id="top">

<div>

<div class="cz-eyebrow">Zig 0.17 · standard library only</div>

<h1>Write the schedule.<br /><span class="cz-hl">Forget the clock.</span></h1>

<p class="cz-lead">
cronz parses a crontab string once and calls your hook when the fields line up.
No regex, no date library, no platform timers. You hand it an <code>std.Io</code>
and it handles the waiting.
</p>

<div class="cz-cta">
<a class="cz-btn cz-btn-accent" href="#get-started">Get started <span>→</span></a>
<a class="cz-btn" href="#notation">Notation reference</a>
</div>

<div class="cz-band">
<span class="cz-tag">STD ONLY</span>
<span><code>zig build test</code> · 8 tests · 0 dependencies</span>
</div>

</div>

<div class="cz-clock">
<div class="cz-clock-bar">
<span class="cz-dot r"></span><span class="cz-dot y"></span><span class="cz-dot g"></span>
<span style="margin-left: 8px">scheduler tick · */2 * * * * *</span>
<span class="cz-pulse" :class="{ on: matched }"></span>
</div>
<div class="cz-clock-body">
<div class="cz-time">{{ clock.slice(0, 5) }}<span>:{{ clock.slice(6) }}</span></div>
<div class="cz-clock-meta">{{ weekday }} · UTC · {{ playing ? "running" : "paused" }} · tick {{ tick }}</div>
<ul class="cz-trace">
<li v-for="(line, i) in trace" :key="i"><span class="cz-prompt">›</span>{{ line }}</li>
</ul>
<div class="cz-clock-actions">
<button class="cz-mini" @click="playing = !playing">{{ playing ? "pause" : "resume" }}</button>
<button class="cz-mini" @click="reset">reset</button>
</div>
</div>
</div>

</section>

<section class="cz-section" id="why">

<div class="cz-eyebrow">why it exists</div>

<h2>Small enough to read. Steady enough to trust.</h2>

<p class="cz-intro">
A scheduler should not drag a regex engine and a timezone database into your
binary. cronz keeps the parser, the clock and the thread in four source files.
Everything else is your application's job.
</p>

<div class="cz-cards">
<div class="cz-card">
<h3>Zero dependencies</h3>
<p>Only the Zig standard library. No package fetch, no C linkage, no helper binaries at build time.</p>
</div>
<div class="cz-card">
<h3>Second precision</h3>
<p>Six fields give you seconds. Five fields still work and fire once at second zero.</p>
</div>
<div class="cz-card">
<h3>Your Io, your rules</h3>
<p>Sleeping, timing and the UTC clock all go through the <code>std.Io</code> you pass in.</p>
</div>
<div class="cz-card">
<h3>Strict parsing</h3>
<p>Bad steps, inverted ranges and trailing garbage return one error instead of silently firing.</p>
</div>
</div>

</section>

</div>

<div class="cz-doc">

## Get started {#get-started}

Add the module. `zig fetch` writes the current commit and hash into your manifest.

```bash
zig fetch --save git+https://github.com/im-ng/cronz.git
```

For a local checkout, use a path dependency:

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

Import it in `build.zig`:

```zig
const cronz = b.dependency("cronz", .{});
exe.root_module.addImport("cronz", cronz.module("cronz"));
```

Then write the scheduler. A 0.17 `main` receives the allocator and the Io.

```zig
const std = @import("std");
const Cronz = @import("cronz");

pub fn main(init: std.process.Init) !void {
    const cronz = try Cronz.create(init.gpa, init.io);
    defer cronz.destroy();

    // Every 0th, 10th, 20th, 30th and 40th second of the minute.
    try cronz.add_cron_job("0,10,20,30,40 * * * * *", "task-1", task1);

    // Every two seconds.
    try cronz.add_cron_job("*/2 * * * * *", "task-2", task2);

    // Blocks until SIGINT, SIGTERM, or another thread calls stop().
    cronz.run();
}

fn task1() !void {
    std.debug.print("task 1 performed\n", .{});
}

fn task2() !void {
    std.debug.print("task 2 performed\n", .{});
}
```

</div>

<div class="cz-home">

<section class="cz-section" id="notation">

<div class="cz-decoder-stack">

<div class="cz-decoder-head">
<div class="cz-eyebrow">notation</div>
<h2>Read a schedule. See the seconds it fires.</h2>
<p class="cz-intro">
Each tile is one second in a minute. Lit tiles are the positions where the job
runs. The green outline follows the live clock above. The tables below use the
same six fields, in the same order.
</p>
</div>

<div class="cz-decoder">
<div class="cz-presets">
<button v-for="(p, i) in presets" :key="p.label" class="cz-preset" :class="{ active: i === active }" @click="active = i">{{ p.label }}</button>
</div>
<div class="cz-grid">
<div v-for="i in cells" :key="i" class="cz-cell" :class="{ on: selected.values.includes(i), now: second === i }">{{ i }}</div>
</div>
<p class="cz-decoder-note"><code>{{ selected.label }}</code> → {{ selected.note }} · {{ selected.values.length }} of 60 seconds.</p>
<p class="cz-decoder-note">Use spaces or tabs between fields. Day and weekday must both match when you restrict both.</p>
</div>

<div class="cz-ref-row">

<div class="cz-ref">
<h3>Fields, left to right</h3>
<table>
<tbody>
<tr><th>Field</th><th>Range</th><th>Meaning</th></tr>
<tr><td>second</td><td>0–59</td><td>Only in six-field schedules.</td></tr>
<tr><td>minute</td><td>0–59</td><td>Minute of the hour.</td></tr>
<tr><td>hour</td><td>0–23</td><td>Hour of the day, UTC.</td></tr>
<tr><td>day</td><td>0–31</td><td>Day of the month.</td></tr>
<tr><td>month</td><td>0–12</td><td>Month of the year.</td></tr>
<tr><td>weekday</td><td>0–6</td><td>0 is Sunday.</td></tr>
</tbody>
</table>
</div>

<div class="cz-ref">
<h3>Notation</h3>
<table>
<tbody>
<tr><th>Format</th><th>Fires at</th></tr>
<tr><td><code>* * * * * *</code></td><td>Every second.</td></tr>
<tr><td><code>* * * * *</code></td><td>Second zero of each minute.</td></tr>
<tr><td><code>1-10 * * * * *</code></td><td>Seconds 1 through 10.</td></tr>
<tr><td><code>*/2 * * * * *</code></td><td>Every second second.</td></tr>
<tr><td><code>10-20/5 * * * * *</code></td><td>Seconds 10, 15, 20.</td></tr>
<tr><td><code>0,5,10-20/5,*/30 * * * * *</code></td><td>Mixed singles, ranges and steps.</td></tr>
</tbody>
</table>
</div>

</div>

</div>

</section>

</div>

<div class="cz-doc">

## Public API {#api}

Everything is exported from the `cronz` module root.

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

`DateTime.now(io)` reads the UTC wall clock. 

`DateTime.from_seconds(timestamp)` converts Unix seconds. 

The `fromSeconds` alias still works.

### Functions

```zig
pub fn create(allocator: std.mem.Allocator, io: std.Io) !*Cronz
pub fn create_without_signals(allocator: std.mem.Allocator, io: std.Io) !*Cronz
pub fn add_cron_job(self: *Cronz, schedule: []const u8, name: []const u8, hook: *const fn () anyerror!void) !void
pub fn add_cron_job_with_context(self: *Cronz, schedule: []const u8, name: []const u8, userdata: ?*anyopaque, hook: *const fn (?*anyopaque) anyerror!void) !void
pub fn run(self: *Cronz) void
pub fn stop(self: *Cronz) void
pub fn destroy(self: *Cronz) void
```

| Function | Behavior |
| --- | --- |
| `create` | Starts the thread and installs SIGINT/SIGTERM handlers for this instance. The allocator and Io must stay valid while the scheduler runs. |
| `create_without_signals` | Same, but leaves process signal handling alone. Use it when the host app owns shutdown. |
| `add_cron_job` | Parses and registers a hook. Returns `CronError.BadScheduleFormat` for a bad schedule. The `name` slice is borrowed. |
| `add_cron_job_with_context` | Passes `userdata` to the hook on every run. The pointer is borrowed and must live until `destroy`. |
| `run` | Joins the thread and blocks until a signal or `stop()`. Calling it twice is safe. |
| `stop` | Sets an atomic flag without joining. Safe from a signal handler or another thread. The loop notices it after the current tick. |
| `destroy` | Stops, joins, frees the jobs and the scheduler. Call it once; the pointer is invalid afterwards. |

The names from the 0.2 release — `AddCronJob`, `AddCronJobWithContext`,
`Run`, `createWithoutSignals` and `fromSeconds` — remain as aliases.

Debug messages are off by default, so a host application does not see cronz
chatter in its own log stream. Errors still use the `cronz` log scope. To opt
in, enable the build option: `b.dependency("cronz", .{ .logs = true })`.

::: warning
Hooks run one at a time on the scheduler thread. Do not call `add_cron_job`
from inside a hook: the job-list mutex is held while hooks run, so that would
deadlock. Register jobs before calling `run`, or from another thread while no
hook is executing.
:::

## Lifecycle {#lifecycle}

```zig
const cronz = try Cronz.create(alloc, io);
defer cronz.destroy(); // stop + join + free; safe after run()

cronz.run(); // blocks until a signal or stop()
```

To drive shutdown yourself, use `create_without_signals` and call `stop` from
your own handler or another thread. The `lifecycle` example shows a thread that
stops the scheduler after four seconds.

## Examples {#examples}

| Example | Shows |
| --- | --- |
| [`basic`](https://github.com/im-ng/cronz/blob/main/examples/basic/main.zig) | Minimal setup, list and step schedules, signal shutdown. |
| [`thread`](https://github.com/im-ng/cronz/blob/main/examples/thread_mode/main.zig) | Scheduler on a worker thread, explicit `stop()`. |
| [`schedules`](https://github.com/im-ng/cronz/blob/main/examples/schedules/main.zig) | Every notation form in a finite five-second run. |
| [`lifecycle`](https://github.com/im-ng/cronz/blob/main/examples/lifecycle/main.zig) | `stop()` from another thread, `run()`, `destroy()`. |

```bash
cd examples
zig build schedules
./zig-out/bin/schedules
```

</div>

<div class="cz-home">

<section class="cz-section cz-foot">

cronz · MIT licensed · built with Zig 0.17 and VitePress

</section>

</div>
