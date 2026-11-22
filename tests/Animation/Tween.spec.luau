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

local LINEAR = TweenInfo.new(1, Enum.EasingStyle.Linear)

describe("Tween", function()
	it("starts at the goal's value and does not animate until the goal changes", function()
		local scope = Fable.scoped()
		local goal = scope:Value(10)
		local tween = scope:Tween(goal, LINEAR)
		expect(tween:get()).toBe(10)
		expect(AnimationLoop.activeCount()).toBe(0)
		scope:destroy()
	end)

	it("keeps its value until the next flush notices the new goal", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal, LINEAR)
		goal:set(100)
		expect(tween:get()).toBe(0)
		expect(AnimationLoop.activeCount()).toBe(0)
		Fable.flush()
		expect(AnimationLoop.activeCount()).toBe(1)
		scope:destroy()
	end)

	it("eases linearly from the old value to the goal and stops exactly on it", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal, LINEAR)
		goal:set(100)
		frame(0.25)
		expect(near(tween:get(), 25)).toBe(true)
		frame(0.25)
		expect(near(tween:get(), 50)).toBe(true)
		frame(0.25)
		expect(near(tween:get(), 75)).toBe(true)
		frame(0.25)
		expect(tween:get()).toBe(100)
		expect(AnimationLoop.activeCount()).toBe(0)
		scope:destroy()
	end)

	it("takes its easing from TweenService:GetValue", function()
		local TweenService = game:GetService("TweenService")
		local styles = { Enum.EasingStyle.Quad, Enum.EasingStyle.Cubic, Enum.EasingStyle.Sine }
		for _, style in styles do
			for _, direction in
				{ Enum.EasingDirection.In, Enum.EasingDirection.Out, Enum.EasingDirection.InOut }
			do
				local scope = Fable.scoped()
				local goal = scope:Value(0)
				local tween = scope:Tween(goal, TweenInfo.new(2, style, direction))
				goal:set(100)
				frame(0.5) -- a quarter of the way through
				local expected = TweenService:GetValue(0.25, style, direction) * 100
				expect(near(tween:get(), expected, 1e-4)).toBe(true)
				scope:destroy()
			end
		end
	end)

	it("restarts from where it is when the goal changes mid-flight", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal, LINEAR)
		goal:set(100)
		frame(0.5)
		expect(near(tween:get(), 50)).toBe(true)
		goal:set(0)
		frame(0.5) -- from 50 towards 0, half way: 25
		expect(near(tween:get(), 25)).toBe(true)
		frame(0.5)
		expect(tween:get()).toBe(0)
		scope:destroy()
	end)

	it("ignores a change to the goal it is already heading for", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal, LINEAR)
		goal:set(100)
		frame(0.5)
		goal:set(100) -- same value: not a change
		goal:set(50)
		goal:set(100) -- back to the target within the batch: still not a change
		frame(0.25)
		expect(near(tween:get(), 75)).toBe(true)
		scope:destroy()
	end)

	it("jumps at once when Time is 0", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal, TweenInfo.new(0))
		goal:set(40)
		Fable.flush()
		expect(tween:get()).toBe(40)
		expect(AnimationLoop.activeCount()).toBe(0)
		scope:destroy()
	end)

	it("uses TweenInfo.new() when no info is given (1 second)", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal)
		goal:set(10)
		frame(0.5)
		expect(tween:get() > 0 and tween:get() < 10).toBe(true)
		frame(0.5)
		expect(tween:get()).toBe(10)
		scope:destroy()
	end)

	it("reads the TweenInfo from a state when a tween starts", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local info = scope:Value(TweenInfo.new(1, Enum.EasingStyle.Linear))
		local tween = scope:Tween(goal, info)
		goal:set(100)
		frame(0.5)
		expect(near(tween:get(), 50)).toBe(true)
		info:set(TweenInfo.new(4, Enum.EasingStyle.Linear))
		goal:set(0)
		frame(1) -- the new info applies to the new tween: 50 -> 0 over 4 seconds
		expect(near(tween:get(), 37.5)).toBe(true)
		scope:destroy()
	end)

	it("warns once about the TweenInfo fields it does not use", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(
			goal,
			TweenInfo.new(1, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 2, true, 0.5)
		)
		goal:set(1)
		frame(0.1)
		goal:set(2)
		frame(0.1)
		local count = 0
		for _, message in warnings do
			if string.find(message, "ignores TweenInfo.RepeatCount", 1, true) then
				count += 1
			end
		end
		expect(count).toBe(1)
		expect(tween:get() > 0).toBe(true)
		scope:destroy()
	end)

	it("follows a plain value without ever animating", function()
		local scope = Fable.scoped()
		local tween = scope:Tween(5, LINEAR)
		Fable.flush()
		frame(1)
		expect(tween:get()).toBe(5)
		scope:destroy()
	end)

	it("can follow another Tween or a Computed", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local doubled = scope:Computed(function(use)
			return use(goal) * 2
		end)
		local first = scope:Tween(doubled, LINEAR)
		local second = scope:Tween(first, LINEAR)
		goal:set(50) -- doubled = 100
		frame(0.5)
		expect(near(first:get(), 50)).toBe(true)
		expect(second:get()).toBe(0) -- notices `first` changing at the next flush
		frame(0.5)
		expect(first:get()).toBe(100)
		expect(second:get() > 0).toBe(true)
		for _ = 1, 4 do
			frame(0.5)
		end
		expect(second:get()).toBe(100)
		scope:destroy()
	end)

	describe("types", function()
		it("tweens UDim2, UDim, Vector2, Vector3, Color3 and CFrame", function()
			local scope = Fable.scoped()
			local udim2 = scope:Value(UDim2.new(0, 0, 0, 0))
			local udim = scope:Value(UDim.new(0, 0))
			local vector2 = scope:Value(Vector2.new(0, 0))
			local vector3 = scope:Value(Vector3.new(0, 0, 0))
			local color = scope:Value(Color3.new(0, 0, 0))
			local cframe = scope:Value(CFrame.new(0, 0, 0))
			local tUdim2 = scope:Tween(udim2, LINEAR)
			local tUdim = scope:Tween(udim, LINEAR)
			local tVector2 = scope:Tween(vector2, LINEAR)
			local tVector3 = scope:Tween(vector3, LINEAR)
			local tColor = scope:Tween(color, LINEAR)
			local tCFrame = scope:Tween(cframe, LINEAR)

			udim2:set(UDim2.new(1, 100, 1, 100))
			udim:set(UDim.new(1, 100))
			vector2:set(Vector2.new(10, 20))
			vector3:set(Vector3.new(10, 20, 30))
			color:set(Color3.new(1, 0.5, 0))
			cframe:set(CFrame.new(10, 0, 0))
			frame(0.5)

			local u2 = tUdim2:get()
			expect(near(u2.X.Scale, 0.5) and u2.X.Offset == 50 and u2.Y.Offset == 50).toBe(true)
			local u1 = tUdim:get()
			expect(near(u1.Scale, 0.5) and u1.Offset == 50).toBe(true)
			expect(tVector2:get() == Vector2.new(5, 10)).toBe(true)
			expect(tVector3:get() == Vector3.new(5, 10, 15)).toBe(true)
			local c = tColor:get()
			expect(near(c.R, 0.5) and near(c.G, 0.25)).toBe(true)
			expect(near(tCFrame:get().Position.X, 5)).toBe(true)
			scope:destroy()
		end)

		it(
			"throws for a goal whose type cannot be tweened, naming the types it supports",
			function()
				local scope = Fable.scoped()
				expect(function()
					scope:Tween("text", LINEAR)
				end).toThrow("scope:Tween cannot tween a string value")
				local state = scope:Value(true)
				expect(function()
					scope:Tween(state, LINEAR)
				end).toThrow("Supported types: number, UDim")
				scope:destroy()
			end
		)

		it("warns and jumps if the goal later changes to a type that cannot be tweened", function()
			local scope = Fable.scoped()
			local goal = scope:Value(1 :: any)
			local tween = scope:Tween(goal, LINEAR)
			goal:set("now a string")
			Fable.flush()
			expect(warned("cannot be tweened")).toBe(true)
			expect(tween:get()).toBe("now a string")
			expect(AnimationLoop.activeCount()).toBe(0)
			scope:destroy()
		end)

		it("jumps if the goal changes to another tweenable type", function()
			local scope = Fable.scoped()
			local goal = scope:Value(1 :: any)
			local tween = scope:Tween(goal, LINEAR)
			goal:set(Vector3.new(1, 2, 3))
			Fable.flush()
			expect(tween:get() == Vector3.new(1, 2, 3)).toBe(true)
			goal:set(Vector3.new(11, 2, 3))
			frame(0.5)
			expect((tween:get() :: Vector3).X > 1 and (tween:get() :: Vector3).X < 11).toBe(true)
			scope:destroy()
		end)
	end)

	describe("reduce motion", function()
		it("jumps straight to the goal when the player asked for reduced motion", function()
			ReducedMotion.setOverride(true)
			local scope = Fable.scoped()
			local goal = scope:Value(0)
			local tween = scope:Tween(goal, LINEAR)
			goal:set(100)
			Fable.flush()
			expect(tween:get()).toBe(100)
			expect(AnimationLoop.activeCount()).toBe(0)
			scope:destroy()
		end)

		it("animates anyway when setRespectReducedMotion(false)", function()
			ReducedMotion.setOverride(true)
			Fable.setRespectReducedMotion(false)
			local scope = Fable.scoped()
			local goal = scope:Value(0)
			local tween = scope:Tween(goal, LINEAR)
			goal:set(100)
			frame(0.5)
			expect(near(tween:get(), 50)).toBe(true)
			scope:destroy()
		end)

		it("animates normally when the setting is off", function()
			ReducedMotion.setOverride(false)
			local scope = Fable.scoped()
			local goal = scope:Value(0)
			local tween = scope:Tween(goal, LINEAR)
			goal:set(100)
			frame(0.5)
			expect(near(tween:get(), 50)).toBe(true)
			scope:destroy()
		end)
	end)

	describe("lifetime", function()
		it("leaves the loop and unlinks from its goal when destroyed mid-animation", function()
			local edgesBefore = Debug.stats.edges
			local liveBefore = Debug.stats.live
			local scope = Fable.scoped()
			local goal = scope:Value(0)
			local tween = scope:Tween(goal, LINEAR)
			goal:set(100)
			frame(0.25)
			expect(AnimationLoop.activeCount()).toBe(1)
			scope:destroy()
			expect(AnimationLoop.activeCount()).toBe(0)
			expect(Debug.stats.edges).toBe(edgesBefore)
			expect(Debug.stats.live).toBe(liveBefore)
			-- Using it afterwards warns once and returns the last value.
			expect(near(tween:get(), 25)).toBe(true)
			expect(warned("Tween:get() was called after")).toBe(true)
		end)

		it("is destroyed with its scope even when it was never animated", function()
			local liveBefore = Debug.stats.live
			local scope = Fable.scoped()
			scope:Tween(scope:Value(0), LINEAR)
			scope:destroy()
			expect(Debug.stats.live).toBe(liveBefore)
			expect(Debug.stats.edges).toBe(0)
		end)
	end)
end)
