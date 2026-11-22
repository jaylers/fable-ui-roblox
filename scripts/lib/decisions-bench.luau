--!nocheck
--[=[
	Micro-benchmarks for the decisions that were deferred to Milestone 7 (Studio; some also run on Lune).

	  DecisionsBench.pcallCost(env)        what a pcall around a property write costs
	  DecisionsBench.effectGranularity(env) one effect per property (now) against one per Instance
	  DecisionsBench.getValueCost(env)     TweenService:GetValue per call, and a plain Luau formula
	  DecisionsBench.chainDepth(env)       how deep a Computed chain can be before it fails

	Each returns an array of text lines. `env` is the one of core-bench.luau, plus env.Dependency
	(Fable.Core.Dependency), env.TweenService and env.Enum where needed.
]=]
local DecisionsBench = {}

local function nanos(harness, clock, runs, count, setup, body, teardown)
	local stats = harness.run(clock, runs, setup, body, teardown)
	return stats.median / count * 1e9, stats
end

-- 1. pcall ---------------------------------------------------------------------------------------------

function DecisionsBench.pcallCost(env)
	local harness, clock, runs = env.harness, env.clock, env.runs
	local N = 20000
	local values = table.create(N)
	for i = 1, N do
		values[i] = i * 0.01
	end
	local function setup()
		local frame = env.newInstance("Frame")
		frame.Parent = env.parent
		return frame
	end
	local function teardown(frame)
		frame:Destroy()
	end
	local prop = "Rotation"
	local function setMember(instance, name, value)
		instance[name] = value
	end
	local raw = nanos(harness, clock, runs, N, setup, function(frame)
		for i = 1, N do
			frame[prop] = values[i]
		end
	end, teardown)
	local called = nanos(harness, clock, runs, N, setup, function(frame)
		for i = 1, N do
			setMember(frame, prop, values[i])
		end
	end, teardown)
	local protected = nanos(harness, clock, runs, N, setup, function(frame)
		for i = 1, N do
			pcall(setMember, frame, prop, values[i])
		end
	end, teardown)
	-- Fable's full update (set + flush + bound write, which includes that pcall) for scale.
	local Fable = env.Fable
	local full = nanos(harness, clock, runs, N, function()
		local scope = Fable.scoped()
		local state = scope:Value(0)
		scope:New("Frame")({ Rotation = state, Parent = env.parent })
		return { scope = scope, state = state }
	end, function(context)
		local state = context.state
		for i = 1, N do
			state:set(values[i])
			Fable.flush()
		end
	end, function(context)
		context.scope:destroy()
	end)
	return {
		string.format("raw write                      %7.0f ns", raw),
		string.format("write through a function call  %7.0f ns", called),
		string.format(
			"write inside pcall             %7.0f ns   (pcall adds %.0f ns = %.1f%% of a raw write)",
			protected,
			protected - called,
			(protected - called) / raw * 100
		),
		string.format(
			"a full Fable update (set + flush + bound write, includes that pcall)  %.0f ns",
			full
		),
		string.format(
			"=> the pcall is %.1f%% of a Fable update (the limit that was set: 10%%)",
			(protected - called) / full * 100
		),
	}
end

-- 2. effect per property or per Instance --------------------------------------------------------------

local PROPS = {
	{
		name = "Rotation",
		make = function(i)
			return i * 0.01
		end,
	},
	{
		name = "Transparency",
		make = function(i)
			return (i % 100) / 100
		end,
	},
	{
		name = "ZIndex",
		make = function(i)
			return i % 50 + 1
		end,
	},
	{
		name = "LayoutOrder",
		make = function(i)
			return i % 70
		end,
	},
	{
		name = "BackgroundTransparency",
		make = function(i)
			return (i % 90) / 100
		end,
	},
	{
		name = "BorderSizePixel",
		make = function(i)
			return i % 5
		end,
	},
}

-- The prototype: one effect for all the bound properties of one Instance. It subscribes to every
-- source; when it runs it looks at each source's version and writes the ones that changed.
local function newInstanceEffect(env, instance, names, sources)
	local Dependency = env.Dependency
	local count = #sources
	local versions, lasts = {}, {}
	for i = 1, count do
		versions[i] = sources[i]._version
		lasts[i] = sources[i]._value
	end
	local effect = { _isEffect = true, _queued = false, _linked = true }
	function effect._run()
		for i = 1, count do
			local source = sources[i]
			if source._state ~= Dependency.CLEAN then
				Dependency.update(source)
			end
			local version = source._version
			if version ~= versions[i] then
				versions[i] = version
				local value = source._value
				if value ~= lasts[i] then
					lasts[i] = value
					pcall(function()
						instance[names[i]] = value
					end)
				end
			end
		end
	end
	for i = 1, count do
		Dependency.subscribe(sources[i], effect)
	end
	return effect
end

function DecisionsBench.effectGranularity(env)
	local Fable, harness, clock, runs = env.Fable, env.harness, env.clock, env.runs
	local lines = {}
	local INSTANCES = 500
	local UPDATES = 10000
	for _, k in { 1, 3, 6 } do
		local props = {}
		for i = 1, k do
			props[i] = PROPS[i]
		end
		local values = {}
		for i = 1, k do
			values[i] = table.create(UPDATES + 1)
			for j = 0, UPDATES do
				values[i][j] = props[i].make(j)
			end
		end

		local function build(perInstance)
			local scope = Fable.scoped()
			local states, frames, effects = {}, {}, {}
			for n = 1, INSTANCES do
				local frame = env.newInstance("Frame")
				local instanceStates, names = {}, {}
				for i = 1, k do
					instanceStates[i] = scope:Value(values[i][0])
					names[i] = props[i].name
				end
				if perInstance then
					for i = 1, k do
						frame[names[i]] = values[i][0]
					end
					effects[n] = newInstanceEffect(env, frame, names, instanceStates)
				else
					local table_ = {}
					for i = 1, k do
						table_[names[i]] = instanceStates[i]
					end
					frame = scope:New("Frame")(table_)
				end
				frame.Parent = env.parent
				frames[n] = frame
				states[n] = instanceStates
			end
			return { scope = scope, states = states, frames = frames, effects = effects }
		end
		local function destroy(context)
			context.scope:destroy()
			for _, frame in context.frames do
				frame:Destroy()
			end
			for _, effect in context.effects do
				for _, source in context.states[1] do
					-- (the sources are destroyed with the scope; effects only hold links)
					env.Dependency.unsubscribe(source, effect)
				end
			end
		end

		-- creation time and Lua memory
		local function creation(perInstance)
			local before = collectgarbage("count")
			local stats = harness.run(clock, math.max(3, runs // 3), function()
				return nil
			end, function()
				local context = build(perInstance)
				destroy(context)
			end)
			local context = build(perInstance)
			local after = collectgarbage("count")
			destroy(context)
			return stats.median, after - before
		end
		local perPropertyTime, perPropertyKB = creation(false)
		local perInstanceTime, perInstanceKB = creation(true)

		-- update cost: one property changes per update, then flush
		local function updates(perInstance)
			return harness.run(clock, runs, function()
				return build(perInstance)
			end, function(context)
				local states = context.states
				for u = 1, UPDATES do
					local n = u % INSTANCES + 1
					local i = u % k + 1
					states[n][i]:set(values[i][u])
					if u % 50 == 0 then
						Fable.flush()
					end
				end
				Fable.flush()
			end, destroy)
		end
		local perPropertyUpdate = updates(false).median / UPDATES * 1e9
		local perInstanceUpdate = updates(true).median / UPDATES * 1e9
		table.insert(
			lines,
			string.format(
				"%d bound properties x %d Instances: update %.0f ns (per property) vs %.0f ns (per Instance, %+.0f%%); "
					.. "build %.2f ms vs %.2f ms (%+.0f%%); Lua memory %.0f KB vs %.0f KB (%+.0f%%)",
				k,
				INSTANCES,
				perPropertyUpdate,
				perInstanceUpdate,
				(perInstanceUpdate / perPropertyUpdate - 1) * 100,
				perPropertyTime * 1000,
				perInstanceTime * 1000,
				(perInstanceTime / perPropertyTime - 1) * 100,
				perPropertyKB,
				perInstanceKB,
				(perInstanceKB / math.max(perPropertyKB, 1) - 1) * 100
			)
		)
	end
	return lines
end

-- 3. TweenService:GetValue ------------------------------------------------------------------------------

function DecisionsBench.getValueCost(env)
	local harness, clock, runs = env.harness, env.clock, env.runs
	local TweenService, Enum = env.TweenService, env.Enum
	local N = 50000
	local alphas = table.create(N)
	for i = 1, N do
		alphas[i] = (i % 1000) / 1000
	end
	local lines = {}
	for _, style in { "Linear", "Quad", "Cubic", "Sine", "Back", "Elastic", "Bounce" } do
		local styleEnum = Enum.EasingStyle[style]
		local direction = Enum.EasingDirection.Out
		local ns = nanos(harness, clock, runs, N, function()
			return nil
		end, function()
			for i = 1, N do
				TweenService:GetValue(alphas[i], styleEnum, direction)
			end
		end)
		table.insert(
			lines,
			string.format("GetValue(%-8s Out)  %6.0f ns per call", style .. ",", ns)
		)
	end
	local formula = nanos(harness, clock, runs, N, function()
		return nil
	end, function()
		local sink = 0
		for i = 1, N do
			local a = alphas[i]
			sink += 1 - (1 - a) * (1 - a)
		end
		return sink
	end)
	table.insert(lines, string.format("plain Luau formula (Quad Out)   %6.0f ns per call", formula))
	local sample = TweenService:GetValue(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	table.insert(
		lines,
		string.format(
			"check: GetValue(0.5, Quad, Out) = %.6f, formula = %.6f",
			sample,
			1 - 0.5 * 0.5
		)
	)
	return lines
end

-- 4. chain depth ------------------------------------------------------------------------------------------

function DecisionsBench.chainDepth(env)
	local Fable, Debug = env.Fable, env.Debug
	local lines = {}
	local firstWarning = nil
	Debug.setWarnHandler(function(message)
		firstWarning = firstWarning or message
	end)
	local deepestOk = 0
	for _, depth in { 500, 1000, 2000, 4000, 8000, 16000, 32000, 64000 } do
		firstWarning = nil
		local scope = Fable.scoped()
		local root = scope:Value(0)
		local tip = root
		for _ = 1, depth do
			local previous = tip
			tip = scope:Computed(function(use)
				return use(previous) + 1
			end)
		end
		local ok, value = pcall(function()
			return tip:get()
		end)
		scope:destroy()
		local fine = ok and value == depth
		table.insert(
			lines,
			string.format(
				"chain of %6d Computeds: %s%s",
				depth,
				if fine then "ok" else "FAILED",
				if fine
					then ""
					else " (" .. tostring(if ok then firstWarning else value):sub(1, 140) .. ")"
			)
		)
		if fine then
			deepestOk = depth
		else
			break
		end
	end
	Debug.setWarnHandler(nil)
	table.insert(lines, `deepest chain that worked here: {deepestOk}`)
	return lines
end

return DecisionsBench
