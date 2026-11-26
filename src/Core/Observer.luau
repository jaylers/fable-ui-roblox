--!strict
--[=[
	Internal. Observer: calls callbacks, deferred and batched, when a state changes.

	An Observer only stays linked to its source while it has at least one callback.
]=]

local Debug = require(script.Parent.Debug)
local Dependency = require(script.Parent.Dependency)

local CLEAN = Dependency.CLEAN

local Observer = {}

local methods = {}
local liveMetatable = { __index = methods }

local function noop() end

local deadMethods = {
	onChange = function(self: any)
		Debug.warnDead(self, "Observer", "onChange")
		return noop
	end,
	destroy = noop,
	_run = noop,
}

local function link(self: any)
	local source = self._source
	if source._state ~= CLEAN then
		Dependency.update(source)
	end
	self._lastVersion = source._version
	self._lastValue = source._value
	Dependency.subscribe(source, self)
	self._linked = true
end

local function unlink(self: any)
	Dependency.unsubscribe(self._source, self)
	self._linked = false
end

local function compact(self: any)
	self._needsCompact = false
	local callbacks = self._callbacks
	for i = #callbacks, 1, -1 do
		if not callbacks[i].active then
			table.remove(callbacks, i)
		end
	end
	if #callbacks == 0 and self._linked then
		unlink(self)
	end
end

--[=[
	Registers `callback(newValue, oldValue)`. It runs deferred, at most once per batch
	of changes, and only if the value really differs from the last one it saw.
	Returns a function that disconnects the callback (safe to call more than once).
]=]
function methods.onChange(self: any, callback: (any, any) -> ()): () -> ()
	local record = { fn = callback, active = true }
	local callbacks = self._callbacks
	callbacks[#callbacks + 1] = record
	if not self._linked then
		link(self)
	end
	return function()
		if not record.active then
			return
		end
		record.active = false
		if self._running then
			self._needsCompact = true
		elseif not self._dead then
			compact(self)
		end
	end
end

--[=[
	Internal. Called by the Scheduler.
]=]
function methods._run(self: any)
	if not self._linked then
		return
	end
	local source = self._source
	if source._state ~= CLEAN then
		Dependency.update(source)
	end
	if source._version == self._lastVersion then
		return
	end

	local newValue = source._value
	local oldValue = self._lastValue
	self._lastVersion = source._version
	self._lastValue = newValue
	-- A -> B -> A within one batch ends where it started: nothing to report.
	if newValue == oldValue or (newValue ~= newValue and oldValue ~= oldValue) then
		return
	end

	self._running = true
	local callbacks = self._callbacks
	for i = 1, #callbacks do
		if self._dead then
			break
		end
		local record = callbacks[i]
		if record.active then
			local ok, err = pcall(record.fn, newValue, oldValue)
			if not ok then
				Debug.warn(`An Observer callback errored: {err}`)
			end
		end
	end
	self._running = false
	if self._needsCompact and not self._dead then
		compact(self)
	end
end

--[=[
	Releases the Observer: it stops watching and no pending callback will run.
]=]
function methods.destroy(self: any)
	if self._linked then
		unlink(self)
	end
	self._callbacks = {}
	self._source = nil
	self._lastValue = nil
	Debug.markDead(self, deadMethods)
end

function Observer.new(scope: any, target: any): any
	if type(target) ~= "table" or not target._isState then
		error("[Fable] Observer expects a Value or Computed, got " .. typeof(target), 2)
	end
	local object = setmetatable({
		kind = "Observer",
		_dead = false,
		_isEffect = true,
		_queued = false,
		_linked = false,
		_running = false,
		_needsCompact = false,
		_source = target,
		_callbacks = {},
		_lastVersion = 0,
		_lastValue = nil,
	}, liveMetatable)
	Debug.stats.live += 1
	table.insert(scope, object)
	return object
end

return Observer
