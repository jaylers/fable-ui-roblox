# Milestone 7 plan: Benchmark and profiling (DRAFT, waiting for the owner's decisions)

Status: draft. No M7 code yet. Section 9 lists what the owner must decide.

Goal: measure Fable in the real engine against the spec's performance rules (section 6), fix what misses
the target (1.5x of setting the property directly), settle the decisions that were deferred to "measure in
M7", and publish the numbers in `docs/performance.md`.

## 0. Measuring method (applies to everything)

* **Where:** in Studio, in a Play session (Client datamodel, a fresh VM with the real frame signal), through
  Rojo-synced modules under `ReplicatedStorage.Benchmarks` called with `execute_luau`; the same measuring
  code also runs on Lune where it makes sense (`lune run scripts/bench`), like `list-bench` does now.
* **How:** `os.clock()` around the operation; one warm-up run, then N runs (15; 7 for the heavy ones), the
  table reports the **median** and the **p90**, plus the coefficient of variation. A full `collectgarbage()` before each
  run. Studio in front, nothing else heavy running (a background Studio window is throttled to 15 fps and
  gives noisy numbers: the harness measures the frame rate and refuses to report when it is throttled).
* **Baseline** ("setting the property directly"): the hand-written equivalent doing the same work for the
  same result (see decision 1), written in the same file and measured in the same run, never a remembered number.
* **Record** in `docs/performance.md`: the machine (model, CPU, RAM), macOS and Studio versions, the commit,
  the date, N, and median/p90.

## 1. The four benchmarks of spec section 6

Shared module `scripts/lib/core-bench.luau` (synced as `Benchmarks.CoreBench`), plus the existing
`list-bench`. Pass line: **Fable time <= 1.5x of the hand-written baseline**, except where noted.

| # | Spec benchmark | Scenarios (each measured against the direct baseline) |
|---|---|---|
| 1 | Update state 10,000 times, compared with setting the property directly | **A1** one label, `set + flush` per update (no batching to help: the worst case), for a string (Text), a number (Rotation), a UDim2 (Size), a Color3, a boolean (Visible). **A2** the same 10,000 `set`s inside one batch (Fable writes once). **A3** 100 Instances, one bound property each, 100 rounds. **A4** one Instance with 5 bound properties, one of them changes per round (the "one effect per property" cost). **A5** a two-level Computed between the state and the property. |
| 2 | List of 500 items: add / remove / reorder, time and Instances created | the 7 cases already in `list-bench`, with N=15 runs, both on Lune and in Studio, plus a 5,000-item list. Includes the **remove 250** fix (section 2). |
| 3 | 200 Tweens at once: MicroProfiler shows one loop | cost per frame of the loop with 200 animations; compared with a hand-written single loop, and, for context, with 200 `TweenService:Create`; the single-loop proof is section 4. |
| 4 | Create and destroy a UI 1,000 times: memory must not grow | `Debug.stats` (edges, live, connections) back to the baseline, Instance count back, `collectgarbage("count")` after a full GC back within a tolerance (decision 7), for a UI with bindings, events, a ForEach and animations; also with the UI destroyed in the middle of an animation. |

Deliverable: a table per benchmark (ratio, absolute microseconds per update, Instances created, memory).

## 2. Fix: removing 250 list items is 1.9x slower than by hand

Today: 2.50 ms against 1.30 ms (500 items, a Frame with a TextLabel each, Studio Play); 1.85 against 0.51 on Lune.

1. **Find it first** (no guessing): time the phases of removing one item (unlinking the Computeds and bindings,
   disconnecting the connections, `Destroy()` of each Instance, `detach` in the parent scope), on Lune with
   counters and in Studio with `debug.profilebegin` scopes read through the MicroProfiler (section 4).
2. **Candidates**, to be accepted only if the numbers support them:
   * Skip `Disconnect()` for connections of an Instance that is being destroyed anyway (the engine drops them);
     keep the `Debug.stats.connections` accounting.
   * Do not call `Destroy()` on Instances whose ancestor is destroyed in the same pass (the ancestor does it).
   * Destroy an item in one pass instead of one scope at a time.
   * Cheaper `detach` for a batch (remove many children of a scope at once).
3. **Done when:** every list case is <= 1.5x of the hand-written loop, all tests still pass, no leak
   (`Debug.stats` back to the baseline), and the numbers before and after are in `docs/performance.md`.

## 3. Decisions that were deferred to "measure in M7"

Each gets a micro-benchmark in Studio and a written verdict with the numbers; the code changes only if the
criterion (decision 4, 5, 6) is met.

1. **`pcall` on every property write** (bound updates, `applyBoundProperty`). Measure: raw write, write in a
   `pcall`, Fable's path, for cheap and expensive properties. If it costs more than the threshold, make it
   debug-only: without `pcall` a bad value raises inside the Scheduler, which already catches errors per
   effect, so the failure still does not break the flush, but the message is the generic "An update failed"
   instead of naming the class and property (in debug mode the precise message stays).
2. **One effect per property or one per Instance.** Today every bound property has its own Binding. Measure
   creation time, memory per Instance and the update cost for Instances with 1, 3 and 6 bound properties
   against a prototype with one effect per Instance (it subscribes to all its sources and, when run, writes
   the ones that changed). The prototype only goes into `src` if it wins clearly (decision 5).
3. **Real cost of `TweenService:GetValue`.** Measure the cost of the call per style and direction. The loop
   calls it once per Tween per frame: 200 tweens at 60 fps is 12,000 calls per second. If the cost is small
   compared with the rest of the frame work, it stays (exact, and it follows the engine's own easing); if
   not, plain Luau formulas for the most used styles (Linear, Quad, Cubic, Sine) with `GetValue` for the rest.
4. **Depth of a Computed chain in the real engine.** The core pulls a Computed recursively through `pcall`,
   one level per call: 1,000 levels work (the suite runs them in Studio too), the limit on Lune is about
   3,500. Find the real ceiling in Studio by growing the chain until it fails, and see what the error is. If
   it is high, document it; if it is lower than a realistic UI chain plus margin (decision 9), change the pull
   to an iterative one.

## 4. MicroProfiler: one animation loop

Doable through the MCP: the Studio skill `rbx-perf-profiling` documents `require("@rbx/LibMP")` and
`LibMP.Session.OpenFromLiveData()` inside `execute_luau`, and manually named scopes are readable.

* Add `debug.profilebegin("Fable.AnimationLoop")` / `profileend` around `AnimationLoop.step` (and
  `"Fable.Flush"` around the Scheduler flush). Their cost is measured (decision 6).
* A Play-session script starts 200 Tweens and Springs, enables the profiler, captures frames, and reads them
  with LibMP: **exactly one `Fable.AnimationLoop` scope per frame** on the `RenderStepped` thread, its
  duration, and no other Fable scope per animation. The same is done for a hand-written version (200
  connections) so the difference is visible.
* The result goes to `docs/performance.md` as numbers. For the owner's own look (not needed for the test): in
  Studio, View > MicroProfiler (Ctrl+Alt+F6), pause with Ctrl+P, and search "Fable".

## 5. Soak test: memory over minutes

* A synced module `Benchmarks.SoakTest` runs the 500-slot stress demo (updates every frame) together with a churn
  loop (every few seconds: reverse, +10 / -10 slots, destroy and rebuild a panel with animations), and
  samples every 10 s: `collectgarbage("count")` before and after a full GC, `Stats:GetTotalMemoryUsageMb()`,
  the Instance count, and `Debug.stats` (edges, live, connections, defers).
* Started in a Play session and read later with `execute_luau`, so it needs no open call. Default length 10
  minutes (decision 7), kept in a table that is printed as a series and as a regression slope.
* **Pass:** after a warm-up of 1 minute, the retained memory (after a full GC) has a slope within the
  tolerance and `Debug.stats` and the Instance count stay flat. The raw (without GC) memory is shown too, since
  the user sees that one.
* The owner can also run it by hand: Play, and watch the numbers in the demo panel (a memory line is added).

## 6. `docs/performance.md`

The page to sell the framework with: headline numbers on top (the ratios against direct property writes, the
list case, the animation loop, the memory result), then one table per benchmark with the method, the machine
and the date, the design decisions backed by the measurements of section 3, and how to rerun everything
(one command per benchmark). Only numbers that were measured on the recorded machine are in it.

## 7. Order of work (a commit after each step)

M7.0 the harness (statistics, frame-rate guard, machine info) and the baselines; M7.1 benchmarks 1 and 4;
M7.2 the list benchmark with N=15 and the remove-250 investigation and fix; M7.3 the four deferred decisions
(micro-benchmarks, verdicts, the changes that qualify); M7.4 MicroProfiler scopes and the one-loop proof;
M7.5 the soak test; M7.6 `docs/performance.md`, re-run of everything on the final code, commit "M7".

## 8. Risks

* **The 1.5x target may not be reachable for the cheapest properties.** A raw write to a number property
  costs a fraction of a microsecond in the engine, and a `set` + queue + flush + write in Fable has a fixed
  cost: A1 could be above 1.5x for those even though it is fast in absolute terms (decision 1 and 2).
* Studio noise (window focus, other apps): the harness refuses to report below a frame-rate floor and reports p90.
* An optimisation that changes behaviour (error messages, ordering) needs tests first and the owner's OK.

## 9. Decisions for the owner

1. **What counts as "setting the property directly"** in A1-A5: a raw `instance.Prop = value` for every update
   (the strict reading of the spec; it will be hardest for cheap properties), or a raw write guarded by "only
   if the value changed" (what hand-written reactive code does). Also: which scenarios are the gate for the
   1.5x (proposal: A1, A3, A4, A5 and all list cases; A2 only needs to be faster).
2. **If a scenario cannot reach 1.5x without hurting the API or the safety** (batching, ordering, error
   messages): accept it with the numbers shown honestly in the performance page (proposal), or redesign?
3. **Throttled Studio:** the harness refuses to report when the frame rate is below 30 (proposal), or reports with a warning?
4. **`pcall`:** make it debug-only if it costs more than 10% of an update (proposal) and accept the generic
   error message in release mode?
5. **Effect per Instance:** adopt it if it is at least 25% faster for 3 or more bound properties, with no
   more memory and no behaviour change (proposal), given the extra complexity.
6. **`debug.profilebegin` scopes** around the animation loop and the flush: always on (a few tens of
   nanoseconds per frame, to be measured) or only in debug mode (then the MicroProfiler proof needs debug on)?
7. **Soak length and tolerance:** 10 minutes (proposal; 30 if you prefer), pass if the retained memory slope
   after the warm-up is under 50 KB per minute and the counters are flat.
8. **GetValue:** replace it for the hot styles only if one call costs more than 1 microsecond **and** the
   formulas match the engine's values to 1e-4 (proposal).
9. **Chain depth:** if the real ceiling is below 500 levels, rewrite the pull as iterative (proposal)?
10. **Publishing numbers:** the page states the machine they come from, and only that. Anything else you want
    on the page (a comparison with other libraries is out of scope unless you ask)?
11. **Your FPS check** from the M5 demo (500 slots) on your machine: the rule was to discuss before M7 if it is
    under 50 FPS. On this machine it is 60 FPS with 3,000 slot updates per second.
