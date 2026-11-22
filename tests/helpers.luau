--!strict
--[=[
	Helpers for tests that run both on Lune (with fake engine signals) and in Studio.

	Lune cannot hook `Instance:Destroy()` or property writes, so the engine events that
	normally happen by themselves (`Destroying`, `GetPropertyChangedSignal`) are fired here
	when running on Lune. In Studio the engine fires them and these helpers just do the real thing.
]=]

local helpers = {}

--[=[
	True when running on Lune (where signals are fakes with an extra `Fire`).
]=]
function helpers.isLune(): boolean
	local event = Instance.new("BindableEvent")
	local ok, fire = pcall(function()
		return (event.Event :: any).Fire
	end)
	event:Destroy()
	return ok and fire ~= nil
end

local lune = helpers.isLune()

--[=[
	Destroys an Instance the way the engine does (including firing `Destroying` for it and
	its descendants on Lune).
]=]
function helpers.destroy(instance: Instance)
	if lune then
		local descendants = instance:GetDescendants()
		for _, descendant in descendants do
			((descendant :: any).Destroying :: any):Fire()
		end
		((instance :: any).Destroying :: any):Fire()
	end
	instance:Destroy()
end

--[=[
	Sets a property and, on Lune, reports the change like the engine would.
]=]
function helpers.setAndNotify(instance: Instance, property: string, value: any)
	(instance :: any)[property] = value
	if lune then
		(instance:GetPropertyChangedSignal(property) :: any):Fire()
	end
end

return helpers
