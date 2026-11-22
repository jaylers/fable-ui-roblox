-- Rebuilds ReplicatedStorage.{Fable, Tests, DevPackages} in the open place from the JSON bundle
-- served by run-tests.sh. Test place only: it replaces those three children of ReplicatedStorage.
-- Patched by run-tests.sh:
local PORT = 8765
local REFRESH_DEV_PACKAGES = false

local HttpService = game:GetService("HttpService")
local RS = game:GetService("ReplicatedStorage")

local wasEnabled = HttpService.HttpEnabled
HttpService.HttpEnabled = true

local function build(node, parent)
	local instance = Instance.new(node.k)
	instance.Name = node.n
	if node.s then
		instance.Source = node.s
	end
	if node.c then
		for _, child in node.c do
			build(child, instance)
		end
	end
	instance.Parent = parent
	return instance
end

local names = { "Fable", "Tests" }
if not RS:FindFirstChild("DevPackages") or REFRESH_DEV_PACKAGES then
	table.insert(names, "DevPackages")
end

local ok, result = pcall(function()
	local log = {}
	for _, name in names do
		local old = RS:FindFirstChild(name)
		if old then
			old:Destroy()
		end
		local raw = HttpService:GetAsync(`http://127.0.0.1:{PORT}/{name}.json`)
		build(HttpService:JSONDecode(raw), RS)
		table.insert(log, `{name} ({#raw} bytes)`)
	end
	return "installed " .. table.concat(log, ", ")
end)

HttpService.HttpEnabled = wasEnabled
if not ok then
	error(result, 0)
end
return result
