--!nocheck
--[=[
	Soak test (Milestone 7, studio only): a 500-slot inventory with a ForEach, updated every frame (50
	slots change per frame, like examples/inventory-stress.client.luau), plus a churn that repeats every
	12 seconds: reverse the list, add 10 slots, remove 10 slots, destroy and rebuild a panel that has
	bindings, an event, a ForEach and a running Tween and Spring. A whole cycle ends where it started, so
	the counters at the end of each cycle must be equal, and the memory must not keep climbing.

	  Soak.start(env, seconds)  -> state   starts it in the background and returns at once
	  Soak.report(state)        -> lines   the samples so far and the verdict
	  Soak.stop(state)

	env: Fable, Debug, clock, wait, parent (a ScreenGui), RunService, UDim2, TweenInfo, Random.
	The memory numbers come from collectgarbage("count") (scripts cannot force a collection in Roblox), so the
	retained memory is the lowest value seen in each 60 second window.
]=]
local Soak = {}

local SLOTS = 500
local CHANGED_PER_FRAME = 50
local CYCLE = 12
local STEP = CYCLE / 4
local PROBE = 60

local NAMES = { "Sword", "Shield", "Potion", "Arrow", "Gem", "Scroll", "Key", "Ore" }

function Soak.start(env, seconds)
	local Fable, Debug, clock = env.Fable, env.Debug, env.clock
	local state = {
		samples = {},
		retained = {},
		running = true,
		paused = false,
		finished = false,
		failure = nil,
		duration = seconds,
		startedAt = clock(),
	}

	local function run()
		local scope = Fable.scoped()
		local nextId = 0
		local function newSlot()
			nextId += 1
			return { id = nextId, name = NAMES[(nextId - 1) % #NAMES + 1], count = nextId % 50 }
		end
		local initial = {}
		for _ = 1, SLOTS do
			table.insert(initial, newSlot())
		end
		local slots = scope:Value(initial)
		scope:New("ScrollingFrame")({
			Parent = env.parent,
			Size = env.UDim2.fromOffset(600, 400),
			[Fable.Children] = {
				scope:New "UIGridLayout" {},
				scope:ForEach(slots, function(_use, item, _key, slot)
					return item:New "Frame" {
						[Fable.Children] = {
							item:New "TextLabel" {
								Text = item:Computed(function(use)
									return use(slot).name
								end),
							},
							item:New "TextLabel" {
								Text = item:Computed(function(use)
									return "x" .. use(slot).count
								end),
							},
						},
					}
				end),
			},
		})

		local panelScope = nil
		local function rebuildPanel()
			if panelScope then
				panelScope:destroy()
			end
			local panel = Fable.scoped()
			panelScope = panel
			local goal = panel:Value(0)
			local shown = panel:Value("hello")
			local items = panel:Value({ "a", "b", "c", "d", "e", "f", "g", "h", "i", "j" })
			local spring = panel:Spring(goal, 20, 0.8)
			panel:New("Frame")({
				Parent = env.parent,
				Size = panel:Tween(
					panel:Computed(function(use)
						return env.UDim2.fromOffset(use(goal) * 100 + 50, 40)
					end),
					env.TweenInfo.new(0.5)
				),
				[Fable.Children] = {
					panel:New "UIScale" {
						Scale = panel:Computed(function(use)
							return 1 + use(spring) * 0.1
						end),
					},
					panel:New "TextButton" {
						Text = panel:Computed(function(use)
							return use(shown) .. "!"
						end),
						[Fable.OnEvent "Activated"] = function()
							shown:set("clicked")
						end,
					},
					panel:ForEach(items, function(_use, inner, _key, value)
						return inner:New "TextLabel" {
							Text = inner:Computed(function(use)
								return use(value)
							end),
						}
					end),
				},
			})
			goal:set(1)
		end
		rebuildPanel()

		local random = env.Random.new(12345)
		local function randomUpdate()
			local nextList = table.clone(slots:get())
			for _ = 1, CHANGED_PER_FRAME do
				local index = random:NextInteger(1, #nextList)
				local old = nextList[index]
				nextList[index] = { id = old.id, name = old.name, count = old.count + 1 }
			end
			slots:set(nextList)
		end

		local sinceStep, stepIndex = 0, 0
		local function churn(index)
			if index == 1 then
				local current = slots:get()
				local reversed = table.create(#current)
				for i = #current, 1, -1 do
					table.insert(reversed, current[i])
				end
				slots:set(reversed)
			elseif index == 2 then
				local nextList = table.clone(slots:get())
				for _ = 1, 10 do
					table.insert(nextList, newSlot())
				end
				slots:set(nextList)
			elseif index == 3 then
				local nextList = table.clone(slots:get())
				for _ = 1, 10 do
					table.remove(nextList)
				end
				slots:set(nextList)
			else
				rebuildPanel()
			end
		end

		local function sample()
			table.insert(state.samples, {
				t = clock() - state.startedAt,
				kb = collectgarbage("count"),
				instances = #env.parent:GetDescendants(),
				edges = Debug.stats.edges,
				live = Debug.stats.live,
				connections = Debug.stats.connections,
				slots = #slots:get(),
			})
		end

		local connection = env.RunService.Heartbeat:Connect(function(dt)
			if not state.running or state.paused then
				return
			end
			randomUpdate()
			sinceStep += dt
			if sinceStep >= STEP then
				sinceStep -= STEP
				stepIndex += 1
				churn((stepIndex - 1) % 4 + 1)
				if stepIndex % 4 == 0 then
					sample()
				end
			end
		end)

		-- Every PROBE seconds the updates pause for a moment and the retained memory is measured with
		-- garbage driving the collector (the lowest count seen), which is steadier than the raw numbers.
		local function probe()
			state.paused = true
			env.wait(1)
			local kb = env.harness.retainedKB(env.wait, 14, clock)
			table.insert(state.retained, { t = clock() - state.startedAt, kb = kb })
			state.paused = false
		end
		probe()
		local nextProbe = PROBE
		while state.running and clock() - state.startedAt < state.duration do
			env.wait(1)
			if
				clock() - state.startedAt >= nextProbe
				and state.duration - (clock() - state.startedAt) > 20
			then
				nextProbe += PROBE
				probe()
			end
		end
		connection:Disconnect()
		state.running = false
		probe()
		panelScope:destroy()
		scope:destroy()
		Fable.flush()
		env.wait(1)
		state.final = {
			kb = collectgarbage("count"),
			instances = #env.parent:GetDescendants(),
			edges = Debug.stats.edges,
			live = Debug.stats.live,
			connections = Debug.stats.connections,
		}
		state.finished = true
	end

	task.spawn(function()
		local ok, err = pcall(run)
		if not ok then
			state.failure = tostring(err)
			state.running = false
			state.finished = true
		end
	end)
	return state
end

function Soak.stop(state)
	state.running = false
end

-- The lowest memory in each window of `window` seconds, the slope (KB per minute) of those minima after
-- a warm-up, and whether the counters were the same at the end of every cycle after the warm-up.
function Soak.report(state)
	local lines = {}
	local samples = state.samples
	local function add(text)
		table.insert(lines, text)
	end
	add(
		string.format(
			"soak: %d samples over %.0f s of %d, %s",
			#samples,
			if samples[#samples] then samples[#samples].t else 0,
			state.duration,
			if state.failure
				then "FAILED: " .. state.failure
				elseif state.finished then "finished"
				else "running"
		)
	)
	if #samples == 0 then
		return lines
	end
	local WINDOW, WARMUP = 60, 120
	local windows = {}
	for _, s in samples do
		local index = s.t // WINDOW + 1
		windows[index] = math.min(windows[index] or math.huge, s.kb)
	end
	-- Raw lowest memory per window, for reference.
	local indexes = {}
	for index in windows do
		table.insert(indexes, index)
	end
	table.sort(indexes)
	for _, index in indexes do
		add(
			string.format(
				"  minute %4.1f: raw lowest memory %7.0f KB",
				(index - 1) * WINDOW / 60,
				windows[index]
			)
		)
	end
	-- The retained memory at the probes, and its slope over the whole run (the warm-up is the first probe).
	local points = {}
	for _, p in state.retained do
		add(string.format("  probe at %5.1f min: retained %7.0f KB", p.t / 60, p.kb))
		table.insert(points, { p.t / 60, p.kb })
	end
	local slope = nil
	if #points >= 3 then
		local n, sx, sy, sxx, sxy = #points - 1, 0, 0, 0, 0
		for i = 2, #points do -- the first probe (before the load) is the baseline, not part of the slope
			local p = points[i]
			sx += p[1]
			sy += p[2]
			sxx += p[1] * p[1]
			sxy += p[1] * p[2]
		end
		slope = (n * sxy - sx * sy) / (n * sxx - sx * sx)
	end
	local first, last = nil, samples[#samples]
	local steady = true
	for _, s in samples do
		if s.t >= WARMUP then
			first = first or s
			if
				s.edges ~= first.edges
				or s.live ~= first.live
				or s.connections ~= first.connections
				or s.instances ~= first.instances
			then
				steady = false
			end
		end
	end
	add(
		string.format(
			"slope of the retained memory (probes after the first): %s KB per minute (limit 50). Counters from %d s on.",
			if slope then string.format("%+.1f", slope) else "(not enough probes yet)",
			WARMUP
		)
	)
	add(
		string.format(
			"counters after the warm-up at the end of each cycle: edges %s, live %s, connections %s, Instances %s -> %s",
			tostring(first and first.edges),
			tostring(first and first.live),
			tostring(first and first.connections),
			tostring(first and first.instances),
			if steady then "all the same" else "NOT the same"
		)
	)
	add(string.format("last sample: %d slots, %.0f KB raw", last.slots, last.kb))
	if state.final then
		add(
			string.format(
				"after destroying everything: %.0f KB raw, Instances left %d, edges %d, live %d, connections %d",
				state.final.kb,
				state.final.instances,
				state.final.edges,
				state.final.live,
				state.final.connections
			)
		)
	end
	if state.finished and slope ~= nil then
		add(if slope < 50 and steady then "RESULT: PASS" else "RESULT: FAIL")
	end
	return lines
end

return Soak
