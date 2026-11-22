--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)
local helpers = require(ReplicatedStorage.Tests.helpers)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

-- Children arrays that mix Instances, states and nested arrays are not one Luau array type;
-- this builds them with a loose type.
local function list(...: any): any
	return { ... }
end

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
	Fable.flush()
end)

local function names(parent: Instance): { string }
	local result = {}
	for _, child in parent:GetChildren() do
		table.insert(result, child.Name)
	end
	return result
end

local function sortedNames(parent: Instance): { string }
	local result = names(parent)
	table.sort(result)
	return result
end

describe("Fable.Children", function()
	it("accepts a single Instance", function()
		local scope = Fable.scoped()
		local host = scope:New("Frame")({
			[Fable.Children] = scope:New("TextLabel")({ Name = "Only" }),
		})
		expect(names(host)).toEqual({ "Only" })
		scope:destroy()
	end)

	it("accepts arrays, in order, and flattens nested arrays", function()
		local scope = Fable.scoped()
		local host = scope:New("Frame")({
			[Fable.Children] = list(
				scope:New("Frame")({ Name = "A" }),
				list(scope:New("Frame")({ Name = "B" }), list(scope:New("Frame")({ Name = "C" }))),
				scope:New("Frame")({ Name = "D" })
			),
		})
		expect(names(host)).toEqual({ "A", "B", "C", "D" })
		scope:destroy()
	end)

	it("uses dictionary keys as names", function()
		local scope = Fable.scoped()
		local host = scope:New("Frame")({
			[Fable.Children] = {
				Header = scope:New("Frame")({}),
				Body = scope:New("Frame")({ Name = "ignored" }),
			},
		})
		expect(sortedNames(host)).toEqual({ "Body", "Header" })
		scope:destroy()
	end)

	it("ignores nil entries", function()
		local scope = Fable.scoped()
		local host = scope:New("Frame")({
			[Fable.Children] = list(scope:New("Frame")({ Name = "A" }), nil),
		})
		expect(names(host)).toEqual({ "A" })
		scope:destroy()
	end)

	it("destroys the children with the scope", function()
		local scope = Fable.scoped()
		local liveBefore = Debug.stats.live
		local host = scope:New("Frame")({
			[Fable.Children] = { scope:New("Frame")({}), scope:New("Frame")({}) },
		})
		expect(#host:GetChildren()).toBe(2)
		scope:destroy()
		expect(Debug.stats.live).toBe(liveBefore)
	end)

	describe("with state", function()
		it("parents the initial value, and swaps children when the state changes", function()
			local scope = Fable.scoped()
			local first = scope:New("Frame")({ Name = "First" })
			local second = scope:New("Frame")({ Name = "Second" })
			local current = scope:Value(first :: Instance?)
			local host = scope:New("Frame")({ [Fable.Children] = current })
			expect(names(host)).toEqual({ "First" })

			current:set(second)
			expect(names(host)).toEqual({ "First" }) -- deferred
			Fable.flush()
			expect(names(host)).toEqual({ "Second" })
			-- Removed children are unparented, not destroyed.
			expect(first.Parent).toBe(nil)
			expect(first.ClassName).toBe("Frame")
			scope:destroy()
		end)

		it("handles arrays that grow, shrink and become empty or nil", function()
			local scope = Fable.scoped()
			local a = scope:New("Frame")({ Name = "A" })
			local b = scope:New("Frame")({ Name = "B" })
			local c = scope:New("Frame")({ Name = "C" })
			local items = scope:Value({ a } :: { Instance }?)
			local host = scope:New("Frame")({ [Fable.Children] = items })
			expect(sortedNames(host)).toEqual({ "A" })

			items:set({ a, b, c })
			Fable.flush()
			expect(sortedNames(host)).toEqual({ "A", "B", "C" })

			items:set({ c })
			Fable.flush()
			expect(sortedNames(host)).toEqual({ "C" })

			items:set({})
			Fable.flush()
			expect(names(host)).toEqual({})

			items:set({ b })
			Fable.flush()
			items:set(nil)
			Fable.flush()
			expect(names(host)).toEqual({})
			scope:destroy()
		end)

		it("keeps a child that stays in the list", function()
			local scope = Fable.scoped()
			local a = scope:New("Frame")({ Name = "A" })
			local b = scope:New("Frame")({ Name = "B" })
			local items = scope:Value({ a } :: { Instance })
			local host = scope:New("Frame")({ [Fable.Children] = items })
			items:set({ a, b })
			Fable.flush()
			expect(a.Parent).toBe(host)
			expect(b.Parent).toBe(host)
			scope:destroy()
		end)

		it("works with a Computed", function()
			local scope = Fable.scoped()
			local count = scope:Value(1)
			local frames: { Instance } = {}
			for i = 1, 3 do
				frames[i] = scope:New("Frame")({ Name = `F{i}` })
			end
			local host = scope:New("Frame")({
				[Fable.Children] = scope:Computed(function(use)
					local result = {}
					for i = 1, use(count) do
						table.insert(result, frames[i])
					end
					return result
				end),
			})
			expect(names(host)).toEqual({ "F1" })
			count:set(3)
			Fable.flush()
			expect(names(host)).toEqual({ "F1", "F2", "F3" })
			scope:destroy()
		end)

		it("supports states inside arrays and dictionaries", function()
			local scope = Fable.scoped()
			local shown = scope:Value(nil :: Instance?)
			local extra = scope:New("Frame")({ Name = "Extra" })
			local host = scope:New("Frame")({
				[Fable.Children] = list(scope:New("Frame")({ Name = "Static" }), shown),
			})
			expect(names(host)).toEqual({ "Static" })
			shown:set(extra)
			Fable.flush()
			expect(sortedNames(host)).toEqual({ "Extra", "Static" })
			scope:destroy()
		end)

		it("warns about a state nested inside a children state's value", function()
			local scope = Fable.scoped()
			local inner = scope:Value(scope:New("Frame")({ Name = "Deep" }) :: Instance?)
			local outer = scope:Value({ inner } :: any)
			local host = scope:New("Frame")({ [Fable.Children] = outer })
			expect(warned("will not update")).toBe(true)
			expect(names(host)).toEqual({ "Deep" })
			scope:destroy()
		end)

		it("unlinks its binding when the scope is destroyed", function()
			local scope = Fable.scoped()
			local current = scope:Value(nil :: Instance?)
			scope:New("Frame")({ [Fable.Children] = current })
			expect(Debug.stats.edges).toBe(1)
			scope:destroy()
			expect(Debug.stats.edges).toBe(0)
		end)
	end)

	describe("with Computed's scope parameter", function()
		it("destroys what the previous run created when the Computed runs again", function()
			local scope = Fable.scoped()
			local label = scope:Value("one")
			local view = scope:Computed(function(use, inner)
				return inner:New("TextLabel")({ Name = use(label) })
			end)
			local host = scope:New("Frame")({ [Fable.Children] = view })
			expect(names(host)).toEqual({ "one" })
			-- Every live Instance holds one engine connection (Destroying), so a stable count
			-- proves the previous run's Instances really were destroyed.
			local connectionsWithOne = Debug.stats.connections

			label:set("two")
			Fable.flush()
			expect(names(host)).toEqual({ "two" })
			label:set("three")
			Fable.flush()
			expect(names(host)).toEqual({ "three" })
			expect(#host:GetChildren()).toBe(1)
			expect(Debug.stats.connections).toBe(connectionsWithOne)
			scope:destroy()
		end)

		it("keeps the previous value and what it owns when a run errors", function()
			local scope = Fable.scoped()
			local label = scope:Value("ok")
			local view = scope:Computed(function(use, inner): Instance
				local text = use(label)
				local frame = inner:New("TextLabel")({ Name = text })
				if text == "bad" then
					error("bad label")
				end
				return frame
			end)
			local host = scope:New("Frame")({ [Fable.Children] = view })
			label:set("bad")
			Fable.flush()
			expect(names(host)).toEqual({ "ok" })
			expect(warned("bad label")).toBe(true)
			label:set("fine")
			Fable.flush()
			expect(names(host)).toEqual({ "fine" })
			scope:destroy()
		end)

		it("destroys the last run's objects when the Computed is destroyed", function()
			local scope = Fable.scoped()
			local liveBefore = Debug.stats.live
			local label = scope:Value("x")
			local view = scope:Computed(function(use, inner)
				return inner:New("TextLabel")({ Name = use(label) })
			end)
			view:get()
			scope:destroy()
			expect(Debug.stats.live).toBe(liveBefore)
			expect(Debug.stats.edges).toBe(0)
		end)

		it("does not give a scope to callbacks that do not ask for one", function()
			local scope = Fable.scoped()
			local received: any = "unset"
			local computed = scope:Computed(function(_use)
				received = "ran"
				return 1
			end)
			computed:get()
			expect(received).toBe("ran")
			scope:destroy()
		end)
	end)

	it("calls an object's _attachChildren hook with the inner scope and the parent", function()
		local scope = Fable.scoped()
		local seenParent: Instance? = nil
		local seenInner: any = nil
		local provider = {
			_attachChildren = function(_self: any, inner: any, parent: Instance)
				seenInner = inner
				seenParent = parent
			end,
		}
		local host = scope:New("Frame")({ [Fable.Children] = provider })
		expect(seenParent).toBe(host)
		expect(seenInner).never.toBe(nil)
		scope:destroy()
	end)

	it("rejects children that are not Instances, naming what it got", function()
		local scope = Fable.scoped()
		local liveBefore = Debug.stats.live
		expect(function()
			scope:New("Frame")({ [Fable.Children] = 5 })
		end).toThrow("Fable.Children expects Instances, arrays or dictionaries of them")
		expect(function()
			scope:New("Frame")({ [Fable.Children] = list(scope:New("Frame")({}), "text") })
		end).toThrow("got string")
		scope:destroy()
		expect(Debug.stats.live).toBe(liveBefore)
	end)

	it("removes a destroyed child on its own without breaking its parent", function()
		local scope = Fable.scoped()
		local child = scope:New("Frame")({ Name = "Child" })
		local host = scope:New("Frame")({ [Fable.Children] = { child } })
		helpers.destroy(child)
		expect(#host:GetChildren()).toBe(0)
		scope:destroy()
	end)
end)
