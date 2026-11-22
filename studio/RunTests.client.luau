--!strict
--[=[
	Studio test runner (client side).

	Instances, Animation and Responsive tests need a client (RenderStepped,
	CurrentCamera, PlayerGui). Run with Play (not Run) so this script executes.
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Jest = require(ReplicatedStorage.DevPackages.Jest)

local root = ReplicatedStorage.Tests

local status, result = Jest.runCLI(root, {
	verbose = true,
	ci = false,
}, { root }):awaitStatus()

if status == "Rejected" then
	warn("[Fable] Client test run failed to start:", result)
end
