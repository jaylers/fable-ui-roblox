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

-- Children arrays that mix Instances and states are not one Luau array type; this builds
-- them with a loose type.
local function list(...: any): any
	return { ... }
end

beforeEach(function()
	Debug.setWarnHandler(function() end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Fable.flush()
end)

describe("Instance cleanup and leaks", function()
	it("does not grow a long-lived scope when its Instances are destroyed on their own", function()
		local scope = Fable.scoped()
		local text = scope:Value("x")
		local edgesBefore = Debug.stats.edges
		local liveBefore = Debug.stats.live
		local connectionsBefore = Debug.stats.connections

		for i = 1, 2000 do
			local frame = scope:New("Frame")({
				Name = `Item{i}`,
				[Fable.OnChange("Name")] = function() end,
				[Fable.Children] = { scope:New("TextLabel")({ Text = text }) },
			})
			helpers.destroy(frame, false)
		end
		helpers.settle()

		expect(#(scope :: any) < 200).toBe(true)
		expect(Debug.stats.edges).toBe(edgesBefore)
		expect(Debug.stats.live).toBe(liveBefore)
		expect(Debug.stats.connections).toBe(connectionsBefore)
		scope:destroy()
	end)

	it("keeps working after the scope's array was compacted", function()
		local scope = Fable.scoped()
		local survivors: { Instance } = {}
		for i = 1, 300 do
			local frame = scope:New("Frame")({ Name = `F{i}` })
			if i % 10 == 0 then
				table.insert(survivors, frame)
			else
				helpers.destroy(frame, false)
			end
		end
		expect(#survivors).toBe(30)
		local liveBefore = Debug.stats.live
		scope:destroy()
		expect(Debug.stats.live).toBe(liveBefore)
		for _, frame in survivors do
			expect(frame.Parent).toBe(nil)
		end
	end)

	it("returns to baseline after creating and destroying 500 UIs", function()
		local edgesBefore = Debug.stats.edges
		local liveBefore = Debug.stats.live
		local connectionsBefore = Debug.stats.connections

		for i = 1, 500 do
			local scope = Fable.scoped()
			local count = scope:Value(i)
			local ref = scope:Value(nil :: Instance?)
			scope:New("Frame")({
				[Fable.Ref] = ref,
				[Fable.OnChange("Name")] = function() end,
				[Fable.Children] = list(
					scope:New("TextLabel")({
						Text = scope:Computed(function(use)
							return `Count: {use(count)}`
						end),
					}),
					scope:Computed(function(use, inner)
						return inner:New("TextButton")({ Name = `B{use(count)}` })
					end)
				),
			})
			count:set(i + 1)
			if i % 2 == 0 then
				Fable.flush()
			end
			scope:destroy()
		end
		Fable.flush()

		expect(Debug.stats.edges).toBe(edgesBefore)
		expect(Debug.stats.live).toBe(liveBefore)
		expect(Debug.stats.connections).toBe(connectionsBefore)
	end)

	it("cleans up children's own scopes when a parent Instance is destroyed", function()
		local scope = Fable.scoped()
		local edgesBefore = Debug.stats.edges
		local text = scope:Value("a")
		local host = scope:New("Frame")({
			[Fable.Children] = {
				scope:New("TextLabel")({ Text = text }),
				scope:New("TextLabel")({ Text = text }),
			},
		})
		expect(Debug.stats.edges).toBe(edgesBefore + 2)
		helpers.destroy(host)
		expect(Debug.stats.edges).toBe(edgesBefore)
		scope:destroy()
	end)

	it(
		"destroys a nested Instance with its scope, and still one that was moved out of its parent",
		function()
			local scope = Fable.scoped()
			local stays = scope:New "TextLabel" {}
			local moved = scope:New "TextLabel" {}
			local host = scope:New "Frame" { [Fable.Children] = { stays, moved } }
			local elsewhere = Instance.new("Folder")
			local movedInstance: any = moved
			movedInstance.Parent = elsewhere
			scope:destroy()
			helpers.settle()
			expect(host.Parent).toBe(nil)
			-- `moved` is no longer inside `host`, so destroying `host` does not destroy it: the scope must.
			expect(moved.Parent).toBe(nil)
			elsewhere:Destroy()
		end
	)

	it("does not keep a record of every child that was ever removed from a list", function()
		local Hydrate = require(ReplicatedStorage.Fable.Instances.Hydrate)
		local scope = Fable.scoped()
		local items = scope:Value({ "a", "b", "c" })
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, function(_use, inner, _key, value)
				return inner:New "TextLabel" { Text = value }
			end),
		}
		for round = 1, 20 do
			items:set({ "a", "b", "c", "d", "e", "f", "g", "h" })
			Fable.flush()
			items:set({ "a", "b", "c" })
			Fable.flush()
			expect(round > 0).toBe(true)
		end
		-- (ForEach items are attached through the ForEach, so also check a plain static parent.)
		expect(Hydrate._kidCount(container) <= 3).toBe(true)
		local parent = scope:New "Frame" { [Fable.Children] = { scope:New "TextLabel" {} } }
		expect(Hydrate._kidCount(parent)).toBe(1)
		scope:destroy()
		helpers.settle()
		expect(Hydrate._kidCount(parent)).toBe(0)
	end)

	it("forgets a child that was destroyed from outside", function()
		local Hydrate = require(ReplicatedStorage.Fable.Instances.Hydrate)
		local scope = Fable.scoped()
		local child = scope:New "TextLabel" {}
		local parent = scope:New "Frame" { [Fable.Children] = { child } }
		expect(Hydrate._kidCount(parent)).toBe(1)
		helpers.destroy(child)
		expect(Hydrate._kidCount(parent)).toBe(0)
		scope:destroy()
	end)
end)
