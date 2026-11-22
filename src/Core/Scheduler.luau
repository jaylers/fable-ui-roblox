--!strict
--[=[
	Internal. Batches effects (Observers, later Instance bindings).

	Effects are queued (once each) when something they depend on changes and run
	FIFO in a single flush, scheduled with `task.defer`. `flush()` runs them now.

	An effect is a table with `_queued: boolean` and a `_run(self)` method.
]=]

local Debug = require(script.Parent.Debug)

-- A flush that keeps producing new work after this many rounds is assumed to loop forever.
local MAX_ROUNDS = 100

local queue: { any } = {}
local head = 1
local tail = 0
local flushScheduled = false
local flushing = false
-- While held, enqueue does not schedule a deferred flush: whoever holds it (the animation loop)
-- flushes itself, so no thread is created per frame.
local held = false

local Scheduler = {}

local function flush()
	if flushing then
		return
	end
	flushing = true

	local rounds = 0
	while head <= tail do
		rounds += 1
		if rounds > MAX_ROUNDS then
			Debug.warn(
				`Update loop did not settle after {MAX_ROUNDS} rounds, so it was stopped. `
					.. "An Observer callback probably sets a state that triggers itself again."
			)
			for i = head, tail do
				queue[i]._queued = false
				queue[i] = nil
			end
			break
		end

		local roundEnd = tail
		while head <= roundEnd do
			local effect = queue[head]
			queue[head] = nil
			head += 1
			effect._queued = false
			local ok, err = pcall(effect._run, effect)
			if not ok then
				Debug.warn(`An update failed: {err}`)
			end
		end
	end

	head = 1
	tail = 0
	flushing = false
end

-- A named scope for the MicroProfiler around the flush that runs on its own (not the one inside the animation
-- loop, which is part of "Fable.AnimationLoop"). Roblox only.
local function noop() end
local profileBegin: (label: string) -> () = (debug :: any).profilebegin or noop
local profileEnd: () -> () = (debug :: any).profileend or noop

local function deferredFlush()
	flushScheduled = false
	profileBegin("Fable.Flush")
	flush()
	profileEnd()
end

--[=[
	Queues an effect. The caller must set `effect._queued = true` first and must not
	enqueue an effect that is already queued.
]=]
function Scheduler.enqueue(effect: any)
	tail += 1
	queue[tail] = effect
	if not flushScheduled and not flushing and not held then
		flushScheduled = true
		Debug.stats.defers += 1
		task.defer(deferredFlush)
	end
end

--[=[
	Internal. While held, `enqueue` does not schedule a deferred flush; the holder must call
	`flush()` itself. Releasing the hold schedules a flush if work is still waiting.
]=]
function Scheduler.hold(on: boolean)
	held = on
	if not on and tail >= head and not flushScheduled and not flushing then
		flushScheduled = true
		Debug.stats.defers += 1
		task.defer(deferredFlush)
	end
end

--[=[
	Runs all queued effects now. Called from inside an effect it does nothing.
]=]
Scheduler.flush = flush

--[=[
	Number of effects currently waiting to run.
]=]
function Scheduler.pending(): number
	return tail - head + 1
end

return Scheduler
