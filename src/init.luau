--!strict
--[=[
	Fable — fine-grained reactive UI framework for Roblox.

	Public API is exported from this file.

	```lua
	local Fable = require(ReplicatedStorage.Fable)
	local scope = Fable.scoped()
	local coins = scope:Value(100)
	local label = scope:Computed(function(use)
		return `Coins: {use(coins)}`
	end)
	scope:Observer(label):onChange(function(new, old) print(old, "->", new) end)
	coins:set(200)
	scope:destroy()
	```
]=]

local Breakpoint = require(script.Responsive.Breakpoint)
local Children = require(script.Instances.Children)
local Computed = require(script.Core.Computed)
local Debug = require(script.Core.Debug)
local Dependency = require(script.Core.Dependency)
local ForEach = require(script.Lists.ForEach)
local Hydrate = require(script.Instances.Hydrate)
local New = require(script.Instances.New)
local Observer = require(script.Core.Observer)
local Px = require(script.Responsive.Px)
local OnChange = require(script.Instances.OnChange)
local OnEvent = require(script.Instances.OnEvent)
local ReducedMotion = require(script.Animation.ReducedMotion)
local ResponsiveGui = require(script.Responsive.ResponsiveGui)
local Ref = require(script.Instances.Ref)
local Scheduler = require(script.Core.Scheduler)
local Scope = require(script.Core.Scope)
local Screen = require(script.Responsive.Screen)
local Spring = require(script.Animation.Spring)
local Tween = require(script.Animation.Tween)
local Types = require(script.Types)
local Value = require(script.Core.Value)

export type StateObject<T> = Types.StateObject<T>
export type UsedAs<T> = Types.UsedAs<T>
export type Use = Types.Use
export type Peek = Types.Peek
export type Value<T> = Types.Value<T>
export type Computed<T> = Types.Computed<T>
export type Observer<T> = Types.Observer<T>
export type Tween<T> = Types.Tween<T>
export type Spring<T> = Types.Spring<T>
export type Scope = Types.Scope
export type ForEach = Types.ForEach
export type Device = Types.Device
export type Orientation = Types.Orientation
export type Insets = Types.Insets
export type SpecialKey = Types.SpecialKey
export type PropertyTable = Types.PropertyTable

local newScope = Scope.newFactory({
	Value = Value.new,
	Computed = Computed.new,
	Observer = Observer.new,
	New = New.new,
	Hydrate = Hydrate.new,
	Tween = Tween.new,
	Spring = Spring.new,
	ForEach = ForEach.new,
	ResponsiveGui = ResponsiveGui.new,
	Breakpoint = Breakpoint.new,
	Px = Px.new,
}, {
	-- On a destroyed scope, New/Hydrate hand back an already-destroyed Instance (or, for
	-- Hydrate, the Instance untouched) instead of nothing.
	New = function(className: string)
		return function(): Instance
			local instance = Instance.new(className)
			instance:Destroy()
			return instance
		end
	end,
	Hydrate = function(instance: Instance)
		return function(): Instance
			return instance
		end
	end,
	ResponsiveGui = function()
		local instance = Instance.new("ScreenGui")
		instance:Destroy()
		return instance
	end,
})

local Fable = {
	version = "0.1.0" :: Types.Version,

	--[=[
		Creates a new scope. Everything created through it is cleaned up by
		`scope:destroy()`.
	]=]
	scoped = newScope :: () -> Types.Scope,

	--[=[
		Reads a state object without tracking it as a dependency. Plain values are
		returned unchanged. A Computed is brought up to date first.
	]=]
	peek = (Dependency.peek :: any) :: Types.Peek,

	--[=[
		Runs all pending deferred work (Observer callbacks) right now instead of waiting for
		the next deferred resumption. Mostly useful in tests. Does nothing when called from
		inside a callback.
	]=]
	flush = Scheduler.flush :: () -> (),

	--[=[
		`[Fable.OnEvent "Activated"] = function() end` in a property table connects a handler
		to an Instance event.
	]=]
	OnEvent = OnEvent :: (eventName: string) -> Types.SpecialKey,

	--[=[
		`[Fable.OnChange "AbsoluteSize"] = function(newValue) end` in a property table calls the
		handler whenever the property changes.
	]=]
	OnChange = OnChange :: (propertyName: string) -> Types.SpecialKey,

	--[=[
		`[Fable.Ref] = someValue` in a property table stores the Instance in a Value.
	]=]
	Ref = Ref :: Types.SpecialKey,

	--[=[
		`[Fable.Children] = { ... }` in a property table parents children to the Instance. Accepts
		an Instance, an array, a dictionary (key = Name) or a state object holding those.
	]=]
	Children = Children.key :: Types.SpecialKey,

	--[=[
		Tween and Spring jump straight to their goal when the player has "reduce motion" turned on
		(`GuiService.ReducedMotionEnabled`). Pass `false` to animate regardless. Default: `true`.
	]=]
	setRespectReducedMotion = ReducedMotion.setRespect :: (enabled: boolean) -> (),

	--[=[
		The player's screen as state objects: `Size`, `Device` ("Phone", "Tablet", "Desktop", "Console"),
		`Orientation` and `SafeInsets`, plus `setDevice` and `setThresholds`. Lazy and event driven.
	]=]
	Screen = (Screen :: any) :: Types.Screen,

	--[=[
		Turns extra diagnostics on or off (for example a warning when `get()` is called inside
		a Computed, where it would not be tracked).
	]=]
	setDebug = Debug.setDebug :: (enabled: boolean) -> (),
}

return Fable
