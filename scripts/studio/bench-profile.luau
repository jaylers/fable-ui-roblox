-- Proves in the MicroProfiler that every animation is driven by ONE loop, and what it costs per frame.
-- Rojo syncs this file as `ReplicatedStorage.Benchmarks.ProfileRunner`; in a Play session send, with
-- `execute_luau` (datamodel_type "Client"):
--
--     return require(game.ReplicatedStorage.Benchmarks.ProfileRunner)(200)   -- number of animations
--
-- It starts N Tweens and Springs, captures about one and a half seconds (at most 64 frames) of MicroProfiler data with LibMP (the module
-- of the Studio skill `rbx-perf-profiling`, `require("@rbx/LibMP")`, available to `execute_luau`), reads the
-- named scopes that Fable puts around its loop ("Fable.AnimationLoop") and counts them per frame. A
-- hand-written version (N separate RenderStepped connections, a scope each) is measured the same way.
-- Studio must be rendering: with no frames (a locked screen, a window on another Space) nothing is reported.
-- To look yourself: View > MicroProfiler (Ctrl+Alt+F6), pause with Ctrl+P, search "Fable".
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local function analyse(session, name: string)
	local tickToMs = session:FetchGlobalDesc().TickToMsCpu
	local idMin, idMax = session:GetFrameIdMin(), session:GetFrameIdMax()
	local wanted: { [number]: boolean } = {}
	-- (a named scope is stored with a prefix, so the name is matched with wildcards)
	local ids = session:FindTimerIds("*" .. name .. "*", false)
	for _, id in ids do
		wanted[id] = true
	end
	local iter = session:CreateLogIterator()
	-- Only the entries of this scope (a full log of a frame has thousands, and Studio is frozen meanwhile).
	iter:Configure({ SkipEvents = true, TimerIds = ids, StartFrameId = 0, EndFrameId = 0 })
	local state = iter:GetState()
	iter:RewindTo(idMin, idMax)
	local perFrame: { [number]: number } = {}
	local totalMs, scopes = 0, 0
	while iter:Step() do
		if
			state:IsExit()
			and not state:ThreadStackIsUnderflowed()
			and not state:ThreadStackWasOverflowed()
		then
			if wanted[state:TimerId()] then
				local element = iter:GetCurrentThreadStackElement(state:ThreadStackDepth())
				if element then
					local frame = state:FrameId()
					perFrame[frame] = (perFrame[frame] or 0) + 1
					totalMs += (state:Timestamp() - element:EnterTimestamp()) * tickToMs
					scopes += 1
				end
			end
		end
	end
	local frames, lowest, highest = 0, math.huge, 0
	for _, count in perFrame do
		frames += 1
		lowest = math.min(lowest, count)
		highest = math.max(highest, count)
	end
	return {
		frames = frames,
		frameRange = idMax - idMin + 1,
		scopes = scopes,
		lowest = if frames > 0 then lowest else 0,
		highest = highest,
		msPerFrame = if frames > 0 then totalMs / frames else 0,
	}
end

return function(count: number?): string
	local n = count or 200
	local harness = require(RS.Benchmarks.Harness)
	local fps = harness.frameRate(RunService.RenderStepped, 1.5, task.wait, os.clock)
	if fps < 5 then
		return string.format(
			"NOT MEASURED: RenderStepped fires %.0f times a second. Studio is not rendering "
				.. "(a locked screen, or a window on another Space while the display sleeps).",
			fps
		)
	end
	-- The count of scopes per frame is valid at any frame rate. The time per frame is the CPU time of the loop;
	-- a window that is not in front is drawn at a lower rate (about 15 per second), so say so.
	local note = if fps < 30
		then string.format(
			"note: Studio is drawing at %.0f frames per second (window not in front); the counts per frame are valid, "
				.. "run again with the Studio window in front for the final timing.",
			fps
		)
		else nil
	local LibMP = require("@rbx/LibMP")
	local Fable = require(RS.Fable)
	LibMP.Control:SetFrameLimit(64)
	LibMP.Control:EnableProfiler(true)

	local function capture(): any
		LibMP.Control:EnableCapture(true)
		task.wait(1.5)
		local buffer = LibMP.Control:CaptureToBufferSync()
		LibMP.Control:EnableCapture(false)
		return LibMP.Session.OpenFromBuffer(buffer)
	end

	-- Fable: n animations, slow enough to run for the whole capture.
	local scope = Fable.scoped()
	local goal = scope:Value(0)
	for i = 1, n do
		if i % 2 == 0 then
			scope:Tween(goal, TweenInfo.new(8, Enum.EasingStyle.Linear))
		else
			scope:Spring(goal, 0.5, 1)
		end
	end
	goal:set(1000)
	local fable = analyse(capture(), "Fable.AnimationLoop")
	scope:destroy()

	-- Hand-written: n connections.
	local connections = {}
	local frame = Instance.new("Frame")
	frame.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	for i = 1, n do
		local value = 0
		connections[i] = RunService.RenderStepped:Connect(function(dt)
			debug.profilebegin("Hand.Animation")
			value += dt * 100
			frame.Rotation = value % 360
			debug.profileend()
		end)
	end
	local hand = analyse(capture(), "Hand.Animation")
	for _, connection in connections do
		connection:Disconnect()
	end
	frame:Destroy()
	LibMP.Control:EnableProfiler(false)

	local function describe(label: string, r: any): string
		return string.format(
			"%-34s %3d frames with it (of %d captured); scopes per frame: %d to %d; %.3f ms per frame",
			label,
			r.frames,
			r.frameRange,
			r.lowest,
			r.highest,
			r.msPerFrame
		)
	end
	return table.concat({
		string.format("%d animations (half Tween, half Spring), RenderStepped %.0f/s", n, fps),
		describe("Fable.AnimationLoop (one loop)", fable),
		describe("Hand.Animation (N connections)", hand),
		note or "",
	}, "\n")
end
