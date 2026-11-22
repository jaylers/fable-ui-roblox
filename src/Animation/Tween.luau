--!strict
--[=[
	`scope:Tween(goal, info)`: a state that follows `goal` by easing towards it.

	  * `goal`: a state (or a plain value) of a type that can be tweened (see Lerp.luau).
	  * `info`: a `TweenInfo` (or a state holding one); default `TweenInfo.new()`. Only `Time`,
	    `EasingStyle` and `EasingDirection` are used; the other fields trigger a warning.

	The Tween starts at the goal's current value. When the goal changes (noticed at the next flush)
	it eases from where it is now. Easing comes from `TweenService:GetValue`. All Tweens and Springs
	share one loop (AnimationLoop). With the player's "reduce motion" setting on, it jumps to the goal.
]=]

local AnimationLoop = require(script.Parent.AnimationLoop)
local Debug = require(script.Parent.Parent.Core.Debug)
local Dependency = require(script.Parent.Parent.Core.Dependency)
local Lerp = require(script.Parent.Lerp)
local ReducedMotion = require(script.Parent.ReducedMotion)

local CLEAN = Dependency.CLEAN
local DIRTY = Dependency.DIRTY

local Tween = {}

local methods = {}
local liveMetatable = { __index = methods }

local deadMethods = {
	get = function(self: any)
		Debug.warnDead(self, "Tween", "get")
		return self._value
	end,
	destroy = function() end,
	_run = function() end,
}

local tweenService: any = nil

--[=[
	Publishes a new output value and marks what depends on it.
]=]
local function publish(self: any, value: any)
	local old = self._value
	if value == old or (value ~= value and old ~= old) then
		return
	end
	self._value = value
	self._version += 1
	if self._subs ~= nil then
		Dependency.markSubs(self, DIRTY)
	end
end

--[=[
	Stops animating and jumps to `value`.
]=]
local function snap(self: any, value: any)
	AnimationLoop.remove(self)
	self._to = value
	publish(self, value)
end

--[=[
	Internal. Called by the AnimationLoop every frame while this Tween is running.
]=]
function methods._step(self: any, dt: number): boolean
	local elapsed = self._elapsed + dt
	local duration = self._duration
	if elapsed >= duration then
		self._elapsed = duration
		publish(self, self._to)
		return false
	end
	self._elapsed = elapsed
	local alpha = tweenService:GetValue(elapsed / duration, self._style, self._direction)
	publish(self, self._adapter.lerp(self._from, self._to, alpha))
	return true
end

--[=[
	Starts easing from the current value towards `goal`.
]=]
local function start(self: any, goal: any)
	local adapter = Lerp.adapterFor(goal)
	if adapter == nil then
		Debug.warn(
			`A Tween's goal changed to a {typeof(goal)}, which cannot be tweened ({Lerp.supported}). It jumps there instead.`
		)
		snap(self, goal)
		return
	end
	if adapter ~= self._adapter then
		-- The goal changed type: there is nothing to interpolate from.
		self._adapter = adapter
		snap(self, goal)
		return
	end
	if ReducedMotion.isReduced() then
		snap(self, goal)
		return
	end

	local info = Dependency.peek(self._info)
	local duration = info.Time
	if duration <= 0 then
		snap(self, goal)
		return
	end
	if not self._warnedInfo and (info.RepeatCount ~= 0 or info.Reverses or info.DelayTime ~= 0) then
		self._warnedInfo = true
		Debug.warn(
			"A Tween ignores TweenInfo.RepeatCount, Reverses and DelayTime; only Time, EasingStyle and "
				.. "EasingDirection are used."
		)
	end

	self._from = self._value
	self._to = goal
	self._elapsed = 0
	self._duration = duration
	self._style = info.EasingStyle
	self._direction = info.EasingDirection
	if tweenService == nil then
		tweenService = game:GetService("TweenService")
	end
	AnimationLoop.add(self)
end

--[=[
	Internal. Called by the Scheduler when the goal may have changed.
]=]
function methods._run(self: any)
	local goal = self._goal
	if goal == nil then
		return
	end
	if goal._state ~= CLEAN then
		Dependency.update(goal)
	end
	if goal._version == self._goalVersion then
		return
	end
	self._goalVersion = goal._version
	local value = goal._value
	local target = self._to
	if value == target or (value ~= value and target ~= target) then
		return
	end
	start(self, value)
end

--[=[
	Returns the current (possibly mid-animation) value.
]=]
function methods.get(self: any): any
	return self._value
end

--[=[
	Stops the Tween and releases it. Later reads return the last value and warn.
]=]
function methods.destroy(self: any)
	AnimationLoop.remove(self)
	local goal = self._goal
	if goal ~= nil then
		Dependency.unsubscribe(goal, self)
	end
	self._goal = nil
	self._info = nil
	self._adapter = nil
	self._from = nil
	self._to = nil
	Debug.markDead(self, deadMethods)
end

function Tween.new(scope: any, goal: any, info: any): any
	local initial = Dependency.peek(goal)
	local adapter = Lerp.adapterFor(initial)
	if adapter == nil then
		error(
			`[Fable] scope:Tween cannot tween a {typeof(initial)} value. Supported types: {Lerp.supported}.`,
			2
		)
	end

	local isState = type(goal) == "table" and goal._isState
	local object = setmetatable({
		kind = "Tween",
		_isState = true,
		_isEffect = true,
		_queued = false,
		_dead = false,
		_state = CLEAN,
		_version = 0,
		_value = initial,
		_subCount = 0,
		_goal = if isState then goal else nil,
		_goalVersion = if isState then goal._version else 0,
		_info = if info == nil then TweenInfo.new() else info,
		_adapter = adapter,
		_to = initial,
		_from = initial,
		_elapsed = 0,
		_duration = 0,
		_warnedInfo = false,
		_looping = false,
		_loopIndex = 0,
	}, liveMetatable)
	if isState then
		Dependency.subscribe(goal, object)
	end
	Debug.stats.live += 1
	table.insert(scope, object)
	return object
end

return Tween
