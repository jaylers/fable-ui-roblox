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

describe("Fable.Ref", function()
	it("stores the Instance in the Value", function()
		local scope = Fable.scoped()
		local ref = scope:Value(nil :: Instance?)
		local frame = scope:New("Frame")({ [Fable.Ref] = ref })
		expect(ref:get()).toBe(frame)
		scope:destroy()
	end)

	it("sets the Value back to nil when the scope is destroyed", function()
		local owner = Fable.scoped()
		local refScope = Fable.scoped()
		local ref = refScope:Value(nil :: Instance?)
		owner:New("Frame")({ [Fable.Ref] = ref })
		expect(ref:get()).never.toBe(nil)
		owner:destroy()
		expect(ref:get()).toBe(nil)
		refScope:destroy()
	end)

	it("sets the Value back to nil when the Instance is destroyed on its own", function()
		local scope = Fable.scoped()
		local ref = scope:Value(nil :: Instance?)
		local frame = scope:New("Frame")({ [Fable.Ref] = ref })
		helpers.destroy(frame)
		expect(ref:get()).toBe(nil)
		scope:destroy()
	end)

	it("leaves the Value alone if it holds something else by then", function()
		local scope = Fable.scoped()
		local other = Instance.new("Folder")
		local ref = scope:Value(nil :: Instance?)
		local frame = scope:New("Frame")({ [Fable.Ref] = ref })
		ref:set(other)
		helpers.destroy(frame)
		expect(ref:get()).toBe(other)
		scope:destroy()
		other:Destroy()
	end)

	it("works with Hydrate", function()
		local scope = Fable.scoped()
		local ref = scope:Value(nil :: Instance?)
		local existing = Instance.new("Frame")
		scope:Hydrate(existing)({ [Fable.Ref] = ref })
		expect(ref:get()).toBe(existing)
		scope:destroy()
		existing:Destroy()
	end)

	it("requires a Value", function()
		local scope = Fable.scoped()
		local computed = scope:Computed(function()
			return 1
		end)
		expect(function()
			scope:New("Frame")({ [Fable.Ref] = computed })
		end).toThrow("Fable.Ref expects a Value")
		expect(function()
			scope:New("Frame")({ [Fable.Ref] = "nope" })
		end).toThrow("Fable.Ref expects a Value")
		scope:destroy()
	end)
end)
