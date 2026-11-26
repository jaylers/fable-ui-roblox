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
	Fable.flush()
end)

describe("Computed", function()
	it("is lazy: the callback does not run until the value is read", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local runs = 0
		local computed = scope:Computed(function(use)
			runs += 1
			return use(source) + 1
		end)
		expect(runs).toBe(0)
		source:set(2)
		expect(runs).toBe(0)
		expect(computed:get()).toBe(3)
		expect(runs).toBe(1)
		scope:destroy()
	end)

	it("caches: reading twice computes once", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local runs = 0
		local computed = scope:Computed(function(use)
			runs += 1
			return use(source)
		end)
		computed:get()
		computed:get()
		expect(runs).toBe(1)
		scope:destroy()
	end)

	it("returns the new value immediately after set (pull)", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local computed = scope:Computed(function(use)
			return use(source) * 10
		end)
		expect(computed:get()).toBe(10)
		source:set(2)
		expect(computed:get()).toBe(20)
		source:set(3)
		source:set(4)
		expect(computed:get()).toBe(40)
		scope:destroy()
	end)

	it("recomputes once for many sets between reads", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local runs = 0
		local computed = scope:Computed(function(use)
			runs += 1
			return use(source)
		end)
		computed:get()
		for i = 1, 100 do
			source:set(i)
		end
		expect(computed:get()).toBe(100)
		expect(runs).toBe(2)
		scope:destroy()
	end)

	it("does not recompute downstream when the result is unchanged", function()
		local scope = Fable.scoped()
		local number = scope:Value(1)
		local isEven = scope:Computed(function(use)
			return use(number) % 2 == 0
		end)
		local downstreamRuns = 0
		local label = scope:Computed(function(use)
			downstreamRuns += 1
			return if use(isEven) then "even" else "odd"
		end)
		expect(label:get()).toBe("odd")
		number:set(3)
		expect(label:get()).toBe("odd")
		expect(downstreamRuns).toBe(1)
		number:set(4)
		expect(label:get()).toBe("even")
		expect(downstreamRuns).toBe(2)
		scope:destroy()
	end)

	it("tracks dependencies dynamically", function()
		local scope = Fable.scoped()
		local useX = scope:Value(true)
		local x = scope:Value(1)
		local y = scope:Value(100)
		local runs = 0
		local computed = scope:Computed(function(use)
			runs += 1
			return if use(useX) then use(x) else use(y)
		end)
		expect(computed:get()).toBe(1)
		y:set(200) -- not a dependency yet
		expect(computed:get()).toBe(1)
		expect(runs).toBe(1)
		useX:set(false)
		expect(computed:get()).toBe(200)
		expect(runs).toBe(2)
		x:set(2) -- no longer a dependency
		expect(computed:get()).toBe(200)
		expect(runs).toBe(2)
		y:set(300)
		expect(computed:get()).toBe(300)
		scope:destroy()
	end)

	it("treats plain values passed to use as constants", function()
		local scope = Fable.scoped()
		local computed = scope:Computed(function(use)
			return use(5) + use(10)
		end)
		expect(computed:get()).toBe(15)
		scope:destroy()
	end)

	it("handles a diamond dependency and computes the join once", function()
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
			return use(b) + use(c)
		end)
		expect(d:get()).toBe(4)
		a:set(2)
		expect(d:get()).toBe(7)
		expect(joinRuns).toBe(2)
		scope:destroy()
	end)

	it("handles a deep chain of 1000 Computeds", function()
		local scope = Fable.scoped()
		local base = scope:Value(0)
		local previous: Fable.StateObject<number> = base
		for _ = 1, 1000 do
			local upstream = previous
			previous = scope:Computed(function(use)
				return use(upstream) + 1
			end)
		end
		expect(previous:get()).toBe(1000)
		base:set(10)
		expect(previous:get()).toBe(1010)
		scope:destroy()
	end)

	it(
		"survives a chain deeper than the stack: reports an error and keeps working afterwards",
		function()
			local Dependency = require(ReplicatedStorage.Fable.Core.Dependency)
			local scope = Fable.scoped()
			local base = scope:Value(0)
			local previous: Fable.StateObject<number> = base
			for _ = 1, 12000 do -- well over the limit of the stack (about 3,500 on Lune, 3,900 in Roblox)
				local upstream = previous
				previous = scope:Computed(function(use)
					return use(upstream) + 1
				end)
			end
			previous:get()
			scope:destroy()
			expect(#warnings > 0).toBe(true)
			-- The depth counter was not left raised: a Value can still be set, and nothing is "inside" a Computed.
			expect(Dependency.depth).toBe(0)
			local other = Fable.scoped()
			local value = other:Value(1)
			value:set(2)
			expect(value:get()).toBe(2)
			other:destroy()
		end
	)

	it("handles a wide fan-out of 1000 Computeds", function()
		local scope = Fable.scoped()
		local base = scope:Value(1)
		local children: { Fable.Computed<number> } = {}
		for i = 1, 1000 do
			children[i] = scope:Computed(function(use)
				return use(base) + i
			end)
		end
		local total = 0
		for _, child in children do
			total += child:get()
		end
		expect(total).toBe(1000 + 500500)
		base:set(2)
		total = 0
		for _, child in children do
			total += child:get()
		end
		expect(total).toBe(2000 + 500500)
		scope:destroy()
	end)

	it("warns on error, names the callback, and keeps the previous value", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local computed = scope:Computed(function(use): number
			local value = use(source)
			if value < 0 then
				error("negative value")
			end
			return value
		end)
		expect(computed:get()).toBe(1)
		source:set(-1)
		expect(computed:get()).toBe(1)
		expect(warned("errored and kept its previous value")).toBe(true)
		expect(warned("negative value")).toBe(true)
		expect(warned("Computed.spec")).toBe(true)
		scope:destroy()
	end)

	it("recovers after an error when a dependency changes again", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local computed = scope:Computed(function(use): number
			local value = use(source)
			if value < 0 then
				error("negative value")
			end
			return value * 2
		end)
		expect(computed:get()).toBe(2)
		source:set(-5)
		expect(computed:get()).toBe(2)
		source:set(4)
		expect(computed:get()).toBe(8)
		scope:destroy()
	end)

	it("rejects a yielding nested callback and recovers on the next update", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local computed = scope:Computed(function(use): number
			local value = use(source)
			if value == 2 then
				coroutine.yield()
			end
			return value
		end)
		local dependent = scope:Computed(function(use)
			return use(computed) * 10
		end)
		expect(dependent:get()).toBe(10)
		source:set(2)
		local update = coroutine.create(function()
			return dependent:get()
		end)
		local ok, result = coroutine.resume(update)
		expect(ok).toBe(true)
		expect(coroutine.status(update)).toBe("dead")
		expect(result).toBe(10)
		expect(warned("Computed callbacks must run synchronously and cannot yield")).toBe(true)
		source:set(3)
		expect(dependent:get()).toBe(30)
		scope:destroy()
	end)

	it("cancels a scheduled wake-up and cleans up the scope of an unfinished run", function()
		local scope = Fable.scoped()
		local shouldWait = scope:Value(true)
		local continued = false
		local liveBeforeRead = Debug.stats.live
		local computed = scope:Computed(function(use, inner): number
			inner:Value(0)
			if use(shouldWait) then
				task.wait()
				continued = true
			end
			return 7
		end)
		local dependent = scope:Computed(function(use)
			return use(computed)
		end)
		local update = coroutine.create(function()
			return dependent:get()
		end)
		local ok, result = coroutine.resume(update)
		expect(ok).toBe(true)
		expect(coroutine.status(update)).toBe("dead")
		expect(result).toBe(nil)
		expect(Debug.stats.live).toBe(liveBeforeRead + 2)
		task.wait()
		expect(continued).toBe(false)
		shouldWait:set(false)
		expect(dependent:get()).toBe(7)
		scope:destroy()
	end)

	it("can invalidate a dependency chain after a nested yield interrupts its check", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local enabled = scope:Value(false)
		local upstream = scope:Computed(function(use): number
			local value = use(source)
			if value == 2 then
				coroutine.yield()
			end
			return value
		end)
		local middle = scope:Computed(function(use)
			return use(upstream)
		end)
		local dependent = scope:Computed(function(use)
			return if use(enabled) then use(middle) else 0
		end)
		expect(middle:get()).toBe(1)
		expect(dependent:get()).toBe(0)
		source:set(2)
		enabled:set(true)
		expect(dependent:get()).toBe(0)
		source:set(3)
		expect(dependent:get()).toBe(3)
		scope:destroy()
	end)

	it("has a nil value if the very first run errors", function()
		local scope = Fable.scoped()
		local computed = scope:Computed(function(_use): number
			error("first run failed")
		end)
		expect(computed:get()).toBe(nil)
		expect(warned("first run failed")).toBe(true)
		scope:destroy()
	end)

	it("keeps dependents working when it errors", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local unstable = scope:Computed(function(use): number
			if use(source) == 2 then
				error("two is not allowed")
			end
			return use(source)
		end)
		local dependent = scope:Computed(function(use)
			return use(unstable) + 100
		end)
		expect(dependent:get()).toBe(101)
		source:set(2)
		expect(dependent:get()).toBe(101)
		source:set(3)
		expect(dependent:get()).toBe(103)
		scope:destroy()
	end)

	it("detects a circular dependency instead of looping forever", function()
		local scope = Fable.scoped()
		local second: any
		local first = scope:Computed(function(use): number
			return (use(second) :: number) + 1
		end)
		second = scope:Computed(function(use): number
			return use(first) + 1
		end)
		first:get()
		expect(warned("Circular dependency")).toBe(true)
		scope:destroy()
	end)

	it("warns when using a destroyed state inside a Computed", function()
		local scope = Fable.scoped()
		local other = Fable.scoped()
		local source = other:Value(5)
		other:destroy()
		local computed = scope:Computed(function(use)
			return use(source)
		end)
		expect(computed:get()).toBe(5)
		expect(warned("Value:use() was called after")).toBe(true)
		scope:destroy()
	end)

	it("unlinks from its sources when destroyed and warns on later reads", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local computed = scope:Computed(function(use)
			return use(source) + 1
		end)
		computed:get()
		expect(Debug.stats.edges).toBe(1)
		scope:destroy()
		expect(Debug.stats.edges).toBe(0)
		expect(computed:get()).toBe(2)
		expect(warned("Computed:get() was called after")).toBe(true)
	end)

	it("links a source once even if it is read several times", function()
		local scope = Fable.scoped()
		local a = scope:Value(1)
		local computed = scope:Computed(function(use)
			return use(a) + use(a) + use(a)
		end)
		expect(computed:get()).toBe(3)
		expect(Debug.stats.edges).toBe(1)
		a:set(2)
		expect(computed:get()).toBe(6)
		expect(Debug.stats.edges).toBe(1)
		scope:destroy()
		expect(Debug.stats.edges).toBe(0)
	end)

	it("follows dependencies that change order or disappear between runs", function()
		local scope = Fable.scoped()
		local flip = scope:Value(false)
		local a = scope:Value(1)
		local b = scope:Value(10)
		local runs = 0
		local computed = scope:Computed(function(use)
			runs += 1
			if use(flip) then
				return use(b) * 100 + use(a)
			end
			return use(a) * 100 + use(b)
		end)
		expect(computed:get()).toBe(110)
		flip:set(true)
		expect(computed:get()).toBe(1001)
		expect(Debug.stats.edges).toBe(3)
		a:set(2)
		expect(computed:get()).toBe(1002)
		b:set(20)
		expect(computed:get()).toBe(2002)
		local before = runs
		computed:get()
		expect(runs).toBe(before)
		scope:destroy()
		expect(Debug.stats.edges).toBe(0)
	end)

	it("drops sources it stops reading and no longer reacts to them", function()
		local scope = Fable.scoped()
		local enough = scope:Value(false)
		local a = scope:Value(1)
		local b = scope:Value(2)
		local runs = 0
		local computed = scope:Computed(function(use)
			runs += 1
			local first = use(a)
			if use(enough) then
				return first
			end
			return first + use(b)
		end)
		expect(computed:get()).toBe(3)
		expect(Debug.stats.edges).toBe(3)
		enough:set(true)
		expect(computed:get()).toBe(1)
		expect(Debug.stats.edges).toBe(2)
		local before = runs
		b:set(50)
		expect(computed:get()).toBe(1)
		expect(runs).toBe(before)
		scope:destroy()
	end)

	it("keeps its previous dependencies when it errors partway through", function()
		local scope = Fable.scoped()
		local explode = scope:Value(false)
		local a = scope:Value(1)
		local b = scope:Value(2)
		local computed = scope:Computed(function(use): number
			local first = use(a)
			if use(explode) then
				error("partway")
			end
			return first + use(b)
		end)
		expect(computed:get()).toBe(3)
		explode:set(true)
		expect(computed:get()).toBe(3)
		expect(Debug.stats.edges).toBe(3) -- b is still linked although it was not read
		explode:set(false)
		b:set(5)
		expect(computed:get()).toBe(6)
		scope:destroy()
	end)
end)
