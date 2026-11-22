-- Runs the Jest-Lua suite inside Studio and returns a compact summary ending in
-- "RESULT: PASSED" or "RESULT: FAILED".
--
-- Meant to be sent to Studio with the Roblox_Studio MCP tool `execute_luau` (datamodel_type "Edit",
-- or "Client" during a Play session). The code reaches the place through Rojo (`rojo serve
-- dev.project.json` plus the Rojo plugin); see docs/testing.md.
local RS = game:GetService("ReplicatedStorage")
local Jest = require(RS.DevPackages.Jest)
local root = RS.Tests

local ok, status, result = pcall(function()
	return Jest.runCLI(root, { verbose = false, ci = true }, { root }):awaitStatus()
end)
if not ok then
	return "CRASH: " .. tostring(status)
end
if status ~= "Resolved" then
	return "NOT RESOLVED: " .. tostring(status) .. " " .. tostring(result)
end

local r = result.results
local lines = {
	string.format(
		"suites passed=%d failed=%d total=%d | tests passed=%d failed=%d total=%d | runtimeErrorSuites=%d",
		r.numPassedTestSuites,
		r.numFailedTestSuites,
		r.numTotalTestSuites,
		r.numPassedTests,
		r.numFailedTests,
		r.numTotalTests,
		r.numRuntimeErrorTestSuites
	),
}
for _, suite in r.testResults do
	if suite.testExecError then
		table.insert(
			lines,
			"SUITE ERROR "
				.. tostring(suite.testFilePath)
				.. ": "
				.. tostring(suite.testExecError):sub(1, 300)
		)
	end
	for _, test in suite.testResults do
		if test.status == "failed" then
			local message = tostring(test.failureMessages and test.failureMessages[1] or "")
			message = message:gsub("\27%[[%d;]*m", ""):gsub("\n", " ")
			table.insert(lines, "FAIL " .. tostring(test.fullName) .. " :: " .. message:sub(1, 260))
		end
	end
end
if r.numFailedTests > 0 or r.numRuntimeErrorTestSuites > 0 or r.numFailedTestSuites > 0 then
	table.insert(lines, "RESULT: FAILED")
else
	table.insert(lines, "RESULT: PASSED")
end
return table.concat(lines, "\n")
