-- Runs the engine specs (`*.spec` modules under a `engine` folder of ReplicatedStorage.Tests) in the
-- current datamodel WITHOUT Jest-Lua, and returns a summary ending in "RESULT: PASSED" or
-- "RESULT: FAILED".
--
-- Why: Jest-Lua needs `loadstring`, which does not exist in a Play session, so the normal runner
-- (run-tests.luau) only works in Edit. This runner has its own tiny describe/it/expect, installed into
-- `tests/engine/Testing.luau` before the specs are required. See docs/testing.md.
--
-- Rojo syncs this file as the module `ReplicatedStorage.Benchmarks.EngineRunner`. Send, with the
-- Roblox_Studio MCP tool `execute_luau` (datamodel_type "Client" during Play):
--
--     return require(game.ReplicatedStorage.Benchmarks.EngineRunner)(nil)
--
-- The argument is a filter: only specs whose name contains that text run (nil = all engine specs).
-- `require` caches the module for the Play session, so after changing this file start a new session.
--
-- What it supports (add to MATCHERS / the functions below only when a spec needs more):
--   describe, it, beforeEach, afterEach (hooks of every enclosing describe, as in Jest),
--   expect(x).toBe / .toEqual, each also behind `.never`.
local TEST_TIMEOUT_SECONDS = 30

return function(FILTER: string?): string
	local RS = game:GetService("ReplicatedStorage")
	local Testing = require(RS.Tests.engine.Testing)

	-- Matchers ----------------------------------------------------------------------------------------

	local function show(value: any): string
		if type(value) == "string" then
			return string.format("%q", value)
		end
		return tostring(value)
	end

	local function deepEqual(a: any, b: any): boolean
		if a == b then
			return true
		end
		if type(a) ~= "table" or type(b) ~= "table" then
			return false
		end
		for key, value in a do
			if not deepEqual(value, b[key]) then
				return false
			end
		end
		for key in b do
			if a[key] == nil then
				return false
			end
		end
		return true
	end

	-- Each matcher returns whether `actual` satisfies it, and a description for the failure message.
	local MATCHERS: { [string]: (actual: any, expected: any) -> (boolean, string) } = {
		toBe = function(actual, expected)
			return actual == expected, `to be {show(expected)}`
		end,
		toEqual = function(actual, expected)
			return deepEqual(actual, expected), `to equal {show(expected)}`
		end,
	}

	local function expect(actual: any): any
		local function build(negate: boolean): { [string]: any }
			local matchers: { [string]: any } = {}
			for name, matcher in MATCHERS do
				matchers[name] = function(expected: any)
					local pass, description = matcher(actual, expected)
					if pass == negate then
						error(
							`expected {show(actual)} {if negate then "not " else ""}{description}`,
							2
						)
					end
				end
			end
			return matchers
		end
		local positive = build(false)
		positive.never = build(true)
		return positive
	end

	-- Test tree -----------------------------------------------------------------------------------------

	type Node = {
		name: string,
		parent: Node?,
		before: { () -> () },
		after: { () -> () },
		items: { any }, -- Node or Test, in registration order
	}
	type Test = { name: string, body: () -> (), parent: Node }

	local function newNode(name: string, parent: Node?): Node
		return { name = name, parent = parent, before = {}, after = {}, items = {} }
	end

	local currentSpec: Node = newNode("", nil)
	local current: Node = currentSpec

	local api: Testing.Api = {
		describe = function(name, body)
			local node = newNode(name, current)
			table.insert(current.items, node)
			local previous = current
			current = node
			body()
			current = previous
		end,
		it = function(name, body)
			table.insert(current.items, { name = name, body = body, parent = current } :: Test)
		end,
		beforeEach = function(body)
			table.insert(current.before, body)
		end,
		afterEach = function(body)
			table.insert(current.after, body)
		end,
		expect = expect,
	}

	local function fullName(test: Test): string
		local parts = { test.name }
		local node: Node? = test.parent
		while node do
			if node.name ~= "" then
				table.insert(parts, 1, node.name)
			end
			node = node.parent
		end
		return table.concat(parts, " ")
	end

	-- Runs `body` as its own thread so a test that yields (task.wait) works and a hung one times out.
	local function runGuarded(body: () -> ()): string?
		local done = false
		local failure: string? = nil
		local thread = task.spawn(function()
			local ok, err = pcall(body)
			if not ok then
				failure = tostring(err)
			end
			done = true
		end)
		local start = os.clock()
		while not done and os.clock() - start < TEST_TIMEOUT_SECONDS do
			task.wait()
		end
		if not done then
			task.cancel(thread)
			return `timed out after {TEST_TIMEOUT_SECONDS}s`
		end
		return failure
	end

	local function runTest(test: Test): string?
		local chain: { Node } = {}
		local node: Node? = test.parent
		while node do
			table.insert(chain, 1, node)
			node = node.parent
		end
		for _, scope in chain do
			for _, hook in scope.before do
				local failure = runGuarded(hook)
				if failure then
					return "beforeEach: " .. failure
				end
			end
		end
		local failure = runGuarded(test.body)
		for i = #chain, 1, -1 do
			for _, hook in chain[i].after do
				local hookFailure = runGuarded(hook)
				if hookFailure and not failure then
					failure = "afterEach: " .. hookFailure
				end
			end
		end
		return failure
	end

	local function collect(node: Node, out: { Test })
		for _, item in node.items do
			if item.items then
				collect(item, out)
			else
				table.insert(out, item)
			end
		end
	end

	-- Find and load the specs ---------------------------------------------------------------------------

	local function underEngineFolder(instance: Instance): boolean
		local ancestor = instance.Parent
		while ancestor and ancestor ~= RS.Tests.Parent do
			if ancestor.Name == "engine" then
				return true
			end
			ancestor = ancestor.Parent
		end
		return false
	end

	local specs: { ModuleScript } = {}
	for _, descendant in RS.Tests:GetDescendants() do
		if
			descendant:IsA("ModuleScript")
			and descendant.Name:match("%.spec$")
			and underEngineFolder(descendant)
			and (FILTER == nil or descendant.Name:find(FILTER, 1, true))
		then
			table.insert(specs, descendant)
		end
	end
	table.sort(specs, function(a, b)
		return a:GetFullName() < b:GetFullName()
	end)

	local lines: { string } = {}
	local suitesFailed = 0
	local tests: { Test } = {}
	Testing.use(api)
	for _, spec in specs do
		currentSpec = newNode(spec.Name, nil)
		current = currentSpec
		-- Require a fresh copy next to the original (so `script.Parent.X` still works): `require` caches the
		-- result of a module, and a cached module would not register its tests again on a second run.
		local copy = spec:Clone()
		copy.Parent = spec.Parent
		local ok, err = pcall(require, copy)
		copy:Destroy()
		-- Jest specs return nothing, which `require` reports after the module body (the describe/it
		-- calls) has already run; that one message is not a failure.
		if not ok and tostring(err):find("did not return exactly one value", 1, true) then
			ok = true
		end
		local before = #tests
		if ok then
			collect(currentSpec, tests)
		end
		if not ok then
			suitesFailed += 1
			table.insert(lines, `SUITE ERROR {spec.Name}: {tostring(err):sub(1, 300)}`)
		elseif #tests == before then
			suitesFailed += 1
			table.insert(lines, `SUITE ERROR {spec.Name}: registered no tests`)
		end
	end
	Testing.use(nil)

	-- Run -----------------------------------------------------------------------------------------------

	local passed, failed = 0, 0
	local frames = 0
	local started = os.clock()
	local frameConnection = game:GetService("RunService").RenderStepped:Connect(function()
		frames += 1
	end)
	Testing.use(api)
	for _, test in tests do
		local failure = runTest(test)
		if failure then
			failed += 1
			table.insert(lines, `FAIL {fullName(test)} :: {failure:gsub("\n", " "):sub(1, 260)}`)
		else
			passed += 1
		end
	end
	Testing.use(nil)
	frameConnection:Disconnect()

	local header = string.format(
		"specs=%d (load errors=%d) | tests passed=%d failed=%d total=%d | RenderStepped %.1f/s over %.1fs",
		#specs,
		suitesFailed,
		passed,
		failed,
		passed + failed,
		frames / math.max(os.clock() - started, 1e-3),
		os.clock() - started
	)
	table.insert(lines, 1, header)
	if #specs == 0 then
		table.insert(
			lines,
			"NO SPECS FOUND (is `rojo serve` connected? filter: " .. tostring(FILTER) .. ")"
		)
		table.insert(lines, "RESULT: FAILED")
	elseif failed > 0 or suitesFailed > 0 then
		table.insert(lines, "RESULT: FAILED")
	else
		table.insert(lines, "RESULT: PASSED")
	end
	return table.concat(lines, "\n")
end
