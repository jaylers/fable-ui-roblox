--!strict
--[=[
	Internal. The dependency graph.

	Nodes are Values (sources), Computeds (derived) and Observers (effects).
	Changes are tracked in two phases so results never show half-updated state:

	  1. PUSH marks. `Value:set` bumps the value's version, marks direct subscribers
	     DIRTY and everything further downstream CHECK, and queues affected Observers.
	     Nothing is computed.
	  2. PULL values. Reading a Computed brings it up to date first. A CHECK node
	     first brings its sources up to date and only recomputes if one of their
	     versions really changed. A diamond (A -> B, A -> C, B + C -> D) therefore
	     recomputes D once, with both B and C already fresh.

	Invariant: if a node is not CLEAN, every node downstream of it is not CLEAN either
	(and every Observer downstream is queued). Marking stops at nodes that are already
	marked, so thousands of `set` calls between reads cost almost nothing.

	Recursion depth: marking and pulling recurse once per level of the dependency
	chain, so extremely deep chains (thousands of levels) can overflow the Luau stack.
]=]

local Debug = require(script.Parent.Debug)
local Scheduler = require(script.Parent.Scheduler)

local CLEAN = 0
local CHECK = 1
local DIRTY = 2

local Dependency = {
	CLEAN = CLEAN,
	CHECK = CHECK,
	DIRTY = DIRTY,
	-- > 0 while a Computed callback is running (used to forbid `set` inside it).
	depth = 0,
}

local stats = Debug.stats

--[=[
	Links `sub` to `source` so `sub` is notified when `source` changes.
]=]
function Dependency.subscribe(source: any, sub: any)
	local subs = source._subs
	if subs == nil then
		subs = {}
		source._subs = subs
		source._subIndex = {}
	end
	local count = source._subCount + 1
	source._subCount = count
	subs[count] = sub
	source._subIndex[sub] = count
	stats.edges += 1
end

--[=[
	Removes the link between `source` and `sub`. O(1), keeps subscriber order stable.
]=]
function Dependency.unsubscribe(source: any, sub: any)
	local index = source._subIndex and source._subIndex[sub]
	if index == nil then
		return
	end
	local subs = source._subs
	local last = source._subCount
	if index ~= last then
		local moved = subs[last]
		subs[index] = moved
		source._subIndex[moved] = index
	end
	subs[last] = nil
	source._subIndex[sub] = nil
	source._subCount = last - 1
	stats.edges -= 1
end

--[=[
	Marks everything downstream of `source` as stale and queues affected Observers.
]=]
local function markSubs(source: any, state: number)
	local subs = source._subs
	if subs == nil then
		return
	end
	for i = 1, source._subCount do
		local sub = subs[i]
		if sub._isEffect then
			if not sub._queued then
				sub._queued = true
				Scheduler.enqueue(sub)
			end
		else
			local previous = sub._state
			if previous < state then
				sub._state = state
				if previous == CLEAN then
					markSubs(sub, CHECK)
				end
			end
		end
	end
end
Dependency.markSubs = markSubs

local update

--[=[
	Brings a Computed's dependency links in line with what its callback just read.
	With `keepOld` (the callback errored) previously known sources are kept, so the
	Computed still reacts to them and can recover.
]=]
local function reconcile(node: any, keepOld: boolean)
	local oldSources, oldCount = node._sources, node._count
	local newSources, newVersions, newCount = node._newSources, node._newVersions, node._newCount
	local seen = node._seen

	if keepOld then
		for i = 1, oldCount do
			local source = oldSources[i]
			if not seen[source] then
				seen[source] = true
				newCount += 1
				newSources[newCount] = source
				newVersions[newCount] = source._version
			end
		end
	end

	local previousSet = node._srcSet
	for i = 1, oldCount do
		local source = oldSources[i]
		if not seen[source] then
			Dependency.unsubscribe(source, node)
		end
	end
	for i = 1, newCount do
		local source = newSources[i]
		if not previousSet[source] then
			Dependency.subscribe(source, node)
		end
	end

	-- Swap the scratch buffers with the live ones; nothing is allocated in steady state.
	table.clear(previousSet)
	node._srcSet = seen
	node._seen = previousSet
	table.clear(oldSources)
	node._sources, node._newSources = newSources, oldSources
	node._versions, node._newVersions = newVersions, node._versions
	node._count = newCount
	node._newCount = 0
end

--[=[
	Leaves the fast path: copies the sources read so far (which matched the previous run
	exactly) into the scratch buffers so the general path can continue from there.
]=]
local function materialize(node: any)
	local count = node._newCount
	local oldSources, oldVersions = node._sources, node._versions
	local newSources, newVersions, seen = node._newSources, node._newVersions, node._seen
	for i = 1, count do
		local source = oldSources[i]
		newSources[i] = source
		newVersions[i] = oldVersions[i]
		seen[source] = true
	end
	node._matching = false
end

local function recompute(node: any)
	node._computing = true
	node._newCount = 0
	-- Fast path: while the callback reads the same sources in the same order as last time
	-- there is nothing to diff, so no bookkeeping tables are touched.
	node._matching = true
	-- A callback that declares a second parameter gets its own scope for this run. Whatever
	-- it creates there is destroyed when the next successful run replaces it (or when the
	-- Computed is destroyed), so recomputing never leaks.
	local fresh = nil
	if node._wantsScope then
		fresh = node._owner:_inner(false)
	end
	-- Restore the depth we started from instead of undoing "+1": when a chain is so deep that the stack
	-- overflows, the error can come from the call to pcall itself, past the line that would undo the
	-- increment of the level that failed. Resetting to the saved value at every level repairs that.
	local startDepth = Dependency.depth
	Dependency.depth = startDepth + 1
	local ok, result = pcall(node._fn, node._use, fresh)
	Dependency.depth = startDepth
	node._computing = false

	if fresh ~= nil then
		if ok then
			local previous = node._inner
			node._inner = fresh
			if previous ~= nil then
				previous:destroy()
			end
		else
			-- Keep the previous value, and with it the things it owns.
			fresh:destroy()
		end
	end

	if ok then
		if node._matching and node._newCount == node._count then
			node._newCount = 0
		else
			if node._matching then
				materialize(node)
			end
			reconcile(node, false)
		end
		local old = node._value
		if not node._hasValue or (result ~= old and not (result ~= result and old ~= old)) then
			node._value = result
			node._version += 1
			node._hasValue = true
		end
	else
		Debug.warn(
			`A Computed ({Debug.describe(node._fn)}) errored and kept its previous value: {result}`
		)
		if node._matching then
			materialize(node)
		end
		reconcile(node, true)
		if not node._hasValue then
			-- First run failed: there is no previous value, so the value is nil.
			node._hasValue = true
			node._version += 1
		end
	end
	node._matching = false
	node._state = CLEAN
end

--[=[
	Brings `node` (a Computed) up to date.
]=]
function update(node: any)
	local state = node._state
	if state == CLEAN then
		return
	end
	if node._computing then
		Debug.warn(
			`Circular dependency: the Computed at {Debug.describe(node._fn)} depends on itself. `
				.. "Its previous value is used."
		)
		return
	end
	if state == CHECK then
		local sources, versions = node._sources, node._versions
		local changed = false
		for i = 1, node._count do
			local source = sources[i]
			if source._state ~= CLEAN then
				update(source)
			end
			if source._version ~= versions[i] then
				changed = true
				break
			end
		end
		if not changed then
			node._state = CLEAN
			return
		end
	end
	recompute(node)
end
Dependency.update = update

--[=[
	Creates the `use` function for a Computed. Created once per Computed.
]=]
function Dependency.newUse(node: any): (target: any) -> any
	return function(target: any): any
		if type(target) == "table" and target._isState then
			if target._dead then
				Debug.warnDead(target, target.kind, "use")
			end
			if target._state ~= CLEAN then
				update(target)
			end
			if node._matching then
				local index = node._newCount + 1
				if node._sources[index] == target then
					node._newCount = index
					node._versions[index] = target._version
					return target._value
				end
				materialize(node)
			end
			local seen = node._seen
			if not seen[target] then
				seen[target] = true
				local count = node._newCount + 1
				node._newCount = count
				node._newSources[count] = target
				node._newVersions[count] = target._version
			end
			return target._value
		end
		return target
	end
end

--[=[
	Reads a state object without tracking it. Plain values are returned as-is.
]=]
function Dependency.peek(target: any): any
	if type(target) == "table" and target._isState then
		if target._state ~= CLEAN then
			update(target)
		end
		return target._value
	end
	return target
end

return Dependency
