--!strict
--[=[
	`scope:ResponsiveGui { ... }`: a ScreenGui whose content is designed in reference pixels
	(1920x1080 by default) and scaled to fit any screen.

	```lua
	local gui = scope:ResponsiveGui {
		Name = "Inventory",
		[Fable.Children] = { scope:New "Frame" { Size = UDim2.fromOffset(900, 640) } },
	}
	```

	Structure: `ScreenGui > Root (Frame, UIScale)`. The Root fills the ScreenGui exactly (it is sized
	`1 / scale` and then scaled), so `UDim2.fromScale(1, 1)` inside it is the whole available area,
	positions given as a scale mean what they say, and offsets are reference pixels. (A UIScale
	directly under the ScreenGui would shrink those scales too.) Your `Fable.Children` go into the
	Root.

	Fields (everything else is a normal ScreenGui property and is passed on):
	  * `ReferenceSize`          Vector2 (or a state), default 1920x1080
	  * `ReferenceSizePortrait`  Vector2 (or a state), default 1080x1920, used when the screen is taller than wide
	  * `MaxScale`               number (or a state), default 1.5
	  * `MinScale`              number, default 0.5: only a level for a debug warning, see below
	  * `ScaleRef`               a Value the gui keeps equal to its scale (for `scope:Px(x, { Scale = ref })`)
	  * `ScreenInsets`           default `Enum.ScreenInsets.CoreUISafeInsets` (avoids the notch and the top bar)
	  * `Parent`                 default: the LocalPlayer's PlayerGui; an error where there is no LocalPlayer

	Scale: `min(fit, MaxScale)` where `fit = min(availW / refW, availH / refH)` and the available area is
	`ScreenGui.AbsoluteSize` (it already excludes the insets). It is never above `fit`, so the content
	never overflows; `MinScale` cannot change that. It is recomputed only when the AbsoluteSize changes.

	In debug mode (`Fable.setDebug(true)`) it warns once when the scale falls below `MinScale` (suggesting a
	`Breakpoint` for a layout made for small screens), when text ends up under 12 real pixels, and, on
	touch devices, when a button is smaller than 44 real pixels.
]=]

local Binding = require(script.Parent.Parent.Instances.Binding)
local Children = require(script.Parent.Parent.Instances.Children)
local Debug = require(script.Parent.Parent.Core.Debug)
local Dependency = require(script.Parent.Parent.Core.Dependency)
local Hydrate = require(script.Parent.Parent.Instances.Hydrate)
local Observer = require(script.Parent.Parent.Core.Observer)
local Scale = require(script.Parent.Scale)
local Scheduler = require(script.Parent.Parent.Core.Scheduler)
local Screen = require(script.Parent.Screen)

local ResponsiveGui = {}

local MIN_TEXT_PIXELS = 12
local MIN_BUTTON_PIXELS = 44

local DEFAULT_REFERENCE = Scale.DEFAULT_REFERENCE
local DEFAULT_REFERENCE_PORTRAIT = Scale.DEFAULT_REFERENCE_PORTRAIT

-- Fields of the property table that are not ScreenGui properties.
local OWN_FIELDS: { [string]: boolean } = {
	ReferenceSize = true,
	ReferenceSizePortrait = true,
	MinScale = true,
	MaxScale = true,
	ScaleRef = true,
}

local function defaultParent(): Instance
	local ok, player = pcall(function()
		return game:GetService("Players").LocalPlayer
	end)
	local playerGui = if ok and player then player:FindFirstChild("PlayerGui") else nil
	if playerGui == nil then
		error(
			"[Fable] scope:ResponsiveGui needs a Parent: there is no LocalPlayer with a PlayerGui here "
				.. "(a server, or a test). Pass Parent = someInstance.",
			3
		)
	end
	return playerGui
end

local function checkVector(name: string, value: any)
	local resolved = Dependency.peek(value)
	if typeof(resolved) ~= "Vector2" or resolved.X <= 0 or resolved.Y <= 0 then
		error(
			`[Fable] ResponsiveGui {name} must be a Vector2 with positive X and Y (or a state of one)`,
			3
		)
	end
end

local function checkNumber(name: string, value: any)
	local resolved = Dependency.peek(value)
	if type(resolved) ~= "number" or resolved <= 0 then
		error(`[Fable] ResponsiveGui {name} must be a number above 0 (or a state of one)`, 3)
	end
end

-- Where the available size comes from. A ScreenGui that is not parented yet, or a test without an
-- engine, reports 0: then the size of the screen is the best guess.
local measureOverride: ((gui: Instance) -> Vector2)? = nil

--[=[
	Internal (for tests, which cannot change a real AbsoluteSize): replaces how the available size is
	read. Pass nil to go back to `ScreenGui.AbsoluteSize`.
]=]
function ResponsiveGui._setMeasure(fn: ((gui: Instance) -> Vector2)?)
	measureOverride = fn
end

local function measure(gui: Instance): Vector2
	local override = measureOverride
	if override ~= nil then
		return override(gui)
	end
	local ok, size = pcall(function()
		return (gui :: any).AbsoluteSize
	end)
	if ok and typeof(size) == "Vector2" and size.X > 0 and size.Y > 0 then
		return size
	end
	return Dependency.peek(Screen.Available)
end

-- The debug-only readability check. Returns a message, or nil if everything is fine.
local function audit(gui: Instance, scale: number): string?
	local tinyText: { string } = {}
	local smallButtons: { string } = {}
	local touch = Dependency.peek(Screen.Device)
	local checkButtons = touch == "Phone" or touch == "Tablet"
	for _, item in gui:GetDescendants() do
		if item:IsA("TextLabel") or item:IsA("TextButton") or item:IsA("TextBox") then
			local text: any = item
			if
				not text.TextScaled
				and text.TextSize * scale < MIN_TEXT_PIXELS
				and #tinyText < 4
			then
				table.insert(
					tinyText,
					`{item.Name} ({text.TextSize} x {string.format("%.2f", scale)})`
				)
			end
		end
		if checkButtons and (item:IsA("TextButton") or item:IsA("ImageButton")) then
			local size = (item :: any).AbsoluteSize
			if math.min(size.X, size.Y) < MIN_BUTTON_PIXELS and #smallButtons < 4 then
				table.insert(
					smallButtons,
					`{item.Name} ({math.floor(size.X)}x{math.floor(size.Y)} px)`
				)
			end
		end
	end
	local parts: { string } = {}
	if #tinyText > 0 then
		table.insert(
			parts,
			`text under {MIN_TEXT_PIXELS} real pixels at this scale: {table.concat(tinyText, ", ")}`
		)
	end
	if #smallButtons > 0 then
		table.insert(
			parts,
			`buttons under {MIN_BUTTON_PIXELS} real pixels: {table.concat(smallButtons, ", ")}`
		)
	end
	if #parts == 0 then
		return nil
	end
	return table.concat(parts, "; ")
		.. ". Use a Fable.Breakpoint to make these larger on small screens."
end

-- The debug-only overflow check: a direct child of the Root that reaches past the available area.
local function overflowing(gui: Instance, root: Instance): string?
	local ok, area = pcall(function()
		return (gui :: any).AbsoluteSize
	end)
	if not ok or typeof(area) ~= "Vector2" or area.X <= 0 or area.Y <= 0 then
		return nil
	end
	local origin = (gui :: any).AbsolutePosition
	local names: { string } = {}
	for _, child in root:GetChildren() do
		if child:IsA("GuiObject") and (child :: any).Visible and #names < 4 then
			local position, size =
				(child :: any).AbsolutePosition - origin, (child :: any).AbsoluteSize
			if
				position.X < -1
				or position.Y < -1
				or position.X + size.X > area.X + 1
				or position.Y + size.Y > area.Y + 1
			then
				table.insert(names, `{child.Name} ({math.floor(size.X)}x{math.floor(size.Y)} px)`)
			end
		end
	end
	if #names == 0 then
		return nil
	end
	return `{table.concat(names, ", ")} extends beyond the available area ({math.floor(area.X)}x{math.floor(
		area.Y
	)} px). ` .. "Sizes in real pixels (scope:Px) are not scaled by the gui: keep Fit on, or size it with scale values."
end

function ResponsiveGui.new(scope: any, props: any): Instance
	if type(props) ~= "table" then
		error(
			"[Fable] scope:ResponsiveGui expects a property table: scope:ResponsiveGui { ... }",
			3
		)
	end
	local parent = props.Parent
	if parent == nil then
		parent = defaultParent()
	end
	local reference: any = if props.ReferenceSize ~= nil
		then props.ReferenceSize
		else DEFAULT_REFERENCE
	local referencePortrait: any = if props.ReferenceSizePortrait ~= nil
		then props.ReferenceSizePortrait
		else DEFAULT_REFERENCE_PORTRAIT
	local maxScale: any = if props.MaxScale ~= nil then props.MaxScale else Scale.DEFAULT_MAX
	local minScale: any = if props.MinScale ~= nil then props.MinScale else 0.5
	checkVector("ReferenceSize", reference)
	checkVector("ReferenceSizePortrait", referencePortrait)
	checkNumber("MaxScale", maxScale)
	checkNumber("MinScale", minScale)

	-- The ScreenGui first, with everything the user passed except the children: the available size is
	-- only known once it is parented.
	local guiProps: { [any]: any } = {
		Name = "ResponsiveGui",
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		Parent = parent,
	}
	local userChildren: any = nil
	for key, value in props do
		if type(key) == "table" and key.kind == "Children" then
			userChildren = value
		elseif not OWN_FIELDS[key] then
			guiProps[key] = value
		end
	end
	local available: any = nil
	local gui: Instance
	guiProps[{ kind = "OnChange", name = "AbsoluteSize" }] = function()
		-- Runs from an engine signal, never inside a Computed.
		if available ~= nil then
			available:set(measure(gui))
		end
	end
	gui = scope:New "ScreenGui"(guiProps)

	available = scope:Value(measure(gui))
	local scale = scope:Computed(function(use)
		local read: any = use -- (the typed overloads of `use` cannot tell these apart)
		local size: Vector2 = read(available)
		local ref = Scale.reference(size, read(reference), read(referencePortrait))
		return Scale.compute(size, ref, read(maxScale))
	end)

	-- ScaleRef: a Value this gui keeps equal to its scale (for scope:Px with `Scale = ref`).
	local scaleRef: any = props.ScaleRef
	if scaleRef ~= nil then
		if type(scaleRef) ~= "table" or type(scaleRef.set) ~= "function" then
			error("[Fable] ResponsiveGui ScaleRef expects a Value, for example scope:Value(1)", 3)
		end
		Binding.new(scope, scale, function(binding: any, value: any)
			binding._a:set(value)
		end, scaleRef, nil, nil)
		local function publish()
			scaleRef:set(Dependency.peek(scale))
		end
		if Dependency.depth == 0 then
			publish()
		else
			-- Inside a Computed a Value cannot be set: do it at the next flush.
			Scheduler.enqueue({ _queued = true, _run = publish })
		end
	end

	local root = scope:New "Frame" {
		Name = "Root",
		BackgroundTransparency = 1,
		Size = scope:Computed(function(use)
			local inverse = 1 / use(scale)
			return UDim2.fromScale(inverse, inverse)
		end),
		[Children.key] = userChildren,
	}
	scope:New "UIScale" { Name = "Scale", Scale = scale, Parent = root }
	Hydrate.new(scope, gui)({ [Children.key] = root })

	-- Debug-only checks. They cost nothing unless Fable.setDebug(true) is on.
	local warned: { [string]: boolean } = {}
	local function check()
		if not Debug.enabled then
			return
		end
		local current = Dependency.peek(scale)
		if current < Dependency.peek(minScale) and not warned.min then
			warned.min = true
			Debug.warn(
				`ResponsiveGui '{gui.Name}' is scaled to {string.format("%.2f", current)}, below its MinScale of `
					.. `{Dependency.peek(minScale)}: the content is small on this screen. Make it fit better with a `
					.. "Fable.Breakpoint (smaller content or another layout). The scale is not raised, because "
					.. "that would overflow the screen."
			)
		end
		local message = audit(gui, current)
		if message ~= nil and not warned[message] then
			warned[message] = true
			Debug.warn(`ResponsiveGui '{gui.Name}': {message}`)
		end
		local overflow = overflowing(gui, root)
		if overflow ~= nil and not warned[overflow] then
			warned[overflow] = true
			Debug.warn(`ResponsiveGui '{gui.Name}': {overflow}`)
		end
	end
	Observer.new(scope, scale):onChange(function()
		-- Later: the new scale is written to the Instances in this flush, after this callback.
		if Debug.enabled then
			task.defer(check)
		end
	end)
	if Debug.enabled then
		task.defer(check)
	end

	return gui
end

return ResponsiveGui
