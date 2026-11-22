--!strict
--[=[
	`scope:New "Frame" { ... }` creates an Instance of the given class and applies the
	property table to it. See Hydrate.luau for what a property table may contain.

	The Instance is destroyed when its scope is destroyed.
]=]

local Hydrate = require(script.Parent.Hydrate)

local New = {}

function New.new(scope: any, className: string): (props: any) -> Instance
	if type(className) ~= "string" then
		error(`[Fable] scope:New expects a class name such as "Frame", got {typeof(className)}`, 2)
	end
	return function(props: any): Instance
		local ok, instance: any = (pcall :: any)(Instance.new, className)
		if not ok then
			error(
				`[Fable] Cannot create an Instance of class '{className}'. `
					.. `Check the spelling and that the class can be created: {instance}`,
				2
			)
		end
		return Hydrate.apply(scope, instance, props, true)
	end
end

return New
