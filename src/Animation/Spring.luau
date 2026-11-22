--!strict
--[=[
	`scope:Spring(goal, speed, damping)`: a state that follows `goal` like a damped spring.

	  * `goal`: a state (or plain value) of number, UDim, UDim2, Vector2, Vector3 or Color3.
	  * `speed`: how fast it settles (angular frequency), default 10. A number or a state.
	  * `damping`: 1 = no overshoot (critically damped), below 1 it overshoots, above 1 it is
	    sluggish. Default 1. A number or a state.

	The Spring starts at the goal's current value. When the goal changes (noticed at the next flush)
	it keeps its current velocity, which is what makes springs feel natural. The motion is the exact
	solution of the spring equation, so it does not depend on the frame rate. It sleeps (and leaves
	the loop) once position and velocity are within 0.001 of rest. With the player's "reduce motion"
	setting on, it jumps to the goal.
]=]

local AnimationLoop = require(script.Parent.AnimationLoop)
local Debug = require(script.Parent.Parent.Core.Debug)
local Dependency = require(script.Parent.Parent.Core.Dependency)
local Lerp = require(script.Parent.Lerp)
local ReducedMotion = require(script.Parent.ReducedMotion)

local CLEAN = Dependency.CLEAN
local DIRTY = Dependency.DIRTY

local DEFAULT_SPEED = 10
local DEFAULT_DAMPING = 1
local MIN_PARAMETER = 0.01
local REST_EPSILON = 0.001
local CRITICAL_BAND = 1e-4

local Spring = {}

local methods = {}
local liveMetatable = { __index = methods }

local deadMethods = {
	get = function(self: any)
		Debug.warnDead(self, "Spring", "get")
		return self._value
	end,
	destroy = function() end,
	_run = function() end,
}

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
	Reads a speed/damping parameter, warning once and clamping if it is not usable.
]=]
local function parameter(self: any, source: any, default: number, name: string): number
	local value = Dependency.peek(source)
	if type(value) ~= "number" or value ~= value then
		value = default
	end
	if value < MIN_PARAMETER then
		local flag = "_warned_" .. name
		if not self[flag] then
			self[flag] = true
			Debug.warn(
				`A Spring's {name} must be at least {MIN_PARAMETER}; {value} was raised to that.`
			)
		end
		value = MIN_PARAMETER
	end
	return value
end

--[=[
	Advances one component by `dt` seconds with the exact damped-spring solution and returns the
	new displacement from the goal and the new velocity.
]=]
local function advance(
	displacement: number,
	velocity: number,
	speed: number,
	damping: number,
	dt: number
): (number, number)
	if math.abs(damping - 1) < CRITICAL_BAND then
		local decay = math.exp(-speed * dt)
		local k = velocity + speed * displacement
		return (displacement + k * dt) * decay, (velocity - k * speed * dt) * decay
	elseif damping < 1 then
		local alpha = damping * speed
		local beta = speed * math.sqrt(1 - damping * damping)
		local decay = math.exp(-alpha * dt)
		local cosine = math.cos(beta * dt)
		local sine = math.sin(beta * dt)
		local newDisplacement = decay
			* (displacement * cosine + ((velocity + alpha * displacement) / beta) * sine)
		local newVelocity = decay
			* (
				velocity * cosine
				- ((alpha * velocity + speed * speed * displacement) / beta) * sine
			)
		return newDisplacement, newVelocity
	else
		local root = speed * math.sqrt(damping * damping - 1)
		local r1 = -damping * speed + root
		local r2 = -damping * speed - root
		local c2 = (velocity - r1 * displacement) / (r2 - r1)
		local c1 = displacement - c2
		local e1 = math.exp(r1 * dt)
		local e2 = math.exp(r2 * dt)
		return c1 * e1 + c2 * e2, c1 * r1 * e1 + c2 * r2 * e2
	end
end

--[=[
	Internal. Called by the AnimationLoop every frame while this Spring is moving.
]=]
function methods._step(self: any, dt: number): boolean
	local speed = if self._speedIsState
		then parameter(self, self._speed, DEFAULT_SPEED, "speed")
		else self._speed
	local damping = if self._dampingIsState
		then parameter(self, self._damping, DEFAULT_DAMPING, "damping")
		else self._damping

	local position, velocity, target = self._position, self._velocity, self._target
	local resting = true
	for i = 1, self._count do
		local goal = target[i]
		local displacement, newVelocity =
			advance(position[i] - goal, velocity[i], speed, damping, dt)
		position[i] = goal + displacement
		velocity[i] = newVelocity
		if math.abs(displacement) > REST_EPSILON or math.abs(newVelocity) > REST_EPSILON then
			resting = false
		end
	end

	if resting then
		for i = 1, self._count do
			position[i] = target[i]
			velocity[i] = 0
		end
		publish(self, self._adapter.pack(position, 1))
		return false
	end
	publish(self, self._adapter.pack(position, 1))
	return true
end

--[=[
	Moves the spring's target to `goal`, keeping the current velocity.
]=]
local function retarget(self: any, goal: any)
	local adapter = Lerp.adapterFor(goal)
	if adapter == nil or adapter.unpack == nil or adapter ~= self._adapter then
		if adapter == nil or adapter.unpack == nil then
			Debug.warn(
				`A Spring's goal changed to a {typeof(goal)}, which cannot be sprung. It jumps there instead.`
			)
		end
		-- Nothing sensible to continue from: jump, and (if possible) adopt the new type.
		AnimationLoop.remove(self)
		if adapter ~= nil and adapter.unpack ~= nil then
			self._adapter = adapter
			self._count = adapter.count :: number
			table.clear(self._velocity)
			for i = 1, self._count do
				self._velocity[i] = 0
			end
			adapter.unpack(goal, self._position, 1)
			adapter.unpack(goal, self._target, 1)
		end
		self._goalValue = goal
		publish(self, goal)
		return
	end

	local unpackInto = adapter.unpack :: (any, { number }, number) -> ()
	unpackInto(goal, self._target, 1)
	self._goalValue = goal
	if ReducedMotion.isReduced() then
		AnimationLoop.remove(self)
		unpackInto(goal, self._position, 1)
		for i = 1, self._count do
			self._velocity[i] = 0
		end
		publish(self, goal)
		return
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
	local current = self._goalValue
	if value == current or (value ~= value and current ~= current) then
		return
	end
	retarget(self, value)
end

--[=[
	Returns the current (possibly moving) value.
]=]
function methods.get(self: any): any
	return self._value
end

--[=[
	Stops the Spring and releases it. Later reads return the last value and warn.
]=]
function methods.destroy(self: any)
	AnimationLoop.remove(self)
	local goal = self._goal
	if goal ~= nil then
		Dependency.unsubscribe(goal, self)
	end
	self._goal = nil
	self._adapter = nil
	self._speed = nil
	self._damping = nil
	Debug.markDead(self, deadMethods)
end

function Spring.new(scope: any, goal: any, speed: any, damping: any): any
	local initial = Dependency.peek(goal)
	local adapter = Lerp.adapterFor(initial)
	if adapter == nil then
		error(
			`[Fable] scope:Spring cannot animate a {typeof(initial)} value. Supported types: {Lerp.supported}.`,
			2
		)
	end
	if adapter.unpack == nil then
		error(`[Fable] scope:Spring does not support {adapter.name}; use scope:Tween for it.`, 2)
	end

	local count = adapter.count :: number
	local position, velocity, target = {}, {}, {}
	adapter.unpack(initial, position, 1)
	adapter.unpack(initial, target, 1)
	for i = 1, count do
		velocity[i] = 0
	end

	local isState = type(goal) == "table" and goal._isState
	local speedSource = if speed == nil then DEFAULT_SPEED else speed
	local dampingSource = if damping == nil then DEFAULT_DAMPING else damping
	local speedIsState = type(speedSource) == "table" and speedSource._isState
	local dampingIsState = type(dampingSource) == "table" and dampingSource._isState

	local object = setmetatable({
		kind = "Spring",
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
		_goalValue = initial,
		_adapter = adapter,
		_count = count,
		_position = position,
		_velocity = velocity,
		_target = target,
		_speed = speedSource,
		_speedIsState = speedIsState,
		_damping = dampingSource,
		_dampingIsState = dampingIsState,
		_looping = false,
		_loopIndex = 0,
	}, liveMetatable)

	-- Validate fixed parameters once now (states are validated whenever they are read).
	if not speedIsState then
		object._speed = parameter(object, speedSource, DEFAULT_SPEED, "speed")
	end
	if not dampingIsState then
		object._damping = parameter(object, dampingSource, DEFAULT_DAMPING, "damping")
	end

	if isState then
		Dependency.subscribe(goal, object)
	end
	Debug.stats.live += 1
	table.insert(scope, object)
	return object
end

return Spring
