--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

-- Arrays that mix Instances, states and nested arrays are not one Luau array type; this builds
-- them with a loose type.
local function list(...: any): any
	return { ... }
end

local function order(instance: Instance): number
	return (instance :: any).LayoutOrder
end

beforeEach(function()
	Debug.setWarnHandler(function() end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Fable.flush()
end)

describe("automatic LayoutOrder in Fable.Children", function()
	it("numbers array children by their position", function()
		local scope = Fable.scoped()
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" {}
		local c = scope:New "Frame" {}
		scope:New "Frame" { [Fable.Children] = { a, b, c } }
		expect({ order(a), order(b), order(c) }).toEqual({ 1, 2, 3 })
		scope:destroy()
	end)

	it("keeps a LayoutOrder the user passed to New", function()
		local scope = Fable.scoped()
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" { LayoutOrder = 10 }
		local c = scope:New "Frame" {}
		scope:New "Frame" { [Fable.Children] = { a, b, c } }
		expect({ order(a), order(b), order(c) }).toEqual({ 1, 10, 3 })
		scope:destroy()
	end)

	it("keeps a LayoutOrder of 0 that the user passed to New", function()
		local scope = Fable.scoped()
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" { LayoutOrder = 0 }
		scope:New "Frame" { [Fable.Children] = { a, b } }
		expect({ order(a), order(b) }).toEqual({ 1, 0 })
		scope:destroy()
	end)

	it("keeps a LayoutOrder given as a state", function()
		local scope = Fable.scoped()
		local fixed = scope:Value(7)
		local a = scope:New "Frame" { LayoutOrder = fixed }
		local b = scope:New "Frame" {}
		scope:New "Frame" { [Fable.Children] = { a, b } }
		expect({ order(a), order(b) }).toEqual({ 7, 2 })
		scope:destroy()
	end)

	it("counts every entry, including ones that are not GuiObjects", function()
		local scope = Fable.scoped()
		local frame = scope:New "Frame" {}
		local corner = scope:New "UICorner" {}
		scope:New "Frame" { [Fable.Children] = { corner, frame } }
		expect(order(frame)).toBe(2)
		-- UICorner has no LayoutOrder; it was simply skipped without an error.
		expect(corner.ClassName).toBe("UICorner")
		scope:destroy()
	end)

	it("continues the count through nested arrays", function()
		local scope = Fable.scoped()
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" {}
		local c = scope:New "Frame" {}
		local d = scope:New "Frame" {}
		scope:New "Frame" { [Fable.Children] = list(a, list(b, c), d) }
		expect({ order(a), order(b), order(c), order(d) }).toEqual({ 1, 2, 3, 4 })
		scope:destroy()
	end)

	it("does not number dictionary children or a single child", function()
		local scope = Fable.scoped()
		local named = scope:New "Frame" {}
		local alone = scope:New "Frame" {}
		scope:New "Frame" { [Fable.Children] = { Header = named } }
		scope:New "Frame" { [Fable.Children] = alone }
		expect(order(named)).toBe(0)
		expect(order(alone)).toBe(0)
		scope:destroy()
	end)

	it(
		"treats a non-zero LayoutOrder on a foreign Instance as the user's, and 0 as unset",
		function()
			local scope = Fable.scoped()
			local unset = Instance.new("Frame")
			local custom = Instance.new("Frame")
			custom.LayoutOrder = 5
			scope:New "Frame" { [Fable.Children] = { unset, custom } }
			expect(order(unset)).toBe(1)
			expect(order(custom)).toBe(5)
			scope:destroy()
			unset:Destroy()
			custom:Destroy()
		end
	)

	it("renumbers a state's array when it changes, but not what the user set", function()
		local scope = Fable.scoped()
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" {}
		local pinned = scope:New "Frame" { LayoutOrder = 50 }
		local items = scope:Value({ a, b, pinned } :: { Instance })
		scope:New "Frame" { [Fable.Children] = items }
		expect({ order(a), order(b), order(pinned) }).toEqual({ 1, 2, 50 })

		items:set({ pinned, b, a })
		Fable.flush()
		expect({ order(b), order(a), order(pinned) }).toEqual({ 2, 3, 50 })
		scope:destroy()
	end)

	it("gives an array with a state a block of numbers per slot", function()
		local scope = Fable.scoped()
		local first = scope:New "Frame" {}
		local last = scope:New "Frame" {}
		local shown = scope:New "Frame" {}
		local slot = scope:Value(nil :: Instance?)
		scope:New "Frame" { [Fable.Children] = list(first, slot, last) }
		slot:set(shown)
		Fable.flush()
		expect({ order(first), order(shown), order(last) }).toEqual({ 100000, 200000, 300000 })
		scope:destroy()
	end)

	it("orders several children of one state inside their slot, between the neighbours", function()
		local scope = Fable.scoped()
		local first = scope:New "Frame" {}
		local last = scope:New "Frame" {}
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" {}
		local c = scope:New "Frame" {}
		local group = scope:Value({ a, b } :: { Instance })
		scope:New "Frame" { [Fable.Children] = list(first, group, last) }
		expect({ order(a), order(b) }).toEqual({ 200001, 200002 })
		group:set({ a, b, c })
		Fable.flush()
		expect(order(c)).toBe(200003)
		expect(order(first) < order(a) and order(c) < order(last)).toBe(true)
		scope:destroy()
	end)

	it("keeps plain numbering (1, 2, 3) for an array without anything dynamic", function()
		local scope = Fable.scoped()
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" {}
		scope:New "Frame" { [Fable.Children] = list(a, list(b)) }
		expect({ order(a), order(b) }).toEqual({ 1, 2 })
		scope:destroy()
	end)

	it(
		"decides per array: a dictionary entry that holds a dynamic array does not change its parent",
		function()
			local scope = Fable.scoped()
			local a = scope:New "Frame" {}
			local x = scope:New "Frame" {}
			local state = scope:Value(nil :: Instance?)
			scope:New "Frame" {
				[Fable.Children] = {
					a,
					Panel = scope:New "Frame" { [Fable.Children] = list(x, state) },
				},
			}
			expect(order(a)).toBe(1)
			expect(order(x)).toBe(100000)
			scope:destroy()
		end
	)

	it("keeps the block numbers inside LayoutOrder's int32 range", function()
		local Children = require(ReplicatedStorage.Fable.Instances.Children)
		expect(Children.slotOrder(3, 2)).toBe(300002)
		expect(Children.slotOrder(30000, 5)).toBe(2147483647)
	end)

	it("stops managing an Instance whose LayoutOrder someone changed afterwards", function()
		local scope = Fable.scoped()
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" {}
		local items = scope:Value({ a, b } :: { Instance })
		scope:New "Frame" { [Fable.Children] = items }
		expect(order(a)).toBe(1);
		(a :: any).LayoutOrder = 99 -- changed by hand after Fable assigned it
		items:set({ b, a })
		Fable.flush()
		expect(order(a)).toBe(99)
		expect(order(b)).toBe(1)
		scope:destroy()
	end)

	it("works through Hydrate on an Instance that already exists", function()
		local scope = Fable.scoped()
		local host = Instance.new("Frame")
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" {}
		scope:Hydrate(host) { [Fable.Children] = { a, b } }
		expect({ order(a), order(b) }).toEqual({ 1, 2 })
		scope:destroy()
		host:Destroy()
	end)
end)
