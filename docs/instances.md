# Fable instances: New, Hydrate, Children, OnEvent, OnChange, Ref

```lua
local Fable = require(ReplicatedStorage.Fable)

local scope = Fable.scoped()
local count = scope:Value(0)
local button = scope:Value(nil :: Instance?)

local gui = scope:New "TextButton" {
	Size = UDim2.fromOffset(200, 50),
	Text = scope:Computed(function(use)
		return `Clicked {use(count)} times`
	end),
	[Fable.Ref] = button,
	[Fable.OnEvent "Activated"] = function()
		count:set(count:get() + 1)
	end,
	[Fable.OnChange "AbsoluteSize"] = function(size)
		print("size is now", size)
	end,
	[Fable.Children] = {
		scope:New "UICorner" { CornerRadius = UDim.new(0, 12) },
	},
	Parent = playerGui, -- always applied last
}

scope:destroy() -- destroys `gui` and cleans up every binding and connection
```

## `scope:New "Class" { ... }` and `scope:Hydrate(instance) { ... }`

`New` creates the Instance; `Hydrate` configures one that already exists (for example UI placed in
Studio). Both take a *property table*:

| Key | Value |
|---|---|
| `Name`, `Size`, ... (string) | A plain value, or a state object (Value/Computed). A state is applied immediately and then kept in sync. |
| `[Fable.OnEvent "Name"]` | A function connected to that Instance event. Every `Fable.OnEvent` call returns a new key, so several handlers can share one event. |
| `[Fable.OnChange "Property"]` | A function called with the new value whenever the property changes. |
| `[Fable.Ref]` | A `Value`. Set to the Instance when it is built, back to `nil` when it is destroyed (if it still holds it). |
| `[Fable.Children]` | See below. |
| `Parent` | Applied last, after everything else, so the finished tree is attached in one go. Can be a state. |

Differences: `New` destroys its Instance when the scope is destroyed and applies the
[defaults](#defaults); `Hydrate` never destroys the Instance and applies no defaults
(it only cleans up its own bindings and connections).

### Errors

Mistakes throw an error that starts with `[Fable]` and names the class and the property: an
unknown class, an unknown property or event, a wrong value type, a handler that is not a function,
a `Ref` that is not a `Value`, a child that is not an Instance. Nothing is leaked when this
happens. A *later* update with a wrong type only warns.

### When property values are written

* The first value is written immediately, so the Instance is correct as soon as `New` returns.
* Later changes are **deferred and batched** with Observer callbacks: set a state 100 times and
  the property is written once, at the next flush. A value that returns to where it started is not
  written. `Fable.flush()` applies pending updates immediately.
* Consequence: right after `state:set(...)`, the Instance still shows the old value until the flush.

## `Fable.Children`

Accepts:

* an Instance;
* an array (nested arrays are flattened, order is parenting order);
* a dictionary: the key becomes the child's `Name`;
* a state object holding any of those. When it changes, new children are parented and children that
  disappeared are *unparented*, not destroyed: whoever created them owns them;
* states inside arrays and dictionaries (each is reactive on its own);
* an object with an `_attachChildren(self, scope, parent)` method (the hook `ForEach` will use).

Sibling order is not managed: use `LayoutOrder`/`ZIndex`.

**Typing note:** with the old Luau type solver, an array that mixes Instances with states or nested
arrays is reported as a type error; cast it (`:: { any }`). See [known issues](known-issues.md).

### Instances created inside a Computed

A Computed that creates Instances must not create them in the outer scope, or every recomputation
leaks. Declare the second parameter, `scope`: it belongs to that run and is destroyed when the next
successful run replaces it (or when the Computed is destroyed). If a run errors, the previous value
and the Instances it owns are kept.

```lua
local view = scope:Computed(function(use, inner)
	return inner:New "TextLabel" { Text = use(message) }
end)
scope:New "Frame" { [Fable.Children] = view }
```

`Fable.Ref` is not allowed inside a Computed callback (it sets a Value).

## Events are delivered by the engine

`OnEvent`, `OnChange` and the `Destroying`-based cleanup use the engine's own signals, so they follow the
place's signal behaviour: with the default *deferred* behaviour (verified in Studio) a handler runs after
the code that caused the event yields, not synchronously inside it. Fable adds no extra delay.

## Cleanup and lifetime

Every Instance gets its own child scope that holds its bindings, connections and (for `New`) the
Instance. It is destroyed when:

* the parent scope is destroyed (children are destroyed in reverse creation order), or
* the Instance's `Destroying` event fires (for example `instance:Destroy()` or a destroyed ancestor).
  With the engine's default *deferred* signal behaviour this cleanup runs shortly after `Destroy()`
  returns (once the calling thread yields), not inside the call.

In the second case the child scope also removes itself from the parent scope, so a long-lived scope
that keeps creating and destroying Instances does not grow (the removal is O(1), amortised).

## Defaults

`scope:New` applies these properties before your own (anything you pass wins). `Hydrate` applies none.
They are structural or behavioural only: no colours, fonts or styles (that is for the future theme
system). Defaults are keyed by the exact class name, with no inheritance.

| Class | Property | Fable default | Engine default | Why |
|---|---|---|---|---|
| `ScreenGui`, `BillboardGui`, `SurfaceGui` | `ResetOnSpawn` | `false` | `true` | A UI should survive a respawn; the engine default re-creates the whole PlayerGui contents. |
| `ScreenGui`, `BillboardGui`, `SurfaceGui` | `ZIndexBehavior` | `Enum.ZIndexBehavior.Sibling` | `Global` | Predictable layering per parent instead of global `ZIndex`. |
| `Frame`, `ScrollingFrame`, `TextLabel`, `TextButton`, `TextBox`, `ImageLabel`, `ImageButton`, `ViewportFrame`, `CanvasGroup` | `BorderSizePixel` | `0` | `1` | No default border. |
| `TextButton`, `ImageButton` | `AutoButtonColor` | `false` | `true` | No automatic hover/press colour change. |
| `TextLabel`, `TextButton` | `Text` | `""` | `"Label"` / `"Button"` | No placeholder text. |
| `TextBox` | `ClearTextOnFocus` | `false` | `true` | Focusing a box does not wipe what was typed. |

Not defaulted on purpose (visual style): `BackgroundColor3`, `BorderColor3`, `Font`, `TextSize`,
`TextColor3`, `ScrollBarImageColor3`.

> Status: enabled in `src/Instances/Defaults.luau`. The engine defaults in the table were read from
> `Instance.new(...)` in Roblox Studio and the test suite checks that every default is applied.
