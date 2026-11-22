--!strict
--[=[
	Internal. Computed: a lazy, cached, read-only derived state.
]=]

local Debug = require(script.Parent.Debug)
local Dependency = require(script.Parent.Dependency)

local CLEAN = Dependency.CLEAN
local DIRTY = Dependency.DIRTY

local Computed = {}

-- What a destroyed Computed points its source lists at (nothing reads them any more).
local EMPTY = table.freeze({})

local methods = {}
local liveMetatable = { __index = methods }

local deadMethods = {
	get = function(self: any)
		Debug.warnDead(self, "Computed", "get")
		return self._value
	end,
	destroy = function() end,
}

--[=[
	Returns the up-to-date value, recomputing first if a dependency changed.
	Does NOT track a dependency: inside another Computed use `use(computed)`.
]=]
function methods.get(self: any): any
	if Debug.enabled and Dependency.depth ~= 0 then
		Debug.warn(
			"Computed:get() was called inside a Computed, so it is not tracked as a dependency. "
				.. "Use `use(computed)` instead."
		)
	end
	if self._state ~= CLEAN then
		Dependency.update(self)
	end
	return self._value
end

--[=[
	Releases the Computed and unlinks it from everything it depends on. Later reads
	return the last value and warn.
]=]
function methods.destroy(self: any)
	local sources = self._sources
	for i = 1, self._count do
		Dependency.unsubscribe(sources[i], self)
	end
	self._sources = EMPTY
	self._newSources = EMPTY
	self._count = 0
	self._fn = nil
	self._use = nil
	local inner = self._inner
	self._inner = nil
	self._owner = nil
	if inner ~= nil then
		inner:destroy()
	end
	self._state = CLEAN
	Debug.markDead(self, deadMethods)
end

function Computed.new(scope: any, callback: (use: any, scope: any) -> any): any
	local parameterCount = debug.info(callback, "a") :: number
	local object: any = setmetatable({
		kind = "Computed",
		_isState = true,
		_dead = false,
		_state = DIRTY,
		_version = 0,
		_value = nil,
		_hasValue = false,
		_computing = false,
		_matching = false,
		_fn = callback,
		_wantsScope = parameterCount >= 2,
		_owner = scope,
		_inner = nil,
		_sources = {},
		_versions = {},
		_count = 0,
		_newSources = {},
		_newVersions = {},
		_newCount = 0,
		_seen = {},
		_srcSet = {},
		_subCount = 0,
	}, liveMetatable)
	object._use = Dependency.newUse(object)
	Debug.stats.live += 1
	table.insert(scope, object)
	return object
end

return Computed
