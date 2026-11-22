--!strict
--[=[
	Studio test runner (server side).

	Build the dev place with `rojo build dev.project.json -o build/dev.rbxl`
	(or `rojo serve dev.project.json`), open it in Studio and press Play/Run.
	Results are printed to the Output window.
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Jest = require(ReplicatedStorage.DevPackages.Jest)

local root = ReplicatedStorage.Tests

local status, result = Jest.runCLI(root, {
	verbose = true,
	ci = false,
}, { root }):awaitStatus()

if status == "Rejected" then
	warn("[Fable] Test run failed to start:", result)
end
