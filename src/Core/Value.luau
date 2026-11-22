--!strict
--[=[
	Internal. Value: a writable state object.
]=]

local Debug = require(script.Parent.Debug)
local Dependency = require(script.Parent.Dependency)

local CLEAN = Dependency.CLEAN
local DIRTY = Dependency.DIRTY

local Value = {}

local methods = {}
local liveMetatable = { __index = methods }

local deadMethods = {
	get = function(self: any)
		Debug.warnDead(self, "Value", "get")
		return self._value
	end,
	set = function(self: any)
		Debug.warnDead(self, "Value", "set")
	end,
	destroy = function() end,
}

--[=[
	Returns the current value. Does NOT track a dependency: inside a Computed use
	`use(value)` instead.
]=]
function methods.get(self: any): any
	if Debug.enabled and Dependency.depth ~= 0 then
		Debug.warn(
			"Value:get() was called inside a Computed, so it is not tracked as a dependency. "
				.. "Use `use(value)` instead."
		)
	end
	return self._value
end

--[=[
	Sets a new value. Does nothing if it equals the current value (`==`; NaN equals NaN).
	Observers are notified later, batched. Not allowed inside a Computed callback.
]=]
function methods.set(self: any, newValue: any)
	if Dependency.depth ~= 0 then
		error(
			"[Fable] Value:set() cannot be called inside a Computed callback. "
				.. "Computed callbacks must not have side effects; use an Observer instead.",
			2
		)
	end
	local old = self._value
	if newValue == old or (newValue ~= newValue and old ~= old) then
		return
	end
	self._value = newValue
	self._version += 1
	if self._subs ~= nil then
		Dependency.markSubs(self, DIRTY)
	end
end

--[=[
	Releases the Value. Later reads return the last value and warn; writes are ignored.
]=]
function methods.destroy(self: any)
	Debug.markDead(self, deadMethods)
end

function Value.new(scope: any, initial: any): any
	local object = setmetatable({
		kind = "Value",
		_isState = true,
		_dead = false,
		_state = CLEAN,
		_version = 0,
		_value = initial,
		_subCount = 0,
	}, liveMetatable)
	Debug.stats.live += 1
	table.insert(scope, object)
	return object
end

return Value
