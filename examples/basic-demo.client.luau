--!strict
--[[
	Fable basic demo
	================

	A small dark UI built only with what Fable has today (no animation, no responsive scaling):

	  * a counter with  -1 / +1 / Reset  buttons
	  * a button that opens and closes the window
	  * text labels that follow state (a Computed that reads the counter)
	  * a "details" panel that appears when the count reaches 5 (a Computed that builds an Instance)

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

-- A button with a hover effect. `hovered` is its own little piece of state, and the
-- background colour is a Computed that follows it.
local function Button(
	props: {
		name: string,
		text: any, -- a string, or a state holding one
		width: number,
		onClick: () -> (),
		accent: boolean?,
		layoutOrder: number?,
	}
)
	local hovered = scope:Value(false)
	local normal = if props.accent then COLORS.accent else COLORS.button
	local hover = if props.accent then COLORS.accentHover else COLORS.buttonHover

	return scope:New "TextButton" {
		Name = props.name,
		LayoutOrder = props.layoutOrder or 0,
		Size = UDim2.fromOffset(props.width, 40),
		BackgroundColor3 = scope:Computed(function(use)
			return if use(hovered) then hover else normal
		end),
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
-- `hasDetails` says whether the panel exists; the window uses it to hide the empty slot so
-- the window shrinks instead of keeping room for a panel that is not there.
local hasDetails = scope:Computed(function(use)
	return use(count) >= 5
end)

local details = scope:Computed(function(use, inner): Instance?
	local n = use(count)
	if n < 5 then
		return nil
	end

	return inner:New "TextLabel" {
		Size = UDim2.new(1, 0, 0, 44),
		BackgroundColor3 = COLORS.card,
		Font = Enum.Font.GothamMedium,
		Text = `Nice, you counted up to {n}!`,
		TextColor3 = COLORS.accentHover,
		TextSize = 16,
		[Fable.Children] = { inner:New "UICorner" { CornerRadius = UDim.new(0, 8) } },
	}
end)

--------------------------------------------------------------------------------
-- 6. The window
--------------------------------------------------------------------------------
-- Children can be an Instance, an array, a dictionary (the key becomes the Name),
-- or a state holding any of those. Sibling order is not managed by Fable, so the
-- layout uses explicit LayoutOrder values.
local window = scope:New "Frame" {
	Name = "Window",
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.45),
	-- Fixed width, and the height follows the content (AutomaticSize), so the window grows
	-- and shrinks as the details panel comes and goes. Its UIPadding is included.
	Size = UDim2.fromOffset(440, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundColor3 = COLORS.panel,
	Visible = windowOpen, -- bound to the Value: change it and the window shows or hides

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

		Label {
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, 28),
			Font = Enum.Font.GothamBold,
			Text = "Fable demo",
			TextSize = 22,
		},
		Label {
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 64),
			Font = Enum.Font.GothamBold,
			Text = countText, -- a Computed: the label updates by itself
			TextSize = 56,
			TextXAlignment = Enum.TextXAlignment.Center,
		},
		Label {
			LayoutOrder = 3,
			Size = UDim2.new(1, 0, 0, 22),
			Text = summaryText,
			TextColor3 = COLORS.textMuted,
			TextXAlignment = Enum.TextXAlignment.Center,
		},

		scope:New "Frame" {
			Name = "Buttons",
			LayoutOrder = 4,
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
					layoutOrder = 1,
					text = "-1",
					width = 120,
					onClick = function()
						count:set(count:get() - 1)
					end,
				},
				Button {
					name = "Plus",
					layoutOrder = 2,
					text = "+1",
					width = 120,
					accent = true,
					onClick = function()
						count:set(count:get() + 1)
					end,
				},
				Button {
					name = "Reset",
					layoutOrder = 3,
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
			LayoutOrder = 5,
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
			layoutOrder = 1,
			text = launcherText, -- text can be a state too
			width = 200,
			accent = true,
			onClick = function()
				windowOpen:set(not windowOpen:get())
			end,
		},
		Label {
			LayoutOrder = 2,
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
