-- Runs the core benchmarks (benchmark 1: state -> property; benchmark 4: build and destroy a UI) in the
-- real engine. Rojo syncs this file as `ReplicatedStorage.Benchmarks.CoreRunner`; in a Play session send,
-- with the Roblox_Studio MCP tool `execute_luau` (datamodel_type "Client"):
--
--     return require(game.ReplicatedStorage.Benchmarks.CoreRunner)("updates")   -- or "churn"
--     return require(game.ReplicatedStorage.Benchmarks.CoreRunner)("updates", { runs = 7, filter = "A1 Text" })
--
-- A call has a time limit of about half a minute: pick scenarios with `filter` (a piece of "A1 Text (string)",
-- "A2 ...", "A3 Size", "A4 3 bound", "A5").
--
-- `require` caches the module for the Play session; after editing a Benchmarks file use `:Clone()`.
-- The benchmark runs only if Studio is not throttled: below 30 frames per second nothing is reported.
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

return function(
	which: string,
	options: { runs: number?, updates: number?, rounds: number?, filter: string? }?
): string
	local Fable = require(RS.Fable)
	local Debug = require(RS.Fable.Core.Debug)
	local harness = require(RS.Benchmarks.Harness)
	local bench = require(RS.Benchmarks.CoreBench)
	local settings = options or {}

	local fps = harness.frameRate(RunService.Heartbeat, 1.5, task.wait, os.clock)
	if fps < 30 then
		return string.format(
			"NOT MEASURED: Studio runs at %.0f frames per second (under 30), so it is throttled. "
				.. "Bring the Studio window to the front and run again.",
			fps
		)
	end

	local gui = Instance.new("ScreenGui")
	gui.Name = "FableBench"
	gui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	local env = {
		Fable = Fable,
		Debug = Debug,
		harness = harness,
		clock = os.clock,
		newInstance = Instance.new,
		parent = gui,
		UDim2 = UDim2,
		Color3 = Color3,
		TweenInfo = TweenInfo,
		wait = task.wait,
		runs = settings.runs or 15,
		updates = settings.updates or 10000,
		rounds = settings.rounds or 1000,
		filter = settings.filter,
	}
	-- selene: allow(undefined_variable)
	local studioVersion = version()
	local result: { string } = {
		string.format(
			"Studio %s | %.0f fps | %d runs, %d updates per run (median)",
			studioVersion,
			fps,
			env.runs,
			env.updates
		),
	}
	local ok, err = pcall(function()
		if which == "updates" then
			for _, line in bench.formatUpdates(env, bench.updates(env)) do
				table.insert(result, line)
			end
		elseif which == "churn" then
			local r = bench.churn(env)
			table.insert(
				result,
				string.format(
					"rounds %d, %.2f ms per build+destroy | edges %d -> %d, live %d -> %d, connections %d -> %d",
					r.rounds,
					r.perRound * 1000,
					r.before.edges,
					r.after.edges,
					r.before.live,
					r.after.live,
					r.before.connections,
					r.after.connections
				)
			)
			table.insert(result, string.format("retained memory: baseline %.0f KB", r.baselineKB))
			for _, c in r.checkpoints do
				table.insert(result, string.format("  after %4d rounds: %.0f KB", c.round, c.kb))
			end
			table.insert(
				result,
				string.format(
					"  final: %.0f KB (change %+.0f KB)",
					r.finalKB,
					r.finalKB - r.baselineKB
				)
			)
		else
			error("unknown benchmark " .. tostring(which))
		end
	end)
	gui:Destroy()
	if not ok then
		table.insert(result, "ERROR: " .. tostring(err))
	end
	return table.concat(result, "\n")
end
