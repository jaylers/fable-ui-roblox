-- The soak test (a 500-slot inventory updated every frame, with a churn of list changes and panel
-- rebuilds) in a Play session. Rojo syncs this file as `ReplicatedStorage.Benchmarks.SoakRunner`.
--
--     require(game.ReplicatedStorage.Benchmarks.SoakRunner)("start", 600)   -- seconds; returns at once
--     return require(game.ReplicatedStorage.Benchmarks.SoakRunner)("status")   -- the report so far
--     require(game.ReplicatedStorage.Benchmarks.SoakRunner)("stop")
--
-- The memory is `collectgarbage("count")` (a script cannot force a collection in Roblox), so the retained
-- memory is the lowest value in each 60 second window.
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local state: any = nil
local gui: ScreenGui? = nil

return function(command: string, seconds: number?): string
	local soak = require(RS.Benchmarks.SoakBench)
	if command == "start" then
		if state ~= nil and not state.finished then
			return "already running"
		end
		if gui ~= nil then
			gui:Destroy()
		end
		gui = Instance.new("ScreenGui")
		gui.Name = "FableSoak"
		gui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
		state = soak.start({
			Fable = require(RS.Fable),
			Debug = require(RS.Fable.Core.Debug),
			clock = os.clock,
			wait = task.wait,
			harness = require(RS.Benchmarks.Harness),
			parent = gui,
			RunService = RunService,
			UDim2 = UDim2,
			TweenInfo = TweenInfo,
			Random = Random,
		}, seconds or 600)
		return string.format("started: %d seconds", seconds or 600)
	elseif command == "status" then
		if state == nil then
			return "not started"
		end
		return table.concat(soak.report(state), "\n")
	elseif command == "stop" then
		if state ~= nil then
			soak.stop(state)
		end
		return "stopping"
	end
	return "unknown command " .. command
end
