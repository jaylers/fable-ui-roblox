# Fable performance

Measured in Roblox Studio (Play session, client) on the machine below. Numbers from other machines will differ;
a low-end device (an old phone, for example) will be slower in absolute terms, so read the **ratios** (Fable
against a hand-written equivalent) more than the microseconds. Everything here can be rerun (section 7).

| | |
|---|---|
| Machine | MacBook Pro (MacBookPro18,3), Apple M1 Pro, 8 cores, 16 GB, macOS 27.2.1 |
| Roblox Studio | 0.748.0.7481526 |
| Lune | 0.11.1 (for the numbers marked Lune; its Instances are fakes) |
| Commit | see `git log` (the Milestone 7 commit) |
| Method | `os.clock()` around the operation; one warm-up round, then N rounds (given per table), median; the runs of Fable and of the hand-written baselines are **interleaved** so a slow moment hits all of them; the coefficient of variation (cv) is printed in the tool output |
| Baselines | written by hand in the same file and measured in the same run: *direct* = a raw `instance.Prop = value` for every update (the strict reading of the spec, and the pass criterion); *guarded* = the same write only if the value changed (what hand-written reactive code does) |

## 1. Headline

| What | Result |
|---|---|
| Many updates to a property in one frame (batching) | **3 to 4 times faster** than writing every update (numeric, UDim2, Color3, boolean properties), and **150 times** for a `Text` property: Fable writes once |
| One update, one write, `set` + `flush` each time, on an expensive property (`Text`) | **1.02x** of a raw write; with 3 or 6 bound properties on one Instance 1.09x and 1.26x; through two Computeds 1.12x |
| The same, on the cheapest properties (Rotation, Size, Color3, Visible) | 1.9x to 2.3x: Fable adds about **0.43 microseconds** per update to a 0.3 to 0.5 microsecond write (section 3.1) |
| A list of 500 items: add, remove, reorder, change | **1.0x to 1.48x** of a hand-written loop (add 500: 1.40x, remove 250: 1.48x, add / remove / swap one item: 0.85x to 1.02x, reverse: 1.00x, change all: 1.06x) |
| 200 Tweens/Springs | **one scope per frame** in the MicroProfiler (a hand-written version has 200); the loop costs 0.17 ms per frame for the 200 (section 3.3) |
| Build and destroy a UI (35 Instances, bindings, events, a ForEach, a running Tween and Spring) 1,000 times | 0.57 ms each; **no Fable object, link or connection left behind; memory flat** after the first 250 rounds (section 3.4) |
| Soak: 500 slots changing every frame for 30 minutes with list and panel churn | counters identical in every cycle and zero after destroy; retained memory **+3.9 KB per minute** (limit 50), see section 3.5 |

## 2. Where the time goes in one update

The price of a Fable property update is fixed, so it shows most when the engine write itself is cheap.

| Step (Studio, nanoseconds, 20,000 updates) | ns |
|---|---|
| raw write of a numeric property (`Rotation`) | 310 to 400 |
| the same through a function call | 310 |
| the same inside `pcall` | 350 (+39) |
| a minimal hand-written reactive pipeline (set, queue, loop, write) | 340 to 370 |
| `Value:set` with no subscriber | 80 |
| Fable: set + queue + flush + bound write (everything) | 750 |

So a Fable update is about 2.3x a raw write when the write is one cheap engine call, and about 1.0x when the write
is expensive (a `Text` change costs 16 microseconds, because the engine lays the text out). The extra 0.43
microseconds (the real difference between 2.3x and 1.0x: under half a microsecond) buy the dependency graph (no glitches, a Computed recomputed once), the equality checks, the
batching and the safe error handling. Removing them to approach the minimal pipeline would give up exactly those.
At 3,000 slot updates per second (the stress demo) the whole cost is about 1.3 ms of a second.

## 3. The four benchmarks of the spec

### 3.1 State -> property (benchmark 1), 10,000 updates per run

Studio, 15 runs (the `Text` row: 2,000 updates and 3 runs; the A3-Text, A4 and A5 rows: 2,000 updates and 5 runs, because
writing 10,000 different texts overruns the time limit of a tool call). `x direct` is the pass criterion (1.5x).

| Scenario | Fable | direct | x direct | x guarded | gate |
|---|---|---|---|---|---|
| **A1** `Text` (string), set + flush per update | 33.5 ms | 33.0 ms | **1.02x** | 1.02x | ok |
| **A1** `Rotation` (number) | 7.52 ms | 3.28 ms | 2.29x | 2.27x | over |
| **A1** `Size` (UDim2) | 8.11 ms | 3.50 ms | 2.31x | 2.22x | over |
| **A1** `BackgroundColor3` (Color3) | 9.83 ms | 5.19 ms | 1.90x | 1.84x | over |
| **A1** `Visible` (boolean) | 7.99 ms | 3.67 ms | 2.18x | 2.17x | over |
| **A2** the same updates in one batch, `Rotation` | 1.05 ms | 3.28 ms | 0.32x | | faster |
| **A2** `Size` / `Color3` / `Visible` / `Text` | 1.21 / 1.19 / 1.03 ms / 0.22 ms | 3.50 / 5.19 / 3.67 / 33.0 ms | 0.34x / 0.23x / 0.28x / 0.007x | | faster |
| **A3** 100 Instances x 100 rounds, `Text` | 33.0 ms | 31.4 ms | **1.05x** | | ok |
| **A3** the same, `Size` | 7.49 ms | 3.49 ms | 2.14x | | over |
| **A4** 3 bound properties on one Instance, one changes per update | 13.2 ms | 12.1 ms | **1.09x** | | ok |
| **A4** 6 bound properties | 8.12 ms | 6.46 ms | **1.26x** | | ok |
| **A5** state -> 2 Computeds -> `Text` | 39.6 ms | 35.2 ms | **1.12x** | | ok |

Reading it: the scenarios that miss the 1.5x line are the ones where the engine write is a fraction of a
microsecond and where a `flush` is done after **every single** update, which is the worst case for a batching
library (in a real frame the updates are batched, and that is A2: 3 to 150 times faster). The absolute extra cost
is the same 0.42 to 0.46 microseconds in all of them. They are **accepted** (decision of the owner, see the
design notes): getting under 1.5x would mean dropping batching, the equality checks, or the error protection.
The same table on Lune (fake Instances, where a write costs 0.8 microseconds): `docs/performance.md` section 6.

### 3.2 Lists of 500 items (benchmark 2)

A `ForEach` of items made of a Frame and a TextLabel, against a hand-written loop that makes the same Instances and
sets the same properties. Studio, 15 runs. The one-item operations do 20 in a row and report one (a single
operation is 0.1 ms, which an engine hitch can double).

| Operation | Fable | by hand | ratio | Instances created (Fable / by hand) |
|---|---|---|---|---|
| add 500 items to an empty list | 20.9 ms | 14.9 ms | 1.40x | 1000 / 1000 |
| add 1 item at the end | 0.074 ms | 0.073 ms | 1.02x | 2 / 2 |
| remove 1 item (the last) | 0.038 ms | 0.044 ms | 0.85x | 0 / 0 |
| remove 250 items (the last half) | 1.79 ms | 1.22 ms | **1.48x** | 0 / 0 |
| reverse the list | 8.23 ms | 8.24 ms | 1.00x | **0 / 0** |
| swap the first and the last item | 0.066 ms | 0.074 ms | 0.89x | **0 / 0** |
| change the value of all 500 items | 8.41 ms | 7.95 ms | 1.06x | **0 / 0** |

Every case that has no new key creates no Instance. A list of 2,000 items (3 runs): add 2,000: 1.39x, remove 1,000:
1.52x, reverse: 1.06x. (5,000 items overran the time limit of a tool call.)

Before Milestone 7 removing 250 items was **2.00x** (2.67 ms against 1.34 ms). The time was Fable's cleanup around
the engine's `Destroy()`, not `Destroy()` itself: the connections of an Instance that the scope destroys are no
longer disconnected one by one (the engine drops them), the cleanup loop of a scope uses one `pcall` instead of one
per object, an owned Instance put into an owned parent is destroyed by the parent's owner bottom-up instead of
being destroyed a second time (an already destroyed Instance still costs 0.9 microseconds to call `Destroy()` on),
destroyed objects share one metatable instead of allocating one each, and `ForEach` skips the update call for
values that did not change.

### 3.3 Animations (benchmark 3)

200 Tweens and Springs, `AnimationLoop`:

| | Result |
|---|---|
| Scopes in the MicroProfiler per frame (LibMP, scope names put around the loop with `debug.profilebegin`) | **Fable: 1**; hand-written, one connection each: 200 |
| Time of the loop per frame, 200 animations (value states, no property writes) | 0.174 ms (0.87 microseconds per animation) |
| For comparison: 200 hand-written connections, a trivial lerp and one property write each | 0.089 ms |
| Lune, per animation per frame: Tween(number) / Spring(number) / Tween(UDim2) / Spring(Vector3) | 0.33 / 0.67 / 1.35 / 2.39 microseconds |
| `TweenService:GetValue`, per call | 74 to 115 ns (a plain Luau formula for Quad Out: 16 ns) |

At 60 frames per second the loop for 200 animations is about 1% of a frame. The MicroProfiler numbers were taken with
Studio drawing at 15 frames per second (the window was not in front): the counts per frame are valid, and the time
per frame is CPU time; the rerun for the final figure could not be done (Studio was not rendering when it was tried, and `ProfileRunner` refuses to report then); run `ProfileRunner` (section 7) with the Studio window in front to replace it. The
hand-written comparison does less work per animation (no easing, no flush), so it is a reminder of what one
connection per animation costs in structure, not a speed claim.

### 3.4 Build and destroy a UI 1,000 times (benchmark 4)

A UI with a Frame, a UIScale, a button with an event and a `Visible` change handler, bound texts, a `ForEach` of 10
labels, a Tween and a Spring that are running when it is destroyed.

| | Result |
|---|---|
| Time per build and destroy | 0.57 ms |
| Fable counters (`edges`, `live`, `connections`) before and after 1,000 rounds | 0 -> 0, 0 -> 0, 0 -> 0 |
| Retained Lua memory (lowest value seen while garbage drives the collector) | baseline 7,613 KB; after 250 rounds 7,807 KB; 500: 7,807; 750: 7,809; 1,000: 7,810 KB |

The first 250 rounds add 194 KB (caches and growth of internal tables, once); the next 750 add 3 KB.

### 3.5 Soak test: 30 minutes

A 500-slot list (`ForEach`, 4 Instances per slot pair) in which 50 slots change **every frame**, plus a churn that
repeats every 12 seconds (reverse the list, add 10 slots, remove 10, destroy and rebuild a panel with bindings, an
event, a `ForEach` and a running Tween and Spring). Run in a fresh Play session with nothing else loaded. Memory is
probed every minute with the updates paused and garbage driving the collector for 14 seconds (the lowest count seen).

| Check | Result |
|---|---|
| Fable counters at the end of each 12-second cycle (edges / live / connections) | **2030 / 2546 / 1516 in every cycle**, and the Instance count 1515 in every cycle |
| After destroying everything | **0** Instances, **0** edges, **0** live objects, **0** connections left |
| Retained memory at the 31 probes | between 11,772 and 12,038 KB (11,811 KB at 0.3 min, 12,038 KB at 30.3 min) |
| Slope of the retained memory (criterion: under 50 KB per minute) | **+3.9 KB per minute: meets the criterion** |

The raw memory a user sees in the Studio memory counter swings between 12 and 18 MB (the collector's sawtooth); the
retained estimate is the steady part under it. `collectgarbage("count")` is the only memory call a Roblox script has,
so the estimate is the lowest count seen while garbage drives the collector, not a forced full collection. The probe
noise is now about 100 KB, small enough against the 1,500 KB that 50 KB per minute allows over 30 minutes.

History: a first 10-minute run (probes every 2 minutes, 6-second windows) was too noisy to decide (+155 KB per minute with
probes moving by 800 KB), which is why the probe was changed; it is not a different result of the code, the counters were
identical then too. A run before the leak of section 5 was fixed measured +19.6 and +31.8 KB per minute.

## 4. Decisions that were deferred to Milestone 7

| Question | Measured | Decision |
|---|---|---|
| `pcall` around every bound property write | pcall adds 39 ns = 5.2% of a Fable update (9.8% of a raw write); limit set: 10% of an update | **kept** |
| One effect per property or one per Instance | a prototype with one effect per Instance: updates -5% / +8% / +26% (1 / 3 / 6 bound properties; it re-reads every source when one changes); the limit was 25% faster | **kept one effect per property** |
| `TweenService:GetValue` | 74 to 115 ns per call; limit 1 microsecond | **kept** (exact, and follows the engine's easing) |
| Depth of a Computed chain in Roblox | works to about **3,970 levels** (Lune: about 3,500); limit 500 | **kept the recursive pull** |
| `debug.profilebegin` scopes around the animation loop and the flush | one `profilebegin` + `profileend` pair costs 57 ns (limit 1 microsecond; two pairs per frame at most) | **always on** (Roblox only) |

## 5. Bugs the benchmarks found (fixed)

* **A stack overflow in a deep Computed chain left a counter raised.** When a chain was deeper than the stack (about
  3,970 levels), the error came from the call to `pcall` itself and skipped the line that undid `depth += 1`, so
  every later `Value:set` failed with "cannot be called inside a Computed callback" until the game restarted. Now
  each level restores the depth it started from (a regression test builds a chain of 12,000).
* **A leak found by the soak test (introduced earlier in this milestone):** a parent's list of owned children kept the
  owner object of every child that had ever been removed from it, so a long-lived list container grew without end.
  The list is now a set and a child leaves it when it is destroyed, also when it is destroyed from outside.

## 6. Lune numbers (fake Instances, for tracking regressions, not for claims)

`lune run scripts/bench`. A write to a fake Instance costs about 0.8 microseconds, so the ratios against a raw write
differ from Studio's (A1: 2.3x to 3.5x; remove 250 items 3.1x, because destroying a fake Instance is almost free and
Fable's cleanup is then all that is left). Core operations: `Value:set` 111 ns, a Computed update 0.9 microseconds in a
fan-out of 1,000 or a chain of 100, create + use + destroy a scope with a Value, a Computed and an Observer 8.7
microseconds. Heap growth on the hot paths (Value, Computed, Observer, Tween, Spring): 0.00 KB.

## 7. How to rerun

Everything runs through Rojo and the Roblox_Studio MCP, in a Play session (see `docs/testing.md`). Studio must be
rendering (a window on another Space, hidden or on a locked screen draws no frames).

```lua
-- datamodel_type "Client"; start a new Play session after changing a file
return require(game.ReplicatedStorage.Benchmarks.CoreRunner)("updates", { runs = 15, filter = "A1 Rotation" })
return require(game.ReplicatedStorage.Benchmarks.CoreRunner)("churn")
return require(game.ReplicatedStorage.Benchmarks.ListRunner)(500, 15, nil, "remove 250")
return require(game.ReplicatedStorage.Benchmarks.DecisionsRunner)("pcall")   -- "granularity", "getvalue", "chain"
return require(game.ReplicatedStorage.Benchmarks.ProfileRunner)(200)
require(game.ReplicatedStorage.Benchmarks.SoakRunner)("start", 1800)          -- then "status" every few minutes
```

On Lune: `lune run scripts/bench`.
