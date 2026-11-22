--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Fable = require(ReplicatedStorage.Fable)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)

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
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Debug.setDebug(false)
	Fable.flush()
end)

describe("Value", function()
	it("reads the initial value and the value after set", function()
		local scope = Fable.scoped()
		local coins = scope:Value(100)
		expect(coins:get()).toBe(100)
		coins:set(200)
		expect(coins:get()).toBe(200)
		scope:destroy()
	end)

	it("does not notify when set to the same value", function()
		local scope = Fable.scoped()
		local coins = scope:Value(100)
		local calls = 0
		scope:Observer(coins):onChange(function()
			calls += 1
		end)
		coins:set(100)
		Fable.flush()
		expect(calls).toBe(0)
		scope:destroy()
	end)

	it("does not recompute dependents when set to the same value", function()
		local scope = Fable.scoped()
		local coins = scope:Value(1)
		local runs = 0
		local doubled = scope:Computed(function(use)
			runs += 1
			return use(coins) * 2
		end)
		doubled:get()
		coins:set(1)
		doubled:get()
		expect(runs).toBe(1)
		scope:destroy()
	end)

	it("treats NaN as equal to NaN so repeated sets do not loop", function()
		local scope = Fable.scoped()
		local number = scope:Value(0 / 0)
		local calls = 0
		scope:Observer(number):onChange(function()
			calls += 1
		end)
		number:set(0 / 0)
		number:set(0 / 0)
		Fable.flush()
		expect(calls).toBe(0)
		number:set(1)
		Fable.flush()
		expect(calls).toBe(1)
		scope:destroy()
	end)

	it("distinguishes nil from false", function()
		local scope = Fable.scoped()
		local flag = scope:Value(false :: boolean?)
		local calls = 0
		scope:Observer(flag):onChange(function()
			calls += 1
		end)
		flag:set(nil)
		Fable.flush()
		expect(calls).toBe(1)
		expect(flag:get()).toBe(nil)
		scope:destroy()
	end)

	it("does not notify when a table is mutated in place, but does for a new table", function()
		local scope = Fable.scoped()
		local list = { 1, 2, 3 }
		local state = scope:Value(list)
		local calls = 0
		scope:Observer(state):onChange(function()
			calls += 1
		end)
		table.insert(list, 4)
		state:set(list)
		Fable.flush()
		expect(calls).toBe(0)
		state:set(table.clone(list))
		Fable.flush()
		expect(calls).toBe(1)
		scope:destroy()
	end)

	it("peek reads plain values, Values and Computeds without tracking", function()
		local scope = Fable.scoped()
		local coins = scope:Value(5)
		local doubled = scope:Computed(function(use)
			return use(coins) * 2
		end)
		expect(Fable.peek(5)).toBe(5)
		expect(Fable.peek("text")).toBe("text")
		expect(Fable.peek(coins)).toBe(5)
		expect(Fable.peek(doubled)).toBe(10)
		coins:set(6)
		expect(Fable.peek(doubled)).toBe(12)
		scope:destroy()
	end)

	it("peek inside a Computed does not create a dependency", function()
		local scope = Fable.scoped()
		local tracked = scope:Value(1)
		local untracked = scope:Value(10)
		local runs = 0
		local sum = scope:Computed(function(use)
			runs += 1
			return use(tracked) + Fable.peek(untracked)
		end)
		expect(sum:get()).toBe(11)
		untracked:set(20)
		expect(sum:get()).toBe(11)
		expect(runs).toBe(1)
		tracked:set(2)
		expect(sum:get()).toBe(22)
		scope:destroy()
	end)

	it("errors when set is called inside a Computed callback", function()
		local scope = Fable.scoped()
		local other = scope:Value(0)
		local computed = scope:Computed(function(_use)
			other:set(1)
			return 5
		end)
		expect(computed:get()).toBe(nil)
		expect(other:get()).toBe(0)
		expect(warned("cannot be called inside a Computed")).toBe(true)
		scope:destroy()
	end)

	it("get() inside a Computed is untracked, and warns only in debug mode", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local runs = 0
		local computed = scope:Computed(function(_use)
			runs += 1
			return source:get()
		end)
		expect(computed:get()).toBe(1)
		expect(#warnings).toBe(0)
		source:set(2)
		expect(computed:get()).toBe(1)
		expect(runs).toBe(1)

		Debug.setDebug(true)
		local other = scope:Computed(function(_use)
			return source:get()
		end)
		other:get()
		expect(warned("not tracked as a dependency")).toBe(true)
		scope:destroy()
	end)

	it("returns the last value from a destroyed Value and ignores writes", function()
		local scope = Fable.scoped()
		local coins = scope:Value(3)
		coins:set(4)
		scope:destroy()
		expect(coins:get()).toBe(4)
		coins:set(99)
		expect(coins:get()).toBe(4)
		expect(warned("Value:get() was called after")).toBe(true)
	end)
end)
