--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Defaults = require(ReplicatedStorage.Fable.Instances.Defaults)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)
local helpers = require(ReplicatedStorage.Tests.helpers)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

-- The real defaults, restored after tests that replace entries.
local originalDefaults = table.clone(Defaults)

local warnings: { string } = {}

local function warned(needle: string): boolean
	for _, message in warnings do
		if string.find(message, needle, 1, true) then
			return true
		end
	end
	return false
end

beforeEach(function()
	warnings = {}
	Debug.setWarnHandler(function(message)
		table.insert(warnings, message)
	end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	for className in Defaults do
		Defaults[className] = nil
	end
	for className, values in originalDefaults do
		Defaults[className] = values
	end
	Fable.flush()
end)

describe("scope:Hydrate", function()
	it("applies properties and children to an existing Instance and returns it", function()
		local scope = Fable.scoped()
		local existing = Instance.new("Frame")
		local result = scope:Hydrate(existing)({
			Name = "Existing",
			[Fable.Children] = { Child = scope:New("TextLabel")({}) },
		})
		expect(result).toBe(existing)
		expect(existing.Name).toBe("Existing")
		expect(#existing:GetChildren()).toBe(1)
		expect(existing:GetChildren()[1].Name).toBe("Child")
		scope:destroy()
		existing:Destroy()
	end)

	it("never destroys the Instance when its scope is destroyed", function()
		local scope = Fable.scoped()
		local folder = Instance.new("Folder")
		local existing = Instance.new("Frame")
		existing.Parent = folder
		scope:Hydrate(existing)({ Name = "Kept" })
		scope:destroy()
		expect(existing.Parent).toBe(folder)
		expect(#folder:GetChildren()).toBe(1)
		existing:Destroy()
		folder:Destroy()
	end)

	it("stops reacting to state after its scope is destroyed", function()
		local scope = Fable.scoped()
		local text = Fable.scoped()
		local value = text:Value("a")
		local existing = Instance.new("TextLabel")
		scope:Hydrate(existing)({ Text = value })
		expect(existing.Text).toBe("a")
		value:set("b")
		Fable.flush()
		expect(existing.Text).toBe("b")

		scope:destroy()
		expect(Debug.stats.edges).toBe(0)
		value:set("c")
		Fable.flush()
		expect(existing.Text).toBe("b")
		text:destroy()
		existing:Destroy()
	end)

	it("applies no defaults", function()
		Defaults.Frame = { BorderSizePixel = 7 }
		local scope = Fable.scoped()
		local existing = Instance.new("Frame")
		scope:Hydrate(existing)({})
		expect((existing :: any).BorderSizePixel).never.toBe(7)
		scope:destroy()
		existing:Destroy()
	end)

	it("cleans up when the Instance is destroyed on its own", function()
		local scope = Fable.scoped()
		local value = scope:Value("a")
		local connectionsBefore = Debug.stats.connections
		local existing = Instance.new("TextLabel")
		scope:Hydrate(existing)({ Text = value })
		expect(Debug.stats.edges).toBe(1)
		helpers.destroy(existing)
		expect(Debug.stats.edges).toBe(0)
		expect(Debug.stats.connections).toBe(connectionsBefore)
		scope:destroy()
	end)

	it("rejects something that is not an Instance", function()
		local scope = Fable.scoped()
		local hydrate: any = scope.Hydrate
		expect(function()
			hydrate(scope, "Frame")
		end).toThrow("scope:Hydrate expects an Instance")
		scope:destroy()
	end)

	it("names the class and property when a property is unknown", function()
		local scope = Fable.scoped()
		local existing = Instance.new("Frame")
		expect(function()
			scope:Hydrate(existing)({ Colour = Color3.new(1, 0, 0) })
		end).toThrow("'Colour' is not a property of Frame")
		scope:destroy()
		existing:Destroy()
	end)

	it("hands back the Instance untouched when the scope is already destroyed", function()
		local scope = Fable.scoped()
		scope:destroy()
		local existing = Instance.new("Frame")
		local result = scope:Hydrate(existing)({ Name = "Changed" })
		expect(warned("Scope:Hydrate() was called after")).toBe(true)
		expect(result).toBe(existing)
		expect(existing.Name).never.toBe("Changed")
		existing:Destroy()
	end)

	it("leaves the Instance untouched when a saved hydrator is called after cleanup", function()
		local scope = Fable.scoped()
		local existing = Instance.new("Frame")
		local hydrate = scope:Hydrate(existing)
		local originalName = existing.Name
		scope:destroy()
		local result = hydrate({ Name = "Changed" })
		expect(warned("Scope:Hydrate() was called after")).toBe(true)
		expect(result).toBe(existing)
		expect(existing.Name).toBe(originalName)
		existing:Destroy()
	end)
end)
