--!strict
--[=[
	Default property values applied by `scope:New` (never by `Hydrate`) before the user's
	own properties. A property the user passes always wins.

	Shape: `Defaults.<ClassName> = { PropertyName = value, ... }`. Defaults are keyed by the
	exact class name (no inheritance), so each class that needs them is listed.

	Only structural and behavioural defaults live here, never colours, fonts or sizes (that is
	for the future theme system). The list was approved by the project owner and each engine
	default it replaces was checked in Roblox Studio; see docs/instances.md.
]=]

local guiRoot = {
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
}

local Defaults: { [string]: { [string]: any }? } = {
	ScreenGui = guiRoot,
	BillboardGui = guiRoot,
	SurfaceGui = guiRoot,

	Frame = { BorderSizePixel = 0 },
	ScrollingFrame = { BorderSizePixel = 0 },
	ViewportFrame = { BorderSizePixel = 0 },
	CanvasGroup = { BorderSizePixel = 0 },
	ImageLabel = { BorderSizePixel = 0 },

	TextLabel = { BorderSizePixel = 0, Text = "" },
	TextButton = { BorderSizePixel = 0, AutoButtonColor = false, Text = "" },
	TextBox = { BorderSizePixel = 0, ClearTextOnFocus = false },
	ImageButton = { BorderSizePixel = 0, AutoButtonColor = false },
}

return Defaults
