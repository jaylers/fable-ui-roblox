--!nocheck
--[=[
	Micro-benchmarks for Fable's reactive core, run on Lune.

	Usage:  lune run scripts/bench

	These numbers are for tracking regressions and spotting hot-path allocation. They
	are NOT the "within 1.5x of setting properties directly" check, which needs real
	Instances and is done in Studio (Milestone 7). The "plain table write" rows are only
	a reference for how cheap the cheapest possible operation is on this machine.
]=]

local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Loader = require("./lib/loader")

local runtime = Loader.create()
local ReplicatedStorage = runtime.game:GetService("ReplicatedStorage")
local Fable = runtime.loadModule(ReplicatedStorage.Fable)
local Debug = runtime.loadModule(ReplicatedStorage.Fable.Core.Debug)
local Scheduler = runtime.loadModule(ReplicatedStorage.Fable.Core.Scheduler)
local AnimationLoop = runtime.loadModule(ReplicatedStorage.Fable.Animation.AnimationLoop)

Debug.setWarnHandler(function() end)

local RUNS = 15

-- This script runs in plain Lune, so the Roblox datatypes it needs come from @lune/roblox.
local UDim2 = roblox.UDim2
local Vector3 = roblox.Vector3
local TweenInfo = {
	new = function(time: number, style: any)
		return {
			Time = time,
			EasingStyle = style,
			EasingDirection = roblox.Enum.EasingDirection.Out,
			RepeatCount = 0,
			Reverses = false,
			DelayTime = 0,
		}
	end,
}
local Enum = roblox.Enum

-- Runs `fn` RUNS times (after one warm-up) and returns the median seconds.
local function measure(fn)
	fn()
	local samples = {}
	for i = 1, RUNS do
		local start = os.clock()
		fn()
		samples[i] = os.clock() - start
	end
	table.sort(samples)
	return samples[(RUNS + 1) // 2]
end

local results = {}

local function report(name, seconds, operations, note)
	local perOp = seconds / operations * 1e9
	table.insert(results, {
		name = name,
		total = seconds * 1000,
		perOp = perOp,
		note = note or "",
	})
end

-- 1. plain table write (reference) -----------------------------------------------------
do
	local t = { x = 0 }
	local seconds = measure(function()
		for i = 1, 10000 do
			t.x = i
		end
	end)
	report("reference: plain table write x10,000", seconds, 10000, `(final x = {t.x})`)
end

-- 2. set x10,000, no subscribers -------------------------------------------------------
do
	local scope = Fable.scoped()
	local value = scope:Value(0)
	report(
		"Value:set x10,000 (changing, no subscribers)",
		measure(function()
			for i = 1, 10000 do
				value:set(i)
			end
		end),
		10000
	)
	report(
		"Value:set x10,000 (same value, no-op path)",
		measure(function()
			for _ = 1, 10000 do
				value:set(value:get())
			end
		end),
		10000
	)
	scope:destroy()
end

-- 3. set x10,000 with a Computed + Observer, then flush ----------------------------------
do
	local scope = Fable.scoped()
	local value = scope:Value(0)
	local doubled = scope:Computed(function(use)
		return use(value) * 2
	end)
	local callbacks = 0
	scope:Observer(doubled):onChange(function()
		callbacks += 1
	end)
	local seconds = measure(function()
		for i = 1, 10000 do
			value:set(i + callbacks)
		end
		Fable.flush()
	end)
	report(
		"Value:set x10,000 + Computed + Observer, 1 flush",
		seconds,
		10000,
		`callbacks/run = {callbacks // (RUNS + 1)}`
	)
	scope:destroy()
end

-- 4. fan-out: 1,000 Computeds from one Value ----------------------------------------------
do
	local scope = Fable.scoped()
	local base = scope:Value(0)
	local children = {}
	for i = 1, 1000 do
		children[i] = scope:Computed(function(use)
			return use(base) + i
		end)
	end
	local n = 0
	report(
		"fan-out 1,000 Computeds: set + read all (x100)",
		measure(function()
			for _ = 1, 100 do
				n += 1
				base:set(n)
				for i = 1, 1000 do
					children[i]:get()
				end
			end
		end),
		100 * 1000,
		"per Computed update"
	)
	scope:destroy()
end

-- 5. chain of 100 Computeds ---------------------------------------------------------------
do
	local scope = Fable.scoped()
	local base = scope:Value(0)
	local previous = base
	for _ = 1, 100 do
		local upstream = previous
		previous = scope:Computed(function(use)
			return use(upstream) + 1
		end)
	end
	local tip = previous
	local n = 0
	report(
		"chain of 100 Computeds: set + read tip (x1,000)",
		measure(function()
			for _ = 1, 1000 do
				n += 1
				base:set(n)
				tip:get()
			end
		end),
		1000 * 100,
		"per Computed update"
	)
	scope:destroy()
end

-- 6. 10 stacked diamonds (30 Computeds) ------------------------------------------------
do
	local scope = Fable.scoped()
	local source = scope:Value(0)
	local previous = source
	for _ = 1, 10 do
		local upstream = previous
		local left = scope:Computed(function(use)
			return use(upstream) + 1
		end)
		local right = scope:Computed(function(use)
			return use(upstream) + 2
		end)
		previous = scope:Computed(function(use)
			return use(left) + use(right)
		end)
	end
	local tip = previous
	local n = 0
	report(
		"10 stacked diamonds: set + read tip (x1,000)",
		measure(function()
			for _ = 1, 1000 do
				n += 1
				source:set(n)
				tip:get()
			end
		end),
		1000 * 30,
		"per Computed update"
	)
	scope:destroy()
end

-- 7. create + destroy 1,000 scopes ---------------------------------------------------------
do
	local edgesBefore = Debug.stats.edges
	local liveBefore = Debug.stats.live
	local seconds = measure(function()
		for i = 1, 1000 do
			local scope = Fable.scoped()
			local value = scope:Value(i)
			local doubled = scope:Computed(function(use)
				return use(value) * 2
			end)
			scope:Observer(doubled):onChange(function() end)
			value:set(i + 1)
			scope:destroy()
		end
		Fable.flush()
	end)
	report(
		"create + use + destroy 1,000 scopes (Value+Computed+Observer)",
		seconds,
		1000,
		`edges left over: {Debug.stats.edges - edgesBefore}, live left over: {Debug.stats.live - liveBefore}`
	)
end

-- 8. animations: 200 running at once, one frame at a time ------------------------------------------
-- A very long duration / far goal keeps every animation running for the whole measurement.
local function animationFrameBenchmark(name, make, note)
	local scope = Fable.scoped()
	local goal = scope:Value(make.start)
	local count = 200
	for i = 1, count do
		make.create(scope, goal, i)
	end
	goal:set(make.target)
	Fable.flush()
	local seconds = measure(function()
		for _ = 1, 100 do
			AnimationLoop.step(1 / 60)
		end
	end)
	report(name, seconds, 100 * count, note or "per animation per frame")
	scope:destroy()
end

-- The Lune TweenService is a fake. Make GetValue the cheapest possible (identity, no allocation) so
-- these numbers show Fable's own cost; the real engine call is measured in Studio (Milestone 7).
runtime.services.TweenService.GetValue = function(_, alpha)
	return alpha
end

-- Long enough to keep running through every measurement; the goals are far enough away that
-- the value changes by whole pixels every frame.
local LONG = TweenInfo.new(10000, Enum.EasingStyle.Linear)
animationFrameBenchmark("200 Tweens (number), 1 loop, step x100 frames", {
	start = 0,
	target = 1000000000,
	create = function(scope, goal)
		scope:Tween(goal, LONG)
	end,
})
animationFrameBenchmark("200 Springs (number), step x100 frames", {
	start = 0,
	target = 1e9,
	create = function(scope, goal)
		scope:Spring(goal, 0.1, 1)
	end,
})
animationFrameBenchmark("200 Tweens (UDim2), step x100 frames", {
	start = UDim2.fromOffset(0, 0),
	target = UDim2.fromOffset(1000000000, 1000000000),
	create = function(scope, goal)
		scope:Tween(goal, LONG)
	end,
}, "per animation per frame (allocates a UDim2)")
animationFrameBenchmark("200 Springs (Vector3), step x100 frames", {
	start = Vector3.new(0, 0, 0),
	target = Vector3.new(1e9, 1e9, 1e9),
	create = function(scope, goal)
		scope:Spring(goal, 0.1, 1)
	end,
})
do
	local scope = Fable.scoped()
	local goal = scope:Value(UDim2.fromOffset(0, 0))
	for _ = 1, 200 do
		scope:New "Frame" { Size = scope:Tween(goal, LONG) }
	end
	goal:set(UDim2.fromOffset(1000000000, 1000000000))
	Fable.flush()
	local writesBefore = Debug.stats.writes
	local seconds = measure(function()
		for _ = 1, 100 do
			AnimationLoop.step(1 / 60)
		end
	end)
	report(
		"200 Frames with Size bound to a Tween: frame + property write",
		seconds,
		100 * 200,
		`per Frame per frame; writes counted: {Debug.stats.writes - writesBefore}`
	)
	scope:destroy()
end

-- 9. allocation in the hot path ----------------------------------------------------------------
-- Lune only exposes collectgarbage("count"), so the collector cannot be forced or stopped.
-- Instead the heap is sampled around small chunks of operations and only growth is summed:
-- a loop that allocates nothing adds exactly ~0, while allocation shows up as growth even if
-- the collector frees some of it between chunks (so this is a lower bound).
local function allocatedKB(operation)
	local CHUNK, CHUNKS = 1000, 100
	local grown = 0
	local n = 0
	for _ = 1, CHUNKS do
		local before = collectgarbage("count")
		for _ = 1, CHUNK do
			n += 1
			operation(n)
		end
		local after = collectgarbage("count")
		if after > before then
			grown += after - before
		end
	end
	return grown
end

local allocations = {}
do
	local scope = Fable.scoped()
	local value = scope:Value(0)
	allocations["Value:set changing, no subscribers (100,000x)"] = allocatedKB(function(i)
		value:set(i)
	end)
	allocations["Value:set same value (100,000x)"] = allocatedKB(function()
		value:set(value:get())
	end)

	local doubled = scope:Computed(function(use)
		return use(value) * 2
	end)
	doubled:get()
	allocations["set + Computed:get recompute (100,000x)"] = allocatedKB(function(i)
		value:set(-i)
		doubled:get()
	end)

	scope:Observer(doubled):onChange(function() end)
	Fable.flush()
	allocations["set + Observer queued + flush (100,000x)"] = allocatedKB(function(i)
		value:set(i)
		Fable.flush()
	end)
	scope:destroy()
end

for _, kind in { "Tween", "Spring" } do
	local scope = Fable.scoped()
	local goalNumber = scope:Value(0)
	for _ = 1, 100 do
		if kind == "Tween" then
			scope:Tween(goalNumber, LONG)
		else
			scope:Spring(goalNumber, 0.1, 1)
		end
	end
	goalNumber:set(1000000000)
	Fable.flush()
	allocations[`100 {kind}s (number) stepping, 1,000 frames`] = allocatedKB(function()
		AnimationLoop.step(1 / 60)
	end)
	scope:destroy()
end

-- ForEach lists (shared with Studio: scripts/lib/list-bench.luau) -------------------------------------
local listLines = require("./lib/list-bench")({
	Fable = Fable,
	newInstance = roblox.Instance.new,
	parent = nil,
	clock = os.clock,
	runs = RUNS,
	size = 500,
})

-- Core benchmarks (shared with Studio: scripts/lib/core-bench.luau) ------------------------------------
local coreEnv = {
	Fable = Fable,
	Debug = Debug,
	harness = require("./lib/bench-harness"),
	clock = os.clock,
	newInstance = roblox.Instance.new,
	parent = nil,
	UDim2 = UDim2,
	Color3 = roblox.Color3,
	TweenInfo = TweenInfo,
	wait = function() end,
	AnimationLoop = AnimationLoop,
	runs = 7,
	updates = 10000,
	rounds = 1000,
	retainedWindow = 0,
}
local coreBench = require("./lib/core-bench")
local coreLines = coreBench.formatUpdates(coreEnv, coreBench.updates(coreEnv))

-- Report -----------------------------------------------------------------------------------------
print("")
print(string.format("%-62s %10s %12s   %s", "benchmark", "total ms", "ns/op", "note"))
print(string.rep("-", 118))
for _, r in results do
	print(string.format("%-62s %10.3f %12.1f   %s", r.name, r.total, r.perOp, r.note))
end
print("")
print("ForEach, Lune (Instances are Lune's, without layout or replication):")
for _, line in listLines do
	print("  " .. line)
end
print("")
print(
	"Benchmark 1 on Lune: state -> property, median of 7 runs of 10,000 updates (fake Instances):"
)
for _, line in coreLines do
	print("  " .. line)
end
print("")
print("hot-path heap growth (KB over 100,000 operations; ~0 means no allocation):")
local names = {}
for name in allocations do
	table.insert(names, name)
end
table.sort(names)
for _, name in names do
	print(string.format("  %-58s %10.2f KB", name, allocations[name]))
end
print("")
print(
	`pending effects left: {Scheduler.pending()}, live links: {Debug.stats.edges}, live objects: {Debug.stats.live}`
)

runtime.stop()
if Scheduler.pending() ~= 0 or Debug.stats.edges ~= 0 or Debug.stats.live ~= 0 then
	process.exit(1)
end
