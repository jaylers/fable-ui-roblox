-- ForEach list benchmark in the real engine (Milestone 5): 500 items, add / remove / reorder / change,
-- Fable vs a hand-written loop, with the number of Instances created.
--
-- Send with the Roblox_Studio MCP tool `execute_luau` (datamodel_type "Edit", or "Client" in a Play
-- session). The measuring code is the module `ReplicatedStorage.Benchmarks.ListBench`, which Rojo
-- syncs from scripts/lib/list-bench.luau (the same file `lune run scripts/bench` uses).
local RS = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local run = require(RS.Benchmarks.ListBench)
local Fable = require(RS.Fable)

local RUNS = 7

-- The items are built under a ScreenGui, like a real UI (layout is not part of the timed operation:
-- the engine does it later, at render time).
local gui = Instance.new("ScreenGui")
gui.Name = "FableListBench"
if RunService:IsRunning() then
	gui.Parent = game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")
else
	gui.Parent = game:GetService("StarterGui")
end

local lines = run({
	Fable = Fable,
	newInstance = Instance.new,
	parent = gui,
	clock = os.clock,
	runs = RUNS,
	size = 500,
})
gui:Destroy()
table.insert(
	lines,
	1,
	`datamodel: {if RunService:IsRunning() then "Play (Client)" else "Edit"}, {RUNS} runs, median`
)
return table.concat(lines, "\n")
