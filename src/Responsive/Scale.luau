--!strict
--[=[
	Internal. The scale rule of `ResponsiveGui`, as pure functions.

	The scale is how many real pixels one reference pixel is: `fit` is the largest scale at which the
	whole reference area still fits the available area, and the scale is never above it ("not
	overflowing the screen" beats everything). `MaxScale` can only lower it further. There is no floor:
	a floor above `fit` would overflow, so `MinScale` is only a warning level (see ResponsiveGui.luau).
]=]

local Scale = {}

-- What `ResponsiveGui` uses unless told otherwise (also the basis of `Fable.Screen.Scale`).
Scale.DEFAULT_REFERENCE = Vector2.new(1920, 1080)
Scale.DEFAULT_REFERENCE_PORTRAIT = Vector2.new(1080, 1920)
Scale.DEFAULT_MAX = 1.5

-- A scale of 0 would hide everything and a window that is not measured yet has no size.
local SMALLEST = 0.01

--[=[
	The largest scale at which `reference` fits inside `available`, keeping the aspect ratio.
]=]
function Scale.fit(available: Vector2, reference: Vector2): number
	return math.min(available.X / reference.X, available.Y / reference.Y)
end

--[=[
	`min(fit, maxScale)`, but never below a tiny positive number.
]=]
function Scale.compute(available: Vector2, reference: Vector2, maxScale: number): number
	local fit = Scale.fit(available, reference)
	return math.max(math.min(fit, maxScale), SMALLEST)
end

--[=[
	Picks the reference size for the orientation of `available` (taller than wide is Portrait).
]=]
function Scale.reference(available: Vector2, landscape: Vector2, portrait: Vector2): Vector2
	return if available.X < available.Y then portrait else landscape
end

return Scale
