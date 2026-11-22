--!strict
--[=[
	Guards against cyclic requires: reads each core module's source and checks that it
	only requires modules from the layers below it.

	Only runs where script sources are readable (Lune). In Studio a script cannot read
	another script's Source, so the test is skipped there.
]=]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)

local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

-- module name -> modules it may require
local allowed: { [string]: { string } } = {
	Types = {},
	Debug = {},
	Scheduler = { "Debug" },
	Dependency = { "Debug", "Scheduler" },
	Scope = { "Debug" },
	Value = { "Debug", "Dependency" },
	Computed = { "Debug", "Dependency" },
	Observer = { "Debug", "Dependency" },
	-- Instances
	Defaults = {},
	OnEvent = {},
	OnChange = {},
	Ref = {},
	Binding = { "Debug", "Dependency" },
	Children = { "Binding", "Debug", "Dependency" },
	Hydrate = { "Binding", "Children", "Debug", "Defaults", "Dependency" },
	New = { "Hydrate" },
	-- Animation
	Lerp = {},
	ReducedMotion = {},
	AnimationLoop = { "Debug", "Scheduler" },
	Tween = { "AnimationLoop", "Debug", "Dependency", "Lerp", "ReducedMotion" },
	Spring = { "AnimationLoop", "Debug", "Dependency", "Lerp", "ReducedMotion" },
}

local function readSource(module: Instance): string?
	local ok, source = pcall(function()
		return (module :: any).Source :: string
	end)
	if ok and type(source) == "string" then
		return source
	end
	return nil
end

local function requiredNames(source: string): { string }
	local names = {}
	for path in string.gmatch(source, "require%(([%w%._]+)%)") do
		local last = string.match(path, "([%w_]+)$")
		if last then
			table.insert(names, last)
		end
	end
	return names
end

describe("Module layering", function()
	it("core modules only require modules from lower layers", function()
		local root = ReplicatedStorage:FindFirstChild("Fable")
		expect(root).toBeDefined()
		local checked = 0
		for _, module in (root :: Instance):GetDescendants() do
			local rules = allowed[module.Name]
			if module:IsA("ModuleScript") and rules then
				local source = readSource(module)
				if source == nil then
					return -- Studio: sources are not readable, skip.
				end
				for _, name in requiredNames(source) do
					local ok = table.find(rules, name) ~= nil
					if not ok then
						error(`{module.Name} must not require {name}`)
					end
				end
				checked += 1
			end
		end
		expect(checked).toBe(21)
	end)

	it("init may require anything, and nothing requires init", function()
		local root = ReplicatedStorage:FindFirstChild("Fable")
		for _, module in (root :: Instance):GetDescendants() do
			if module:IsA("ModuleScript") then
				local source = readSource(module)
				if source == nil then
					return
				end
				for _, name in requiredNames(source) do
					expect(name).never.toBe("Fable")
				end
			end
		end
	end)
end)
