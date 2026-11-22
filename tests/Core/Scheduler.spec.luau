--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Fable = require(ReplicatedStorage.Fable)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Scheduler = require(ReplicatedStorage.Fable.Core.Scheduler)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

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
	-- Let any deferred flush left over from a previous test run first.
	task.wait()
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Fable.flush()
end)

describe("Scheduler", function()
	it("schedules a single deferred flush no matter how many sets happen", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local calls = 0
		scope:Observer(source):onChange(function()
			calls += 1
		end)
		local defersBefore = Debug.stats.defers
		for i = 1, 1000 do
			source:set(i)
		end
		expect(Debug.stats.defers - defersBefore).toBe(1)
		task.wait()
		expect(calls).toBe(1)
		scope:destroy()
	end)

	it("runs effects first-in first-out", function()
		local scope = Fable.scoped()
		local a = scope:Value(0)
		local b = scope:Value(0)
		local order: { string } = {}
		scope:Observer(a):onChange(function()
			table.insert(order, "a")
		end)
		scope:Observer(b):onChange(function()
			table.insert(order, "b")
		end)
		b:set(1)
		a:set(1)
		Fable.flush()
		expect(order).toEqual({ "b", "a" })
		scope:destroy()
	end)

	it("does nothing when flushed with nothing pending", function()
		Fable.flush()
		Fable.flush()
		expect(Scheduler.pending()).toBe(0)
		expect(#warnings).toBe(0)
	end)

	it("ignores a flush requested from inside a callback", function()
		local scope = Fable.scoped()
		local a = scope:Value(0)
		local b = scope:Value(0)
		local order: { string } = {}
		scope:Observer(a):onChange(function()
			table.insert(order, "a-start")
			Fable.flush()
			table.insert(order, "a-end")
		end)
		scope:Observer(b):onChange(function()
			table.insert(order, "b")
		end)
		a:set(1)
		b:set(1)
		Fable.flush()
		expect(order).toEqual({ "a-start", "a-end", "b" })
		scope:destroy()
	end)

	it("stops an update loop that never settles after 100 rounds, and warns", function()
		local scope = Fable.scoped()
		local counter = scope:Value(0)
		local calls = 0
		scope:Observer(counter):onChange(function(newValue)
			calls += 1
			counter:set(newValue + 1)
		end)
		counter:set(1)
		Fable.flush()
		expect(calls).toBe(100)
		expect(warned("did not settle after 100 rounds")).toBe(true)
		expect(Scheduler.pending()).toBe(0)

		-- The scheduler recovers: a fresh change is delivered again.
		calls = 0
		warnings = {}
		counter:set(-1000)
		Fable.flush()
		expect(calls > 0).toBe(true)
		scope:destroy()
	end)

	it("lets a manual flush and the deferred flush coexist", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local calls = 0
		scope:Observer(source):onChange(function()
			calls += 1
		end)
		source:set(1)
		Fable.flush()
		expect(calls).toBe(1)
		source:set(2)
		task.wait()
		expect(calls).toBe(2)
		scope:destroy()
	end)
end)
