--!strict
--[=[
	`Fable.Children` is a key for a property table. Its value can be:

	  * an Instance,
	  * an array of children (nested arrays are flattened),
	  * a dictionary: the key becomes the child's `Name`,
	  * a state object (Value/Computed) holding any of the above: when it changes, new
	    children are parented and children that disappeared are unparented (not destroyed;
	    whoever created them owns them, see the `scope` parameter of Computed),
	  * an object with an `_attachChildren(self, inner, parent, position?)` method (used by ForEach); it
	    returns how many array positions it used.

	States may also appear inside arrays and dictionaries; each is reactive on its own.

	Order: children that come from an array get `LayoutOrder` = their position in it (1, 2, 3, ...,
	counting every entry, nested arrays continue the count), unless the user set `LayoutOrder`
	themselves. See `assignOrder` below for the exact rules. Dictionaries get no automatic order.
]=]

local Binding = require(script.Parent.Binding)
local Debug = require(script.Parent.Parent.Core.Debug)
local Dependency = require(script.Parent.Parent.Core.Dependency)

local Children = {
	key = { kind = "Children" },
}

-- Instances whose LayoutOrder the user set themselves (recorded by New/Hydrate), so the automatic
-- order never touches them. Weak, so it does not keep Instances alive.
local userOrdered: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- Instances this module gave an automatic LayoutOrder -> the value it gave. If the Instance has a
-- different value later, someone changed it and it is theirs from then on.
local autoOrdered: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any

--[=[
	Called by New/Hydrate when the property table contains `LayoutOrder` (plain value or state).
]=]
function Children.markUserOrder(instance: Instance)
	userOrdered[instance] = true
end

--[=[
	Gives `child` the LayoutOrder `index` unless it is not a GuiObject, the user set it
	themselves, or it was changed by someone else after Fable assigned it.

	An Instance that was not created by Fable has no record, so a non-zero LayoutOrder is taken as
	the user's. Zero is the engine default and is taken as "not set": that is the one case where a
	deliberate 0 is overwritten (create the Instance with `New`/`Hydrate` and pass
	`LayoutOrder = 0` to keep it).
]=]
local function assignOrder(child: Instance, index: number)
	if not child:IsA("GuiObject") then
		return
	end
	local current = (child :: any).LayoutOrder
	local assigned = autoOrdered[child]
	if assigned == nil then
		if userOrdered[child] or current ~= 0 then
			return
		end
	elseif current ~= assigned then
		return
	end
	if current ~= index then
		(child :: any).LayoutOrder = index
	end
	autoOrdered[child] = index
end

local function describeBadChild(value: any): string
	return `[Fable] Fable.Children expects Instances, arrays or dictionaries of them, or a state holding those; got {typeof(
		value
	)}`
end

--[=[
	Flattens the value of a children state into `out`. `orders[i]` is the position of `out[i]` in
	an array (nested arrays continue the count, `ctx.n` is the counter), or `false` if it did not
	come from an array.
]=]
local function collect(
	value: any,
	out: { Instance },
	orders: { number | boolean },
	ctx: { n: number },
	inArray: boolean
)
	if value == nil then
		return
	end
	if typeof(value) == "Instance" then
		table.insert(out, value)
		if inArray then
			ctx.n += 1
			orders[#out] = ctx.n
		else
			orders[#out] = false
		end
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
		collect(Dependency.peek(value), out, orders, ctx, inArray)
		return
	end
	for i = 1, #value do
		collect(value[i], out, orders, ctx, true)
	end
	for key, child in value do
		if type(key) == "string" then
			if typeof(child) == "Instance" then
				child.Name = key
			end
			collect(child, out, orders, ctx, false)
		end
	end
end

--[=[
	Binding apply function: makes `parent`'s children match `value`.
	`binding._a` is the parent, `binding._b` the set of children parented by this binding and
	`binding._c` the array slot the state sits in (nil if the state is the whole Children value).
]=]
local function reconcile(binding: any, value: any)
	local parent = binding._a
	local current: { Instance } = {}
	local orders: { number | boolean } = {}
	collect(value, current, orders, { n = 0 }, false)

	local slot = binding._c
	local previous = binding._b
	local nextSet = {}
	for index, child in current do
		nextSet[child] = true
		local order = orders[index]
		if slot then
			assignOrder(child, slot)
		elseif order then
			assignOrder(child, order :: number)
		end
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
	`position` is the next array position (nil when `value` is not inside an array, in which case
	nothing gets an automatic order). Returns the next free position.
]=]
local function attach(inner: any, parent: Instance, value: any, position: number?): number
	local nextPosition = if position then position + 1 else 0
	if value == nil then
		return position or 0
	end
	if typeof(value) == "Instance" then
		if position then
			assignOrder(value, position)
		end
		value.Parent = parent
		return nextPosition
	end
	if type(value) ~= "table" then
		error(describeBadChild(value), 0)
	end

	if value._isState then
		local binding = Binding.new(inner, value, reconcile, parent, {}, position)
		reconcile(binding, Dependency.peek(value))
		return nextPosition
	elseif value._attachChildren then
		-- The hook (ForEach) may use several positions: it returns how many.
		local used = value:_attachChildren(inner, parent, position)
		if position and type(used) == "number" then
			return position + used
		end
		return nextPosition
	end

	local cursor = position or 1
	for i = 1, #value do
		cursor = attach(inner, parent, value[i], cursor)
	end
	for key, child in value do
		if type(key) == "string" then
			if typeof(child) == "Instance" then
				child.Name = key
			end
			attach(inner, parent, child, nil)
		end
	end
	return cursor
end
Children.attach = attach

return Children
