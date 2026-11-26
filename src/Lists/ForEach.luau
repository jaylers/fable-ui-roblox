--!strict
--[=[
	`scope:ForEach(items, callback)`: builds one item (an Instance, or an array of them) for every entry
	of `items`, and keeps them in sync when `items` changes.

	```lua
	scope:New "Frame" {
		[Fable.Children] = scope:ForEach(inventory, function(use, scope, key, value)
			return scope:New "TextLabel" { Text = scope:Computed(function(use) return use(value).name end) }
		end),
	}
	```

	* `items` is a state (or a plain value) holding an **array** or a **dictionary**.
	* Identity is the key. An array's keys are its positions (1, 2, 3, ...), so the list grows and shrinks
	  at the end and every item whose value differs gets the new value; a dictionary keeps its keys (and
	  has no guaranteed order).
	* The callback runs once for each new key, with a scope that belongs to that item (destroyed when the
	  item goes away) and `value`, a **state** holding the item's current value. When the value of an
	  existing key changes, `value` is set, and only what depends on it updates: the item is not destroyed
	  and recreated.
	* `use` in the callback reads a state once and does not subscribe (otherwise a change would have to
	  re-run the callback and recreate the item). Read states reactively inside `scope:Computed` or bind
	  them to a property. With `Fable.setDebug(true)` a warning tells you when `use` is used in the callback.
	* Items from an array get an automatic `LayoutOrder` (see Children.luau); a dictionary's items get none.
	  In an array of children, the ForEach gets a block of numbers of its own (slot * 100000 + n).

	ForEach plugs into `Fable.Children` through its `_attachChildren` hook; it does nothing until it is
	attached to an Instance.
]=]

local Binding = require(script.Parent.Parent.Instances.Binding)
local Children = require(script.Parent.Parent.Instances.Children)
local Debug = require(script.Parent.Parent.Core.Debug)
local Dependency = require(script.Parent.Parent.Core.Dependency)

local ForEach = {}

type Entry = {
	scope: any, -- nil when the callback failed (the slot stays, empty)
	value: any,
	count: number, -- how many LayoutOrder positions the item uses
	seen: number,
}

-- What one attachment of a ForEach to an Instance keeps.
type List = {
	inner: any,
	parent: Instance,
	callback: (...any) -> any,
	mode: string?, -- "array" | "dict", decided by the first non-empty value
	items: { Entry }, -- array mode
	size: number,
	entries: { [any]: Entry }, -- dictionary mode
	stamp: number,
	startOrder: number,
	nextOrder: number,
	limit: number?, -- the highest LayoutOrder this list may use (nil: no limit)
	warnedUnread: boolean,
	warnedLimit: boolean,
}

local EMPTY = table.freeze({})

local warnedUse = false

-- `use` for the callback: an untracked read (see the header), with a debug warning.
local function useOnce(target: any): any
	if Debug.enabled and not warnedUse and type(target) == "table" and target._isState then
		warnedUse = true
		Debug.warn(
			"use() inside a ForEach callback reads the state once and does not update the item "
				.. "(the callback runs only once per key). Read it inside scope:Computed(function(use) ... end) "
				.. "or bind the state to a property instead. (This warning is shown once.)"
		)
	end
	return Dependency.peek(target)
end

local function create(list: List, key: any, value: any, position: number?): Entry
	local itemScope = list.inner:_inner(true)
	local state = itemScope:Value(value)
	local entry: Entry = { scope = itemScope, value = state, count = 0, seen = list.stamp }
	local ok, err = pcall(function()
		local result = list.callback(useOnce, itemScope, key, state)
		local nextPosition = Children.attach(itemScope, list.parent, result, position, false)
		if position then
			entry.count = nextPosition - position
		end
	end)
	if not ok then
		itemScope:destroy()
		entry.scope = nil
		entry.value = nil
		entry.count = 0
		Debug.warn(
			`The ForEach callback ({Debug.describe(list.callback)}) errored for key {tostring(key)}: `
				.. `{err}. That item is skipped.`
		)
	end
	return entry
end

local function remove(entry: Entry)
	local itemScope = entry.scope
	if itemScope then
		entry.scope = nil
		entry.value = nil
		itemScope:destroy()
	end
end

local function update(list: List, entry: Entry, value: any)
	local state = entry.value
	if state == nil then
		return
	end
	if
		Debug.enabled
		and not list.warnedUnread
		and state._subCount == 0
		and state._value ~= value
	then
		list.warnedUnread = true
		Debug.warn(
			"A ForEach item's value changed but nothing reads it. Did the callback read `value` once "
				.. "(for example with value:get() or use(value)) instead of binding it or reading it inside "
				.. "scope:Computed? (This warning is shown once per list.)"
		)
	end
	state:set(value)
end

local function clear(list: List)
	for i = list.size, 1, -1 do
		remove(list.items[i])
		list.items[i] = nil
	end
	for key, entry in list.entries do
		remove(entry)
		list.entries[key] = nil
	end
	list.size = 0
	list.nextOrder = list.startOrder
	list.mode = nil
end

-- A positive array length alone also matches dictionaries with a key at index 1.
local function isDenseArray(data: { [any]: any }, length: number): boolean
	local count = 0
	for key in next, data do
		if type(key) ~= "number" or key < 1 or key > length or key % 1 ~= 0 then
			return false
		end
		count += 1
	end
	return count == length
end

--[=[
	Makes the items match `data`.
]=]
local function sync(list: List, data: any)
	if data == nil then
		data = EMPTY
	end
	if type(data) ~= "table" then
		error(
			`[Fable] ForEach expects an array or a dictionary (or a state holding one), got {typeof(
				data
			)}`,
			0
		)
	end

	local length = rawlen(data)
	if next(data) ~= nil then
		local wanted = if length > 0 and isDenseArray(data, length) then "array" else "dict"
		if list.mode ~= nil and list.mode ~= wanted then
			clear(list) -- the shape of the data changed completely: start over
		end
		list.mode = wanted
	elseif list.mode == nil then
		list.mode = "array"
	end

	if list.mode == "array" then
		local items = list.items
		local size = length
		local old = list.size
		for i = 1, math.min(size, old) do
			-- Most values are the same as before: skip the call for those.
			local entry, value = items[i], data[i]
			local state = entry.value
			if state ~= nil and state._value ~= value then
				update(list, entry, value)
			end
		end
		for i = old + 1, size do
			local entry = create(list, i, data[i], list.nextOrder)
			items[i] = entry
			list.nextOrder += entry.count
			if list.limit and list.nextOrder - 1 > list.limit and not list.warnedLimit then
				list.warnedLimit = true
				Debug.warn(
					`A ForEach in an array slot has more than {Children.SLOT_STRIDE - 1} LayoutOrder numbers: `
						.. "its numbers now overlap with the next slot's. Put it in its own container."
				)
			end
		end
		for i = old, size + 1, -1 do
			local entry = items[i]
			list.nextOrder -= entry.count
			items[i] = nil
			remove(entry)
		end
		list.size = size
	else
		local stamp = list.stamp + 1
		list.stamp = stamp
		local entries = list.entries
		for key, value in data do
			local entry = entries[key]
			if entry then
				entry.seen = stamp
				local state = entry.value
				if state ~= nil and state._value ~= value then
					update(list, entry, value)
				end
			else
				entries[key] = create(list, key, value, nil)
			end
		end
		for key, entry in entries do
			if entry.seen ~= stamp then
				entries[key] = nil
				remove(entry)
			end
		end
	end
end

-- Shared apply function for the binding on the items state (no closure per list).
local function apply(binding: any, value: any)
	sync(binding._a, value)
end

local methods = {}
local liveMetatable = { __index = methods }

local deadMethods = {
	_attachChildren = function(self: any): number
		Debug.warnDead(self, "ForEach", "attach")
		return 0
	end,
	destroy = function() end,
}

--[=[
	Internal. The hook `Fable.Children` calls to attach this ForEach to `parent`. `inner` owns what
	the items create. `position` is the first LayoutOrder it may use (nil: start at 1); `limit` is the last one it may use (nil: no limit).
	Returns how many positions the items use.
]=]
function methods._attachChildren(
	self: any,
	inner: any,
	parent: Instance,
	position: number?,
	limit: number?
): number
	local startOrder = position or 1
	local list: List = {
		inner = inner,
		parent = parent,
		callback = self._callback,
		mode = nil,
		items = {},
		size = 0,
		entries = {},
		stamp = 0,
		startOrder = startOrder,
		nextOrder = startOrder,
		limit = limit,
		warnedUnread = false,
		warnedLimit = false,
	}
	local source = self._items
	if type(source) == "table" and source._isState then
		Binding.new(inner, source, apply, list, nil, nil)
		sync(list, Dependency.peek(source))
	else
		sync(list, source)
	end
	return list.nextOrder - startOrder
end

--[=[
	Releases the ForEach. Items that are already attached live on until the Instance they are
	attached to (or its scope) is destroyed.
]=]
function methods.destroy(self: any)
	self._items = nil
	self._callback = nil
	Debug.markDead(self, deadMethods)
end

function ForEach.new(scope: any, items: any, callback: any): any
	if type(callback) ~= "function" then
		error(
			"[Fable] scope:ForEach(items, callback) expects a function as its second argument, "
				.. `got {typeof(callback)}`,
			2
		)
	end
	local object = setmetatable({
		kind = "ForEach",
		_dead = false,
		_items = items,
		_callback = callback,
	}, liveMetatable)
	Debug.stats.live += 1
	table.insert(scope, object)
	return object
end

return ForEach
