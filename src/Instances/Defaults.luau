--!strict
--[=[
	Default property values applied by `scope:New` (never by `Hydrate`) before the user's
	own properties. A property the user passes always wins.

	Shape: `Defaults.<ClassName> = { PropertyName = value, ... }`. Defaults are keyed by the
	exact class name (no inheritance), so list each class that needs them.

	The list is intentionally empty until the project owner approves it.
]=]
local Defaults: { [string]: { [string]: any }? } = {}

return Defaults
