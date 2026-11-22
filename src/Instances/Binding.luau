--!strict
--[=[
	Internal. A Binding is an effect that applies a state's value somewhere (a property of an
	Instance, the children of an Instance) whenever the state really changes.

	Updates go through the Scheduler, so several changes within a batch result in one write,
	and a value that returns to where it started results in none.

	`apply(binding, value)` is a plain function shared by all bindings of a kind, so creating
	a binding allocates no closure; `a`, `b`, `c` carry what the function needs.
]=]

local Debug = require(script.Parent.Parent.Core.Debug)
local Dependency = require(script.Parent.Parent.Core.Dependency)

local CLEAN = Dependency.CLEAN

local Binding = {}

local methods = {}
local metatable = { __index = methods }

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
	local version = source._version
	if version == self._lastVersion then
		return
	end
	self._lastVersion = version
	local value = source._value
	local last = self._lastValue
	if value == last or (value ~= value and last ~= last) then
		return
	end
	self._lastValue = value
	self._apply(self, value)
end

function methods.destroy(self: any)
	if self._dead then
		return
	end
	self._dead = true
	if self._linked then
		Dependency.unsubscribe(self._source, self)
		self._linked = false
	end
	self._source = nil
	self._lastValue = nil
	self._a = nil
	self._b = nil
	self._c = nil
	Debug.stats.live -= 1
end

--[=[
	Creates a binding owned by `inner` and linked to `source`. The caller applies the
	initial value itself; the binding only reacts to later changes.
]=]
function Binding.new(
	inner: any,
	source: any,
	apply: (binding: any, value: any) -> (),
	a: any,
	b: any,
	c: any
): any
	if source._state ~= CLEAN then
		Dependency.update(source)
	end
	local binding = setmetatable({
		_isEffect = true,
		_queued = false,
		_linked = true,
		_dead = false,
		_source = source,
		_apply = apply,
		_lastVersion = source._version,
		_lastValue = source._value,
		_a = a,
		_b = b,
		_c = c,
	}, metatable)
	Dependency.subscribe(source, binding)
	Debug.stats.live += 1
	table.insert(inner, binding)
	return binding
end

return Binding
