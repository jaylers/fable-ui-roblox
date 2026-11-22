--!strict
--[=[
	Internal. Scopes own everything created through them and clean it up together.

	A scope is an array of objects (each with a `destroy` method) plus a metatable that
	provides the constructors (`scope:Value(...)`, ...). `init.luau` supplies the
	constructors, so this module never requires them (no cyclic requires).
]=]

local Debug = require(script.Parent.Debug)

local Scope = {}

--[=[
	Builds a factory that creates scopes with the given constructors. Each constructor
	has the shape `(scope, ...) -> object` and must append the object to `scope`.
]=]
function Scope.newFactory(constructors: { [string]: (any, ...any) -> any }): () -> any
	local methods: { [string]: any } = table.clone(constructors)
	local deadMethods: { [string]: any } = {}
	local liveMetatable = { __index = methods }
	local deadMetatable = { __index = deadMethods }

	function methods.destroy(self: any)
		-- Switch to the dead metatable first so a re-entrant destroy does nothing.
		setmetatable(self, deadMetatable)
		for i = #self, 1, -1 do
			local object = self[i]
			self[i] = nil
			local ok, err = pcall(object.destroy, object)
			if not ok then
				Debug.warn(`A cleanup failed while destroying a scope: {err}`)
			end
		end
	end

	deadMethods.destroy = function() end
	for name, constructor in constructors do
		-- Creating something in a destroyed scope hands back an already-destroyed object, so
		-- callers do not crash on nil but nothing leaks either.
		deadMethods[name] = function(self: any, ...: any)
			Debug.warnDead(self, "Scope", name)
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
