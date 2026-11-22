--!strict
--[=[
	Compile-time test: only analysed (luau-lsp), never run. Makes sure scope:ForEach type-checks with
	arrays, dictionaries, states and plain values.
]=]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Fable = require(ReplicatedStorage.Fable)

local scope = Fable.scoped()
local names = scope:Value({ "a", "b" })
local stock = scope:Value({ sword = 1, shield = 2 })

local fromArray: Fable.ForEach = scope:ForEach(names, function(_use, inner, key, value)
	local _position: any = key
	return inner:New "TextLabel" { Text = value }
end)

local fromDictionary: Fable.ForEach = scope:ForEach(stock, function(_use, inner, key, value)
	local _name: any = key
	return inner:New "TextLabel" {
		Text = inner:Computed(function(use)
			return `{key}: {use(value)}`
		end),
	}
end)

local fromPlain: Fable.ForEach = scope:ForEach({ 1, 2, 3 }, function(_use, inner, _key, value)
	return { inner:New "UICorner" {}, inner:New "TextLabel" { Text = value } }
end)

local _container: Instance = scope:New "Frame" {
	[Fable.Children] = fromArray,
}
local _container2: Instance = scope:New "Frame" {
	[Fable.Children] = { scope:New "UIListLayout" {}, fromDictionary, fromPlain } :: { any },
}
