--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)
local helpers = require(ReplicatedStorage.Tests.helpers)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

beforeEach(function()
	Debug.setWarnHandler(function() end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Fable.flush()
end)

describe("Fable.OnChange", function()
	it("calls the handler with the new value when the property changes", function()
		local scope = Fable.scoped()
		local frame = Instance.new("Frame")
		local seen: { number } = {}
		scope:Hydrate(frame)({
			[Fable.OnChange("BackgroundTransparency")] = function(value: number)
				table.insert(seen, value)
			end,
		})
		helpers.setAndNotify(frame, "BackgroundTransparency", 0.5)
		task.wait()
		expect(seen).toEqual({ 0.5 })
		scope:destroy()
		frame:Destroy()
	end)

	it("disconnects when the scope is destroyed", function()
		local scope = Fable.scoped()
		local frame = Instance.new("Frame")
		local connectionsBefore = Debug.stats.connections
		local calls = 0
		scope:Hydrate(frame)({
			[Fable.OnChange("Name")] = function()
				calls += 1
			end,
		})
		expect(Debug.stats.connections).toBe(connectionsBefore + 2)
		scope:destroy()
		expect(Debug.stats.connections).toBe(connectionsBefore)
		helpers.setAndNotify(frame, "Name", "Renamed")
		task.wait()
		expect(calls).toBe(0)
		frame:Destroy()
	end)

	it("rejects an unknown property, naming the class", function()
		local scope = Fable.scoped()
		expect(function()
			scope:New("Frame")({ [Fable.OnChange("NotAProperty")] = function() end })
		end).toThrow("'NotAProperty' is not a property of Frame")
		scope:destroy()
	end)

	it("rejects a handler that is not a function", function()
		local scope = Fable.scoped()
		expect(function()
			scope:New("Frame")({ [Fable.OnChange("Name")] = "nope" })
		end).toThrow('The value for Fable.OnChange "Name" must be a function')
		scope:destroy()
	end)

	it("rejects a non-string property name", function()
		local onChange: any = Fable.OnChange
		expect(function()
			onChange(nil)
		end).toThrow("Fable.OnChange expects a property name")
	end)
end)
