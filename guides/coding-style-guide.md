# Style (adapted from TigerBeetle TIGER_STYLE)

This is a simplified, repo-tailored version of TigerBeetle's
[TIGER_STYLE](https://github.com/tigerbeetle/tigerbeetle/blob/main/docs/TIGER_STYLE.md).
`zero` is a general-purpose web framework, so some TigerBeetle rules (static
allocation, zero dependencies, no recursion) are **adapted**, not adopted
verbatim. Rules marked **N/A** are documented exceptions, not mistakes.

## Hard rules (keep)

- `snake_case` for functions, variables, and files. Acronyms keep case
  (`VSRState`). Tech-name files like `SQL.zig`/`MQTT.zig` are accepted.
- 4-space indent. Hard 100-column limit. Braces on every `if` (no bare
  single-statement `if`).
- Comments explain **why**, as full sentences. Show your workings.
- Use options structs for named arguments when two params could be confused.
- State invariants **positively**: `if (index < count)` not `if (index >= count)`.
- Put units/qualifiers **last**: `wait_ms_max`, not `max_wait_ms`.
- **Handle every error.** No silent `catch {}`, no `catch unreachable` on
  paths that can fail. Truly-infallible sites (exact-size `bufPrint`,
  comptime-constant parse) may keep `catch unreachable` — say why in a comment.
- Prefer `@divFloor` / `@divExact` over `@divTrunc`; justify the rounding.

## Zig 0.16 idioms (verify before guessing)

When a std API doesn't compile the way you expect, **search the repo for a
working call before guessing**. The vendored std is 0.16.0 and several
constructors changed from older Zig:

- **`std.ArrayList(T)` has no `.init(allocator)`.** Construct with
  `var list = std.ArrayList(T).empty;` (see `src/otel.zig:148`), then pass the
  allocator to every method: `list.appendSlice(allocator, slice)`,
  `list.deinit(allocator)`. A `void`-returning function (`run`, thread
  entries) cannot use `try` to propagate — use `catch return;` instead.
- Prefer an existing in-repo usage as the canonical example over memory of
  older Zig syntax.

## Adapted for a web framework

- **Allocation.** Dynamic allocation is required. Control it: arenas per
  request, a `FixedBufferAllocator` bootstrap that fails fast
  (`src/app.zig`), and **cap every unbounded collection** (result sets,
  directory walks). Assert the cap.
- **Function length.** Target <= 70 lines; treat > 100 as a review trigger,
  not a hard failure (config/setup functions are the known exceptions).
- **Recursion.** Avoid. If needed, pass a depth arg and `std.debug.assert`
  it stays bounded.
- **Dependencies.** **N/A** — `zero` is batteries-included (14 Zig deps + C
  libs). Inherit upstream risk knowingly; do not add more without reason.

## Assertions

Assert pre/postconditions and invariants. Fail fast and loud. A bad input or
corrupt state must crash or return an error — never silently continue.

## Status legend

- **Fixed** — done this effort.
- **Partial** — done where it matters most; remainder documented.
- **Deferred** — intentionally not done (excluded by request, or too broad to
  change mechanically without churn/regression risk).
- **Exception** — TigerBeetle rule that does not apply here; documented why.

## Current status

| Rule                  | Status           | Evidence / fix                                                                                                    |
| --------------------- | ---------------- | ----------------------------------------------------------------------------------------------------------------- |
| Cache invalidation    | **Fixed (P0)**   | `kvstore/memory.zig` `get`/`exists` now evict expired entries on read                                             |
| `catch unreachable`   | **Partial (P0)** | Replaced on request paths (`handler.zig`, `httpServer.zig`, `kafka.zig`); comptime/infallible sites kept          |
| Silent `catch {}`     | **Partial (P0)** | `graphql.zig:mergeObjects` now propagates; best-effort stdout writes left as `catch {}`                           |
| `@divTrunc`           | **Fixed (P1)**   | 5 sites -> `@divFloor` (`utils`, `authProvider`, `generator`, `migration`, `s3`)                                  |
| Unbounded recursion   | **Fixed (P1)**   | `filestore/local.zig` depth cap (`max_walk_depth`); `cronz` `expandOccurances` length assert                      |
| Unbounded result sets | **Fixed (P1)**   | `datasource/SQL.zig` `max_query_rows = 10_000` guard on `queryRows`/`selectSlice`                                 |
| 100-column limit      | **Fixed (P2)**   | `zig fmt src/` applied; remaining >100-col lines are unwrappable string literals                                  |
| Braces on `if`        | **Exception**    | Zig already forbids braceless assignment bodies; the `~307` are `if (c) return/continue/break` (unambiguous)      |
| 70-line functions     | **Partial (P2)** | `loadKafkaPubSub` 225→~55 (`kafkaConfSet`); `authz.execute` 105→~60 (`deny`); `app.initBase` helpers; `load*` DRY |
| Dependencies          | **Exception**    | Batteries-included by design (see above)                                                                          |
| Naming                | **Deferred**     | Excluded by request: `max_*` -> `*_max`; typos `occuances`/`destrory`; abbrev in public API                       |
| Tooling               | **Fixed (P3)**   | `mem-test.sh` honors `$ZIG`/`PATH`; `Makefile clean` is a loop over `examples/*`                                  |
| Explicit `usize`      | **Deferred**     | 158 uses; bulk change risks churn/regressions — handle incrementally per file                                     |
| Compound conditions   | **Partial**      | `configureLogFormat` split; ~57 remain, mostly OR-of-null-checks (low value to split)                             |

## Done this pass

- **P0:** cache eviction; `catch unreachable` on request paths; `mergeObjects` error propagation.
- **P1:** recursion depth bounds; `@divFloor` over `@divTrunc`; `max_query_rows` cap.
- **P2:** `zig fmt src/` (100-col); split `loadKafkaPubSub` / `authz.execute` / `app.initBase`;
  DRY `load*` backends via `wireDatasource` + `registerSqlHealth`;
  `httpServer.create` (`configIntOr`/`configMsOr`); `client.createAndSendRequest` (`applyRequestMaps`).
- **P3:** `mem-test.sh` + `Makefile clean` tooling fixes; representative compound-condition split.

## Deferred (by request / risk)

- **Naming** — excluded per request.
- **`usize` -> sized types** (158 sites) and **bulk compound-condition split**
  — too broad to change mechanically without churn/regression risk; do incrementally per file.

## Still over ~100 lines (config-heavy setup, soft limit)

`httpServer.create`, `service/client.createAndSendRequest`, `datasource/SQL.loadSQL`.
These are dominated by necessary config parsing; further splits are low-value.
