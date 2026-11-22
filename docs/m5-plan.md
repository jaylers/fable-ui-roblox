# Milestone 5 plan: ForEach (confirmed)

Status: plan confirmed by the owner. Implemented; see `docs/lists.md`.

## Order of work

1. Run `tests/engine/AnimationFrames.spec` in a Play session (Client) through the Roblox_Studio MCP
   (`start_stop_play` + `execute_luau`) and get it to pass. Report passed/failed counts and any error.
   If the code must change, tell the owner first.
2. Only after step 1 passes, write the M5 code and tests.
3. At the end: tests + StyLua + Selene + luau-lsp pass, benchmark on Lune and Studio, commit, and tell the
   owner how to press Play to see the 500-slot demo.

## API

```lua
scope:ForEach(itemsState, function(use, scope, key, value) return Instance end)
```

* `itemsState` is a state (or a plain value) holding a dictionary `{[key]: value}` or an array
  (an array is read as key = position).
* `use` reads other states (the item's own Computed). `scope` is the item's sub-scope, destroyed when
  the item is removed. `value` is **always a state**: read it with `use(value)`.
* The callback returns one Instance or an array of Instances. `ForEach` attaches through the existing
  `_attachChildren(self, scope, parent)` hook, so it works directly in `[Fable.Children]` and inside an
  array slot.

## Behaviour

* **Identity is the key.** Same key: the item is kept, even if its value or position changed.
  New key: new sub-scope and one callback call. Removed key: sub-scope destroyed (Instances removed),
  in reverse order.
* **Value changes** set the item's value state (compared with `==`, like `Value`); only the parts that
  `use(value)` update. The item is not destroyed and recreated.
* Changes are diffed once per flush through the Scheduler, so many changes in one frame cost one diff.
* Tables mutated in place are not noticed (same rule as `Value`): clone and set.
* **Sub-scope per item**, parented to the ForEach scope, with the O(1) amortised cleanup from M3.
* **LayoutOrder:** automatic numbering works with ForEach. Items get their position; reordering touches
  only items whose position changed; an array returned by the callback counts consecutively; the user's own
  `LayoutOrder` still wins; ForEach next to other children in an array does not clash with their numbers.

## Decisions

| | Decision |
|---|---|
| A | **A1**: accept both a dictionary and an array. |
| B | **B1**: a dictionary has no guaranteed order. For a defined order pass an array. This must be written clearly in the docs. |
| C | **C1**: the callback may return an array; LayoutOrder numbers continue across it. |
| D | **D1**: always pass a state. If a callback reads the value the wrong way, warn in debug mode. |

## Benchmarks (Lune and Studio)

A list of 500 items; measure time and count the Instances created:

* add 500 from empty; add 1 at the end; remove 1; remove 250;
* reorder (reverse, swap two);
* change the value of all 500 at once.

Target: every case with no new key creates **0** Instances and grows the heap by 0. Report the numbers next
to a hand-written loop.

## Demo: 500-slot Inventory stress test

* `examples/inventory-stress.client.luau`, added to `dev.project.json`. A grid of 500 slots whose numbers
  keep changing.
* HUD: FPS, Instance count, updates per second.
* **Update frequency option: every frame / 10 per second / off**, so the owner can compare.
* Buttons for random numbers, reorder, add and remove slots.
* If the FPS on the owner's machine is **below 50**, bring it to the owner to discuss **before M7 starts**.

## Virtual list: deferred

Not in M5. Reasons: the spec (4.7 and section 6) does not require it; it depends on item size and scroll
position, which belong with layout and responsive (M6); the 500-slot numbers should decide whether it is
needed; and it is close to the component-library work that is outside Phase 1. The `_attachChildren` hook
leaves room for a virtual ForEach later without changing the API. Revisit if the 500-slot demo runs under
50 FPS (see above).

## Implementation notes (decisions taken while building)

* `use` in the ForEach callback is an **untracked read** (like `Fable.peek`): if it tracked, a change of
  `value` would re-run the callback and recreate the item, which the spec forbids. D1 is kept as: the item
  gets a state, reading it inside `scope:Computed` or binding it updates the item, and in debug mode a
  warning appears when `use` is called on a state in the callback body or when an item's value changes and
  nothing reads it.
* An array's keys are its positions (A1 + "same key = same item").
* Inside an array of children, a ForEach gets a block of numbers per slot (`slot * 100000 + n`), only for
  arrays that contain something dynamic (option B, chosen by the owner after M5), so it can sit anywhere.
* `scope:ForEach` is typed with `any` for items and the callback (see `docs/known-issues.md`).
