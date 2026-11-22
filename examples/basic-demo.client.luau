--!strict
--[[
	Fable basic demo
	================

	A small dark UI built with Fable (no responsive scaling yet):

	  * a counter with  -1 / +1 / Reset  buttons (hover colours are Tweens)
	  * a button that opens and closes the window (a Spring scales it, a Tween fades it)
	  * text labels that follow state (a Computed that reads the counter)
	  * a "details" panel that pops in when the count reaches 5 (a Computed that builds an Instance,
	    plus a Spring and a Tween for the pop-in)

	Animation follows the player's "Reduce motion" setting: when it is on, every Tween and Spring
	jumps straight to its end value (nothing to do here; Fable.setRespectReducedMotion(false)
	would turn that off).

	How to run it
	-------------
	Put this file in StarterPlayer > StarterPlayerScripts as a LocalScript and press Play.
	Fable must be a ModuleScript named `Fable` in ReplicatedStorage.

	Read it top to bottom: state first, then small helper functions, then the UI tree.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

ReplicatedStorage:WaitForChild("Fable") -- make sure it has replicated before requiring it
local Fable = require(ReplicatedStorage.Fable)
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

--------------------------------------------------------------------------------
-- 1. The scope
--------------------------------------------------------------------------------
-- A scope owns everything created through it (states, Instances, connections).
-- Destroying it at the end cleans all of that up.
local scope = Fable.scoped()

--------------------------------------------------------------------------------
-- 2. Style (a plain table of colours; nothing special)
--------------------------------------------------------------------------------
local COLORS = {
	panel = Color3.fromRGB(30, 33, 41),
	panelStroke = Color3.fromRGB(58, 63, 78),
	card = Color3.fromRGB(40, 44, 55),
	button = Color3.fromRGB(52, 57, 72),
	buttonHover = Color3.fromRGB(68, 74, 94),
	accent = Color3.fromRGB(94, 129, 244),
	accentHover = Color3.fromRGB(116, 148, 255),
	text = Color3.fromRGB(236, 239, 247),
	textMuted = Color3.fromRGB(150, 157, 176),
}

--------------------------------------------------------------------------------
-- 3. State
--------------------------------------------------------------------------------
-- A Value holds something that can change. `set` changes it; reading is `get()`.
local count = scope:Value(0)
local windowOpen = scope:Value(true)

-- A Computed is derived from other states. Inside it, read states with `use(...)`:
-- that is what tells Fable "recompute me when this changes". It only runs when needed
-- and only when something it read has really changed.
local countText = scope:Computed(function(use)
	return tostring(use(count))
end)

local summaryText = scope:Computed(function(use)
	local n = use(count)
	local parity = if n % 2 == 0 then "even" else "odd"
	return `The count is {parity}. Double: {n * 2}.`
end)

local launcherText = scope:Computed(function(use)
	return if use(windowOpen) then "Close window" else "Open window"
end)

local launcherHint = scope:Computed(function(use)
	return if use(windowOpen) then "The window is open" else "The window is closed"
end)

local hasDetails = scope:Computed(function(use)
	return use(count) >= 5
end)

--------------------------------------------------------------------------------
-- 3b. Animation
--------------------------------------------------------------------------------
-- scope:Tween(goal, info) is a state that eases towards `goal`; scope:Spring(goal, speed, damping)
-- is one that follows it like a spring. Both start at the goal's current value and only move when
-- the goal changes. Bind them to properties like any other state. They all share one frame loop.
local FADE = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local HOVER = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- The window: fades (Tween) and scales (Spring, damping below 1 gives a small overshoot).
local windowFade = scope:Tween(
	scope:Computed(function(use)
		return if use(windowOpen) then 0 else 1
	end),
	FADE
)
local windowScale = scope:Spring(
	scope:Computed(function(use)
		return if use(windowOpen) then 1 else 0.92
	end),
	24,
	0.8
)
-- Hidden for real once it has faded out, so it cannot be clicked or take part in layout.
local windowVisible = scope:Computed(function(use)
	return use(windowFade) < 1
end)

-- The details panel: fades in and pops up a little when it appears.
local detailsFade = scope:Tween(
	scope:Computed(function(use)
		return if use(hasDetails) then 0 else 1
	end),
	FADE
)
local detailsScale = scope:Spring(
	scope:Computed(function(use)
		return if use(hasDetails) then 1 else 0.85
	end),
	28,
	0.7
)

--------------------------------------------------------------------------------
-- 4. Small building blocks
--------------------------------------------------------------------------------
-- `scope:New "ClassName" { ... }` creates an Instance. Plain values set a property;
-- a state (Value/Computed) is applied now and kept in sync afterwards.
local function Corner(radius: number)
	return scope:New "UICorner" { CornerRadius = UDim.new(0, radius) }
end

local function Label(props: { [string]: any })
	-- Fable sets no colours or fonts for you, so a label spells out what it needs.
	local properties: { [any]: any } = {
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextColor3 = COLORS.text,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
	for key, value in props do
		properties[key] = value
	end
	return scope:New("TextLabel")(properties)
end

-- A button with a hover effect. `hovered` is its own little piece of state, the wanted colour is
-- a Computed that follows it, and a Tween eases the real colour towards that.
local function Button(
	props: {
		name: string,
		text: any, -- a string, or a state holding one
		width: number,
		onClick: () -> (),
		accent: boolean?,
	}
)
	local hovered = scope:Value(false)
	local normal = if props.accent then COLORS.accent else COLORS.button
	local hover = if props.accent then COLORS.accentHover else COLORS.buttonHover

	return scope:New "TextButton" {
		Name = props.name,
		Size = UDim2.fromOffset(props.width, 40),
		-- The colour the button should have, eased: moving the mouse in and out fades it.
		BackgroundColor3 = scope:Tween(
			scope:Computed(function(use)
				return if use(hovered) then hover else normal
			end),
			HOVER
		),
		Font = Enum.Font.GothamMedium,
		Text = props.text,
		TextColor3 = COLORS.text,
		TextSize = 16,

		-- Events: a key built with Fable.OnEvent, and a function as the value.
		[Fable.OnEvent "Activated"] = props.onClick,
		[Fable.OnEvent "MouseEnter"] = function()
			hovered:set(true)
		end,
		[Fable.OnEvent "MouseLeave"] = function()
			hovered:set(false)
		end,

		[Fable.Children] = { Corner(8) },
	}
end

--------------------------------------------------------------------------------
-- 5. The "details" panel
--------------------------------------------------------------------------------
-- A Computed can return an Instance (or nothing). To create Instances inside a Computed,
-- take the second parameter, `inner`: a scope that belongs to this run of the Computed.
-- When the Computed runs again, Fable destroys what the previous run made in `inner`,
-- so nothing leaks. Returning nil means "nothing to show".
--
-- `hasDetails` (section 3) says whether the panel exists; the window uses it to hide the empty
-- slot so the window shrinks instead of keeping room for a panel that is not there.
local details = scope:Computed(function(use, inner): Instance?
	local n = use(count)
	if n < 5 then
		return nil
	end

	return inner:New "TextLabel" {
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundColor3 = COLORS.card,
		BackgroundTransparency = detailsFade, -- starts invisible, fades in
		Font = Enum.Font.GothamMedium,
		Text = `Nice, you counted up to {n}!`,
		TextColor3 = COLORS.accentHover,
		TextSize = 16,
		TextTransparency = detailsFade,
		[Fable.Children] = {
			inner:New "UICorner" { CornerRadius = UDim.new(0, 8) },
			-- The pop: this spring (section 3b) scales the panel up as it appears.
			inner:New "UIScale" { Scale = detailsScale },
		},
	}
end)

--------------------------------------------------------------------------------
-- 6. The window
--------------------------------------------------------------------------------
-- Children can be an Instance, an array, a dictionary (the key becomes the Name),
-- or a state holding any of those. Fable numbers the children of an array for you, so the
-- children of an array get LayoutOrder = their position automatically (unless you set one).
--
-- The window is a CanvasGroup so that the whole thing (text, strokes, children) can fade as one with
-- GroupTransparency. A CanvasGroup draws its content into an offscreen texture, which costs memory
-- and can make text slightly blurry, so use one only where a group fade is really needed.
local window = scope:New "CanvasGroup" {
	Name = "Window",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.45),
	-- Fixed width, and the height follows the content (AutomaticSize), so the window grows
	-- and shrinks as the details panel comes and goes. Its UIPadding is included.
	Size = UDim2.fromOffset(440, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundColor3 = COLORS.panel,
	GroupTransparency = windowFade,
	Visible = windowVisible,

	[Fable.Children] = {
		Corner(14),
		scope:New "UIStroke" { Color = COLORS.panelStroke, Thickness = 1 },
		scope:New "UIPadding" {
			PaddingTop = UDim.new(0, 20),
			PaddingBottom = UDim.new(0, 20),
			PaddingLeft = UDim.new(0, 20),
			PaddingRight = UDim.new(0, 20),
		},
		scope:New "UIListLayout" {
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 12),
		},
		-- Scales the whole window around its centre (the spring from section 3b).
		scope:New "UIScale" { Scale = windowScale },

		Label {
			Size = UDim2.new(1, 0, 0, 28),
			Font = Enum.Font.GothamBold,
			Text = "Fable demo",
			TextSize = 22,
		},
		Label {
			Size = UDim2.new(1, 0, 0, 64),
			Font = Enum.Font.GothamBold,
			Text = countText, -- a Computed: the label updates by itself
			TextSize = 56,
			TextXAlignment = Enum.TextXAlignment.Center,
		},
		Label {
			Size = UDim2.new(1, 0, 0, 22),
			Text = summaryText,
			TextColor3 = COLORS.textMuted,
			TextXAlignment = Enum.TextXAlignment.Center,
		},

		scope:New "Frame" {
			Name = "Buttons",
			Size = UDim2.new(1, 0, 0, 40),
			BackgroundTransparency = 1,
			[Fable.Children] = {
				scope:New "UIListLayout" {
					FillDirection = Enum.FillDirection.Horizontal,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 10),
				},
				Button {
					name = "Minus",
					text = "-1",
					width = 120,
					onClick = function()
						count:set(count:get() - 1)
					end,
				},
				Button {
					name = "Plus",
					text = "+1",
					width = 120,
					accent = true,
					onClick = function()
						count:set(count:get() + 1)
					end,
				},
				Button {
					name = "Reset",
					text = "Reset",
					width = 120,
					onClick = function()
						count:set(0)
					end,
				},
			},
		},

		-- The Computed from section 5 is the *only* child here, so it can be given directly.
		-- Hidden (and so skipped by the layout) while there is nothing in it.
		scope:New "Frame" {
			Name = "Details",
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Visible = hasDetails,
			[Fable.Children] = details,
		},
	},
}

--------------------------------------------------------------------------------
-- 7. The launcher button and the ScreenGui
--------------------------------------------------------------------------------
local launcher = scope:New "Frame" {
	Name = "Launcher",
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -24),
	Size = UDim2.fromOffset(200, 70),
	BackgroundTransparency = 1,

	[Fable.Children] = {
		scope:New "UIListLayout" {
			SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, 6),
		},
		Button {
			name = "Toggle",
			text = launcherText, -- text can be a state too
			width = 200,
			accent = true,
			onClick = function()
				windowOpen:set(not windowOpen:get())
			end,
		},
		Label {
			Size = UDim2.fromOffset(200, 20),
			Text = launcherHint,
			TextColor3 = COLORS.textMuted,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Center,
		},
	},
}

-- ScreenGui gets ResetOnSpawn = false and Sibling ZIndexBehavior from Fable's defaults.
-- `Parent` is always applied last, so the finished tree is attached in one go.
scope:New "ScreenGui" {
	Name = "FableBasicDemo",
	Parent = playerGui,
	[Fable.Children] = { window, launcher },
}

--------------------------------------------------------------------------------
-- 8. Cleanup
--------------------------------------------------------------------------------
-- If this script is removed, destroy the scope: the ScreenGui, every state and every
-- connection made above go away together.
script.Destroying:Connect(function()
	scope:destroy()
end)
