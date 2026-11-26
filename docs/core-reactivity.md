# Fable core: Scope, Value, Computed, Observer

```lua check
local Fable = require(ReplicatedStorage.Fable)

local scope = Fable.scoped()
local coins = scope:Value(100)
local label = scope:Computed(function(use)
	return `Coins: {use(coins)}`
end)
scope:Observer(label):onChange(function(new, old)
	print(old, "->", new)
end)

coins:set(200)   -- Observer runs later, batched
Fable.flush()    -- or wait for the deferred flush
scope:destroy()  -- cleans up everything above
```

## API

| API | Description |
|---|---|
| `Fable.scoped(): Scope` | Creates a scope. |
| `scope:Value(initial)` | Writable state. `get()`, `set(v)`. |
| `scope:Computed(function(use, scope) ... end)` | Lazy, cached derived state. `get()`. The optional second parameter is a scope that belongs to that run (see [instances](instances.md)). |
| `scope:Observer(state)` | `:onChange(function(newValue, oldValue) ... end)` returns a disconnect function. |
| `scope:destroy()` | Destroys everything created through the scope (reverse order). Safe to call twice. |
| `Fable.peek(x)` | Reads a state without tracking it; plain values are returned unchanged. |
| `Fable.flush()` | Runs pending Observer callbacks now. Does nothing when called from inside a callback. |
| `Fable.setDebug(enabled)` | Extra diagnostics (see below). |

## How updates work

* `Value:set` does nothing if the new value equals the old one (`==`, and NaN equals NaN).
  Tables are compared by reference: mutating a table in place does **not** notify anyone.
  Clone the table and `set` the clone.
* Setting a Value only *marks* what depends on it as stale. Nothing is computed yet.
* **Computed is lazy and pull-based.** It recomputes when its value is read and a dependency
  really changed. `coins:set(5)` followed by `label:get()` returns the new value immediately.
  If the result is unchanged, things downstream are not recomputed.
* **No glitches.** A computed that depends on two computeds that share a source (a "diamond")
  runs once, seeing both of them up to date. Observers never see half-updated state.
* **Observers are deferred and batched.** Callbacks run in one flush (`task.defer`, or
  `Fable.flush()`), at most once per batch of changes, and only if the value really differs
  from what the Observer last saw (A -> B -> A in one batch reports nothing). Callbacks may
  `set` other states; the resulting cascade is processed in further rounds, up to 100 rounds
  before a warning stops it.

## `use` and `get`

Inside a Computed callback, read states with `use(state)`: that is what records the
dependency. `state:get()` does **not** track anything. With `Fable.setDebug(true)` calling
`get()` inside a Computed prints a warning. `Value:set` inside a Computed callback is an error
(callbacks must not have side effects; use an Observer).
Computed callbacks run synchronously. A callback that yields is cancelled and the Computed keeps its
previous value. To use data from an asynchronous operation, update a Value when the operation finishes
and read that Value in the Computed.

## Errors and edge cases

* **Error in a Computed callback:** a `[Fable]` warning with the callback's source location is
  printed and the previous value is kept. Dependencies seen so far are kept too, so it
  recovers when they change.
* **First run errors:** there is no previous value, so the Computed's value is **`nil`** (with a
  warning), even if its type says otherwise.
* **Circular dependency:** detected, warned about, and the previous value is used.
* **Error in an Observer callback:** warned about; other callbacks still run.
* **Using something after its scope was destroyed:** a `[Fable]` warning (once per object).
  A destroyed Value/Computed returns its last value; `set` is ignored. Creating something with a
  destroyed scope returns an already-destroyed object.

## Limits

* Pulling a Computed recurses once per level of the dependency chain (through `pcall`). Measured limits: about
  **3,970 levels in Roblox** (Studio, Play) and about 3,500 on Lune; the test suite runs chains of 1,000. Past
  the limit the stack overflows: the Computed that hit it reports a `[Fable]` warning ("stack overflow") and keeps
  its previous value, and everything else keeps working (the depth counter is restored, see the regression
  test). Real UI dependency chains are a few levels deep.
* `Fable` is client-first: requiring it on the server (or in tests) is fine, it touches no
  engine services in this milestone.
