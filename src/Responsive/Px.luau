--!strict
--[=[
	`scope:Px(value, options?)`: a state holding `value` in **real pixels on the screen**, as reference pixels
	for a `ResponsiveGui`. It is the value divided by the current scale, so after the gui's `UIScale` it
	measures `value` pixels again.

	```lua
	local textSize = scope:Px(14)                           -- 14 real pixels, on every screen
	local button = scope:Px(Vector2.new(130, 48))           -- a button of 130x48 real pixels
	local window = scope:Px(UDim2.fromOffset(900, 640))     -- 900x640 real pixels, but never beyond the screen
	local cell = scope:Px(scope:Breakpoint { Phone = 52, Desktop = 72 })   -- also fine the other way round
	```

	* `value` may be a number, a `UDim`, a `UDim2` (only its Offsets: Scales stay as they are), a `Vector2`, or
	  a state of one of those (a Value, a Computed, a `Breakpoint`, another `Px`).
	* Results are whole numbers (Offsets and TextSize are integers) and are rounded **up**, so a size you ask
	  for as a minimum (a 44 pixel button) is never below it; it can be up to one reference pixel more.
	* **Fit.** A `UDim2` or `Vector2` has two sides, and a size in real pixels is not scaled by the gui, so it
	  could be larger than the screen. By default it is shrunk, keeping its aspect ratio, until it fills at
	  most 95% of `Fable.Screen.Available` (a shrunk size is rounded down, so it cannot overflow). Options:
	  `Fit = false` turns it off, `Fit = 0.8` uses another fraction. It does nothing to numbers and UDims.
	* `Scale = state` (for a ResponsiveGui with its own ReferenceSize / MaxScale, pass its `ScaleRef`) and
	  `Available = state` replace `Fable.Screen.Scale` and `Fable.Screen.Available`.
	* It changes when the scale does (rotating, another device, a resized window), and the properties bound to
	  it are written once for that change. Nothing runs per frame.
]=]

local Computed = require(script.Parent.Parent.Core.Computed)
local Dependency = require(script.Parent.Parent.Core.Dependency)
local Screen = require(script.Parent.Screen)

local Px = {}

local DEFAULT_FIT = 0.95

-- Whole reference pixels for `real` real pixels: up (so a minimum holds) or, for a size that was
-- shrunk to fit, down (so it cannot go past the screen). The magnitude is rounded, so -5 behaves like 5.
local function toReference(real: number, scale: number, shrunk: boolean): number
	local exact = real / scale
	if shrunk then
		return if exact >= 0 then math.floor(exact) else math.ceil(exact)
	end
	return if exact >= 0 then math.ceil(exact) else math.floor(exact)
end

-- The factor (at most 1) that makes a `width` x `height` size fit in `fraction` of `available`.
local function fitFactor(
	width: number,
	height: number,
	available: Vector2,
	fraction: number
): number
	local factor = 1
	if width > 0 then
		factor = math.min(factor, fraction * available.X / width)
	end
	if height > 0 then
		factor = math.min(factor, fraction * available.Y / height)
	end
	return factor
end

local KINDS: { [string]: boolean } = { number = true, UDim = true, UDim2 = true, Vector2 = true }

local function kindOf(value: any): string
	local kind = typeof(value)
	if KINDS[kind] then
		return kind
	end
	return ""
end

function Px.new(scope: any, value: any, options: any): any
	local resolved = Dependency.peek(value)
	if kindOf(resolved) == "" then
		error(
			"[Fable] scope:Px expects a number, a UDim, a UDim2 or a Vector2 (or a state of one), "
				.. `got {typeof(resolved)}`,
			3
		)
	end
	local fit: number? = DEFAULT_FIT
	local scaleSource: any = Screen.Scale
	local availableSource: any = Screen.Available
	if options ~= nil then
		if type(options) ~= "table" then
			error("[Fable] scope:Px options must be a table such as { Fit = false }", 3)
		end
		if options.Fit == false then
			fit = nil
		elseif type(options.Fit) == "number" then
			if options.Fit <= 0 or options.Fit > 1 then
				error(
					"[Fable] scope:Px Fit must be false, true or a number above 0 and at most 1",
					3
				)
			end
			fit = options.Fit
		elseif options.Fit ~= nil and options.Fit ~= true then
			error("[Fable] scope:Px Fit must be false, true or a number above 0 and at most 1", 3)
		end
		if options.Scale ~= nil then
			scaleSource = options.Scale
		end
		if options.Available ~= nil then
			availableSource = options.Available
		end
	end

	return Computed.new(scope, function(use): any
		local read: any = use -- (the typed overloads of `use` cannot tell these apart)
		local scale: number = read(scaleSource)
		local current: any = read(value)
		local kind = typeof(current)
		if kind == "number" then
			return toReference(current, scale, false)
		elseif kind == "UDim" then
			return UDim.new(current.Scale, toReference(current.Offset, scale, false))
		elseif kind == "UDim2" then
			local x, y = current.X.Offset, current.Y.Offset
			local shrunk = false
			if fit ~= nil then
				local factor = fitFactor(x, y, read(availableSource), fit)
				if factor < 1 then
					x, y, shrunk = x * factor, y * factor, true
				end
			end
			return UDim2.new(
				current.X.Scale,
				toReference(x, scale, shrunk),
				current.Y.Scale,
				toReference(y, scale, shrunk)
			)
		elseif kind == "Vector2" then
			local x, y = current.X, current.Y
			local shrunk = false
			if fit ~= nil then
				local factor = fitFactor(x, y, read(availableSource), fit)
				if factor < 1 then
					x, y, shrunk = x * factor, y * factor, true
				end
			end
			return Vector2.new(toReference(x, scale, shrunk), toReference(y, scale, shrunk))
		end
		-- The state changed to something else: keep it visible instead of failing silently.
		error(
			`[Fable] scope:Px: the value became a {kind}; it must stay a number, UDim, UDim2 or Vector2`,
			0
		)
	end)
end

return Px
