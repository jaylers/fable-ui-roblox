--!strict
--[=[
	`Fable.OnChange "AbsoluteSize"` creates a key for a property table that calls a handler
	with the new value whenever the property changes:

	```lua
	scope:New "Frame" {
		[Fable.OnChange "AbsoluteSize"] = function(size) print(size) end,
	}
	```

	The handler runs synchronously when the engine reports the change. The connection is
	disconnected when the Instance's scope is destroyed.
]=]
local function OnChange(propertyName: string)
	if type(propertyName) ~= "string" then
		error('[Fable] Fable.OnChange expects a property name such as "AbsoluteSize"', 2)
	end
	return { kind = "OnChange", name = propertyName }
end

return OnChange
