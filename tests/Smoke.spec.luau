--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Fable = require(ReplicatedStorage.Fable)

local describe = JestGlobals.describe
local it = JestGlobals.it
local expect = JestGlobals.expect

describe("Fable smoke test", function()
	it("can be required", function()
		expect(Fable).toBeDefined()
	end)

	it("exposes a version string", function()
		expect(typeof(Fable.version)).toBe("string")
	end)
end)
