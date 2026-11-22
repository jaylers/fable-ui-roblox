--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local AnimationLoop = require(ReplicatedStorage.Fable.Animation.AnimationLoop)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)
local helpers = require(ReplicatedStorage.Tests.helpers)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

local LINEAR = TweenInfo.new(1, Enum.EasingStyle.Linear)

local function frame(dt: number)
	Fable.flush()
	AnimationLoop.step(dt)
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

describe("animations with Instances and Observers", function()
	it("writes the animated property inside the frame, once per frame", function()
		local scope = Fable.scoped()
		local goal = scope:Value(UDim2.fromOffset(0, 0))
		local size = scope:Tween(goal, LINEAR)
		local frameInstance = scope:New "Frame" { Size = size }
		goal:set(UDim2.fromOffset(100, 0))
		Fable.flush() -- the tween notices the goal

		local writesBefore = Debug.stats.writes
		AnimationLoop.step(0.25)
		expect((frameInstance :: any).Size.X.Offset).toBe(25) -- already applied when step returns
		AnimationLoop.step(0.25)
		expect((frameInstance :: any).Size.X.Offset).toBe(50)
		expect(Debug.stats.writes - writesBefore).toBe(2)
		scope:destroy()
	end)

	it("does not schedule a deferred flush for each animated frame", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local spring = scope:Spring(goal, 10, 1)
		scope:New "Frame" { BackgroundTransparency = spring }
		goal:set(1)
		Fable.flush()
		task.wait()
		local defersBefore = Debug.stats.defers
		for _ = 1, 20 do
			AnimationLoop.step(1 / 60)
		end
		expect(Debug.stats.defers).toBe(defersBefore)
		scope:destroy()
	end)

	it("calls an Observer once per animated frame, in the frame", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal, LINEAR)
		local seen: { number } = {}
		scope:Observer(tween):onChange(function(new)
			table.insert(seen, new)
		end)
		goal:set(100)
		Fable.flush()
		AnimationLoop.step(0.5)
		AnimationLoop.step(0.5)
		expect(seen).toEqual({ 50, 100 })
		scope:destroy()
	end)

	it("drives a Computed from an animated value", function()
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal, LINEAR)
		local label = scope:Computed(function(use)
			return `{math.floor(use(tween))}%`
		end)
		goal:set(100)
		Fable.flush()
		AnimationLoop.step(0.5)
		expect(label:get()).toBe("50%")
		AnimationLoop.step(0.5)
		expect(label:get()).toBe("100%")
		scope:destroy()
	end)

	it("keeps one connection for 200 animations running at the same time", function()
		local scope = Fable.scoped()
		local connectionsBefore = Debug.stats.connections
		local goal = scope:Value(0)
		local animated: { any } = {}
		for i = 1, 200 do
			animated[i] = if i % 2 == 0
				then scope:Tween(goal, LINEAR)
				else scope:Spring(goal, 10, 1)
		end
		goal:set(100)
		Fable.flush()
		expect(AnimationLoop.activeCount()).toBe(200)
		expect(Debug.stats.connections).toBe(connectionsBefore + 1)
		for _ = 1, 400 do
			AnimationLoop.step(1 / 60)
		end
		for _, state in animated do
			expect(state:get()).toBe(100)
		end
		expect(AnimationLoop.activeCount()).toBe(0)
		expect(Debug.stats.connections).toBe(connectionsBefore)
		scope:destroy()
	end)

	it(
		"leaves nothing behind after creating and destroying 1000 animated UIs mid-animation",
		function()
			local edgesBefore = Debug.stats.edges
			local liveBefore = Debug.stats.live
			local connectionsBefore = Debug.stats.connections
			for i = 1, 1000 do
				local scope = Fable.scoped()
				local goal = scope:Value(0)
				local width = scope:Tween(goal, LINEAR)
				scope:New "Frame" {
					Size = scope:Computed(function(use)
						return UDim2.fromOffset(use(width), 10)
					end),
					BackgroundTransparency = scope:Spring(goal, 10, 0.7),
				}
				goal:set(i)
				frame(1 / 60)
				scope:destroy()
			end
			Fable.flush()
			expect(AnimationLoop.activeCount()).toBe(0)
			expect(Debug.stats.edges).toBe(edgesBefore)
			expect(Debug.stats.live).toBe(liveBefore)
			expect(Debug.stats.connections).toBe(connectionsBefore)
		end
	)

	it("creates Tweens inside a Computed through the scope parameter without leaking", function()
		local liveBefore = Debug.stats.live
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local view = scope:Computed(function(use, inner)
			return inner:Tween(use(goal), LINEAR)
		end)
		for i = 1, 20 do
			goal:set(i)
			view:get()
		end
		scope:destroy()
		expect(Debug.stats.live).toBe(liveBefore)
		expect(Debug.stats.edges).toBe(0)
	end)

	it("runs through the engine's frame signal on Lune", function()
		if not helpers.isLune() then
			return -- real frames are covered in tests/engine
		end
		local runService: any = game:GetService("RunService")
		local scope = Fable.scoped()
		local goal = scope:Value(0)
		local tween = scope:Tween(goal, LINEAR)
		goal:set(100)
		Fable.flush()
		runService.RenderStepped:Fire(0.5)
		expect(tween:get()).toBe(50)
		runService.RenderStepped:Fire(0.5)
		expect(tween:get()).toBe(100)
		scope:destroy()
	end)
end)
