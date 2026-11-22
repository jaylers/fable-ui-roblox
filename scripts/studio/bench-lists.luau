-- ForEach list benchmark (benchmark 2 of spec section 6) in the real engine: add / remove / reorder /
-- change, Fable against a hand-written loop doing the same, with the number of Instances created.
--
-- Rojo syncs this file as `ReplicatedStorage.Benchmarks.ListRunner` (the measuring code is
-- `Benchmarks.ListBench`, the same file `lune run scripts/bench` uses). In a Play session send, with the
-- Roblox_Studio MCP tool `execute_luau` (datamodel_type "Client"):
--
--     return require(game.ReplicatedStorage.Benchmarks.ListRunner)(500, 15)   -- items, runs
--
-- A call has a time limit of about half a minute: run the cases one by one with the fourth argument, a
-- piece of a case name ("add 500", "add 1 ", "remove 1 ", "remove 250", "reverse", "swap", "change").
--
-- Third argument (optional): another copy of the Fable module to measure (for example
-- `ReplicatedStorage.Fable:Clone()` after an edit, since `require` caches modules for the session).
-- Below 30 frames per second (a throttled Studio) nothing is reported.
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

return function(size: number?, runs: number?, fableModule: Instance?, filter: string?): string
	local harness = require(RS.Benchmarks.Harness)
	local fps = harness.frameRate(RunService.Heartbeat, 1.5, task.wait, os.clock)
	if fps < 30 then
		return string.format("NOT MEASURED: Studio runs at %.0f frames per second (under 30).", fps)
	end
	local run = require(RS.Benchmarks.ListBench)
	local Fable = require(fableModule or RS.Fable)
	local gui = Instance.new("ScreenGui")
	gui.Name = "FableListBench"
	gui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
	local ok, result = pcall(run, {
		Fable = Fable,
		newInstance = Instance.new,
		parent = gui,
		clock = os.clock,
		runs = runs or 15,
		size = size or 500,
		filter = filter,
	})
	gui:Destroy()
	if not ok then
		return "ERROR: " .. tostring(result)
	end
	table.insert(
		result,
		1,
		string.format(
			"Play (Client), %.0f fps, %d items, %d runs, median",
			fps,
			size or 500,
			runs or 15
		)
	)
	return table.concat(result, "\n")
end
