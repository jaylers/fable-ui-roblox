--!strict
--[=[
	`Fable.Children` is a key for a property table. Its value can be:

	  * an Instance,
	  * an array of children (nested arrays are flattened),
	  * a dictionary: the key becomes the child's `Name`,
	  * a state object (Value/Computed) holding any of the above: when it changes, new
	    children are parented and children that disappeared are unparented (not destroyed;
	    whoever created them owns them, see the `scope` parameter of Computed),
	  * an object with an `_attachChildren(self, scope, parent)` method (used by ForEach).

	States may also appear inside arrays and dictionaries; each is reactive on its own.
	The order of siblings is not managed: use `LayoutOrder`/`ZIndex`.
]=]

local Binding = require(script.Parent.Binding)
local Debug = require(script.Parent.Parent.Core.Debug)
local Dependency = require(script.Parent.Parent.Core.Dependency)

local Children = {
	key = { kind = "Children" },
}

local function describeBadChild(value: any): string
	return `[Fable] Fable.Children expects Instances, arrays or dictionaries of them, or a state holding those; got {typeof(
		value
	)}`
end

--[=[
	Flattens the value of a children state into `out`.
]=]
local function collect(value: any, out: { Instance })
	if value == nil then
		return
	end
	if typeof(value) == "Instance" then
		table.insert(out, value)
		return
	end
	if type(value) ~= "table" then
		error(describeBadChild(value), 0)
	end
	if value._isState then
		Debug.warn(
			"A state nested inside the value of a children state is read once and will not update. "
				.. "Put the state directly in Fable.Children instead."
		)
		collect(Dependency.peek(value), out)
		return
	end
	for i = 1, #value do
		collect(value[i], out)
	end
	for key, child in value do
		if type(key) == "string" then
			if typeof(child) == "Instance" then
				child.Name = key
			end
			collect(child, out)
		end
	end
end

--[=[
	Binding apply function: makes `parent`'s children match `value`.
	`binding._a` is the parent, `binding._b` the set of children parented by this binding.
]=]
local function reconcile(binding: any, value: any)
	local parent = binding._a
	local current: { Instance } = {}
	collect(value, current)

	local previous = binding._b
	local nextSet = {}
	for _, child in current do
		nextSet[child] = true
		if child.Parent ~= parent then
			child.Parent = parent
		end
	end
	for child in previous do
		if not nextSet[child] and child.Parent == parent then
			child.Parent = nil
		end
	end
	binding._b = nextSet
end

--[=[
	Attaches `value` as children of `parent`; everything it creates is owned by `inner`.
]=]
local function attach(inner: any, parent: Instance, value: any)
	if value == nil then
		return
	end
	if typeof(value) == "Instance" then
		value.Parent = parent
		return
	end
	if type(value) ~= "table" then
		error(describeBadChild(value), 0)
	end

	if value._isState then
		local binding = Binding.new(inner, value, reconcile, parent, {}, nil)
		reconcile(binding, Dependency.peek(value))
	elseif value._attachChildren then
		value:_attachChildren(inner, parent)
	else
		for i = 1, #value do
			attach(inner, parent, value[i])
		end
		for key, child in value do
			if type(key) == "string" then
				if typeof(child) == "Instance" then
					child.Name = key
				end
				attach(inner, parent, child)
			end
		end
	end
end
Children.attach = attach

return Children
