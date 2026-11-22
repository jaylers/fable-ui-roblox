--!strict
--[[
	Fable responsive inventory
	==========================

	One inventory window that lays itself out differently on a computer, a tablet and a phone.

	How it works
	------------
	* `scope:ResponsiveGui` scales a 1920x1080 canvas to the screen. It never overflows: on a phone the
	  whole canvas is scaled down to about 0.3, so things get *small* unless you make them bigger
	  for that device.
	* `scope:Breakpoint { Phone = ..., Tablet = ..., Desktop = ... }` is how you make them bigger:
	  it is a state that follows `Fable.Screen.Device`, and every number below that differs per
	  device comes from one. The sizes are chosen so that, after scaling, text is at least 12 real
	  pixels and buttons at least 44 (that is the rule the framework warns about in debug mode).
	* Desktop and tablet dock the details panel on the right of the grid. On a phone there is no room,
	  so the details open as a drawer over the grid instead.

	How to run it
	-------------
	In the Rojo dev project (`dev.project.json`) this script is already in StarterPlayerScripts. Press
	Play, and try other devices with the Studio Device Simulator (Test tab). Or put this file in
	StarterPlayer > StarterPlayerScripts yourself, with Fable as a ModuleScript named `Fable` in
	ReplicatedStorage.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

ReplicatedStorage:WaitForChild("Fable")
local Fable = require(ReplicatedStorage.Fable)

local scope = Fable.scoped()
local Screen = Fable.Screen

--------------------------------------------------------------------------------
-- Style
--------------------------------------------------------------------------------
local COLORS = {
	panel = Color3.fromRGB(30, 33, 41),
	panelStroke = Color3.fromRGB(58, 63, 78),
	slot = Color3.fromRGB(40, 44, 55),
	slotSelected = Color3.fromRGB(62, 72, 110),
	button = Color3.fromRGB(52, 57, 72),
	accent = Color3.fromRGB(94, 129, 244),
	text = Color3.fromRGB(236, 239, 247),
	textMuted = Color3.fromRGB(150, 157, 176),
}
local RARITY = {
	Color3.fromRGB(120, 126, 145), -- common
	Color3.fromRGB(88, 190, 120), -- uncommon
	Color3.fromRGB(94, 150, 244), -- rare
	Color3.fromRGB(190, 110, 240), -- epic
	Color3.fromRGB(245, 180, 70), -- legendary
}
local RARITY_NAMES = { "Common", "Uncommon", "Rare", "Epic", "Legendary" }
local FONT = Enum.Font.GothamMedium

--------------------------------------------------------------------------------
-- Everything that differs per device, in reference pixels (the 1920x1080 canvas).
-- The numbers are big on purpose on small screens: a phone shows the canvas at about 0.3, so 192 reference
-- pixels are about 50 real ones (a finger-sized button) and 52 are about 14 (readable text).
--------------------------------------------------------------------------------
local windowSize = scope:Breakpoint {
	Phone = UDim2.fromOffset(1800, 1000),
	Tablet = UDim2.fromOffset(1560, 900),
	Desktop = UDim2.fromOffset(900, 640),
}
-- The scale depends on the screen, not only on the device: a 1080p desktop shows the canvas at 0.945
-- (the top bar takes 58 px), a 1366x768 laptop at 0.657, a tablet at 0.53 to 0.72, a phone at 0.26 to
-- 0.31 (less when the top bar is taller). The numbers below are chosen for the smallest scale of each device in the test matrix, so text
-- stays at least 12 real pixels and buttons at least 44 (it is bigger than needed on big screens).
local headerHeight = scope:Breakpoint { Phone = 210, Tablet = 120, Desktop = 94 }
local titleSize = scope:Breakpoint { Phone = 68, Tablet = 40, Desktop = 30 }
local bodySize = scope:Breakpoint { Phone = 52, Tablet = 28, Desktop = 20 }
local buttonWidth = scope:Breakpoint { Phone = 440, Tablet = 240, Desktop = 150 }
local buttonHeight = scope:Breakpoint { Phone = 192, Tablet = 90, Desktop = 72 }
local cellSize = scope:Breakpoint { Phone = 192, Tablet = 110, Desktop = 90 }
local gap = scope:Breakpoint { Phone = 14, Tablet = 10, Desktop = 8 }
local margin = scope:Breakpoint { Phone = 30, Tablet = 24, Desktop = 16 }
local detailWidth = scope:Breakpoint { Phone = 760, Tablet = 520, Desktop = 280 }
-- On a phone the details are a drawer over the grid; elsewhere they are docked beside it.
local docked = scope:Breakpoint { Phone = false, Tablet = true, Desktop = true }

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
type Item = { name: string, count: number, rarity: number }

local NAMES = { "Sword", "Shield", "Potion", "Arrow", "Gem", "Scroll", "Key", "Ore" }
local function newItem(index: number): Item
	return {
		name = NAMES[(index - 1) % #NAMES + 1],
		count = 1 + (index * 7) % 40,
		rarity = (index * 3) % 5 + 1,
	}
end

local initial: { Item } = {}
for index = 1, 48 do
	table.insert(initial, newItem(index))
end

local items = scope:Value(initial)
local selected = scope:Value(nil :: number?)

local function sortItems()
	local list = table.clone(items:get())
	table.sort(list, function(a, b)
		return if a.count ~= b.count then a.count > b.count else a.name < b.name
	end)
	items:set(list)
end

local function addItem()
	local list = table.clone(items:get())
	table.insert(list, newItem(#list + 1))
	items:set(list)
end

--------------------------------------------------------------------------------
-- Pieces
--------------------------------------------------------------------------------
local function button(label: string, onClick: () -> ())
	return scope:New "TextButton" {
		Size = scope:Computed(function(use)
			return UDim2.fromOffset(use(buttonWidth), use(buttonHeight))
		end),
		Text = label,
		Font = FONT,
		TextSize = bodySize,
		TextColor3 = COLORS.text,
		BackgroundColor3 = COLORS.button,
		[Fable.OnEvent "Activated"] = onClick,
		[Fable.Children] = { scope:New "UICorner" { CornerRadius = UDim.new(0, 8) } },
	}
end

local function label(text: any, size: any, color: Color3, bold: boolean?, boxSize: any?)
	return scope:New "TextLabel" {
		Size = boxSize,
		BackgroundTransparency = 1,
		Font = if bold then Enum.Font.GothamBold else FONT,
		TextSize = size,
		TextColor3 = color,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		Text = text,
	}
end

-- One slot of the grid. `item` is a state holding that slot's data (see ForEach).
local slotList = scope:ForEach(items, function(_use, slotScope, index, item)
	return slotScope:New "TextButton" {
		BackgroundColor3 = slotScope:Computed(function(use)
			return if use(selected) == index then COLORS.slotSelected else COLORS.slot
		end),
		Font = FONT,
		TextSize = bodySize,
		TextColor3 = COLORS.text,
		Text = slotScope:Computed(function(use)
			local data = use(item)
			return `{data.name}\nx{data.count}`
		end),
		[Fable.OnEvent "Activated"] = function()
			selected:set(index)
		end,
		[Fable.Children] = {
			slotScope:New "UICorner" { CornerRadius = UDim.new(0, 8) },
			slotScope:New "UIStroke" {
				-- Border only: on a TextButton a stroke would otherwise outline the text as well.
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
				Thickness = 2,
				Color = slotScope:Computed(function(use)
					return RARITY[use(item).rarity]
				end),
			},
		},
	}
end)

-- The details of the selected item, as text.
local detailText = scope:Computed(function(use)
	local index = use(selected)
	local list = use(items)
	local item = if index then list[index] else nil
	if item == nil then
		return "Select a slot."
	end
	return `{item.name}\nAmount: {item.count}\nRarity: {RARITY_NAMES[item.rarity]}`
end)

local screenText = scope:Computed(function(use)
	local size = use(Screen.Size)
	local insets = use(Screen.SafeInsets)
	return `{use(Screen.Device)} {math.floor(size.X)}x{math.floor(size.Y)} {use(Screen.Orientation)}`
		.. `\nsafe T{insets.Top} L{insets.Left} B{insets.Bottom} R{insets.Right}`
end)

local detailsPanel = scope:New "Frame" {
	Name = "Details",
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.fromScale(1, 0),
	BackgroundColor3 = COLORS.slot,
	-- Docked: a column on the right, as tall as the body. Drawer (phone): same place, over the grid, and
	-- only while something is selected.
	Size = scope:Computed(function(use)
		return UDim2.new(0, use(detailWidth), 1, 0)
	end),
	Visible = scope:Computed(function(use)
		return use(docked) or use(selected) ~= nil
	end),
	ZIndex = 5,
	[Fable.Children] = {
		scope:New "UICorner" { CornerRadius = UDim.new(0, 10) },
		scope:New "UIPadding" {
			PaddingTop = scope:Computed(function(use)
				return UDim.new(0, use(margin))
			end),
			PaddingLeft = scope:Computed(function(use)
				return UDim.new(0, use(margin))
			end),
			PaddingRight = scope:Computed(function(use)
				return UDim.new(0, use(margin))
			end),
			PaddingBottom = scope:Computed(function(use)
				return UDim.new(0, use(margin))
			end),
		},
		scope:New "UIListLayout" {
			Padding = scope:Computed(function(use)
				return UDim.new(0, use(gap))
			end),
			SortOrder = Enum.SortOrder.LayoutOrder,
		},
		label(detailText, bodySize, COLORS.text, false, UDim2.fromScale(1, 0.45)),
		label(screenText, bodySize, COLORS.textMuted, false, UDim2.fromScale(1, 0.3)),
		button("Close", function()
			selected:set(nil)
		end),
	} :: { any },
}

local gridArea = scope:New "ScrollingFrame" {
	Name = "Grid",
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ScrollBarThickness = 6,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	-- Docked: leave room for the details panel. Phone: the whole body (the drawer covers part of it).
	Size = scope:Computed(function(use)
		if use(docked) then
			return UDim2.new(1, -(use(detailWidth) + use(gap)), 1, 0)
		end
		return UDim2.fromScale(1, 1)
	end),
	[Fable.Children] = {
		scope:New "UIGridLayout" {
			SortOrder = Enum.SortOrder.LayoutOrder,
			CellSize = scope:Computed(function(use)
				return UDim2.fromOffset(use(cellSize), use(cellSize))
			end),
			CellPadding = scope:Computed(function(use)
				return UDim2.fromOffset(use(gap), use(gap))
			end),
		},
		slotList,
	} :: { any },
}

local body = scope:New "Frame" {
	Name = "Body",
	BackgroundTransparency = 1,
	Position = scope:Computed(function(use)
		return UDim2.fromOffset(use(margin), use(headerHeight) + use(margin))
	end),
	Size = scope:Computed(function(use)
		local inset = use(margin) * 2
		return UDim2.new(1, -inset, 1, -(use(headerHeight) + inset))
	end),
	[Fable.Children] = { gridArea, detailsPanel } :: { any },
}

local header = scope:New "Frame" {
	Name = "Header",
	BackgroundTransparency = 1,
	Size = scope:Computed(function(use)
		return UDim2.new(1, 0, 0, use(headerHeight))
	end),
	[Fable.Children] = {
		scope:New "UIPadding" {
			PaddingLeft = scope:Computed(function(use)
				return UDim.new(0, use(margin))
			end),
			PaddingRight = scope:Computed(function(use)
				return UDim.new(0, use(margin))
			end),
		},
		scope:New "UIListLayout" {
			FillDirection = Enum.FillDirection.Horizontal,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = scope:Computed(function(use)
				return UDim.new(0, use(gap))
			end),
		},
		label(
			"Inventory",
			titleSize,
			COLORS.text,
			true,
			scope:Computed(function(use)
				local taken = use(buttonWidth) * 2 + use(gap) * 2 + use(margin) * 2
				return UDim2.new(1, -taken, 0, use(buttonHeight))
			end)
		),
		button("Sort", sortItems),
		button("Add", addItem),
	} :: { any },
}

--------------------------------------------------------------------------------
-- The window, inside a ResponsiveGui
--------------------------------------------------------------------------------
scope:ResponsiveGui {
	Name = "ResponsiveInventory",
	[Fable.Children] = {
		scope:New "Frame" {
			Name = "Window",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = windowSize,
			BackgroundColor3 = COLORS.panel,
			[Fable.Children] = {
				scope:New "UICorner" { CornerRadius = UDim.new(0, 14) },
				scope:New "UIStroke" { Color = COLORS.panelStroke, Thickness = 1 },
				header,
				body,
			} :: { any },
		},
	},
}

script.Destroying:Connect(function()
	scope:destroy()
end)
