-- Checks that Rojo has synced Fable into the open place before running the tests.
-- Send with the Roblox_Studio MCP tool `execute_luau` (datamodel_type "Edit" or "Client").
local RS = game:GetService("ReplicatedStorage")

local function count(instance: Instance?): number
	if instance == nil then
		return 0
	end
	local total = 0
	for _, descendant in instance:GetDescendants() do
		if descendant:IsA("LuaSourceContainer") then
			total += 1
		end
	end
	return total + (if instance:IsA("LuaSourceContainer") then 1 else 0)
end

local lines = {}
local missing = false
for _, name in { "Fable", "DevPackages", "Tests" } do
	local child = RS:FindFirstChild(name)
	if child == nil then
		missing = true
	end
	table.insert(lines, `{name}: {if child then `{count(child)} scripts` else "MISSING"}`)
end

local ok, Fable = pcall(function()
	return require(RS.Fable)
end)
table.insert(
	lines,
	`Fable version: {if ok
		then tostring((Fable :: any).version)
		else "cannot require: " .. tostring(Fable)}`
)

if missing or not ok then
	table.insert(
		lines,
		"SYNC: NOT READY (is `rojo serve dev.project.json` running and the Rojo plugin connected?)"
	)
else
	table.insert(lines, "SYNC: READY")
end
return table.concat(lines, "\n")
