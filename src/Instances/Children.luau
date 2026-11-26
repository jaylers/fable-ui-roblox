--!strict
--[=[
	`Fable.Children` is a key for a property table. Its value can be:

	  * an Instance,
	  * an array of children (nested arrays are flattened),
	  * a dictionary: the key becomes the child's `Name`,
	  * a state object (Value/Computed) holding any of the above: when it changes, new
	    children are parented and children that disappeared are unparented (not destroyed;
	    whoever created them owns them, see the `scope` parameter of Computed),
	  * an object with an `_attachChildren(self, inner, parent, firstOrder?, limit?)` method (used by ForEach);
	    it numbers its items from `firstOrder` and returns how many numbers it used.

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
	-- Set by Hydrate: updates ownership bookkeeping after a change to Parent.
	updateOwnerParent = nil :: ((child: Instance) -> ())?,
}

local function setParent(child: Instance, parent: Instance?)
	child.Parent = parent
	local updateOwnerParent = Children.updateOwnerParent
	if updateOwnerParent ~= nil then
		updateOwnerParent(child)
	end
end

-- Instances whose LayoutOrder the user set themselves (recorded by New/Hydrate), so the automatic
-- order never touches them. Weak, so it does not keep Instances alive.
local userOrdered: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- Instances this module gave an automatic LayoutOrder -> the value it gave. If the Instance has a
-- different value later, someone changed it and it is theirs from then on.
local autoOrdered: { [Instance]: number } = setmetatable({}, { __mode = "k" }) :: any

-- An array that contains something dynamic (a state, a ForEach) gives each array slot its own block of
-- numbers: slot * SLOT_STRIDE + n, so the dynamic parts can grow or shrink without ever colliding with
-- their neighbours. LayoutOrder is an int32, so the numbers are clamped.
local SLOT_STRIDE = 100000
local MAX_ORDER = 2147483647

local function slotOrder(slot: number, offset: number): number
	local order = slot * SLOT_STRIDE + offset
	if order > MAX_ORDER then
		return MAX_ORDER
	end
	return order
end

local warnedStride = false

local function warnStride()
	if not warnedStride then
		warnedStride = true
		Debug.warn(
			`More than {SLOT_STRIDE - 1} items in one array slot (or more than {MAX_ORDER // SLOT_STRIDE} slots): `
				.. "their LayoutOrder numbers overlap with the next slot's. Split the list or set LayoutOrder yourself. "
				.. "(This warning is shown once.)"
		)
	end
end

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
			if binding._strided then
				local offset = if type(order) == "number" then order else 0
				if offset >= SLOT_STRIDE then
					warnStride()
				end
				assignOrder(child, slotOrder(slot, offset))
			else
				assignOrder(child, slot)
			end
		elseif order then
			assignOrder(child, order :: number)
		end
		if child.Parent ~= parent then
			setParent(child, parent)
		end
	end
	for child in previous do
		if not nextSet[child] and child.Parent == parent then
			setParent(child, nil)
		end
	end
	binding._b = nextSet
end

-- True if an array (nested arrays included) holds a state or a ForEach-like hook. Only the array
-- part counts: dictionary entries are never numbered.
local function containsDynamic(value: any): boolean
	for i = 1, #value do
		local entry = value[i]
		if type(entry) == "table" then
			if entry._isState or entry._attachChildren then
				return true
			end
			if containsDynamic(entry) then
				return true
			end
		end
	end
	return false
end

--[=[
	Attaches `value` as children of `parent`; everything it creates is owned by `inner`.
	`position` is the next array position (nil when `value` is not inside an array, in which case
	nothing gets an automatic order). `strided` says how positions turn into LayoutOrder: false, the
	position itself (1, 2, 3, ...); true, a block per slot (`slot * 100000 + n`). It is decided once for
	the outermost array (by whether it holds anything dynamic) and passed down; pass `false` to force
	plain numbering. Returns the next free position.
]=]
local function attach(
	inner: any,
	parent: Instance,
	value: any,
	position: number?,
	strided: boolean?
): number
	local nextPosition = if position then position + 1 else 0
	if value == nil then
		return position or 0
	end
	if typeof(value) == "Instance" then
		if position then
			assignOrder(value, if strided then slotOrder(position, 0) else position)
		end
		setParent(value, parent)
		return nextPosition
	end
	if type(value) ~= "table" then
		error(describeBadChild(value), 0)
	end

	if value._isState then
		local binding = Binding.new(inner, value, reconcile, parent, {}, position)
		binding._strided = strided == true
		reconcile(binding, Dependency.peek(value))
		return nextPosition
	elseif value._attachChildren then
		-- The hook (ForEach) numbers its own items from `first` and returns how many it used.
		local first: number? = position
		local limit: number? = nil
		if position and strided then
			local base = slotOrder(position, 0) + 1
			first = base
			limit = base + SLOT_STRIDE - 2
		end
		local used = value:_attachChildren(inner, parent, first, limit)
		if position then
			if strided then
				return nextPosition
			elseif type(used) == "number" then
				return position + used
			end
		end
		return nextPosition
	end

	local useStride = strided
	if useStride == nil then
		useStride = containsDynamic(value)
	end
	local cursor = position or 1
	for i = 1, #value do
		cursor = attach(inner, parent, value[i], cursor, useStride)
	end
	for key, child in value do
		if type(key) == "string" then
			if typeof(child) == "Instance" then
				child.Name = key
			end
			attach(inner, parent, child, nil, nil)
		end
	end
	return cursor
end
Children.attach = attach
Children.slotOrder = slotOrder
Children.SLOT_STRIDE = SLOT_STRIDE

return Children
