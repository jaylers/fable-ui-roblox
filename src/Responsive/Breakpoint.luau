--!strict
--[=[
	`scope:Breakpoint { Phone = ..., Tablet = ..., Desktop = ..., Console = ... }`: a state whose value
	depends on `Fable.Screen.Device`. Bind it to any property, or read it with `use(...)`.

	```lua
	local columns = scope:Breakpoint { Phone = 4, Tablet = 6, Desktop = 8 }
	scope:New "UIGridLayout" { FillDirectionMaxCells = columns }
	```

	A value may itself be a state (`Phone = scope:Px(52)`): the Breakpoint reads through it and follows it, so
	both `scope:Px(scope:Breakpoint { ... })` and `scope:Breakpoint { Phone = scope:Px(...) }` work. (The
	price: a state can never be the *value* of a Breakpoint, it is always read.)

	A device you do not list uses the nearest one you did, going along Phone, Tablet, Desktop, Console;
	if two are equally near, the smaller device wins (the safer choice on a small screen). The fallbacks
	are worked out once, so a change of device costs one table read and allocates nothing.
]=]

local Computed = require(script.Parent.Parent.Core.Computed)
local Screen = require(script.Parent.Screen)

local Breakpoint = {}

local ORDER: { string } = { "Phone", "Tablet", "Desktop", "Console" }

--[=[
	Internal (public for tests). For every device, the key of `values` to use for it.
]=]
function Breakpoint.resolve(values: { [string]: any }): { [string]: any }
	local resolved: { [string]: any } = {}
	for index, device in ORDER do
		local bestKey: string? = nil
		local bestDistance = math.huge
		for otherIndex, other in ORDER do
			if values[other] ~= nil then
				local distance = math.abs(otherIndex - index)
				-- `<` keeps the first (smaller) device when two are equally near.
				if distance < bestDistance then
					bestDistance = distance
					bestKey = other
				end
			end
		end
		resolved[device] = if bestKey ~= nil then values[bestKey] else nil
	end
	return resolved
end

function Breakpoint.new(scope: any, values: any): any
	if type(values) ~= "table" then
		error("[Fable] scope:Breakpoint expects a table such as { Phone = ..., Desktop = ... }", 3)
	end
	local count = 0
	for key in values do
		if not table.find(ORDER, key) then
			error(
				`[Fable] scope:Breakpoint: '{tostring(key)}' is not a device. Use Phone, Tablet, Desktop or Console.`,
				3
			)
		end
		count += 1
	end
	if count == 0 then
		error("[Fable] scope:Breakpoint needs a value for at least one device", 3)
	end
	local resolved = Breakpoint.resolve(values)
	return Computed.new(scope, function(use)
		local value = resolved[use(Screen.Device)]
		-- A value that is itself a state (a Px, a Value, another Breakpoint) is read through, and the
		-- Breakpoint then follows it too.
		if type(value) == "table" and value._isState then
			local read: any = use
			return read(value)
		end
		return value
	end)
end

return Breakpoint
