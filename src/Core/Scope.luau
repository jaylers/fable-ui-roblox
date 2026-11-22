--!strict
--[=[
	Internal. Scopes own everything created through them and clean it up together.

	A scope is an array of objects (each with a `destroy` method) plus a metatable that
	provides the constructors (`scope:Value(...)`, ...). `init.luau` supplies the
	constructors, so this module never requires them (no cyclic requires).

	A scope can also own *child scopes* (see `_inner`). A child scope that is destroyed on
	its own (for example because its Instance was destroyed) removes itself from its parent
	in O(1) (amortised), so a long-lived scope that keeps creating and destroying children
	does not grow.
]=]

local Debug = require(script.Parent.Debug)

local Scope = {}

-- Compact the parent's array only when it is mostly holes, so removal is amortised O(1).
local COMPACT_MIN_HOLES = 32

--[=[
	Removes a destroyed child scope from its parent: its slot becomes `false` and the array
	is compacted (order preserved) once more than half of it is holes.
]=]
local function detach(child: any)
	local parent = rawget(child, "_parent")
	if parent == nil then
		return
	end
	child._parent = nil
	if rawget(parent, "_destroying") then
		-- The parent is cleaning everything up itself.
		return
	end

	parent[child._slot] = false
	local holes = (rawget(parent, "_holes") or 0) + 1
	parent._holes = holes
	local size = #parent
	if holes >= COMPACT_MIN_HOLES and holes * 2 > size then
		local kept = 0
		for i = 1, size do
			local item = parent[i]
			if item then
				kept += 1
				if kept ~= i then
					parent[kept] = item
					if rawget(item, "_parent") == parent then
						item._slot = kept
					end
				end
			end
		end
		for i = size, kept + 1, -1 do
			parent[i] = nil
		end
		parent._holes = 0
	end
end

-- Destroys the objects of a scope, last created first. Each is taken out of the array before its
-- `destroy` runs, so running this again after an error continues with the rest.
local function destroyAll(self: any)
	for i = #self, 1, -1 do
		local object = self[i]
		self[i] = nil
		if object then
			object.destroy(object)
		end
	end
end

--[=[
	Builds a factory that creates scopes with the given constructors. Each constructor
	has the shape `(scope, ...) -> object` and must append the object to `scope`.

	`deadOverrides` lets a constructor decide what to return when it is called on an
	already destroyed scope (default: build the object and destroy it right away).
]=]
function Scope.newFactory(
	constructors: { [string]: (any, ...any) -> any },
	deadOverrides: { [string]: (...any) -> any }?
): () -> any
	local methods: { [string]: any } = table.clone(constructors)
	local deadMethods: { [string]: any } = {}
	local liveMetatable = { __index = methods }
	local deadMetatable = { __index = deadMethods }

	function methods.destroy(self: any)
		-- Switch to the dead metatable first so a re-entrant destroy does nothing.
		rawset(self, "_destroying", true)
		setmetatable(self, deadMetatable)
		-- One pcall for the whole loop (one per object would be slower). If a cleanup errors, say so and
		-- carry on with the objects that are left: destroyAll removes each one before it runs it.
		local ok, err = (pcall :: any)(destroyAll, self)
		while not ok do
			Debug.warn(`A cleanup failed while destroying a scope: {err}`)
			ok, err = (pcall :: any)(destroyAll, self)
		end
		detach(self)
	end

	--[=[
		Internal. Creates a child scope. With `register`, the parent destroys it and the child
		removes itself from the parent when destroyed first. Without it the caller owns it.
	]=]
	function methods._inner(self: any, register: boolean): any
		local inner = setmetatable({}, liveMetatable)
		if register then
			local slot = #self + 1
			self[slot] = inner
			inner._parent = self
			inner._slot = slot
		end
		return inner
	end

	deadMethods.destroy = function() end
	for name, constructor in constructors do
		-- Creating something in a destroyed scope hands back an already-destroyed object, so
		-- callers do not crash on nil but nothing leaks either.
		local override = if deadOverrides then deadOverrides[name] else nil
		deadMethods[name] = function(self: any, ...: any)
			Debug.warnDead(self, "Scope", name)
			if override then
				return override(...)
			end
			local object = constructor({}, ...)
			object:destroy()
			return object
		end
	end

	return function()
		return setmetatable({}, liveMetatable)
	end
end

return Scope
