--!strict
--[[
	Fable inventory stress test
	===========================

	500 inventory slots (a grid inside a ScrollingFrame, 5 Instances per slot) built with
	`scope:ForEach`, while the numbers keep changing:

	  * every update changes the count of 50 random slots (the other 450 are not touched);
	  * you choose how often it updates: every frame, 10 times a second, or off, so you can compare;
	  * "Reverse order" moves every slot's value one way or the other (the Instances stay);
	  * "+10 slots" / "-10 slots" add and remove slots at the end.

	The panel shows the frame rate, the number of Instances in this UI, the update rate and how many
	slots changed per second. The expected result: with updates off the FPS is your baseline; with
	updates on, the FPS should barely move, because only the changed slots write to their labels.

	How to run it
	-------------
	In the Rojo dev project (`dev.project.json`) this script is already in StarterPlayerScripts, in place
	of the basic demo. Press Play. Or put this file in StarterPlayer > StarterPlayerScripts yourself with
	Fable as a ModuleScript named `Fable` in ReplicatedStorage.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

ReplicatedStorage:WaitForChild("Fable")
local Fable = require(ReplicatedStorage.Fable)
local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

local scope = Fable.scoped()

--------------------------------------------------------------------------------
-- Style
--------------------------------------------------------------------------------
local COLORS = {
	panel = Color3.fromRGB(30, 33, 41),
	panelStroke = Color3.fromRGB(58, 63, 78),
	slot = Color3.fromRGB(40, 44, 55),
	button = Color3.fromRGB(52, 57, 72),
	buttonOn = Color3.fromRGB(94, 129, 244),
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
local FONT = Enum.Font.GothamMedium

--------------------------------------------------------------------------------
-- State
--------------------------------------------------------------------------------
type Slot = { id: number, name: string, count: number, rarity: number }

local NAMES = { "Sword", "Shield", "Potion", "Arrow", "Gem", "Scroll", "Key", "Ore" }
local CHANGED_PER_UPDATE = 50

local nextId = 0
local function newSlot(): Slot
	nextId += 1
	return {
		id = nextId,
		name = NAMES[(nextId - 1) % #NAMES + 1],
		count = math.random(1, 99),
		rarity = math.random(1, #RARITY),
	}
end

local initial: { Slot } = {}
for _ = 1, 500 do
	table.insert(initial, newSlot())
end

local slots = scope:Value(initial)
-- "frame" (every frame), "10hz" (10 times a second) or "off".
local rate = scope:Value("frame")

-- Shown in the panel.
local fpsText = scope:Value("FPS: -")
local instancesText = scope:Value("Instances: -")
local updatesText = scope:Value("Updates: -")

--------------------------------------------------------------------------------
-- Changing the data. A Value only notices a *new* table, so each change clones the array and
-- replaces the slots that changed with new tables (the other 450 slots keep theirs: unchanged
-- values are skipped by ForEach, so those slots do no work at all).
--------------------------------------------------------------------------------
local function randomUpdate()
	local current = slots:get()
	local nextList = table.clone(current)
	for _ = 1, math.min(CHANGED_PER_UPDATE, #nextList) do
		local index = math.random(1, #nextList)
		local old = nextList[index]
		nextList[index] =
			{ id = old.id, name = old.name, count = old.count + 1, rarity = old.rarity }
	end
	slots:set(nextList)
end

local function reverseOrder()
	local current = slots:get()
	local nextList = table.create(#current)
	for i = #current, 1, -1 do
		table.insert(nextList, current[i])
	end
	slots:set(nextList)
end

local function addSlots(amount: number)
	local nextList = table.clone(slots:get())
	for _ = 1, amount do
		table.insert(nextList, newSlot())
	end
	slots:set(nextList)
end

local function removeSlots(amount: number)
	local nextList = table.clone(slots:get())
	for _ = 1, math.min(amount, #nextList) do
		table.remove(nextList)
	end
	slots:set(nextList)
end

--------------------------------------------------------------------------------
-- UI pieces
--------------------------------------------------------------------------------
local function modeButton(label: string, mode: string)
	return scope:New "TextButton" {
		Size = UDim2.fromOffset(110, 30),
		Text = label,
		Font = FONT,
		TextSize = 14,
		TextColor3 = COLORS.text,
		BackgroundColor3 = scope:Computed(function(use)
			return if use(rate) == mode then COLORS.buttonOn else COLORS.button
		end),
		[Fable.OnEvent "Activated"] = function()
			rate:set(mode)
		end,
		[Fable.Children] = { scope:New "UICorner" { CornerRadius = UDim.new(0, 8) } },
	}
end

local function actionButton(label: string, action: () -> ())
	return scope:New "TextButton" {
		Size = UDim2.fromOffset(110, 30),
		Text = label,
		Font = FONT,
		TextSize = 14,
		TextColor3 = COLORS.text,
		BackgroundColor3 = COLORS.button,
		[Fable.OnEvent "Activated"] = action,
		[Fable.Children] = { scope:New "UICorner" { CornerRadius = UDim.new(0, 8) } },
	}
end

local function infoLabel(text: any)
	return scope:New "TextLabel" {
		Size = UDim2.fromOffset(190, 20),
		BackgroundTransparency = 1,
		Font = FONT,
		TextSize = 14,
		TextColor3 = COLORS.textMuted,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = text,
	}
end

local function row(children: { any })
	return scope:New "Frame" {
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		[Fable.Children] = {
			scope:New "UIListLayout" {
				FillDirection = Enum.FillDirection.Horizontal,
				Padding = UDim.new(0, 8),
				SortOrder = Enum.SortOrder.LayoutOrder,
			},
			children,
		} :: { any },
	}
end

-- One slot. The callback runs once per slot; `slot` is a state holding that slot's current data,
-- and only the Computeds that read it update when it changes.
local slotList = scope:ForEach(slots, function(_use, item, _key, slot)
	return item:New "Frame" {
		BackgroundColor3 = COLORS.slot,
		[Fable.Children] = {
			item:New "UICorner" { CornerRadius = UDim.new(0, 8) },
			item:New "UIStroke" {
				Thickness = 2,
				Color = item:Computed(function(use)
					return RARITY[use(slot).rarity]
				end),
			},
			item:New "TextLabel" {
				Size = UDim2.new(1, 0, 0, 20),
				Position = UDim2.fromOffset(0, 6),
				BackgroundTransparency = 1,
				Font = FONT,
				TextSize = 13,
				TextColor3 = COLORS.text,
				Text = item:Computed(function(use)
					return use(slot).name
				end),
			},
			item:New "TextLabel" {
				Size = UDim2.new(1, 0, 0, 20),
				Position = UDim2.new(0, 0, 1, -26),
				BackgroundTransparency = 1,
				Font = FONT,
				TextSize = 15,
				TextColor3 = COLORS.text,
				Text = item:Computed(function(use)
					return `x{use(slot).count}`
				end),
			},
		},
	}
end)

--------------------------------------------------------------------------------
-- The UI tree
--------------------------------------------------------------------------------
local gui = scope:New "ScreenGui" {
	Name = "FableInventoryStress",
	IgnoreGuiInset = true,
	Parent = playerGui,

	[Fable.Children] = {
		scope:New "Frame" {
			Position = UDim2.fromOffset(20, 20),
			Size = UDim2.fromOffset(660, 640),
			BackgroundColor3 = COLORS.panel,
			[Fable.Children] = {
				scope:New "UICorner" { CornerRadius = UDim.new(0, 14) },
				scope:New "UIStroke" { Color = COLORS.panelStroke, Thickness = 1 },
				scope:New "UIPadding" {
					PaddingTop = UDim.new(0, 14),
					PaddingBottom = UDim.new(0, 14),
					PaddingLeft = UDim.new(0, 14),
					PaddingRight = UDim.new(0, 14),
				},
				scope:New "UIListLayout" {
					Padding = UDim.new(0, 8),
					SortOrder = Enum.SortOrder.LayoutOrder,
				},
				scope:New "TextLabel" {
					Size = UDim2.new(1, 0, 0, 26),
					BackgroundTransparency = 1,
					Font = Enum.Font.GothamBold,
					TextSize = 20,
					TextColor3 = COLORS.text,
					TextXAlignment = Enum.TextXAlignment.Left,
					Text = "Inventory stress test: 500 slots",
				},
				row({ infoLabel(fpsText), infoLabel(instancesText), infoLabel(updatesText) }),
				row({
					modeButton("Every frame", "frame"),
					modeButton("10 / second", "10hz"),
					modeButton("Off", "off"),
				}),
				row({
					actionButton("Reverse order", reverseOrder),
					actionButton("+10 slots", function()
						addSlots(10)
					end),
					actionButton("-10 slots", function()
						removeSlots(10)
					end),
				}),
				scope:New "ScrollingFrame" {
					Size = UDim2.new(1, 0, 1, -140),
					BackgroundTransparency = 1,
					BorderSizePixel = 0,
					ScrollBarThickness = 6,
					CanvasSize = UDim2.new(),
					AutomaticCanvasSize = Enum.AutomaticSize.Y,
					[Fable.Children] = {
						scope:New "UIGridLayout" {
							CellSize = UDim2.fromOffset(68, 68),
							CellPadding = UDim2.fromOffset(6, 6),
							SortOrder = Enum.SortOrder.LayoutOrder,
						},
						slotList,
					} :: { any },
				},
			},
		},
	},
}

--------------------------------------------------------------------------------
-- The update loop and the readout (one Heartbeat connection for both)
--------------------------------------------------------------------------------
local sinceUpdate = 0
local updatesThisSecond = 0
local frames = 0
local elapsed = 0
local readoutAge = 0

local connection = RunService.Heartbeat:Connect(function(dt)
	local mode = rate:get()
	if mode == "frame" then
		randomUpdate()
		updatesThisSecond += 1
	elseif mode == "10hz" then
		sinceUpdate += dt
		if sinceUpdate >= 0.1 then
			sinceUpdate -= 0.1
			randomUpdate()
			updatesThisSecond += 1
		end
	end

	frames += 1
	elapsed += dt
	if elapsed >= 0.5 then
		fpsText:set(string.format("FPS: %.0f", frames / elapsed))
		frames = 0
		elapsed = 0
	end
	readoutAge += dt
	if readoutAge >= 1 then
		updatesText:set(
			string.format(
				"Updates: %d/s, %d slots/s",
				updatesThisSecond,
				updatesThisSecond * CHANGED_PER_UPDATE
			)
		)
		instancesText:set(`Instances: {#gui:GetDescendants()}`)
		updatesThisSecond = 0
		readoutAge -= 1
	end
end)

script.Destroying:Connect(function()
	connection:Disconnect()
	scope:destroy()
end)
