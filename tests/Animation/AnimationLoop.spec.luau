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

local warnings: { string } = {}

local function warned(needle: string): boolean
	for _, message in warnings do
		if string.find(message, needle, 1, true) then
			return true
		end
	end
	return false
end

-- A minimal animation: runs for `frames` frames, then finishes.
local function fakeAnimation(frames: number, log: { string }?, name: string?): any
	local remaining = frames
	return {
		_looping = false,
		_loopIndex = 0,
		_step = function()
			remaining -= 1
			if log then
				table.insert(log, name or "?")
			end
			return remaining > 0
		end,
	}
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
	-- Nothing may be left running between tests.
	expect(AnimationLoop.activeCount()).toBe(0)
	expect(AnimationLoop.isConnected()).toBe(false)
end)

describe("AnimationLoop", function()
	it(
		"connects when the first animation starts and disconnects when the last one is gone",
		function()
			local connectionsBefore = Debug.stats.connections
			expect(AnimationLoop.isConnected()).toBe(false)
			local animation = fakeAnimation(100)
			AnimationLoop.add(animation)
			expect(AnimationLoop.isConnected()).toBe(true)
			expect(Debug.stats.connections).toBe(connectionsBefore + 1)
			AnimationLoop.remove(animation)
			expect(AnimationLoop.isConnected()).toBe(false)
			expect(Debug.stats.connections).toBe(connectionsBefore)
		end
	)

	it("uses a single connection for 200 animations", function()
		local connectionsBefore = Debug.stats.connections
		local animations = {}
		for i = 1, 200 do
			animations[i] = fakeAnimation(i)
			AnimationLoop.add(animations[i])
		end
		expect(AnimationLoop.activeCount()).toBe(200)
		expect(Debug.stats.connections).toBe(connectionsBefore + 1)
		for _ = 1, 200 do
			AnimationLoop.step(1 / 60)
		end
		expect(AnimationLoop.activeCount()).toBe(0)
		expect(Debug.stats.connections).toBe(connectionsBefore)
	end)

	it(
		"stops an animation that reports it is finished, and disconnects once none is left",
		function()
			local animation = fakeAnimation(2)
			AnimationLoop.add(animation)
			AnimationLoop.step(1 / 60)
			expect(AnimationLoop.activeCount()).toBe(1)
			AnimationLoop.step(1 / 60)
			expect(AnimationLoop.activeCount()).toBe(0)
			expect(AnimationLoop.isConnected()).toBe(false)
		end
	)

	it("ignores adding the same animation twice and removing one that is not running", function()
		local animation = fakeAnimation(5)
		AnimationLoop.add(animation)
		AnimationLoop.add(animation)
		expect(AnimationLoop.activeCount()).toBe(1)
		AnimationLoop.remove(animation)
		AnimationLoop.remove(animation)
		expect(AnimationLoop.activeCount()).toBe(0)
	end)

	it("lets an animation add another one while the loop is stepping", function()
		local log: { string } = {}
		local second = fakeAnimation(2, log, "second")
		local first = fakeAnimation(2, log, "first")
		local originalStep = first._step
		first._step = function(self: any, dt: number)
			AnimationLoop.add(second)
			return originalStep(self, dt)
		end
		AnimationLoop.add(first)
		AnimationLoop.step(1 / 60)
		-- `second` was added during the frame, so it first runs on the next one.
		expect(log).toEqual({ "first" })
		AnimationLoop.step(1 / 60)
		table.sort(log)
		expect(log).toEqual({ "first", "first", "second" })
		AnimationLoop.step(1 / 60)
		AnimationLoop.step(1 / 60)
	end)

	it("flushes the Scheduler itself every frame, without scheduling deferred flushes", function()
		local scope = Fable.scoped()
		local source = scope:Value(0)
		local calls = 0
		scope:Observer(source):onChange(function()
			calls += 1
		end)
		local animation = fakeAnimation(10)
		local originalStep = animation._step
		local frame = 0
		animation._step = function(self: any, dt: number)
			frame += 1
			source:set(frame)
			return originalStep(self, dt)
		end
		AnimationLoop.add(animation)
		-- Run any flush left over from earlier work now. (Not task.wait(): in a real engine a frame could
		-- fire during the wait, and the connected loop would step this animation one extra time.)
		Fable.flush()
		local defersBefore = Debug.stats.defers
		for _ = 1, 5 do
			AnimationLoop.step(1 / 60)
		end
		expect(calls).toBe(5) -- one callback per frame, delivered inside the frame
		expect(Debug.stats.defers).toBe(defersBefore)
		AnimationLoop.remove(animation)
		scope:destroy()
	end)

	it(
		"recovers when an animation errors: warns, drops it, keeps the others, releases the hold",
		function()
			local log: { string } = {}
			local bad: any = {
				_looping = false,
				_loopIndex = 0,
				_step = function()
					error("animation exploded")
				end,
			}
			local good = fakeAnimation(3, log, "good")
			AnimationLoop.add(bad)
			AnimationLoop.add(good)
			AnimationLoop.step(1 / 60)
			expect(warned("animation exploded")).toBe(true)
			expect(AnimationLoop.activeCount()).toBe(1)
			AnimationLoop.step(1 / 60)
			expect(#log >= 1).toBe(true)

			-- Take `good` out first so no real frame can step it while this test yields.
			AnimationLoop.remove(good)
			-- The hold was released: a new change schedules a deferred flush again.
			local scope = Fable.scoped()
			local source = scope:Value(0)
			local calls = 0
			scope:Observer(source):onChange(function()
				calls += 1
			end)
			source:set(1)
			task.wait()
			expect(calls).toBe(1)
			scope:destroy()
		end
	)

	it("uses Heartbeat instead of RenderStepped when not on a client (Lune)", function()
		if not helpers.isLune() then
			return -- the real RunService cannot be switched; covered by tests/engine
		end
		local runService: any = game:GetService("RunService")
		local original = runService.IsClient
		runService.IsClient = function()
			return false
		end
		local animation = fakeAnimation(2)
		AnimationLoop.add(animation)
		runService.IsClient = original
		runService.Heartbeat:Fire(1 / 60)
		expect(AnimationLoop.activeCount()).toBe(1)
		runService.Heartbeat:Fire(1 / 60)
		expect(AnimationLoop.activeCount()).toBe(0)
		expect(AnimationLoop.isConnected()).toBe(false)
	end)

	it("is driven by RenderStepped on a client (Lune)", function()
		if not helpers.isLune() then
			return
		end
		local runService: any = game:GetService("RunService")
		local animation = fakeAnimation(2)
		AnimationLoop.add(animation)
		runService.RenderStepped:Fire(1 / 60)
		expect(AnimationLoop.activeCount()).toBe(1)
		runService.RenderStepped:Fire(1 / 60)
		expect(AnimationLoop.activeCount()).toBe(0)
	end)
end)
