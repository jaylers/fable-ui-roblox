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

local Computed = require(script.Core.Computed)
local Debug = require(script.Core.Debug)
local Dependency = require(script.Core.Dependency)
local Observer = require(script.Core.Observer)
local Scheduler = require(script.Core.Scheduler)
local Scope = require(script.Core.Scope)
local Types = require(script.Types)
local Value = require(script.Core.Value)

export type StateObject<T> = Types.StateObject<T>
export type UsedAs<T> = Types.UsedAs<T>
export type Use = Types.Use
export type Peek = Types.Peek
export type Value<T> = Types.Value<T>
export type Computed<T> = Types.Computed<T>
export type Observer<T> = Types.Observer<T>
export type Scope = Types.Scope

local newScope = Scope.newFactory({
	Value = Value.new,
	Computed = Computed.new,
	Observer = Observer.new,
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
		Turns extra diagnostics on or off (for example a warning when `get()` is called inside
		a Computed, where it would not be tracked).
	]=]
	setDebug = Debug.setDebug :: (enabled: boolean) -> (),
}

return Fable
