--!strict
--[=[
	Import switch for the specs in `tests/engine/`.

	By default every function forwards to Jest-Lua (`JestGlobals`), so the specs run unchanged with
	Jest in the Edit datamodel. Jest-Lua needs `loadstring`, which is not available in a Play session,
	so `scripts/studio/run-engine-tests.luau` installs its own small implementation with `Testing.use`
	before it requires the specs; the same spec files then run in Play. Lune never loads this file
	(it skips `tests/engine`).

	The API is the subset the engine specs use: describe, it, beforeEach, afterEach, expect.
]=]
local ReplicatedStorage = game:GetService("ReplicatedStorage")

export type Api = {
	describe: (name: string, body: () -> ()) -> (),
	it: (name: string, body: () -> ()) -> (),
	beforeEach: (body: () -> ()) -> (),
	afterEach: (body: () -> ()) -> (),
	expect: (value: any) -> any,
}

local override: Api? = nil

local function resolve(): Api
	if override then
		return override
	end
	return (require(ReplicatedStorage.DevPackages.JestGlobals) :: any) :: Api
end

local Testing = {}

--[=[
	Replaces the implementation (pass `nil` to go back to Jest-Lua). Used by the Play runner.
]=]
function Testing.use(api: Api?)
	override = api
end

function Testing.describe(name: string, body: () -> ())
	resolve().describe(name, body)
end

function Testing.it(name: string, body: () -> ())
	resolve().it(name, body)
end

function Testing.beforeEach(body: () -> ())
	resolve().beforeEach(body)
end

function Testing.afterEach(body: () -> ())
	resolve().afterEach(body)
end

function Testing.expect(value: any): any
	return resolve().expect(value)
end

return Testing
