-- The micro-benchmarks behind the Milestone 7 decisions, in the real engine. Rojo syncs this file as
-- `ReplicatedStorage.Benchmarks.DecisionsRunner`; in a Play session send, with `execute_luau`
-- (datamodel_type "Client"), one of "pcall", "granularity", "getvalue", "chain":
--
--     return require(game.ReplicatedStorage.Benchmarks.DecisionsRunner)("pcall")
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

return function(which: string, runs: number?): string
	local harness = require(RS.Benchmarks.Harness)
	local fps = harness.frameRate(RunService.Heartbeat, 1.5, task.wait, os.clock)
	if fps < 30 then
		return string.format("NOT MEASURED: Studio runs at %.0f frames per second (under 30).", fps)
	end
	local bench = require(RS.Benchmarks.DecisionsBench)
	local gui = Instance.new("ScreenGui")
	gui.Name = "FableBench"
	gui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	local env = {
		Fable = require(RS.Fable),
		Debug = require(RS.Fable.Core.Debug),
		Dependency = require(RS.Fable.Core.Dependency),
		harness = harness,
		clock = os.clock,
		newInstance = Instance.new,
		parent = gui,
		TweenService = game:GetService("TweenService"),
		Enum = Enum,
		runs = runs or 11,
	}
	local functions: { [string]: (any) -> { string } } = {
		pcall = bench.pcallCost,
		granularity = bench.effectGranularity,
		getvalue = bench.getValueCost,
		chain = bench.chainDepth,
	}
	local run = functions[which]
	if run == nil then
		gui:Destroy()
		return "unknown benchmark " .. which
	end
	local ok, result = pcall(run, env)
	gui:Destroy()
	if not ok then
		return "ERROR: " .. tostring(result)
	end
	table.insert(
		result,
		1,
		string.format("Play (Client), %.0f fps, %d runs (median)", fps, env.runs)
	)
	return table.concat(result, "\n")
end
