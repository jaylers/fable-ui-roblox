--!strict
--[=[
	Compile-time test: this file is only analysed (luau-lsp), never run. It makes sure
	the public core API type-checks and infers useful types for autocomplete.
]=]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Fable = require(ReplicatedStorage.Fable)

local scope = Fable.scoped()
local coins = scope:Value(100)
local name = scope:Value("Ana")

local label = scope:Computed(function(use)
	return `{use(name)}: {use(coins)}`
end)

local doubled = scope:Computed(function(use)
	return use(coins) * 2
end)

-- Inference checks: each line must type-check, so these assert the inferred types.
local labelText: string = label:get()
local doubledNumber: number = doubled:get()
local coinsNumber: number = coins:get()
coins:set(5)

local peeked: number = Fable.peek(coins)
local peekedPlain: string = Fable.peek("plain")
local peekedComputed: string = Fable.peek(label)

local observer = scope:Observer(coins)
local disconnect = observer:onChange(function(newValue: number, oldValue: number)
	local _delta: number = newValue - oldValue
end)
disconnect()

Fable.flush()
Fable.setDebug(true)
scope:destroy()

return {
	labelText = labelText,
	doubledNumber = doubledNumber,
	coinsNumber = coinsNumber,
	peeked = peeked,
	peekedPlain = peekedPlain,
	peekedComputed = peekedComputed,
}
