# Fable API reference

Everything Fable exports, in one page. Each section says what a call does, what it returns and the one rule
that is easy to get wrong; the guides linked at the top of each section have the long explanations. The code
blocks are run by `lune run scripts/check-docs`, so they are known to work.

New here? Start with [getting-started.md](getting-started.md). Responsive UI has its own guide:
[responsive-guide.md](responsive-guide.md).

```lua check
local Fable = require(ReplicatedStorage.Fable)
print(Fable.version) -- "0.1.0"
```

Contents: [Scope](#scope) · [Value](#value) · [Computed](#computed) · [Observer](#observer) ·
[New and Hydrate](#new-and-hydrate) · [Special keys](#special-keys) · [Tween and Spring](#tween-and-spring) ·
[ForEach](#foreach) · [Responsive](#responsive) · [Utilities](#utilities) · [Types](#types) · [Cheat sheet](#cheat-sheet)

## Scope

Guide: [core-reactivity.md](core-reactivity.md)

A scope owns everything created through it, and `scope:destroy()` cleans all of it up. Make one per screen,
panel or script, and destroy it when that thing goes away.

| Call | Returns | Notes |
|---|---|---|
| `Fable.scoped()` | `Scope` | A new scope. |
| `scope:destroy()` | nothing | Destroys what the scope made, in reverse order of creation. Safe to call twice. |

```lua check
local Fable = require(ReplicatedStorage.Fable)

local scope = Fable.scoped()
local label = scope:New "TextLabel" { Text = "hello" }
scope:destroy() -- the label is destroyed, every binding and connection is gone
print(label.Parent == nil)
```

Using something after its scope was destroyed warns once (`[Fable]` in the output) and does nothing. Creating
something through a destroyed scope returns an object that is already destroyed.

## Value

`scope:Value(initial)` is a piece of state you can change.

| Call | Returns | Notes |
|---|---|---|
| `scope:Value(initial)` | `Value<T>` | |
| `value:get()` | `T` | Reads the value. Does **not** track a dependency (see [Computed](#computed)). |
| `value:set(new)` | nothing | Does nothing if `new == old`. Not allowed inside a Computed callback. |

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local coins = scope:Value(100)
coins:set(coins:get() + 50)
print(coins:get()) -- 150
scope:destroy()
```

**Tables are compared by reference.** Changing a table in place is not noticed; clone it and set the clone:

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local items = scope:Value({ "sword" })
local nextItems = table.clone(items:get())
table.insert(nextItems, "shield")
items:set(nextItems) -- a new table, so everything that depends on `items` updates
scope:destroy()
```

## Computed

`scope:Computed(function(use, scope) ... end)` is a value worked out from other states. It is lazy (it runs
when somebody reads it) and cached (it re-runs only when something it used really changed).

| Call | Returns | Notes |
|---|---|---|
| `scope:Computed(callback)` | `Computed<T>` | `callback(use, scope)` returns the value. |
| `computed:get()` | `T` | Brings it up to date first. |
| `use(state)` | the state's value | **This is what records a dependency.** `state:get()` does not. Plain values pass through unchanged. |
| `scope` (2nd parameter) | `Scope` | Belongs to one run: destroyed when the next run replaces it. Create Instances here. |

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local first = scope:Value("Ada")
local last = scope:Value("Lovelace")
local full = scope:Computed(function(use)
	return `{use(first)} {use(last)}`
end)
print(full:get()) -- Ada Lovelace
last:set("King")
print(full:get()) -- Ada King

-- Instances made inside a Computed use the run's own scope, so a recompute does not leak them.
local view = scope:Computed(function(use, inner)
	return inner:New "TextLabel" { Text = use(full) }
end)
scope:New "Frame" { [Fable.Children] = view }
scope:destroy()
```

A callback that errors keeps the previous value and prints a `[Fable]` warning; on the first run the value is
`nil`. A circular dependency is detected and warned about. Chains can be about 3,970 levels deep in Roblox.

## Observer

`scope:Observer(state)` runs a function when a state changes, for effects that are not a property of an
Instance (a sound, a remote call, a log).

| Call | Returns | Notes |
|---|---|---|
| `scope:Observer(state)` | `Observer<T>` | |
| `observer:onChange(callback)` | a function that disconnects | `callback(newValue, oldValue)` |

Callbacks are **deferred and batched**: they run once per batch of changes, only if the value really differs from what
the Observer last saw. `Fable.flush()` runs them right now.

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local level = scope:Value(1)
local stop = scope:Observer(level):onChange(function(new, old)
	print(`level {old} -> {new}`)
end)
level:set(2)
Fable.flush() -- level 1 -> 2
stop()
scope:destroy()
```

## New and Hydrate

Guide: [instances.md](instances.md)

`scope:New "Class" { properties }` creates an Instance and `scope:Hydrate(instance) { properties }` configures
one that exists (UI placed in Studio, for example). Both return the Instance.

A property can be a plain value or a state; a state is applied now and kept in sync. Later changes are
deferred and batched into one write per flush, so right after `state:set(x)` the Instance still shows the old value
until the flush (or the next frame). `Parent` is applied last, so the finished tree is attached in one go.

| | `New` | `Hydrate` |
|---|---|---|
| Creates the Instance | yes | no |
| Destroys it with the scope | yes | **never** (it only removes its own bindings and connections) |
| Applies [defaults](instances.md#defaults) (no border, no auto button colour, ...) | yes | no |

Mistakes (unknown class or property, wrong value type, a handler that is not a function) throw a `[Fable]` error
that names the class and the property.

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local name = scope:Value("Sword")
local button = scope:New "TextButton" {
	Size = UDim2.fromOffset(200, 50),
	Text = name, -- bound: follows `name`
	Parent = playerGui,
}
name:set("Shield")
Fable.flush()
print(button.Text) -- Shield

local existing = Instance.new("Frame")
scope:Hydrate(existing) { BackgroundTransparency = 0.5 } -- configures it, never destroys it
scope:destroy()
```

## Special keys

Keys of a property table that are not property names. All are fields or functions of `Fable`.

| Key | Meaning |
|---|---|
| `[Fable.OnEvent "Activated"] = function(...) end` | Connects a handler to an Instance event. Several handlers can share one event. |
| `[Fable.OnChange "AbsoluteSize"] = function(new) end` | Calls the handler when that property changes. |
| `[Fable.Ref] = value` | Stores the Instance in a `Value` (set back to `nil` when it is destroyed). Not allowed inside a Computed. |
| `[Fable.Children] = ...` | Parents children: an Instance, an array (nested arrays flatten), a dictionary (key = `Name`), a state holding those, or a [`ForEach`](#foreach). |

Children from an array get an automatic `LayoutOrder` (their position), so a `UIListLayout` with
`SortOrder = LayoutOrder` shows them in the order you wrote them; a `LayoutOrder` you set always wins
([the rules](instances.md#automatic-layoutorder)). A child that disappears from a state is *unparented*, not
destroyed: whoever created it owns it.

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local frame = scope:Value(nil :: Instance?)
local count = scope:Value(0)
scope:New "Frame" {
	Parent = playerGui,
	[Fable.Ref] = frame,
	[Fable.OnChange "AbsoluteSize"] = function(size)
		print("size", size)
	end,
	[Fable.Children] = {
		scope:New "UIListLayout" { SortOrder = Enum.SortOrder.LayoutOrder },
		scope:New "TextButton" {
			Text = "+1",
			[Fable.OnEvent "Activated"] = function()
				count:set(count:get() + 1)
			end,
		},
	} :: { any },
}
print(frame:get() ~= nil) -- true
scope:destroy()
```

(`:: { any }` is needed only when an array mixes Instances with states, see [known issues](known-issues.md).)

## Tween and Spring

Guide: [animation.md](animation.md)

A Tween or Spring is itself a state that moves towards a goal (a state or a plain value). Bind it to a
property, or read it like any state. They start at the goal's value, so nothing animates on creation; all of them
share one loop on `RenderStepped`.

| Call | Notes |
|---|---|
| `scope:Tween(goal, info?)` | `info` is a `TweenInfo` (or a state holding one); only `Time`, `EasingStyle` and `EasingDirection` are used. Types: number, UDim, UDim2, Vector2, Vector3, Color3, CFrame. |
| `scope:Spring(goal, speed?, damping?)` | Defaults 10 and 1 (no overshoot; below 1 it overshoots). Same types except CFrame. Sleeps when at rest. |
| `Fable.setRespectReducedMotion(enabled)` | Default `true`: with the player's "Reduce motion" on, both jump to the goal. |

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local open = scope:Value(false)
local goal = scope:Computed(function(use)
	return if use(open) then 1 else 0.9
end)
local fade = scope:Tween(scope:Computed(function(use)
	return if use(open) then 0 else 1
end), TweenInfo.new(0.2, Enum.EasingStyle.Quad))
local scale = scope:Spring(goal, 24, 0.8)

scope:New "CanvasGroup" {
	Parent = playerGui,
	GroupTransparency = fade,
	[Fable.Children] = { scope:New "UIScale" { Scale = scale } },
}
open:set(true) -- both start moving on the next frame
scope:destroy()
```

## ForEach

Guide: [lists.md](lists.md)

`scope:ForEach(items, callback)` builds one item per entry of a list and updates only what changed. Put it in
`[Fable.Children]`.

| Argument | Meaning |
|---|---|
| `items` | A state holding an **array** or a **dictionary** (or a plain table that never changes). |
| `callback(use, scope, key, value)` | Runs **once per new key**; returns an Instance or an array of Instances. |

* The **key is the identity**: same key, same item. In an array the keys are positions, so reordering moves values
  between existing Instances instead of creating new ones.
* `scope` belongs to the item; create the item's Instances through it, they go away with the item.
* `value` is a **state** of the item's current value. Bind it or read it with `use` in a Computed; the
  callback itself never re-runs.
* A dictionary has no guaranteed order; use an array when order matters.

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local inventory = scope:Value({
	{ name = "Sword", count = 1 },
	{ name = "Potion", count = 5 },
})
scope:New "Frame" {
	Parent = playerGui,
	[Fable.Children] = {
		scope:New "UIListLayout" { SortOrder = Enum.SortOrder.LayoutOrder },
		scope:ForEach(inventory, function(_use, item, _key, value)
			return item:New "TextLabel" {
				Text = item:Computed(function(use)
					local entry = use(value)
					return `{entry.name} x{entry.count}`
				end),
			}
		end),
	} :: { any },
}
inventory:set({ { name = "Sword", count = 2 } }) -- the first label updates, the second is removed
scope:destroy()
```

## Responsive

Guide: [responsive-guide.md](responsive-guide.md) (when to use which); detail: [responsive.md](responsive.md).

| Call | Returns | Notes |
|---|---|---|
| `scope:ResponsiveGui { ... }` | `ScreenGui` | Scales a 1920x1080 canvas to fit the screen, never overflowing. Fields: `ReferenceSize`, `ReferenceSizePortrait`, `MaxScale` (1.5), `MinScale` (a debug-warning level), `ScreenInsets`, `Parent` (default `PlayerGui`), `[Fable.Children]`, and any ScreenGui property. |
| `scope:Px(value, options?)` | state | `value` in **real screen pixels** (number, UDim, UDim2, Vector2, or a state of one). `Fit` shrinks a UDim2/Vector2 to 95% of the screen. |
| `scope:Breakpoint { Phone = ..., Tablet = ..., Desktop = ..., Console = ... }` | state | A value that follows `Fable.Screen.Device`; a device you leave out uses the nearest one. |
| `Fable.Screen.Size` / `.Device` / `.Orientation` / `.Available` / `.Scale` / `.SafeInsets` | states | The screen as state. Lazy and event driven. |
| `Fable.Screen.setDevice(device?)` | | Forces a device to try a layout; `nil` goes back to automatic. |
| `Fable.Screen.setThresholds { PhoneMaxShortSide?, Hysteresis? }` | | Changes the phone/tablet border (500, with a band of 20). |

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local textSize = scope:Px(14) -- 14 real pixels on every device
local windowSize = scope:Px(scope:Breakpoint {
	Phone = UDim2.fromOffset(700, 300),
	Desktop = UDim2.fromOffset(900, 640), -- Tablet and Console use the nearest one
})
scope:ResponsiveGui {
	Name = "Inventory",
	Parent = playerGui,
	[Fable.Children] = {
		scope:New "Frame" {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = windowSize,
			[Fable.Children] = { scope:New "TextLabel" { Text = "Inventory", TextSize = textSize } },
		},
	},
}

Fable.Screen.setDevice("Phone") -- try the phone layout on a desktop
print(Fable.peek(Fable.Screen.Device)) -- Phone
Fable.Screen.setDevice(nil)
scope:destroy()
```

## Utilities

| Call | Notes |
|---|---|
| `Fable.peek(x)` | Reads a state without tracking it; a plain value is returned unchanged. |
| `Fable.flush()` | Runs pending Observer callbacks and property updates now. Does nothing when called from inside a callback. |
| `Fable.setDebug(enabled)` | Extra diagnostics: `get()` inside a Computed, `use` in a ForEach callback, text under 12 px or buttons under 44 px on a phone, a `ResponsiveGui` scale below `MinScale`, children that overflow. No cost when off. |
| `Fable.version` | The version string. |

## Types

`Fable` exports the types for annotating your own code: `Scope`, `Value<T>`, `Computed<T>`, `Observer<T>`,
`Tween<T>`, `Spring<T>`, `StateObject<T>` (anything you can `use`), `UsedAs<T>` (a `T` or a state of `T`: the type
of a property that accepts both), `Use`, `Peek`, `ForEach`, `Device`, `Orientation`, `Insets`, `SpecialKey`,
`PropertyTable`.

```lua check
local Fable = require(ReplicatedStorage.Fable)

local function title(scope: Fable.Scope, text: Fable.UsedAs<string>): Instance
	return scope:New "TextLabel" { Text = text } -- works with "Hello" and with a Value<string>
end

local scope = Fable.scoped()
title(scope, "Hello")
title(scope, scope:Value("Hello"))
scope:destroy()
```

## Cheat sheet

| I want to... | Use |
|---|---|
| keep a number, string or table that the UI shows | `scope:Value(x)`, change it with `:set` |
| show something worked out from state | `scope:Computed(function(use) ... end)` |
| react to a change with an effect (not a property) | `scope:Observer(state):onChange(fn)` |
| make an Instance whose properties follow state | `scope:New "Class" { Prop = state }` |
| click, hover, text input | `[Fable.OnEvent "Activated"] = fn` |
| animate a property | `scope:Tween(goal, info)` / `scope:Spring(goal, speed, damping)` bound to it |
| a list that changes | `scope:ForEach(listState, fn)` inside `[Fable.Children]` |
| a UI that fits every screen | `scope:ResponsiveGui`, `scope:Px`, `scope:Breakpoint` |
| clean everything up | `scope:destroy()` |
