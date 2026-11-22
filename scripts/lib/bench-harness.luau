--!nocheck
--[=[
	Measuring helpers shared by the benchmarks (Lune and Studio). A benchmark file receives this module
	as `env.harness`, so it needs no require of its own.

	  stats(samples)                       median, p90, min, max, cv (coefficient of variation), n
	  run(runs, setup, body, teardown?)    time `body(context)` `runs` times after one warm-up run;
	                                       `setup()` builds the context and is not timed
	  retainedKB(wait, seconds)            an estimate of the memory that is really retained
	  frameRate(signal, seconds)           frames per second of an engine signal (Studio)
	  formatTime(seconds)                  "12.3 us", "4.56 ms", ...

	Roblox lets scripts call only `collectgarbage("count")`, not a full collection, so the retained
	memory is estimated as the lowest value seen over a window of a few seconds in which garbage is
	allocated to keep the collector cycling (a finished cycle brings the count down to what is live).
]=]
local Harness = {}

function Harness.stats(samples: { number })
	local sorted = table.clone(samples)
	table.sort(sorted)
	local n = #sorted
	local sum = 0
	for _, value in sorted do
		sum += value
	end
	local mean = sum / n
	local variance = 0
	for _, value in sorted do
		variance += (value - mean) ^ 2
	end
	return {
		n = n,
		median = sorted[(n + 1) // 2],
		p90 = sorted[math.max(1, math.ceil(n * 0.9))],
		min = sorted[1],
		max = sorted[n],
		cv = if mean > 0 then math.sqrt(variance / n) / mean else 0,
	}
end

--[=[
	`clock` is os.clock. The context returned by `setup` is passed to `body` and `teardown`.
]=]
function Harness.run(clock, runs, setup, body, teardown)
	local samples = {}
	for run = 0, runs do
		local context = setup()
		local start = clock()
		body(context)
		local elapsed = clock() - start
		if teardown then
			teardown(context)
		end
		if run > 0 then
			table.insert(samples, elapsed)
		end
	end
	return Harness.stats(samples)
end

--[=[
	Like `run`, for several variants of the same operation at once: `variants` is an array of
	`{ setup = ..., body = ..., teardown = ... }`. The runs are interleaved (every round times each variant,
	in a rotating order), so a slow moment of the machine hits them all alike instead of one of them. Returns
	an array of stats in the order of `variants`.
]=]
function Harness.runMany(clock, runs, variants)
	local samples = {}
	for i = 1, #variants do
		samples[i] = {}
	end
	for run = 0, runs do
		for k = 0, #variants - 1 do
			local index = (run + k) % #variants + 1
			local variant = variants[index]
			local context = variant.setup()
			local start = clock()
			variant.body(context)
			local elapsed = clock() - start
			if variant.teardown then
				variant.teardown(context)
			end
			if run > 0 then
				table.insert(samples[index], elapsed)
			end
		end
	end
	local result = {}
	for i = 1, #variants do
		result[i] = Harness.stats(samples[i])
	end
	return result
end

function Harness.retainedKB(wait, seconds, clock)
	local lowest = math.huge
	local start = clock()
	repeat
		-- Garbage drives the collector through its cycles (about half a megabyte per step); the
		-- lowest count seen is then close to what is really live.
		local garbage = {}
		for i = 1, 4000 do
			garbage[i] = { i, i, i, i }
		end
		garbage = nil
		wait()
		lowest = math.min(lowest, collectgarbage("count"))
	until clock() - start >= seconds
	return lowest
end

--[=[
	Counts the firings of `signal` over `seconds` (the caller waits).
]=]
function Harness.frameRate(signal, seconds, wait, clock)
	local frames = 0
	local connection = signal:Connect(function()
		frames += 1
	end)
	local start = clock()
	repeat
		wait()
	until clock() - start >= seconds
	connection:Disconnect()
	return frames / (clock() - start)
end

function Harness.formatTime(seconds: number): string
	if seconds >= 1 then
		return string.format("%.2f s", seconds)
	elseif seconds >= 1e-3 then
		return string.format("%.3f ms", seconds * 1e3)
	end
	return string.format("%.2f us", seconds * 1e6)
end

return Harness
