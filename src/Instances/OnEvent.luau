--!strict
--[=[
	`Fable.OnEvent "Activated"` creates a key for a property table that connects a handler
	to an Instance event:

	```lua
	scope:New "TextButton" {
		[Fable.OnEvent "Activated"] = function() print("clicked") end,
	}
	```

	Every call returns a new key, so several handlers can listen to the same event. The
	connection is disconnected when the Instance's scope is destroyed.
]=]
local function OnEvent(eventName: string)
	if type(eventName) ~= "string" then
		error('[Fable] Fable.OnEvent expects an event name such as "Activated"', 2)
	end
	return { kind = "OnEvent", name = eventName }
end

return OnEvent
