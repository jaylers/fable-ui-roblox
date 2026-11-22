--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Fable = require(ReplicatedStorage.Fable)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local ScopeModule = require(ReplicatedStorage.Fable.Core.Scope)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

local warnings: { string } = {}

local function warned(needle: string): boolean
	for _, message in warnings do
		if string.find(message, needle, 1, true) then
			return true
		end
	end
	return false
end

beforeEach(function()
	warnings = {}
	Debug.setWarnHandler(function(message)
		table.insert(warnings, message)
	end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
end)

describe("Scope", function()
	it("creates and destroys a scope with nothing in it", function()
		local scope = Fable.scoped()
		scope:destroy()
		expect(#warnings).toBe(0)
	end)

	it("destroys everything it created", function()
		local liveBefore = Debug.stats.live
		local scope = Fable.scoped()
		local value = scope:Value(1)
		local computed = scope:Computed(function(use)
			return use(value) + 1
		end)
		scope:Observer(computed):onChange(function() end)
		expect(Debug.stats.live).toBe(liveBefore + 3)
		scope:destroy()
		expect(Debug.stats.live).toBe(liveBefore)
		expect(Debug.stats.edges).toBe(0)
	end)

	it("cleans up in reverse order of creation", function()
		local log: { string } = {}
		local factory = ScopeModule.newFactory({
			Thing = function(scope: any, name: string)
				local object = {
					destroy = function()
						table.insert(log, name)
					end,
				}
				table.insert(scope, object)
				return object
			end,
		})
		local scope = factory()
		scope:Thing("a")
		scope:Thing("b")
		scope:Thing("c")
		scope:destroy()
		expect(log).toEqual({ "c", "b", "a" })
	end)

	it("can be destroyed twice without errors or warnings", function()
		local scope = Fable.scoped()
		scope:Value(1)
		scope:destroy()
		scope:destroy()
		expect(#warnings).toBe(0)
	end)

	it("keeps cleaning up when one cleanup errors, and warns", function()
		local log: { string } = {}
		local factory = ScopeModule.newFactory({
			Thing = function(scope: any, name: string, shouldFail: boolean)
				local object = {
					destroy = function()
						table.insert(log, name)
						if shouldFail then
							error("cleanup boom")
						end
					end,
				}
				table.insert(scope, object)
				return object
			end,
		})
		local scope = factory()
		scope:Thing("first", false)
		scope:Thing("failing", true)
		scope:Thing("last", false)
		scope:destroy()
		expect(log).toEqual({ "last", "failing", "first" })
		expect(warned("cleanup failed")).toBe(true)
	end)

	it("handles a re-entrant destroy from inside a cleanup", function()
		local factory: any
		local scope: any
		factory = ScopeModule.newFactory({
			Thing = function(owner: any)
				local object = {
					destroy = function()
						scope:destroy()
					end,
				}
				table.insert(owner, object)
				return object
			end,
		})
		scope = factory()
		scope:Thing()
		scope:destroy()
		expect(#warnings).toBe(0)
	end)

	it("warns when creating something in a destroyed scope and returns a dead object", function()
		local scope = Fable.scoped()
		scope:destroy()
		local liveBefore = Debug.stats.live
		local value = scope:Value(7)
		expect(warned("Scope:Value() was called after")).toBe(true)
		expect(Debug.stats.live).toBe(liveBefore)
		-- The returned object is already destroyed: it still reads, but warns.
		expect(value:get()).toBe(7)
		expect(warned("Value:get() was called after")).toBe(true)
	end)

	it("warns only once per destroyed object", function()
		local scope = Fable.scoped()
		local value = scope:Value(1)
		scope:destroy()
		value:get()
		value:get()
		value:set(2)
		local count = 0
		for _, message in warnings do
			if string.find(message, "was called after", 1, true) then
				count += 1
			end
		end
		expect(count).toBe(1)
	end)

	it("starts every warning with [Fable]", function()
		local scope = Fable.scoped()
		local value = scope:Value(1)
		scope:destroy()
		value:get()
		expect(string.sub(warnings[1] :: string, 1, 8)).toBe("[Fable] ")
	end)

	it("child scopes remove themselves from the parent, keeping cleanup order", function()
		local log: { string } = {}
		local factory = ScopeModule.newFactory({
			Thing = function(owner: any, name: string)
				local object = {
					destroy = function()
						table.insert(log, name)
					end,
				}
				table.insert(owner, object)
				return object
			end,
		})
		local parent: any = factory()
		parent:Thing("first")
		local children: { any } = {}
		for i = 1, 100 do
			local child = parent:_inner(true)
			child:Thing(`child{i}`)
			children[i] = child
		end
		-- Destroy 80 of the 100 children on their own: enough holes to trigger compaction.
		for i = 1, 100 do
			if i % 5 ~= 0 then
				children[i]:destroy()
			end
		end
		expect(#parent < 101).toBe(true)
		log = {}
		parent:Thing("last")
		parent:destroy()
		-- Survivors (every 5th) are destroyed in reverse creation order, between "last" and "first".
		local expected = { "last" }
		for i = 100, 1, -5 do
			table.insert(expected, `child{i}`)
		end
		table.insert(expected, "first")
		expect(log).toEqual(expected)
	end)

	it("a child scope destroyed first does not break its parent's destroy", function()
		local factory = ScopeModule.newFactory({})
		local parent: any = factory()
		local child = parent:_inner(true)
		child:destroy()
		parent:destroy()
		expect(#warnings).toBe(0)
	end)
end)
