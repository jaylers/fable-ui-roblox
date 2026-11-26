# Fable lists: ForEach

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
		scope:ForEach(inventory, function(use, scope, key, value)
			return scope:New "TextLabel" {
				Text = scope:Computed(function(use)
					local item = use(value)
					return `{item.name} x{item.count}`
				end),
			}
		end),
	} :: { any },
}

inventory:set({ { name = "Sword", count = 2 } }) -- adds, removes and updates only what changed
scope:destroy()
```

## `scope:ForEach(items, callback)`

| Argument | Meaning |
|---|---|
| `items` | A state (`Value`/`Computed`) holding an **array** or a **dictionary**, or a plain table that never changes. |
| `callback(use, scope, key, value)` | Runs **once per new key** and returns the item: an Instance, or an array of Instances. |

* `key` is the array position (1, 2, 3, ...) or the dictionary key.
* `scope` belongs to this item. Create the item's Instances, states and bindings through it: it is
  destroyed when the item goes away.
* `value` is a **state** holding the item's current value. When the value of an existing key changes,
  `value` is set and only what depends on it updates. **The item is not destroyed and recreated.** Read it
  inside `scope:Computed(function(use) ... use(value) ... end)` or bind it straight to a property
  (`Text = value`).
* `use` in the callback is an untracked read, like `Fable.peek`. It exists so the callback has the same
  shape as the spec, but the callback itself never re-runs (that would recreate the item). With
  `Fable.setDebug(true)`, using `use` on a state in the callback body warns once.

## Identity and order

* **Identity is the key.** Same key = same item, whatever its value or position.
* **Array:** the keys are consecutive integers starting at 1. The list grows and shrinks at the end,
  and an item whose value differs gets the new value. Reordering an array keeps every Instance and moves the
  *values* between them (a reversed list of 500 items creates no Instance). Inserting in the middle
  shifts the values after it by one position.
* **Dictionary:** items are kept by key, so removing or adding a key touches only that item.
  Tables with gaps in their numeric keys or with a mix of key types are treated as dictionaries.
  **A dictionary has no guaranteed order** (Luau does not define the order of `pairs`). If the order
  matters, pass an array. Items from a dictionary get no automatic `LayoutOrder`.
* If the value changes from an array to a dictionary (or back), the list starts over.

## LayoutOrder

Items from an **array** get an automatic `LayoutOrder` (see [instances](instances.md)).

* Alone in `[Fable.Children]` (or in a container of its own), the items are numbered 1, 2, 3, ...
* **Anywhere in an array of children, put it where you want.** A ForEach in an array gets a block of
  numbers of its own (`slot * 100000 + 1`, `+ 2`, ...), so entries before and after it keep their order
  when the list grows or shrinks.
* If the callback returns an array, its entries are numbered consecutively; every entry counts, also
  ones that are not GuiObjects (a `UICorner` uses a number).
* A `LayoutOrder` the item set itself (`New`/`Hydrate`) always wins.
* New items are numbered after the existing ones, and removing items from the end frees their numbers.
* Limit: one ForEach in an array slot can number up to 99,999 LayoutOrders; beyond that it warns once
  (give such a list a container of its own).

## Errors and edge cases

* A callback that errors: a `[Fable]` warning with the key and the callback's location; that item is
  skipped (it keeps its slot), the rest of the list is built.
* `items` that is not a table: error. `nil` is an empty list.
* Mutating the table inside the state in place is not noticed, like any `Value`: clone and `set`.
* A ForEach does nothing until it is attached (put in `[Fable.Children]`). Attaching the same ForEach to
  two Instances gives each its own items.
* Items that your callback returns but did not create through the item `scope` are not destroyed with
  the item (they are only unparented): create them through `scope`.
* Inside an item, another `scope:ForEach` works (use the item `scope` to create it).
* Typing: `items` and the callback are typed loosely (`any`), because the old Luau solver cannot infer a
  precise key/value type through the two overloads we would need. Check your own item types inside the
  callback.

## Cost

Measured with a list of 500 items (a Frame holding a TextLabel each), see `docs/testing.md` to run it:

| Operation | Instances created | Fable vs. a hand-written loop doing the same |
|---|---|---|
| add 500 to an empty list | 1000 | 1.4x |
| add 1 at the end | 2 | 1.02x |
| remove 1 / remove 250 | 0 | 0.85x / 1.48x |
| reverse / swap two / change all values | 0 | 1.00x / 0.89x / 1.06x |

(Studio, Play, client, after the Milestone 7 work; the full table, method and machine are in [performance.md](performance.md).)
