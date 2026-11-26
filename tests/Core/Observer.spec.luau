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
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Fable.flush()
end)

describe("Observer", function()
	it("is deferred: not called synchronously, called by flush", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local calls = 0
		scope:Observer(source):onChange(function()
			calls += 1
		end)
		source:set(2)
		expect(calls).toBe(0)
		Fable.flush()
		expect(calls).toBe(1)
		scope:destroy()
	end)

	it("is called by the deferred flush without an explicit flush", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local calls = 0
		scope:Observer(source):onChange(function()
			calls += 1
		end)
		source:set(2)
		expect(calls).toBe(0)
		task.wait()
		expect(calls).toBe(1)
		scope:destroy()
	end)

	it("passes (newValue, oldValue)", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local seen: { number } = {}
		scope:Observer(source):onChange(function(newValue, oldValue)
			table.insert(seen, oldValue)
			table.insert(seen, newValue)
		end)
		source:set(2)
		Fable.flush()
		source:set(5)
		Fable.flush()
		expect(seen).toEqual({ 1, 2, 2, 5 })
		scope:destroy()
	end)

	it("batches several sets into one call with the first old and the last new value", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local calls = 0
		local lastNew, lastOld = nil, nil
		scope:Observer(source):onChange(function(newValue, oldValue)
			calls += 1
			lastNew, lastOld = newValue, oldValue
		end)
		for i = 1, 50 do
			source:set(i)
		end
		Fable.flush()
		expect(calls).toBe(1)
		expect(lastNew).toBe(50)
		expect(lastOld).toBe(0)
		scope:destroy()
	end)

	it("does not call when the value returns to where it started within a batch", function()
		local scope = Fable.scoped()
		local source = scope:Value("a")
		local calls = 0
		scope:Observer(source):onChange(function()
			calls += 1
		end)
		source:set("b")
		source:set("a")
		Fable.flush()
		expect(calls).toBe(0)
		scope:destroy()
	end)

	it("calls multiple callbacks in registration order", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local order: { string } = {}
		local observer = scope:Observer(source)
		observer:onChange(function()
			table.insert(order, "first")
		end)
		observer:onChange(function()
			table.insert(order, "second")
		end)
		source:set(1)
		Fable.flush()
		expect(order).toEqual({ "first", "second" })
		scope:destroy()
	end)

	it("stops calling a disconnected callback, and disconnect is idempotent", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local calls = 0
		local disconnect = scope:Observer(source):onChange(function()
			calls += 1
		end)
		source:set(1)
		Fable.flush()
		expect(calls).toBe(1)
		disconnect()
		disconnect()
		source:set(2)
		Fable.flush()
		expect(calls).toBe(1)
		expect(Debug.stats.edges).toBe(0)
		scope:destroy()
	end)

	it("lets a callback disconnect itself during a flush", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local calls = 0
		local disconnect: (() -> ())?
		local observer = scope:Observer(source)
		disconnect = observer:onChange(function()
			calls += 1
			if disconnect then
				disconnect()
			end
		end)
		source:set(1)
		Fable.flush()
		source:set(2)
		Fable.flush()
		expect(calls).toBe(1)
		scope:destroy()
	end)

	it("isolates callback errors: others still run and a warning is printed", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local ran = false
		local observer = scope:Observer(source)
		observer:onChange(function()
			error("callback boom")
		end)
		observer:onChange(function()
			ran = true
		end)
		source:set(1)
		Fable.flush()
		expect(ran).toBe(true)
		expect(warned("callback boom")).toBe(true)
		scope:destroy()
	end)

	it("observes a lazy Computed and recomputes it at flush time", function()
		local scope = Fable.scoped()
		local source = scope:Value(1)
		local runs = 0
		local doubled = scope:Computed(function(use)
			runs += 1
			return use(source) * 2
		end)
		local seen: { number } = {}
		scope:Observer(doubled):onChange(function(newValue)
			table.insert(seen, newValue)
		end)
		source:set(2)
		source:set(3)
		source:set(4)
		Fable.flush()
		expect(seen).toEqual({ 8 })
		expect(runs).toBe(2) -- once on creation of the Observer, once at flush
		scope:destroy()
	end)

	it("does not call when a Computed's result is unchanged", function()
		local scope = Fable.scoped()
		local number = scope:Value(1)
		local isOdd = scope:Computed(function(use)
			return use(number) % 2 == 1
		end)
		local calls = 0
		scope:Observer(isOdd):onChange(function()
			calls += 1
		end)
		number:set(3)
		Fable.flush()
		expect(calls).toBe(0)
		number:set(4)
		Fable.flush()
		expect(calls).toBe(1)
		scope:destroy()
	end)

	it("supports a callback that sets another state (cascade)", function()
		local scope = Fable.scoped()
		local input = scope:Value(1)
		local mirrored = scope:Value(0)
		scope:Observer(input):onChange(function(newValue)
			mirrored:set(newValue * 10)
		end)
		local seen: { number } = {}
		scope:Observer(mirrored):onChange(function(newValue)
			table.insert(seen, newValue)
		end)
		input:set(2)
		Fable.flush()
		expect(mirrored:get()).toBe(20)
		expect(seen).toEqual({ 20 })
		scope:destroy()
	end)

	it("never calls a callback after its scope is destroyed, even if it was queued", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local calls = 0
		scope:Observer(source):onChange(function()
			calls += 1
		end)
		source:set(1)
		expect(Scheduler.pending()).toBe(1)
		scope:destroy()
		Fable.flush()
		expect(calls).toBe(0)
		expect(#warnings).toBe(0)
	end)

	it("stops dispatching callbacks when a callback destroys its scope", function()
		local scope = Fable.scoped()
		local value = scope:Value(0)
		local observer = scope:Observer(value)
		local called = false
		observer:onChange(function()
			scope:destroy()
		end)
		observer:onChange(function()
			called = true
		end)
		value:set(1)
		Fable.flush()
		expect(called).toBe(false)
	end)

	it("warns when onChange is used after destroy", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local observer = scope:Observer(source)
		scope:destroy()
		observer:onChange(function() end)
		expect(warned("Observer:onChange() was called after")).toBe(true)
	end)

	it("rejects targets that are not state objects", function()
		local scope = Fable.scoped()
		local observerFactory: any = scope.Observer
		expect(function()
			observerFactory(scope, 5)
		end).toThrow("Observer expects a Value or Computed")
		scope:destroy()
	end)
end)
