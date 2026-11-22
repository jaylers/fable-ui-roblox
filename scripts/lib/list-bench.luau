--!nocheck
--[=[
	List benchmark for ForEach (Milestone 5), shared by Lune (`lune run scripts/bench`) and Studio
	(`scripts/studio/bench-lists.luau`, sent with the Roblox_Studio MCP `execute_luau`).

	It returns `function(env) -> { string }`. `env` supplies what differs between the two places:

	  Fable      the library
	  newInstance function(className) -> Instance
	  parent     an Instance to put the test container in (nil is fine)
	  clock      function() -> seconds
	  runs       measured runs per case (one extra warm-up run is added)
	  size       number of items (500)
	  filter     optional: only the cases whose name contains this text

	Each case starts from a list of `size` items (or `0` / another size where noted), changes the
	state once and times "set + Fable.flush()". The same change is then applied by a hand-written
	loop that updates the same Instances the same way (by position, setting LayoutOrder and Text), so
	the comparison is fair: both do the minimum for the same result. Every item is a Frame holding a
	TextLabel (2 Instances).
]=]
return function(env)
	local Fable = env.Fable
	local clock = env.clock
	local size = env.size
	local runs = env.runs

	local function labels(count, prefix)
		local list = table.create(count)
		for i = 1, count do
			list[i] = prefix .. i
		end
		return list
	end

	local function median(samples)
		table.sort(samples)
		return samples[(#samples + 1) // 2]
	end

	local base = labels(size, "item ")
	local changed = labels(size, "changed ")
	local reversed = table.create(size)
	for i = 1, size do
		reversed[i] = base[size + 1 - i]
	end
	local swapped = table.clone(base)
	swapped[1], swapped[size] = swapped[size], swapped[1]

	-- A single operation on a list takes a tenth of a millisecond, which a hitch of the engine can double:
	-- the one-item cases do 20 in a row (each with its own set + flush) and report the time of one.
	local REPEAT = 20
	local function sequence(count, make)
		local list = {}
		for i = 1, count do
			list[i] = make(i)
		end
		return list
	end

	local cases = {
		{ name = `add {size} items to an empty list`, from = {}, to = base },
		{
			name = "add 1 item at the end (average of 20)",
			from = base,
			steps = sequence(REPEAT, function(i)
				return labels(size + i, "item ")
			end),
		},
		{
			name = "remove 1 item (the last) (average of 20)",
			from = base,
			steps = sequence(REPEAT, function(i)
				return labels(size - i, "item ")
			end),
		},
		{
			name = `remove {size // 2} items (the last half)`,
			from = base,
			to = labels(size // 2, "item "),
		},
		{ name = "reverse the list", from = base, to = reversed },
		{
			name = "swap the first and the last (average of 20)",
			from = base,
			steps = sequence(REPEAT, function(i)
				return if i % 2 == 1 then swapped else base
			end),
		},
		{ name = `change the value of all {size} items`, from = base, to = changed },
	}

	-- Fable ---------------------------------------------------------------------------------------
	local function fable(case)
		local samples = {}
		local createdItems, descendantDelta = 0, 0
		for run = 0, runs do
			local scope = Fable.scoped()
			local counter = 0
			local items = scope:Value(case.from)
			local container = scope:New "Frame" {
				Parent = env.parent,
				[Fable.Children] = scope:ForEach(items, function(_use, inner, _key, value)
					counter += 1
					return inner:New "Frame" {
						[Fable.Children] = { inner:New "TextLabel" { Text = value } },
					}
				end),
			}
			Fable.flush()
			local countBefore = counter
			local descendantsBefore = #container:GetDescendants()
			local start = clock()
			for _, target in case.steps or { case.to } do
				items:set(target)
				Fable.flush()
			end
			local elapsed = clock() - start
			if run > 0 then
				table.insert(samples, elapsed)
			end
			createdItems = counter - countBefore
			descendantDelta = #container:GetDescendants() - descendantsBefore
			scope:destroy()
		end
		return median(samples), createdItems * 2, descendantDelta
	end

	-- Hand-written equivalent ----------------------------------------------------------------------
	local function newItem(container, index, text)
		local frame = env.newInstance("Frame")
		frame.LayoutOrder = index
		local label = env.newInstance("TextLabel")
		label.Text = text
		label.Parent = frame
		frame.Parent = container
		return frame, label
	end

	local function hand(case)
		local samples = {}
		local created = 0
		for run = 0, runs do
			local container = env.newInstance("Frame")
			container.Parent = env.parent
			local frames, texts = {}, {}
			for i, text in case.from do
				frames[i], texts[i] = newItem(container, i, text)
			end
			local createdNow = 0
			local start = clock()
			for _, target in case.steps or { case.to } do
				for i = 1, math.min(#target, #frames) do
					if texts[i].Text ~= target[i] then
						texts[i].Text = target[i]
					end
				end
				for i = #frames + 1, #target do
					frames[i], texts[i] = newItem(container, i, target[i])
					createdNow += 2
				end
				for i = #frames, #target + 1, -1 do
					frames[i]:Destroy()
					frames[i] = nil
					texts[i] = nil
				end
			end
			local elapsed = clock() - start
			if run > 0 then
				table.insert(samples, elapsed)
			end
			created = createdNow
			container:Destroy()
		end
		return median(samples), created
	end

	-- Report --------------------------------------------------------------------------------------
	local lines = {
		string.format(
			"%-40s %12s %12s %7s %14s %14s",
			`list of {size} items (Frame + TextLabel each)`,
			"Fable ms",
			"by hand ms",
			"ratio",
			"created Fable",
			"created hand"
		),
	}
	for _, case in cases do
		-- `env.filter` (optional): only the cases whose name contains this text (a call has a time limit).
		if env.filter == nil or string.find(case.name, env.filter, 1, true) then
			local fableSeconds, fableCreated, delta = fable(case)
			local handSeconds, handCreated = hand(case)
			local repeats = if case.steps then #case.steps else 1
			fableSeconds, handSeconds = fableSeconds / repeats, handSeconds / repeats
			fableCreated, handCreated = fableCreated // repeats, handCreated // repeats
			delta = delta // repeats
			table.insert(
				lines,
				string.format(
					"%-40s %12.3f %12.3f %6.2fx %14d %14d%s",
					case.name,
					fableSeconds * 1000,
					handSeconds * 1000,
					fableSeconds / math.max(handSeconds, 1e-9),
					fableCreated,
					handCreated,
					if delta ~= fableCreated and delta >= 0 then `   (tree grew by {delta})` else ""
				)
			)
		end
	end
	return lines
end
