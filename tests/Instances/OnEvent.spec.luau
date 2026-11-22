--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)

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

describe("Fable.OnEvent", function()
	it("calls the handler with the event's arguments", function()
		local scope = Fable.scoped()
		local bindable = Instance.new("BindableEvent")
		local received: { number } = {}
		scope:Hydrate(bindable)({
			[Fable.OnEvent("Event")] = function(a: number, b: number)
				table.insert(received, a + b)
			end,
		})
		bindable:Fire(1, 2)
		task.wait()
		expect(received).toEqual({ 3 })
		scope:destroy()
		bindable:Destroy()
	end)

	it("allows several handlers for the same event", function()
		local scope = Fable.scoped()
		local bindable = Instance.new("BindableEvent")
		local calls: { string } = {}
		scope:Hydrate(bindable)({
			[Fable.OnEvent("Event")] = function()
				table.insert(calls, "first")
			end,
			[Fable.OnEvent("Event")] = function()
				table.insert(calls, "second")
			end,
		})
		bindable:Fire()
		task.wait()
		table.sort(calls)
		expect(calls).toEqual({ "first", "second" })
		scope:destroy()
		bindable:Destroy()
	end)

	it("disconnects when the scope is destroyed", function()
		local scope = Fable.scoped()
		local bindable = Instance.new("BindableEvent")
		local connectionsBefore = Debug.stats.connections
		local calls = 0
		scope:Hydrate(bindable)({
			[Fable.OnEvent("Event")] = function()
				calls += 1
			end,
		})
		expect(Debug.stats.connections).toBe(connectionsBefore + 2) -- Destroying + Event
		bindable:Fire()
		task.wait()
		expect(calls).toBe(1)

		scope:destroy()
		expect(Debug.stats.connections).toBe(connectionsBefore)
		bindable:Fire()
		task.wait()
		expect(calls).toBe(1)
		bindable:Destroy()
	end)

	it("works on a New Instance too", function()
		local scope = Fable.scoped()
		local connectionsBefore = Debug.stats.connections
		local button = scope:New("TextButton")({
			[Fable.OnEvent("Activated")] = function() end,
		})
		expect(button.ClassName).toBe("TextButton")
		expect(Debug.stats.connections).toBe(connectionsBefore + 2)
		scope:destroy()
		expect(Debug.stats.connections).toBe(connectionsBefore)
	end)

	it("rejects a name that is not an event, naming the class", function()
		local scope = Fable.scoped()
		expect(function()
			scope:New("Frame")({ [Fable.OnEvent("Size")] = function() end })
		end).toThrow("'Size' is not an event of Frame")
		expect(function()
			scope:New("Frame")({ [Fable.OnEvent("Nonsense")] = function() end })
		end).toThrow("'Nonsense' is not an event of Frame")
		scope:destroy()
	end)

	it("rejects a handler that is not a function", function()
		local scope = Fable.scoped()
		expect(function()
			scope:New("Frame")({ [Fable.OnEvent("ChildAdded")] = 5 })
		end).toThrow('The value for Fable.OnEvent "ChildAdded" must be a function')
		scope:destroy()
	end)

	it("rejects a non-string event name", function()
		local onEvent: any = Fable.OnEvent
		expect(function()
			onEvent(5)
		end).toThrow("Fable.OnEvent expects an event name")
	end)
end)
