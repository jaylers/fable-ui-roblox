--!strict
--[=[
	Internal. The one loop that drives every Tween and Spring.

	It connects to `RenderStepped` (or `Heartbeat` when not running on a client) when the first
	animation starts and disconnects when none is left, so an idle UI costs nothing.

	One frame:
	  1. hold the Scheduler, so nothing schedules a deferred flush;
	  2. step every animation (each one sets its output state and marks what depends on it);
	  3. drop the animations that finished;
	  4. flush the Scheduler once, here, so property writes and Observer callbacks happen in this
	     same frame before it is rendered, not on a later resumption;
	  5. release the hold, and disconnect if nothing is left.

	An animation is a table with `_step(self, dt) -> boolean` (true = keep running) and the fields
	`_looping` and `_loopIndex`, which only this module touches.
]=]

local Debug = require(script.Parent.Parent.Core.Debug)
local Scheduler = require(script.Parent.Parent.Core.Scheduler)

local AnimationLoop = {}

-- Named scopes for the MicroProfiler (View > MicroProfiler): one "Fable.AnimationLoop" per frame shows
-- that every animation is driven by this one loop. Roblox only; Lune has no debug.profilebegin.
local function noop() end
local profileBegin: (label: string) -> () = (debug :: any).profilebegin or noop
local profileEnd: () -> () = (debug :: any).profileend or noop

local active: { any } = {}
local activeCount = 0
local connection: any = nil
local stepping = false

local function removeAt(index: number)
	local animation = active[index]
	local last = active[activeCount]
	if index ~= activeCount then
		active[index] = last
		last._loopIndex = index
	end
	active[activeCount] = nil
	activeCount -= 1
	animation._looping = false
end

local current: any = nil

local function stepAll(dt: number)
	for index = activeCount, 1, -1 do
		local animation = active[index]
		current = animation
		if not animation._step(animation, dt) then
			removeAt(index)
		end
	end
	current = nil
end

local function disconnect()
	if connection ~= nil then
		connection:Disconnect()
		connection = nil
		Debug.stats.connections -= 1
	end
end

--[=[
	Advances every running animation by `dt` seconds. Called once per frame by the engine; tests
	call it directly to drive time.
]=]
function AnimationLoop.step(dt: number)
	if stepping then
		return
	end
	stepping = true
	profileBegin("Fable.AnimationLoop")
	Scheduler.hold(true)

	local ok, err = (pcall :: any)(stepAll, dt)
	if not ok then
		Debug.warn(`An animation failed and was stopped: {err}`)
		if current ~= nil and current._looping then
			removeAt(current._loopIndex)
		end
		current = nil
	end

	Scheduler.flush()
	Scheduler.hold(false)
	stepping = false
	profileEnd()

	if activeCount == 0 then
		disconnect()
	end
end

local function connect()
	if connection ~= nil then
		return
	end
	local runService = game:GetService("RunService")
	local signal = if runService:IsClient() then runService.RenderStepped else runService.Heartbeat
	connection = signal:Connect(AnimationLoop.step)
	Debug.stats.connections += 1
end

--[=[
	Starts stepping `animation` every frame (no effect if it already is).
]=]
function AnimationLoop.add(animation: any)
	if animation._looping then
		return
	end
	activeCount += 1
	active[activeCount] = animation
	animation._loopIndex = activeCount
	animation._looping = true
	connect()
end

--[=[
	Stops stepping `animation` (no effect if it is not running).
]=]
function AnimationLoop.remove(animation: any)
	if not animation._looping then
		return
	end
	removeAt(animation._loopIndex)
	if activeCount == 0 and not stepping then
		disconnect()
	end
end

--[=[
	Number of animations currently running.
]=]
function AnimationLoop.activeCount(): number
	return activeCount
end

--[=[
	Whether the loop is currently connected to the engine's frame signal.
]=]
function AnimationLoop.isConnected(): boolean
	return connection ~= nil
end

return AnimationLoop
