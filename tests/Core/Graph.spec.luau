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

beforeEach(function()
	Debug.setWarnHandler(function() end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Fable.flush()
end)

describe("Dependency graph", function()
	it("never exposes half-updated state to an Observer on a diamond", function()
		local scope = Fable.scoped()
		local a = scope:Value(1)
		local b = scope:Computed(function(use)
			return use(a) + 1
		end)
		local c = scope:Computed(function(use)
			return use(a) * 2
		end)
		local joinRuns = 0
		local d = scope:Computed(function(use)
			joinRuns += 1
			local bValue = use(b)
			local cValue = use(c)
			-- For a consistent snapshot: b = a + 1, c = 2a, so c - b = a - 1 and b + c = 3a + 1.
			return { b = bValue, c = cValue, sum = bValue + cValue }
		end)

		local snapshots: { { b: number, c: number, sum: number } } = {}
		scope:Observer(d):onChange(function(newValue)
			table.insert(snapshots, newValue)
		end)

		for i = 2, 6 do
			a:set(i)
			Fable.flush()
		end

		expect(#snapshots).toBe(5)
		for index, snapshot in snapshots do
			local aValue = index + 1
			expect(snapshot.b).toBe(aValue + 1)
			expect(snapshot.c).toBe(aValue * 2)
			expect(snapshot.sum).toBe(3 * aValue + 1)
		end
		-- One run on creation of the Observer plus exactly one per set.
		expect(joinRuns).toBe(6)
		scope:destroy()
	end)

	it("handles stacked diamonds without recomputing anything twice", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local runs = 0
		local previous: Fable.StateObject<number> = source
		for _ = 1, 10 do
			local upstream = previous
			local left = scope:Computed(function(use)
				runs += 1
				return use(upstream) + 1
			end)
			local right = scope:Computed(function(use)
				runs += 1
				return use(upstream) + 2
			end)
			previous = scope:Computed(function(use)
				runs += 1
				return use(left) + use(right)
			end)
		end
		previous:get()
		local initialRuns = runs
		expect(initialRuns).toBe(30)
		source:set(2)
		previous:get()
		expect(runs - initialRuns).toBe(30)
		scope:destroy()
	end)

	it("only the changed branch recomputes", function()
		local scope = Fable.scoped()
		local left = scope:Value(1)
		local right = scope:Value(1)
		local leftRuns, rightRuns = 0, 0
		local leftComputed = scope:Computed(function(use)
			leftRuns += 1
			return use(left)
		end)
		local rightComputed = scope:Computed(function(use)
			rightRuns += 1
			return use(right)
		end)
		local total = scope:Computed(function(use)
			return use(leftComputed) + use(rightComputed)
		end)
		total:get()
		left:set(2)
		expect(total:get()).toBe(3)
		expect(leftRuns).toBe(2)
		expect(rightRuns).toBe(1)
		scope:destroy()
	end)

	it("returns to baseline after creating and destroying 1000 scopes", function()
		local edgesBefore = Debug.stats.edges
		local liveBefore = Debug.stats.live
		local fired = 0

		for i = 1, 1000 do
			local scope = Fable.scoped()
			local value = scope:Value(i)
			local doubled = scope:Computed(function(use)
				return use(value) * 2
			end)
			local text = scope:Computed(function(use)
				return `n={use(doubled)}`
			end)
			scope:Observer(text):onChange(function()
				fired += 1
			end)
			scope:Observer(value):onChange(function() end)
			value:set(i + 1)
			if i % 2 == 0 then
				Fable.flush()
			end
			scope:destroy()
		end
		Fable.flush()

		expect(Debug.stats.edges).toBe(edgesBefore)
		expect(Debug.stats.live).toBe(liveBefore)
		expect(Scheduler.pending()).toBe(0)
		expect(fired).toBe(500)
	end)

	it(
		"returns to baseline when only parts of a scope's graph are destroyed in odd order",
		function()
			local edgesBefore = Debug.stats.edges
			local outer = Fable.scoped()
			local inner = Fable.scoped()
			local value = outer:Value(1)
			-- `inner` depends on `outer`; destroying `outer` first must not break `inner`'s cleanup.
			local computed = inner:Computed(function(use)
				return use(value) + 1
			end)
			inner:Observer(computed):onChange(function() end)
			outer:destroy()
			inner:destroy()
			Fable.flush()
			expect(Debug.stats.edges).toBe(edgesBefore)
		end
	)
end)
