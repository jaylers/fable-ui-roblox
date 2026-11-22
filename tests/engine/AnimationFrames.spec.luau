--!strict
--[=[
	Engine-only animation tests: they use the engine's real frame signal, real time and the real
	GuiService, so they cannot run on Lune (the Lune runner skips tests/engine). Run them with
	the Studio flow in docs/testing.md: in the Edit datamodel (Jest-Lua, via run-tests.luau)
	RenderStepped fires at a reduced rate; in a Play session (Client datamodel) it runs at the real frame
	rate, and there scripts/studio/run-engine-tests.luau runs this file without Jest-Lua. Imports come
	from Testing.luau so the same file works with both.
]=]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AnimationLoop = require(ReplicatedStorage.Fable.Animation.AnimationLoop)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)
local Testing = require(script.Parent.Testing)

local afterEach = Testing.afterEach
local beforeEach = Testing.beforeEach
local describe = Testing.describe
local expect = Testing.expect
local it = Testing.it

local function waitUntil(predicate: () -> boolean, timeoutSeconds: number): boolean
	local start = os.clock()
	while not predicate() and os.clock() - start < timeoutSeconds do
		task.wait()
	end
	return predicate()
end

beforeEach(function()
	Debug.setWarnHandler(function() end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Fable.flush()
	expect(AnimationLoop.activeCount()).toBe(0)
	expect(AnimationLoop.isConnected()).toBe(false)
end)

describe("animations in the real engine", function()
	it("reads the player's reduce-motion setting from GuiService", function()
		local GuiService = game:GetService("GuiService")
		expect(typeof(GuiService.ReducedMotionEnabled)).toBe("boolean")
	end)

	it("completes a Tween in real time through the engine's frame signal", function()
		local connectionsBefore = Debug.stats.connections
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal, TweenInfo.new(0.3, Enum.EasingStyle.Linear))
		local start = os.clock()
		goal:set(100)
		Fable.flush()
		-- It does not jump: it only moves when the engine's frame signal fires.
		expect(tween:get() ~= 100).toBe(true)

		expect(waitUntil(function()
			return tween:get() == 100
		end, 5)).toBe(true)
		-- No lower bound on the time: the first frame's delta time can include time from before the
		-- change (a slow frame in Edit mode), so a 0.3 s tween may finish in less than 0.3 s of wall time.
		local elapsed = os.clock() - start
		expect(elapsed < 4).toBe(true)
		expect(Debug.stats.connections).toBe(connectionsBefore)
		scope:destroy()
	end)

	it("writes an animated property to a real GuiObject while it runs", function()
		local scope = Fable.scoped()
		local goal = scope:Value(UDim2.fromOffset(0, 0))
		local size = scope:Tween(goal, TweenInfo.new(0.4, Enum.EasingStyle.Linear))
		local frame = scope:New "Frame" { Size = size }
		goal:set(UDim2.fromOffset(200, 0))

		local seen: { number } = {}
		waitUntil(function()
			local width = (frame :: any).Size.X.Offset
			if seen[#seen] ~= width then
				table.insert(seen, width)
			end
			return width == 200
		end, 5)
		expect(seen[#seen]).toBe(200)
		-- It really moved through intermediate values, increasing each time.
		expect(#seen >= 3).toBe(true)
		for i = 2, #seen do
			expect(seen[i] > seen[i - 1]).toBe(true)
		end
		scope:destroy()
	end)

	it("settles a Spring in real time and then leaves the loop", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local spring = scope:Spring(goal, 25, 0.8)
		goal:set(1)
		expect(waitUntil(function()
			return spring:get() == 1
		end, 8)).toBe(true)
		task.wait()
		expect(AnimationLoop.activeCount()).toBe(0)
		scope:destroy()
	end)

	it("stays connected to a single frame signal for many animations", function()
		local connectionsBefore = Debug.stats.connections
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local states: { any } = {}
		for i = 1, 50 do
			states[i] = if i % 2 == 0
				then scope:Tween(goal, TweenInfo.new(0.5, Enum.EasingStyle.Linear))
				else scope:Spring(goal, 20, 1)
		end
		goal:set(10)
		task.wait()
		task.wait()
		expect(AnimationLoop.activeCount() > 0).toBe(true)
		expect(Debug.stats.connections).toBe(connectionsBefore + 1)
		expect(waitUntil(function()
			return AnimationLoop.activeCount() == 0
		end, 8)).toBe(true)
		for _, state in states do
			expect(state:get()).toBe(10)
		end
		scope:destroy()
	end)
end)
