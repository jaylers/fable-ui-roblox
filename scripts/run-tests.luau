--!nocheck
--[=[
	Runs the Jest-Lua test suite under Lune (no Roblox Studio needed).

	Usage:  lune run scripts/run-tests [-- <testPathPattern>]

	See scripts/lib/loader.luau for how the Roblox-like runtime is provided.
	Only the reactive core (no Instances / RunService / camera) is expected to
	pass here. Engine-dependent suites will live under tests/engine (from
	Milestone 3) and run in Studio.
]=]

local process = require("@lune/process")

local Loader = require("./lib/loader")

local runtime = Loader.create()
local ReplicatedStorage = runtime.game:GetService("ReplicatedStorage")

local loaded, Jest = pcall(runtime.loadModule, ReplicatedStorage.DevPackages.Jest)
if not loaded then
	print("[Fable] Failed to load Jest-Lua:", Jest)
	process.exit(1)
end

local root = ReplicatedStorage.Tests
-- tests/engine needs the real Roblox engine (layout, input) and runs in Studio only.
local options = { verbose = true, ci = true, testPathIgnorePatterns = { "engine" } }
if process.args[1] then
	options.testPathPattern = process.args[1]
end

local ok, status, result = pcall(function()
	return Jest.runCLI(root, options, { root }):awaitStatus()
end)

runtime.stop()

if not ok then
	print("[Fable] Jest crashed:", status)
	process.exit(1)
end
if status ~= "Resolved" then
	print("[Fable] Test run did not resolve:", status, result)
	process.exit(1)
end

local summary = result.results
if summary.numFailedTests > 0 or summary.numRuntimeErrorTestSuites > 0 then
	process.exit(1)
end
