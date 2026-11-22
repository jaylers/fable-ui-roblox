--!strict
--[=[
	Internal. Warnings, debug flag and live counters.

	All warnings start with `[Fable]`. Counters are plain integers so tests and
	benchmarks can verify that nothing leaks (every link must be unlinked again).
]=]

local Debug = {
	-- When true, extra (slightly costlier) diagnostics are enabled.
	enabled = false,
	stats = {
		-- Live dependency links (source -> subscriber).
		edges = 0,
		-- Live (not destroyed) reactive objects.
		live = 0,
		-- Number of times a deferred flush was scheduled.
		defers = 0,
		-- Live engine connections made by Fable (events, property-changed, Destroying).
		connections = 0,
		-- Number of times a bound property was written to an Instance after creation.
		writes = 0,
	},
	warnHandler = nil :: ((message: string) -> ())?,
}

--[=[
	Enables or disables extra diagnostics (for example warning when `get()` is called
	inside a Computed, where it would not be tracked).
]=]
function Debug.setDebug(enabled: boolean)
	Debug.enabled = enabled
end

--[=[
	Internal. Redirects warnings (used by tests). Pass nil to restore `warn`.
]=]
function Debug.setWarnHandler(handler: ((message: string) -> ())?)
	Debug.warnHandler = handler
end

function Debug.warn(message: string)
	local full = "[Fable] " .. message
	local handler = Debug.warnHandler
	if handler then
		handler(full)
	else
		warn(full)
	end
end

--[=[
	Returns "source:line" for a function, for use in warnings.
]=]
function Debug.describe(callback: (...any) -> ...any): string
	local source, line = debug.info(callback, "sl")
	return `{source}:{line}`
end

--[=[
	Warns once per destroyed object that it was used after `destroy`.
]=]
function Debug.warnDead(object: any, className: string, action: string)
	if rawget(object, "_warned") then
		return
	end
	rawset(object, "_warned", true)
	Debug.warn(
		`{className}:{action}() was called after the {className} was destroyed. `
			.. "Its scope has been destroyed; do not keep using objects after their scope is gone."
	)
end

--[=[
	Turns `object` into a "dead" object: its methods are replaced by `methods`, which
	warn when called. Costs nothing for live objects, because only destroyed objects
	get the replacement metatable.
]=]
local deadMetatables: { [any]: any } = setmetatable({}, { __mode = "k" }) :: any

function Debug.markDead(object: any, methods: { [string]: any })
	object._dead = true
	Debug.stats.live -= 1
	-- One metatable per set of dead methods, not one per dead object.
	local metatable = deadMetatables[methods]
	if metatable == nil then
		metatable = { __index = methods }
		deadMetatables[methods] = metatable
	end
	setmetatable(object, metatable)
end

return Debug
