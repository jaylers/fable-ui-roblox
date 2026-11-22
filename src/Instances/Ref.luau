--!strict
--[=[
	`Fable.Ref` is a key for a property table. Its value must be a `Value`; Fable sets it to
	the Instance once the Instance is built, and back to `nil` when the Instance's scope is
	destroyed (if it still holds that Instance):

	```lua
	local button = scope:Value(nil :: Instance?)
	scope:New "TextButton" { [Fable.Ref] = button }
	```

	Not allowed inside a Computed callback (it sets a Value).
]=]
return { kind = "Ref" }
