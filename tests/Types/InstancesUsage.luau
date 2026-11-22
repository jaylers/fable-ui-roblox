--!strict
--[=[
	Compile-time test: only analysed (luau-lsp), never run. Makes sure New/Hydrate/OnEvent/
	OnChange/Ref/Children and the Computed scope parameter type-check.
]=]
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Fable = require(ReplicatedStorage.Fable)

local scope = Fable.scoped()
local button = scope:Value(nil :: Instance?)
local text = scope:Value("Hi")

local frame: Instance = scope:New("Frame")({
	Size = UDim2.fromOffset(100, 50),
	[Fable.Ref] = button,
	[Fable.OnEvent("Activated")] = function() end,
	[Fable.OnChange("AbsoluteSize")] = function(size: Vector2)
		local _width: number = size.X
	end,
	[Fable.Children] = {
		scope:New("UICorner")({ CornerRadius = UDim.new(0, 12) }),
		Label = scope:New("TextLabel")({ Text = text }),
	},
})

local hydrated: Instance = scope:Hydrate(frame)({ Name = text })

local view = scope:Computed(function(use, inner)
	return inner:New("Frame")({ Name = use(text) })
end)
local viewInstance: Instance = view:get()

local plain = scope:Computed(function(use)
	return use(text) .. "!"
end)
local plainText: string = plain:get()

-- The call syntax used throughout the spec and the docs:
local spec: Instance = scope:New "Frame" { Name = "Spec" }
local specHydrated: Instance = scope:Hydrate(spec) { Visible = true }

local key: Fable.SpecialKey = Fable.OnEvent("MouseButton1Click")
scope:destroy()

return {
	hydrated = hydrated,
	spec = specHydrated,
	viewInstance = viewInstance,
	plainText = plainText,
	key = key,
}
