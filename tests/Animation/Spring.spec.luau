--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local AnimationLoop = require(ReplicatedStorage.Fable.Animation.AnimationLoop)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)
local ReducedMotion = require(ReplicatedStorage.Fable.Animation.ReducedMotion)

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

local function near(a: number, b: number, epsilon: number?): boolean
	return math.abs(a - b) <= (epsilon or 1e-5)
end

-- One frame: lets the animations notice goal changes (flush), then advances time.
local function frame(dt: number)
	Fable.flush()
	AnimationLoop.step(dt)
end

beforeEach(function()
	warnings = {}
	Debug.setWarnHandler(function(message)
		table.insert(warnings, message)
	end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	ReducedMotion.setOverride(nil)
	Fable.setRespectReducedMotion(true)
	Fable.flush()
	expect(AnimationLoop.activeCount()).toBe(0)
	expect(AnimationLoop.isConnected()).toBe(false)
end)

-- Runs the spring for `seconds`, in `steps` equal frames, and returns the last value.
local function run(spring: any, seconds: number, steps: number): any
	for _ = 1, steps do
		frame(seconds / steps)
	end
	return spring:get()
end

describe("Spring", function()
	it("starts at the goal's value and does not move until the goal changes", function()
		local scope = Fable.scoped()
		local goal = scope:Value(5)
		local spring = scope:Spring(goal, 10, 1)
		expect(spring:get()).toBe(5)
		expect(AnimationLoop.activeCount()).toBe(0)
		scope:destroy()
	end)

	it("matches the closed-form solution for a critically damped spring", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local spring = scope:Spring(goal, 10, 1)
		goal:set(1)
		-- x(t) = 1 - (1 + w t) e^(-w t) for a spring starting at rest at 0 heading for 1
		frame(0.1)
		expect(near(spring:get(), 1 - 2 * math.exp(-1), 1e-9)).toBe(true)
		frame(0.1)
		expect(near(spring:get(), 1 - 3 * math.exp(-2), 1e-9)).toBe(true)
		scope:destroy()
	end)

	it("gives the same result however the time is split into frames", function()
		for _, damping in { 0.4, 1, 2.5 } do
			local reference = 0
			for index, steps in { 1, 5, 30, 300 } do
				local scope = Fable.scoped()
				local goal = scope:Value(0)
				local spring = scope:Spring(goal, 8, damping)
				goal:set(10)
				local value = run(spring, 0.3, steps)
				if index == 1 then
					reference = value
				else
					expect(near(value, reference, 1e-6)).toBe(true)
				end
				scope:destroy()
			end
		end
	end)

	it("overshoots when underdamped and settles on the goal", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local spring = scope:Spring(goal, 12, 0.3)
		goal:set(10)
		local highest = 0
		for _ = 1, 600 do
			frame(1 / 60)
			highest = math.max(highest, spring:get())
		end
		expect(highest > 10.5).toBe(true)
		expect(spring:get()).toBe(10)
		expect(AnimationLoop.activeCount()).toBe(0)
		scope:destroy()
	end)

	it("does not overshoot when critically damped or overdamped", function()
		for _, damping in { 1, 3 } do
			local scope = Fable.scoped()
			local goal = scope:Value(0)
			local spring = scope:Spring(goal, 12, damping)
			goal:set(10)
			local highest = 0
			for _ = 1, 600 do
				frame(1 / 60)
				highest = math.max(highest, spring:get())
			end
			expect(highest <= 10 + 1e-9).toBe(true)
			expect(spring:get()).toBe(10)
			scope:destroy()
		end
	end)

	it("sleeps when at rest and leaves the loop", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local spring = scope:Spring(goal, 20, 1)
		goal:set(1)
		frame(0.01)
		expect(AnimationLoop.activeCount()).toBe(1)
		for _ = 1, 200 do
			frame(1 / 60)
		end
		expect(spring:get()).toBe(1)
		expect(AnimationLoop.activeCount()).toBe(0)
		scope:destroy()
	end)

	it("settles in one step after a very long frame", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local spring = scope:Spring(goal, 10, 0.5)
		goal:set(10)
		frame(30)
		expect(spring:get()).toBe(10)
		scope:destroy()
	end)

	it("keeps its velocity when the goal changes mid-motion", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local spring = scope:Spring(goal, 10, 1)
		goal:set(10)
		run(spring, 0.1, 6)
		local before = spring:get()
		expect(before > 0 and before < 10).toBe(true)
		goal:set(0) -- turn round: momentum carries it a little further up first
		frame(1 / 120)
		expect(spring:get() >= before).toBe(true)
		for _ = 1, 600 do
			frame(1 / 60)
		end
		expect(spring:get()).toBe(0)
		scope:destroy()
	end)

	it("ignores a change to the goal it already has", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		scope:Spring(goal, 10, 1)
		goal:set(10)
		frame(0.1)
		goal:set(10)
		goal:set(3)
		goal:set(10)
		Fable.flush()
		expect(AnimationLoop.activeCount()).toBe(1)
		scope:destroy()
	end)

	it("uses speed 10 and damping 1 by default", function()
		local scope = Fable.scoped()
		local goalA = scope:Value(0)
		local explicit = scope:Spring(goalA, 10, 1)
		local goalB = scope:Value(0)
		local implicit = scope:Spring(goalB)
		goalA:set(1)
		goalB:set(1)
		frame(0.1)
		expect(near(explicit:get(), implicit:get(), 1e-12)).toBe(true)
		scope:destroy()
	end)

	it("warns and raises a speed or damping that is not positive", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local spring = scope:Spring(goal, 0, -3)
		expect(warned("speed must be at least")).toBe(true)
		expect(warned("damping must be at least")).toBe(true)
		goal:set(1)
		frame(0.1)
		expect(spring:get() > 0 and spring:get() < 1).toBe(true) -- usable, not NaN
		scope:destroy()
	end)

	it("reads speed and damping from states each frame", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local speed = scope:Value(1)
		local spring = scope:Spring(goal, speed, 1)
		goal:set(1)
		frame(0.1)
		local slow = spring:get()
		speed:set(50)
		frame(0.1)
		expect(spring:get() > slow + 0.3).toBe(true)
		scope:destroy()
	end)

	it("follows a plain value without moving", function()
		local scope = Fable.scoped()
		local spring = scope:Spring(7)
		frame(1)
		expect(spring:get()).toBe(7)
		scope:destroy()
	end)

	describe("types", function()
		it("springs Vector2, Vector3, UDim, UDim2 and Color3 to their goals", function()
			local scope = Fable.scoped()
			local vector2 = scope:Value(Vector2.new(0, 0))
			local vector3 = scope:Value(Vector3.new(0, 0, 0))
			local udim = scope:Value(UDim.new(0, 0))
			local udim2 = scope:Value(UDim2.new(0, 0, 0, 0))
			local color = scope:Value(Color3.new(0, 0, 0))
			local s2 = scope:Spring(vector2, 10, 1)
			local s3 = scope:Spring(vector3, 10, 1)
			local s1 = scope:Spring(udim, 10, 1)
			local su2 = scope:Spring(udim2, 10, 1)
			local sc = scope:Spring(color, 10, 1)

			vector2:set(Vector2.new(10, 20))
			vector3:set(Vector3.new(10, 20, 30))
			udim:set(UDim.new(1, 100))
			udim2:set(UDim2.new(1, 100, 0.5, 40))
			color:set(Color3.new(1, 0.5, 0.25))
			frame(0.05)
			expect(s2:get().X > 0 and s2:get().X < 10).toBe(true)
			expect(s3:get().Z > 0 and s3:get().Z < 30).toBe(true)
			expect(s1:get().Scale > 0 and s1:get().Scale < 1).toBe(true)
			expect(su2:get().X.Scale > 0 and su2:get().X.Scale < 1).toBe(true)
			expect(sc:get().R > 0 and sc:get().R < 1).toBe(true)

			for _ = 1, 400 do
				frame(1 / 60)
			end
			expect(s2:get() == Vector2.new(10, 20)).toBe(true)
			expect(s3:get() == Vector3.new(10, 20, 30)).toBe(true)
			expect(s1:get() == UDim.new(1, 100)).toBe(true)
			expect(su2:get() == UDim2.new(1, 100, 0.5, 40)).toBe(true)
			expect(sc:get() == Color3.new(1, 0.5, 0.25)).toBe(true)
			expect(AnimationLoop.activeCount()).toBe(0)
			scope:destroy()
		end)

		it("refuses CFrame and points to Tween", function()
			local scope = Fable.scoped()
			expect(function()
				scope:Spring(CFrame.new(), 10, 1)
			end).toThrow("scope:Spring does not support CFrame; use scope:Tween")
			scope:destroy()
		end)

		it("throws for a goal whose type cannot be animated", function()
			local scope = Fable.scoped()
			expect(function()
				scope:Spring("text", 10, 1)
			end).toThrow("scope:Spring cannot animate a string value")
			scope:destroy()
		end)

		it("warns and jumps if the goal later changes to a type that cannot be sprung", function()
			local scope = Fable.scoped()
			local goal = scope:Value(1 :: any)
			local spring = scope:Spring(goal, 10, 1)
			goal:set(CFrame.new(1, 2, 3))
			Fable.flush()
			expect(warned("cannot be sprung")).toBe(true)
			expect(typeof(spring:get())).toBe("CFrame")
			scope:destroy()
		end)
	end)

	describe("reduce motion", function()
		it("jumps straight to the goal when the player asked for reduced motion", function()
			ReducedMotion.setOverride(true)
			local scope = Fable.scoped()
			local goal = scope:Value(0)
			local spring = scope:Spring(goal, 10, 1)
			goal:set(100)
			Fable.flush()
			expect(spring:get()).toBe(100)
			expect(AnimationLoop.activeCount()).toBe(0)
			scope:destroy()
		end)

		it("moves anyway when setRespectReducedMotion(false)", function()
			ReducedMotion.setOverride(true)
			Fable.setRespectReducedMotion(false)
			local scope = Fable.scoped()
			local goal = scope:Value(0)
			local spring = scope:Spring(goal, 10, 1)
			goal:set(100)
			frame(0.05)
			expect(spring:get() > 0 and spring:get() < 100).toBe(true)
			scope:destroy()
		end)
	end)

	describe("lifetime", function()
		it("leaves the loop and unlinks when destroyed mid-motion", function()
			local edgesBefore = Debug.stats.edges
			local liveBefore = Debug.stats.live
			local scope = Fable.scoped()
			local goal = scope:Value(0)
			local spring = scope:Spring(goal, 10, 1)
			goal:set(10)
			frame(0.05)
			scope:destroy()
			expect(AnimationLoop.activeCount()).toBe(0)
			expect(Debug.stats.edges).toBe(edgesBefore)
			expect(Debug.stats.live).toBe(liveBefore)
			expect(spring:get() > 0).toBe(true)
			expect(warned("Spring:get() was called after")).toBe(true)
		end)
	end)
end)
