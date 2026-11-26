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
	-- Depth of the active evaluation. Restored even if a callback fails or yields.
	depth = 0,
}

local evaluationThread: thread? = nil
local activeNode: any = nil
local idleThread: thread? = nil
local EVALUATION_COMPLETE = table.freeze({})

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

local function trackSource(node: any, target: any): any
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

local function finishEvaluation(node: any, ok: boolean, result: any)
	local fresh = node._evaluationScope
	node._evaluationScope = nil
	node._evaluationParent = nil
	node._computing = false

	if node._dead then
		if fresh ~= nil then
			fresh:destroy()
		end
		return
	end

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

local function warnFailure(callback: (...any) -> ...any, message: any)
	Debug.warn(
		`A Computed ({Debug.describe(callback)}) errored and kept its previous value: {message}`
	)
end

local function evaluate(node: any)
	node._computing = true
	node._newCount = 0
	-- While the callback reads the same sources in the same order, no diff is needed.
	node._matching = true
	local fresh = if node._wantsScope then node._owner:_inner(false) else nil
	local parent = activeNode
	node._evaluationScope = fresh
	node._evaluationParent = parent
	activeNode = node

	-- Restore the saved depth even if a deeper call ran out of stack before its pcall started.
	local startDepth = Dependency.depth
	Dependency.depth = startDepth + 1
	local callback = node._fn
	local ok, result = pcall(callback, node._use, fresh)
	Dependency.depth = startDepth
	activeNode = parent
	node._readingSource = nil
	finishEvaluation(node, ok, result)
	if not ok then
		warnFailure(callback, result)
	end
end

local function evaluateOnDemand(node: any)
	while true do
		evaluate(node)
		node = nil -- Release the previous Computed while this coroutine is idle.
		node = coroutine.yield(EVALUATION_COMPLETE)
	end
end

local function evaluateSynchronously(node: any)
	-- A reusable coroutine lets us reject a yield before it suspends the caller.
	-- Nested Computeds share its stack, so deep dependency chains retain their normal limit.
	local previousThread, previousNode, previousDepth =
		evaluationThread, activeNode, Dependency.depth
	local thread = idleThread or coroutine.create(evaluateOnDemand)
	idleThread = nil
	evaluationThread, activeNode, Dependency.depth = thread, nil, 0
	local ok, result = coroutine.resume(thread, node)
	local pending = activeNode
	evaluationThread, activeNode, Dependency.depth = previousThread, previousNode, previousDepth

	if not ok then
		error(result, 0)
	end
	if result == EVALUATION_COMPLETE then
		idleThread = thread
		return
	end

	-- Cancel a possible scheduled wake-up (for example task.wait), then discard the unfinished runs.
	if not pcall(task.cancel, thread) then
		coroutine.close(thread)
	end
	local callback = if pending ~= nil then pending._fn else nil
	while pending ~= nil do
		local parent = pending._evaluationParent
		if pending._computing then
			local source = pending._readingSource
			pending._readingSource = nil
			if source ~= nil and not pending._dead then
				-- The read was interrupted by a nested yield. Keep the link for the next update.
				trackSource(pending, source)
			end
			finishEvaluation(pending, false, nil)
		else
			-- A dependency check was interrupted before its callback ran. The cached value
			-- survives, and the next source change can mark this node again.
			pending._evaluationParent = nil
			pending._state = CLEAN
		end
		pending = parent
	end
	if callback ~= nil then
		warnFailure(callback, "Computed callbacks must run synchronously and cannot yield.")
	end
end

--[=[
	Brings `node` (a Computed) up to date.
]=]
function update(node: any, inEvaluation: boolean)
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
		local parent = if inEvaluation then activeNode else nil
		if parent ~= nil then
			node._evaluationParent = parent
			activeNode = node
		end
		local sources, versions = node._sources, node._versions
		local changed = false
		for i = 1, node._count do
			local source = sources[i]
			if source._state ~= CLEAN then
				update(source, inEvaluation)
			end
			if source._version ~= versions[i] then
				changed = true
				break
			end
		end
		if parent ~= nil then
			activeNode = parent
			node._evaluationParent = nil
		end
		if not changed then
			node._state = CLEAN
			return
		end
	end
	if inEvaluation then
		evaluate(node)
	else
		evaluateSynchronously(node)
	end
end

function Dependency.update(node: any)
	update(node, evaluationThread ~= nil and coroutine.running() == evaluationThread)
end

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
				node._readingSource = target
				update(target, node._computing)
				node._readingSource = nil
			end
			return trackSource(node, target)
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
			Dependency.update(target)
		end
		return target._value
	end
	return target
end

return Dependency
