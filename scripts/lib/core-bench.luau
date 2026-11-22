--!nocheck
--[=[
	Benchmarks 1 and 4 of spec section 6, shared by Lune (`lune run scripts/bench`) and Studio
	(`scripts/studio/bench-core.luau`, through the module `ReplicatedStorage.Benchmarks.CoreBench`).

	It returns a table of functions, each taking `env`:

	  env.Fable      the library                 env.Debug     Fable.Core.Debug
	  env.harness    scripts/lib/bench-harness   env.clock     os.clock
	  env.newInstance function(className)        env.parent    where the Instances go (nil is fine)
	  env.UDim2, env.Color3, env.TweenInfo       datatypes (globals in Studio, @lune/roblox on Lune)
	  env.runs       measured runs per case      env.updates   updates per run (10,000)
	  env.wait       task.wait                   env.AnimationLoop (for the churn UI)

	`updates(env)` -> rows, one per scenario of benchmark 1. Every scenario is measured against two
	hand-written baselines in the same run: (a) a raw `instance.Prop = value` for every update, which is
	the strict reading of the spec and the pass criterion, and (b) the same write guarded by "only if the
	value changed", which is what hand-written reactive code does.

	`churn(env)` -> a result table, benchmark 4: build and destroy a UI 1,000 times, then check that
	nothing is left behind.
]=]
local CoreBench = {}

local function kinds(env)
	local UDim2, Color3 = env.UDim2, env.Color3
	return {
		{
			name = "Text (string)",
			class = "TextLabel",
			prop = "Text",
			make = function(i)
				return "v" .. i
			end,
		},
		{
			name = "Rotation (number)",
			class = "Frame",
			prop = "Rotation",
			make = function(i)
				return i * 0.01
			end,
		},
		{
			name = "Size (UDim2)",
			class = "Frame",
			prop = "Size",
			make = function(i)
				return UDim2.fromOffset(i % 500 + 1, 20)
			end,
		},
		{
			name = "BackgroundColor3 (Color3)",
			class = "Frame",
			prop = "BackgroundColor3",
			make = function(i)
				return Color3.fromRGB(i % 256, (i * 7) % 256, (i * 13) % 256)
			end,
		},
		{
			name = "Visible (boolean)",
			class = "Frame",
			prop = "Visible",
			make = function(i)
				return i % 2 == 0
			end,
		},
	}
end

local function valuesOf(kind, count)
	local values = table.create(count + 1)
	for i = 0, count do
		values[i] = kind.make(i)
	end
	return values
end

-- Benchmark 1 ----------------------------------------------------------------------------------------

function CoreBench.updates(env)
	local Fable, harness, clock = env.Fable, env.harness, env.clock
	local runs, N = env.runs, env.updates
	local rows = {}
	-- `env.filter` (optional): only the scenarios whose "id name" contains this text (a call has a time limit).
	local function wanted(label)
		return env.filter == nil or string.find(label, env.filter, 1, true) ~= nil
	end

	local function row(id, name, gate, fable, direct, guarded, count)
		table.insert(rows, {
			id = id,
			name = name,
			gate = gate,
			updates = count,
			fable = fable,
			direct = direct,
			guarded = guarded,
			ratioDirect = fable.median / direct.median,
			ratioGuarded = if guarded then fable.median / guarded.median else nil,
			fableNs = fable.median / count * 1e9,
			directNs = direct.median / count * 1e9,
		})
	end

	local function newInstance(class)
		local instance = env.newInstance(class)
		instance.Parent = env.parent
		return instance
	end
	local function destroyInstance(instance)
		instance:Destroy()
	end

	-- The variants for one property kind. The runs of the four are interleaved (see Harness.runMany).
	local function propertyVariants(kind, values, count)
		local prop = kind.prop
		local function fableSetup()
			local scope = Fable.scoped()
			local state = scope:Value(values[0])
			scope:New(kind.class)({ [prop] = state, Parent = env.parent })
			return { scope = scope, state = state }
		end
		local function fableTeardown(context)
			context.scope:destroy()
		end
		return {
			{
				setup = function()
					return newInstance(kind.class)
				end,
				body = function(instance)
					for i = 1, count do
						instance[prop] = values[i]
					end
				end,
				teardown = destroyInstance,
			},
			{
				setup = function()
					return newInstance(kind.class)
				end,
				body = function(instance)
					local last = nil
					for i = 1, count do
						local value = values[i]
						if last ~= value then
							instance[prop] = value
							last = value
						end
					end
				end,
				teardown = destroyInstance,
			},
			{
				-- A1: set + flush for every update (no batching to help).
				setup = fableSetup,
				body = function(context)
					local state = context.state
					for i = 1, count do
						state:set(values[i])
						Fable.flush()
					end
				end,
				teardown = fableTeardown,
			},
			{
				-- A2: the same updates inside one batch: Fable writes once.
				setup = fableSetup,
				body = function(context)
					local state = context.state
					for i = 1, count do
						state:set(values[i])
					end
					Fable.flush()
				end,
				teardown = fableTeardown,
			},
		}
	end

	for _, kind in kinds(env) do
		if wanted("A1 " .. kind.name) or wanted("A2 " .. kind.name) then
			local values = valuesOf(kind, N)
			local result = harness.runMany(clock, runs, propertyVariants(kind, values, N))
			local direct, guarded, a1, a2 = result[1], result[2], result[3], result[4]
			row("A1", kind.name, true, a1, direct, guarded, N)
			row("A2", kind.name .. ", one batch", false, a2, direct, guarded, N)
		end
	end

	-- A3: 100 Instances with one bound property each, 100 rounds.
	for _, kind in kinds(env) do
		if (kind.prop == "Text" or kind.prop == "Size") and wanted("A3 " .. kind.name) then
			local count = 100
			local rounds = N // count
			local values = valuesOf(kind, rounds)
			local result = harness.runMany(clock, runs, {
				{
					setup = function()
						local list = {}
						for i = 1, count do
							list[i] = newInstance(kind.class)
						end
						return list
					end,
					body = function(list)
						local prop = kind.prop
						for round = 1, rounds do
							local value = values[round]
							for i = 1, count do
								list[i][prop] = value
							end
						end
					end,
					teardown = function(list)
						for i = 1, count do
							list[i]:Destroy()
						end
					end,
				},
				{
					setup = function()
						local scope = Fable.scoped()
						local states = {}
						for i = 1, count do
							states[i] = scope:Value(values[0])
							scope:New(kind.class)({ [kind.prop] = states[i], Parent = env.parent })
						end
						return { scope = scope, states = states }
					end,
					body = function(context)
						local states = context.states
						for round = 1, rounds do
							local value = values[round]
							for i = 1, count do
								states[i]:set(value)
							end
							Fable.flush()
						end
					end,
					teardown = function(context)
						context.scope:destroy()
					end,
				},
			})
			row(
				"A3",
				kind.name .. ", 100 Instances x 100 rounds",
				true,
				result[2],
				result[1],
				nil,
				rounds * count
			)
		end
	end

	-- A4: one Instance with K bound properties; one of them changes per update.
	do
		local all = {
			{ prop = "Text", make = kinds(env)[1].make },
			{ prop = "Size", make = kinds(env)[3].make },
			{ prop = "Rotation", make = kinds(env)[2].make },
			{ prop = "BackgroundColor3", make = kinds(env)[4].make },
			{ prop = "TextColor3", make = kinds(env)[4].make },
			{ prop = "Visible", make = kinds(env)[5].make },
		}
		for _, k in { 3, 6 } do
			if wanted(`A4 {k} bound`) then
				local props = {}
				for i = 1, k do
					props[i] = all[i]
				end
				local values = {}
				for i = 1, k do
					values[i] = valuesOf(props[i], N)
				end
				local result = harness.runMany(clock, runs, {
					{
						setup = function()
							return newInstance("TextLabel")
						end,
						body = function(instance)
							for i = 1, N do
								local index = i % k + 1
								instance[props[index].prop] = values[index][i]
							end
						end,
						teardown = destroyInstance,
					},
					{
						setup = function()
							local scope = Fable.scoped()
							local states = {}
							local table_ = { Parent = env.parent }
							for i = 1, k do
								states[i] = scope:Value(values[i][0])
								table_[props[i].prop] = states[i]
							end
							scope:New("TextLabel")(table_)
							return { scope = scope, states = states }
						end,
						body = function(context)
							local states = context.states
							for i = 1, N do
								local index = i % k + 1
								states[index]:set(values[index][i])
								Fable.flush()
							end
						end,
						teardown = function(context)
							context.scope:destroy()
						end,
					},
				})
				row(
					"A4",
					`{k} bound properties, one changes per update`,
					true,
					result[2],
					result[1],
					nil,
					N
				)
			end
		end
	end

	-- A5: state -> Computed -> Computed -> property.
	if wanted("A5") then
		local result = harness.runMany(clock, runs, {
			{
				setup = function()
					return newInstance("TextLabel")
				end,
				body = function(instance)
					for i = 1, N do
						instance.Text = "v" .. (i * 2)
					end
				end,
				teardown = destroyInstance,
			},
			{
				setup = function()
					local scope = Fable.scoped()
					local number = scope:Value(0)
					local doubled = scope:Computed(function(use)
						return use(number) * 2
					end)
					local text = scope:Computed(function(use)
						return "v" .. use(doubled)
					end)
					scope:New("TextLabel")({ Text = text, Parent = env.parent })
					return { scope = scope, number = number }
				end,
				body = function(context)
					local number = context.number
					for i = 1, N do
						number:set(i)
						Fable.flush()
					end
				end,
				teardown = function(context)
					context.scope:destroy()
				end,
			},
		})
		row("A5", "state -> 2 Computeds -> Text", true, result[2], result[1], nil, N)
	end

	return rows
end

-- Benchmark 4 ----------------------------------------------------------------------------------------

--[=[
	Builds a UI with bindings, an event, a ForEach and animations; a Tween and a Spring are running when it
	is destroyed.
]=]
local function buildUi(env, scope)
	local Fable = env.Fable
	local goal = scope:Value(0)
	local items = scope:Value({ "a", "b", "c", "d", "e", "f", "g", "h", "i", "j" })
	local shown = scope:Value("hello")
	local tween = scope:Tween(
		scope:Computed(function(use)
			return env.UDim2.fromOffset(use(goal) * 100 + 50, 40)
		end),
		env.TweenInfo.new(0.5)
	)
	local spring = scope:Spring(goal, 20, 0.8)
	local gui = scope:New "Frame" {
		Size = tween,
		Parent = env.parent,
		[Fable.Children] = {
			scope:New "UIScale" {
				Scale = scope:Computed(function(use)
					return 1 + use(spring) * 0.1
				end),
			},
			scope:New "TextButton" {
				Text = scope:Computed(function(use)
					return use(shown) .. "!"
				end),
				[Fable.OnEvent "Activated"] = function()
					shown:set("clicked")
				end,
				[Fable.OnChange "Visible"] = function() end,
			},
			scope:ForEach(items, function(_use, inner, _key, value)
				return inner:New "TextLabel" {
					Text = inner:Computed(function(use)
						return use(value)
					end),
				}
			end),
		},
	}
	goal:set(1) -- both animations start
	return gui
end

function CoreBench.churn(env)
	local Fable, Debug, harness, clock = env.Fable, env.Debug, env.harness, env.clock
	local rounds = env.rounds or 1000
	local checkpoints = {}

	local function retained()
		-- Let deferred cleanups (Instance.Destroying handlers) run first.
		for _ = 1, 3 do
			env.wait()
		end
		return harness.retainedKB(env.wait, env.retainedWindow or 4, clock)
	end

	Fable.flush()
	local before = {
		edges = Debug.stats.edges,
		live = Debug.stats.live,
		connections = Debug.stats.connections,
	}
	local baselineKB = retained()
	local busy = 0
	for round = 1, rounds do
		local started = clock()
		local scope = Fable.scoped()
		buildUi(env, scope)
		Fable.flush()
		scope:destroy()
		busy += clock() - started
		if round % (rounds // 4) == 0 then
			Fable.flush()
			table.insert(checkpoints, { round = round, kb = retained() })
		end
	end
	Fable.flush()
	for _ = 1, 3 do
		env.wait()
	end
	local after = {
		edges = Debug.stats.edges,
		live = Debug.stats.live,
		connections = Debug.stats.connections,
	}
	local finalKB = retained()
	return {
		rounds = rounds,
		before = before,
		after = after,
		baselineKB = baselineKB,
		finalKB = finalKB,
		checkpoints = checkpoints,
		perRound = busy / rounds,
	}
end

--[=[
	Lines of text for the rows of `updates`.
]=]
function CoreBench.formatUpdates(env, rows)
	local harness = env.harness
	local lines = {
		string.format(
			"%-4s %-42s %10s %10s %10s %8s %8s %9s %s",
			"id",
			"scenario",
			"Fable",
			"direct",
			"guarded",
			"x direct",
			"x guard",
			"cv F/D",
			"gate"
		),
	}
	for _, r in rows do
		table.insert(
			lines,
			string.format(
				"%-4s %-42s %10s %10s %10s %7.2fx %8s %4.0f%%/%2.0f%% %s",
				r.id,
				r.name,
				harness.formatTime(r.fable.median),
				harness.formatTime(r.direct.median),
				if r.guarded then harness.formatTime(r.guarded.median) else "-",
				r.ratioDirect,
				if r.ratioGuarded then string.format("%.2fx", r.ratioGuarded) else "-",
				r.fable.cv * 100,
				r.direct.cv * 100,
				if r.gate
					then (if r.ratioDirect <= 1.5 then "ok" else "OVER 1.5x")
					else "(batched: must be faster)"
			)
		)
	end
	return lines
end

return CoreBench
