--!strict
--[[
	Fable hello counter
	===================

	The smallest useful Fable UI: a button that counts clicks. This is the program of
	docs/getting-started.md.

	How to run it
	-------------
	Put this file in StarterPlayer > StarterPlayerScripts as a LocalScript, with Fable as a ModuleScript
	named `Fable` in ReplicatedStorage, and press Play. In the Rojo dev project it is already there (disabled;
	enable it in the Explorer and turn the other demos off, or they share the screen).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fable = require(ReplicatedStorage:WaitForChild("Fable"))

local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
local scope = Fable.scoped()

local clicks = scope:Value(0)

scope:New "ScreenGui" {
	Name = "HelloCounter",
	Parent = playerGui,
	[Fable.Children] = {
		scope:New "TextButton" {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(240, 60),
			Text = scope:Computed(function(use)
				return `Clicked {use(clicks)} times`
			end),
			[Fable.OnEvent "Activated"] = function()
				clicks:set(clicks:get() + 1)
			end,
		},
	},
}
