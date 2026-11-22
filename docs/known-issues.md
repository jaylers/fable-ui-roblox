# Known issues

## Mixed `Fable.Children` arrays need a cast with the old Luau type solver

**Symptom.** With the old type solver (the default in `luau-lsp` 1.70.1; not yet checked in Studio), an
array literal in `[Fable.Children]` that mixes element types is reported as a type error even though
it works at runtime:

```lua
scope:New "Frame" {
	[Fable.Children] = {
		scope:New "Frame" {},   -- Instance
		someState,              -- Value<Instance?>  -> "Expected 'Frame', but got 'Value<...>'"
		{ scope:New "Frame" {} }, -- nested array   -> "Expected 'Frame', but got '{Frame}'"
	},
}
```

Arrays that contain only Instances are fine, and so are dictionaries whose values are all Instances.

**Why (observed, not looked up in Luau's source).** The old solver takes one element type for an array
literal from its first element, and giving it an expected type through `PropertyTable` (`{ [any]: any }`)
did not change that in the experiments below.

**Workarounds.**

* Cast the literal: `{ a, state } :: { any }`.
* Or build it with a helper that returns `any`: `local function list(...: any): any return { ... } end`.

**What was tried (Milestone 3).** Giving the children value a precise recursive type
(`Instance | StateObject | { ChildrenValue }`) as the indexer value type does **not** help with either
solver, because a property table has a single indexer whose value type has to cover every property
(strings, numbers, UDim2, callbacks, ...). A type can only guide the literal if the key names the
`Children` field, and Luau cannot give one table a different value type per *table-typed* key.

**New type solver.** With `--flag:LuauSolverV2=true` the current `{ [any]: any }` typing accepts all the
mixed arrays above with no cast, so this goes away when the new solver becomes the default.

**Status.** Left as is; revisit when the new solver is the default or if a better typing for property
tables turns up (for example a generated per-class property type, which Phase 1 does not do).

## `scope:ForEach` is typed loosely

`items` is `any` and the callback gets `key: any, value: StateObject<any>`. A generic signature
(`<K, V>(items: StateObject<{ [K]: V }>, ...)`) needs two overloads (state or plain table), and with the
old Luau solver it reports sealed table literals and the scope type as incompatible. Annotate inside
the callback instead (`local item: Slot = use(value)` in a Computed). Revisit with the new solver.
