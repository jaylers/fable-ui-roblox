--!strict
--[=[
	Shared types for Fable.

	This module contains types only and never requires another module, so every
	other module may depend on it without creating a cycle.
]=]

export type Version = string

--[=[
	Anything that holds a value that can change over time (Value, Computed).
	Read it with `:get()` outside reactive code, or with `use(...)` inside a Computed.
]=]
export type StateObject<T> = {
	kind: string,
	get: (self: any) -> T,
}

--[=[
	A plain value, or a state object holding one. APIs that accept `UsedAs<T>`
	work with both.
]=]
export type UsedAs<T> = T | StateObject<T>

--[=[
	Reads a state object (or plain value) without tracking it.
]=]
export type Peek = (<T>(target: StateObject<T>) -> T) & (<T>(target: T) -> T)

--[=[
	The function passed to a Computed callback. Reads a state object **and records it
	as a dependency**. Plain values are returned as-is. (Declared as two overloads so
	`use(someValue)` infers `T`, not `Value<T>`.)
]=]
export type Use = (<T>(target: StateObject<T>) -> T) & (<T>(target: T) -> T)

--[=[
	A writable state object.

	Values are compared with `==`. Mutating a table in place does not notify anyone;
	clone the table and `set` the clone.
]=]
export type Value<T> = {
	kind: string,
	get: (self: Value<T>) -> T,
	set: (self: Value<T>, newValue: T) -> (),
}

--[=[
	A read-only state derived from other states. Lazy: the callback only runs when the
	value is read (directly or through an Observer). If the callback errors on its very
	first run there is no previous value, so the value is `nil` (a warning is printed).
]=]
export type Computed<T> = {
	kind: string,
	get: (self: Computed<T>) -> T,
}

--[=[
	A state that eases towards its goal. See `scope:Tween`.
]=]
export type Tween<T> = {
	kind: string,
	get: (self: Tween<T>) -> T,
}

--[=[
	A state that follows its goal like a damped spring. See `scope:Spring`.
]=]
export type Spring<T> = {
	kind: string,
	get: (self: Spring<T>) -> T,
}

--[=[
	Watches a state object and calls callbacks, deferred and batched, after it changes.
]=]
export type Observer<T> = {
	kind: string,
	--[=[
		Registers a callback `(newValue, oldValue)`. Returns a function that disconnects it.
	]=]
	onChange: (self: Observer<T>, callback: (newValue: T, oldValue: T) -> ()) -> () -> (),
}

--[=[
	A key for a property table, created by `Fable.OnEvent`, `Fable.OnChange`, `Fable.Ref`
	and `Fable.Children`.
]=]
export type SpecialKey = {
	kind: string,
	name: string?,
}

--[=[
	What `scope:New` and `scope:Hydrate` accept: property names (values may be state objects),
	and special keys such as `[Fable.OnEvent "Activated"]` or `[Fable.Children]`.
]=]
export type PropertyTable = { [any]: any }

--[=[
	The kind of device: chosen from the screen size and the input devices (see Screen.luau).
]=]
export type Device = "Phone" | "Tablet" | "Desktop" | "Console"

export type Orientation = "Landscape" | "Portrait"

--[=[
	Pixels to keep clear on each edge, measured from the full screen.
]=]
export type Insets = { Top: number, Left: number, Bottom: number, Right: number }

--[=[
	`Fable.Screen`: the player's screen as state objects.
]=]
export type Screen = {
	Size: StateObject<Vector2>,
	Device: StateObject<Device>,
	Orientation: StateObject<Orientation>,
	SafeInsets: StateObject<Insets>,
	Available: StateObject<Vector2>,
	Scale: StateObject<number>,
	setDevice: (device: Device?) -> (),
	setThresholds: (values: { PhoneMaxShortSide: number?, Hysteresis: number? }) -> (),
}

--[=[
	What `scope:ForEach` returns. Put it in `[Fable.Children]` (alone, or as an entry of an array).
]=]
export type ForEach = {
	kind: string,
}

--[=[
	Owns everything created through it. `destroy` cleans all of it up.
]=]
export type Scope = {
	Value: <T>(self: Scope, initial: T) -> Value<T>,
	--[=[
		The callback may declare a second parameter, `scope`: a scope that belongs to this run.
		It is destroyed when the next successful run replaces it, so Instances created there
		do not leak when the Computed recomputes.
	]=]
	Computed: <T>(self: Scope, callback: (use: Use, scope: Scope) -> T) -> Computed<T>,
	Observer: <T>(self: Scope, target: StateObject<T>) -> Observer<T>,
	--[=[
		`scope:New "Frame" { ... }` creates an Instance. It is destroyed with the scope.
	]=]
	New: (self: Scope, className: string) -> (props: PropertyTable) -> Instance,
	--[=[
		`scope:Hydrate(instance) { ... }` configures an existing Instance. It is never
		destroyed by Fable.
	]=]
	Hydrate: (self: Scope, instance: Instance) -> (props: PropertyTable) -> Instance,
	--[=[
		`scope:Tween(goal, info)`: a state that eases towards `goal` (a state or a plain value).
		Only `Time`, `EasingStyle` and `EasingDirection` of the TweenInfo are used. Works with
		number, UDim, UDim2, Vector2, Vector3, Color3 and CFrame.
	]=]
	Tween: (<T>(self: Scope, goal: StateObject<T>, info: UsedAs<TweenInfo>?) -> Tween<T>)
		& (<T>(self: Scope, goal: T, info: UsedAs<TweenInfo>?) -> Tween<T>),
	--[=[
		`scope:Spring(goal, speed, damping)`: a state that follows `goal` like a damped spring
		(defaults: speed 10, damping 1). Works with number, UDim, UDim2, Vector2, Vector3, Color3.
	]=]
	Spring: (<T>(
		self: Scope,
		goal: StateObject<T>,
		speed: UsedAs<number>?,
		damping: UsedAs<number>?
	) -> Spring<T>) & (<T>(
		self: Scope,
		goal: T,
		speed: UsedAs<number>?,
		damping: UsedAs<number>?
	) -> Spring<T>),
	--[=[
		`scope:ForEach(items, callback)`: one item per entry of `items` (an array or a dictionary, or a
		state holding one). Identity is the key; a changed value updates the item in place. The callback
		receives `(use, scope, key, value)`: `value` is a state, and `use` reads once without subscribing.
	]=]
	--[=[
		`scope:ResponsiveGui { ... }`: a ScreenGui whose content is designed in reference pixels
		(`ReferenceSize`, default 1920x1080) and scaled to fit the screen without overflowing. Returns the
		ScreenGui; `Fable.Children` go into a root Frame inside it. Accepts the ScreenGui properties too.
	]=]
	ResponsiveGui: (self: Scope, props: PropertyTable) -> Instance,
	--[=[
		`scope:Breakpoint { Phone = ..., Tablet = ..., Desktop = ..., Console = ... }`: a state that follows
		`Fable.Screen.Device`; a missing device uses the nearest listed one. Values may be any type.
	]=]
	Breakpoint: (self: Scope, values: { [string]: any }) -> Computed<any>,
	--[=[
		`scope:Px(value, options?)`: `value` (a number, UDim, UDim2 offsets or Vector2, or a state of one) in
		real pixels on the screen, as a state in reference pixels for a ResponsiveGui. Rounded up; a UDim2 or
		Vector2 is shrunk to at most 95% of the screen (`Fit = false` or `Fit = 0.8` change that).
	]=]
	Px: (
		self: Scope,
		value: any,
		options: { Fit: (boolean | number)?, Scale: any?, Available: any? }?
	) -> Computed<any>,
	ForEach: (
		self: Scope,
		items: any,
		callback: (use: Use, scope: Scope, key: any, value: StateObject<any>) -> any
	) -> ForEach,
	destroy: (self: Scope) -> (),
}

return {}
