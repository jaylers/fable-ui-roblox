# Getting started

From nothing installed to your first UI that follows state, in about ten minutes. You need Roblox Studio and
a place to try things in (a new Baseplate is fine). No Rojo needed for the first path.

## 1. Install Fable

Fable is one ModuleScript named `Fable` that must end up in `ReplicatedStorage`. Pick **one** way.

### Way A: drag a file in (no tools)

1. Get `Fable.rbxm`: from the project's release page once a release is published (Milestone 9). Until then,
   build it from this repository: `rojo build default.project.json -o Fable.rbxm` (needs [Rokit](https://github.com/rojo-rbx/rokit),
   then `rokit install` in the repository folder).
2. In Studio, use **File > Insert from File...** (or drag `Fable.rbxm` into the Explorer window) and choose it. A
   ModuleScript named `Fable` appears in the Explorer.
3. Drag it into **ReplicatedStorage**. Check: ReplicatedStorage now holds a ModuleScript called `Fable` with folders
   (`Core`, `Instances`, ...) inside it.

### Way B: Rojo (with or without Wally)

With [Rojo](https://rojo.space), your code lives in files and syncs into Studio. In your Rojo project, map Fable
into ReplicatedStorage. Today the simplest way is the source folder (copy or git-submodule this repository's
`src/` next to your project, or point at a clone):

```json
{
	"name": "MyGame",
	"tree": {
		"$className": "DataModel",
		"ReplicatedStorage": {
			"$className": "ReplicatedStorage",
			"Fable": { "$path": "vendor/Fable/src" }
		},
		"StarterPlayer": {
			"$className": "StarterPlayer",
			"StarterPlayerScripts": {
				"$className": "StarterPlayerScripts",
				"$path": "src/client"
			}
		}
	}
}
```

Then `rojo serve`, and connect from Studio's Rojo plugin. Scripts in `src/client` named `*.client.luau` become
LocalScripts.

**With Wally** (once the package is published, Milestone 9): add `Fable = "jaylers/fable@0.1.0"` under
`[dependencies]` of your `wally.toml`, run `wally install`, and map the `Packages` folder:
`"Packages": { "$path": "Packages" }` inside `ReplicatedStorage`. You then load it with
`require(ReplicatedStorage.Packages.Fable)` instead of `ReplicatedStorage.Fable`; everything else is the same.

## 2. Your first UI

In Studio, add a **LocalScript** to **StarterPlayer > StarterPlayerScripts** (Way B: a file such as
`src/client/Hello.client.luau`). It runs on the player's screen when you press Play.

Start with the smallest thing, a label:

```lua check
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fable = require(ReplicatedStorage:WaitForChild("Fable"))

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local scope = Fable.scoped()

scope:New "ScreenGui" {
	Name = "HelloCounter",
	Parent = playerGui,
	[Fable.Children] = {
		scope:New "TextLabel" {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(240, 60),
			Text = "Hello, Fable!",
		},
	},
}
```

Press **Play**: a label in the middle of the screen. What you wrote:

* `Fable.scoped()` makes a **scope**. Everything you create through it (`scope:New ...`) is cleaned up together when
  you call `scope:destroy()`. Think of it as the owner of this screen.
* `scope:New "TextLabel" { ... }` makes an Instance and sets its properties from a table. `Parent` goes last.
* `[Fable.Children] = { ... }` puts things inside it.

## 3. Add state

State is a value the UI follows. Change the label into a button that counts clicks:

```lua check
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fable = require(ReplicatedStorage:WaitForChild("Fable"))

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local scope = Fable.scoped()

local clicks = scope:Value(0)

scope:New "ScreenGui" {
	Name = "HelloCounter",
	Parent = playerGui,
	[Fable.Children] = {
		scope:New "TextButton" {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(240, 60),
			Text = scope:Computed(function(use)
				return `Clicked {use(clicks)} times`
			end),
			[Fable.OnEvent "Activated"] = function()
				clicks:set(clicks:get() + 1)
			end,
		},
	},
}
```

This is `examples/hello-counter.client.luau`. Press **Play** and click the button. What is new:

* `scope:Value(0)` is a piece of state. `clicks:set(...)` changes it, `clicks:get()` reads it.
* `scope:Computed(function(use) ... end)` works out a value from state. Reading `clicks` through **`use(clicks)`**
  is what tells Fable "this text depends on `clicks`". When `clicks` changes, the text is rewritten, and nothing else is.
* Putting a state (or a Computed) where a property value goes **binds** it: `Text = ...` now follows the state.
* `[Fable.OnEvent "Activated"]` connects a function to the button's event.

You never write "update the label" yourself: you change the state, the UI follows. Several changes in the same frame
become one write (property updates are batched and applied on the next frame).

## 4. Clean up

When a screen goes away, destroy its scope:

```lua check
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Fable = require(ReplicatedStorage:WaitForChild("Fable"))
local playerGui = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")

local scope = Fable.scoped()
local gui = scope:New "ScreenGui" { Parent = playerGui }

-- later, when the screen is closed:
scope:destroy() -- destroys the ScreenGui and every binding and connection made through `scope`
print(gui.Parent == nil)
```

A scope that you never destroy keeps its Instances (like any Roblox UI you forget to destroy), so give each screen,
or each popup that comes and goes, its own scope.

## 5. Where to go next

| You want to | Read |
|---|---|
| see every call and what it returns | [api.md](api.md) |
| a list that grows and shrinks (an inventory) | [lists.md](lists.md) |
| smooth movement (fades, springs) | [animation.md](animation.md) |
| a UI that looks right on a phone, a tablet and a desktop | [responsive-guide.md](responsive-guide.md) |
| the rules of reactivity (batching, errors, limits) | [core-reactivity.md](core-reactivity.md), [instances.md](instances.md) |
| bigger examples | [../examples](../examples/README.md) |

If something prints a `[Fable]` warning in the Output window, read it: the messages name the class, the property and
the line. `Fable.setDebug(true)` adds more checks while you are developing.
