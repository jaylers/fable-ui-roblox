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
	Lets deferred engine signals run. The engine delivers signals such as `Destroying`,
	property-changed and BindableEvent.Event after the current thread yields (deferred signal
	behaviour), so code that reacts to them can only be observed after a yield.
]=]
function helpers.settle()
	task.wait()
end

--[=[
	Destroys an Instance the way the engine does (including firing `Destroying` for it and
	its descendants on Lune), then waits for the deferred `Destroying` handlers to run.
	Pass `false` as the second argument to skip the wait (call `helpers.settle()` later).
]=]
function helpers.destroy(instance: Instance, wait: boolean?)
	if lune then
		local descendants = instance:GetDescendants()
		for _, descendant in descendants do
			((descendant :: any).Destroying :: any):Fire()
		end
		((instance :: any).Destroying :: any):Fire()
	end
	instance:Destroy()
	if wait ~= false then
		helpers.settle()
	end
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
