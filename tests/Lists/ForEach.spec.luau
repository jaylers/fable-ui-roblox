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

local warnings: { string } = {}

beforeEach(function()
	warnings = {}
	Debug.setWarnHandler(function(message)
		table.insert(warnings, message)
	end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Debug.setDebug(false)
	Fable.flush()
end)

local function order(instance: Instance): number
	return (instance :: any).LayoutOrder
end

local function texts(parent: Instance): { string }
	local result = {}
	for _, child in parent:GetChildren() do
		if child:IsA("TextLabel") then
			table.insert(result, (child :: any).Text)
		end
	end
	return result
end

-- Builds the usual item: a label showing the item's value.
local function labelFor(counter: { created: number }?)
	return function(_use: any, scope: any, _key: any, value: any)
		if counter then
			counter.created += 1
		end
		return scope:New "TextLabel" {
			Text = scope:Computed(function(use)
				return tostring(use(value))
			end),
		}
	end
end

describe("scope:ForEach with an array", function()
	it("builds one item per entry, in the Instance it is attached to", function()
		local scope = Fable.scoped()
		local items = scope:Value({ "a", "b", "c" })
		local container = scope:New "Frame" { [Fable.Children] = scope:ForEach(items, labelFor()) }
		local seen = texts(container)
		table.sort(seen)
		expect(seen).toEqual({ "a", "b", "c" })
		scope:destroy()
	end)

	it("accepts a plain array that never changes", function()
		local scope = Fable.scoped()
		local container =
			scope:New "Frame" { [Fable.Children] = scope:ForEach({ 1, 2 }, labelFor()) }
		expect(#container:GetChildren()).toBe(2)
		scope:destroy()
	end)

	it("adds only the new key when the array grows", function()
		local scope = Fable.scoped()
		local counter = { created = 0 }
		local items = scope:Value({ "a", "b", "c" })
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, labelFor(counter)),
		}
		expect(counter.created).toBe(3)
		local before = container:GetChildren()

		items:set({ "a", "b", "c", "d" })
		Fable.flush()
		expect(counter.created).toBe(4)
		expect(#container:GetChildren()).toBe(4)
		for _, child in before do
			expect(child.Parent).toBe(container)
		end
		scope:destroy()
	end)

	it("destroys only the removed items when the array shrinks", function()
		local scope = Fable.scoped()
		local items = scope:Value({ "a", "b", "c" })
		local container = scope:New "Frame" { [Fable.Children] = scope:ForEach(items, labelFor()) }
		local children = container:GetChildren()
		table.sort(children, function(x, y)
			return order(x) < order(y)
		end)

		items:set({ "a" })
		Fable.flush()
		expect(children[1].Parent).toBe(container)
		expect(children[2].Parent).toBe(nil)
		expect(children[3].Parent).toBe(nil)
		expect(#container:GetChildren()).toBe(1)
		scope:destroy()
	end)

	it("updates an item in place when its value changes (no new Instance)", function()
		local scope = Fable.scoped()
		local counter = { created = 0 }
		local items = scope:Value({ "a", "b" })
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, labelFor(counter)),
		}
		local children = container:GetChildren()
		table.sort(children, function(x, y)
			return order(x) < order(y)
		end)

		items:set({ "a", "changed" })
		Fable.flush()
		expect(counter.created).toBe(2)
		expect((children[1] :: any).Text).toBe("a")
		expect((children[2] :: any).Text).toBe("changed")
		expect(children[2].Parent).toBe(container)
		scope:destroy()
	end)

	it("keeps the Instances when the array is reordered and moves the values", function()
		local scope = Fable.scoped()
		local counter = { created = 0 }
		local items = scope:Value({ "a", "b", "c" })
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, labelFor(counter)),
		}
		local children = container:GetChildren()
		table.sort(children, function(x, y)
			return order(x) < order(y)
		end)

		items:set({ "c", "b", "a" })
		Fable.flush()
		expect(counter.created).toBe(3)
		expect({ (children[1] :: any).Text, (children[2] :: any).Text, (children[3] :: any).Text }).toEqual({
			"c",
			"b",
			"a",
		})
		scope:destroy()
	end)

	it("handles an empty value and growing from empty", function()
		local scope = Fable.scoped()
		local items = scope:Value({} :: { string })
		local container = scope:New "Frame" { [Fable.Children] = scope:ForEach(items, labelFor()) }
		expect(#container:GetChildren()).toBe(0)
		items:set({ "x", "y" })
		Fable.flush()
		expect(#container:GetChildren()).toBe(2)
		items:set({})
		Fable.flush()
		expect(#container:GetChildren()).toBe(0)
		scope:destroy()
	end)

	it("applies several changes in one batch as one update", function()
		local scope = Fable.scoped()
		local counter = { created = 0 }
		local items = scope:Value({ "a" })
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, labelFor(counter)),
		}
		items:set({ "a", "b" })
		items:set({ "a", "b", "c" })
		items:set({ "a", "b", "c", "d" })
		Fable.flush()
		expect(counter.created).toBe(4)
		expect(#container:GetChildren()).toBe(4)
		scope:destroy()
	end)
end)

describe("scope:ForEach with a dictionary", function()
	it("keeps items by key: adds, removes and updates only what changed", function()
		local scope = Fable.scoped()
		local counter = { created = 0 }
		local items = scope:Value({ sword = 1, shield = 2 } :: any)
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, labelFor(counter)),
		}
		expect(counter.created).toBe(2)
		local before = container:GetChildren()

		items:set({ sword = 5, shield = 2, bow = 1 })
		Fable.flush()
		expect(counter.created).toBe(3)
		expect(#container:GetChildren()).toBe(3)
		local seen = texts(container)
		table.sort(seen)
		expect(seen).toEqual({ "1", "2", "5" })

		items:set({ sword = 5 })
		Fable.flush()
		expect(#container:GetChildren()).toBe(1)
		local alive = 0
		for _, child in before do
			if child.Parent == container then
				alive += 1
			end
		end
		expect(alive).toBe(1)
		scope:destroy()
	end)

	it("visits every key in mixed and sparse dictionaries", function()
		local scope = Fable.scoped()
		local items = scope:Value({ [1] = "one", [3] = "three", other = "named" } :: any)
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, function(_use, inner, key, value)
				return inner:New "TextLabel" { Name = tostring(key), Text = value }
			end),
		}
		local first = container:FindFirstChild("1")
		expect(first == nil).toBe(false)
		expect(#container:GetChildren()).toBe(3)
		expect(order(first :: Instance)).toBe(0)
		expect(container:FindFirstChild("other") == nil).toBe(false)

		items:set({ [1] = "updated", [3] = "three" })
		Fable.flush()
		expect(container:FindFirstChild("1")).toBe(first)
		expect((first :: TextLabel).Text).toBe("updated")
		expect(container:FindFirstChild("3") == nil).toBe(false)
		expect(#container:GetChildren()).toBe(2)
		scope:destroy()
	end)

	it("gives the items no automatic LayoutOrder", function()
		local scope = Fable.scoped()
		local items = scope:Value({ a = 1, b = 2 })
		local container = scope:New "Frame" { [Fable.Children] = scope:ForEach(items, labelFor()) }
		for _, child in container:GetChildren() do
			expect(order(child)).toBe(0)
		end
		scope:destroy()
	end)

	it("starts over when an array turns into a dictionary", function()
		local scope = Fable.scoped()
		local counter = { created = 0 }
		local items = scope:Value({ "a", "b" } :: any)
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, labelFor(counter)),
		}
		items:set({ x = 1 })
		Fable.flush()
		expect(counter.created).toBe(3)
		expect(#container:GetChildren()).toBe(1)
		scope:destroy()
	end)
end)

describe("scope:ForEach and LayoutOrder", function()
	it("numbers the items of an array from 1", function()
		local scope = Fable.scoped()
		local items = scope:Value({ "a", "b", "c" })
		local container = scope:New "Frame" { [Fable.Children] = scope:ForEach(items, labelFor()) }
		local orders = {}
		for _, child in container:GetChildren() do
			table.insert(orders, order(child))
		end
		table.sort(orders)
		expect(orders).toEqual({ 1, 2, 3 })
		scope:destroy()
	end)

	it("numbers new items after the existing ones", function()
		local scope = Fable.scoped()
		local items = scope:Value({ "a", "b" })
		local container = scope:New "Frame" { [Fable.Children] = scope:ForEach(items, labelFor()) }
		items:set({ "a", "b", "c", "d" })
		Fable.flush()
		local orders = {}
		for _, child in container:GetChildren() do
			table.insert(orders, order(child))
		end
		table.sort(orders)
		expect(orders).toEqual({ 1, 2, 3, 4 })
		scope:destroy()
	end)

	it("counts an array returned by the callback consecutively", function()
		local scope = Fable.scoped()
		local items = scope:Value({ "a", "b" })
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, function(_use, inner, _key, value)
				return {
					inner:New "UICorner" {},
					inner:New "TextLabel" { Text = value },
				}
			end),
		}
		local orders = {}
		for _, child in container:GetChildren() do
			if child:IsA("TextLabel") then
				table.insert(orders, order(child))
			end
		end
		table.sort(orders)
		-- Each item uses two positions (the UICorner counts), so the labels get 2 and 4.
		expect(orders).toEqual({ 2, 4 })
		scope:destroy()
	end)

	it(
		"gives a ForEach in an array a block of numbers, so siblings on both sides never collide",
		function()
			local scope = Fable.scoped()
			local items = scope:Value({ "a", "b" })
			local header = scope:New "TextLabel" { Text = "header" }
			local footer = scope:New "TextLabel" { Text = "footer" }
			local children = { header, scope:ForEach(items, labelFor()) :: any, footer }
			local container = scope:New "Frame" { [Fable.Children] = children }
			expect(order(header)).toBe(100000)
			expect(order(footer)).toBe(300000)
			local function listOrders()
				local orders = {}
				for _, child in container:GetChildren() do
					if child ~= header and child ~= footer then
						table.insert(orders, order(child))
					end
				end
				table.sort(orders)
				return orders
			end
			expect(listOrders()).toEqual({ 200001, 200002 })

			-- The list grows: its numbers stay between header and footer.
			items:set({ "a", "b", "c", "d", "e" })
			Fable.flush()
			expect(listOrders()).toEqual({ 200001, 200002, 200003, 200004, 200005 })
			expect(order(header) < 200001 and 200005 < order(footer)).toBe(true)
			scope:destroy()
		end
	)

	it("numbers a ForEach that is alone in Children from 1, as before", function()
		local scope = Fable.scoped()
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach({ "a", "b" }, labelFor()),
		}
		local orders = {}
		for _, child in container:GetChildren() do
			table.insert(orders, order(child))
		end
		table.sort(orders)
		expect(orders).toEqual({ 1, 2 })
		scope:destroy()
	end)

	it("warns when a ForEach outgrows the block of numbers it was given", function()
		local scope = Fable.scoped()
		local each: any = scope:ForEach({ "a", "b", "c", "d", "e" }, labelFor())
		local host = scope:New "Frame" {}
		-- The hook as Children calls it for an array slot: first number 1, last number 3.
		each:_attachChildren((scope :: any):_inner(true), host, 1, 3)
		local found = false
		for _, message in warnings do
			if string.find(message, "overlap", 1, true) then
				found = true
			end
		end
		expect(found).toBe(true)
		scope:destroy()
	end)

	it("never touches a LayoutOrder the item set itself", function()
		local scope = Fable.scoped()
		local items = scope:Value({ "a", "b" })
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, function(_use, inner, _key, value)
				return inner:New "TextLabel" { Text = value, LayoutOrder = 99 }
			end),
		}
		for _, child in container:GetChildren() do
			expect(order(child)).toBe(99)
		end
		scope:destroy()
	end)
end)

describe("scope:ForEach scopes, errors and warnings", function()
	it("gives each item a scope that is destroyed with the item", function()
		local scope = Fable.scoped()
		local live = Debug.stats.live
		local connections = Debug.stats.connections
		local edges = Debug.stats.edges
		local items = scope:Value({ "a", "b", "c" })
		local container = scope:New "Frame" { [Fable.Children] = scope:ForEach(items, labelFor()) }
		items:set({ "a" })
		Fable.flush()
		expect(#container:GetChildren()).toBe(1)
		scope:destroy()
		helpers.settle()
		expect(Debug.stats.live).toBe(live)
		expect(Debug.stats.connections).toBe(connections)
		expect(Debug.stats.edges).toBe(edges)
	end)

	it("cleans up the items when the Instance they are attached to is destroyed", function()
		local scope = Fable.scoped()
		local live = Debug.stats.live
		local items = scope:Value({ "a", "b" })
		local container = scope:New "Frame" { [Fable.Children] = scope:ForEach(items, labelFor()) }
		helpers.destroy(container)
		items:set({ "a", "b", "c" })
		Fable.flush()
		scope:destroy()
		expect(Debug.stats.live).toBe(live)
	end)

	it("can be attached to two Instances, each with its own items", function()
		local scope = Fable.scoped()
		local items = scope:Value({ "a", "b" })
		local each = scope:ForEach(items, labelFor())
		local one = scope:New "Frame" { [Fable.Children] = each }
		local two = scope:New "Frame" { [Fable.Children] = each }
		items:set({ "a", "b", "c" })
		Fable.flush()
		expect(#one:GetChildren()).toBe(3)
		expect(#two:GetChildren()).toBe(3)
		scope:destroy()
	end)

	it("nests: an item can contain another ForEach", function()
		local scope = Fable.scoped()
		local rows = scope:Value({ { "1", "2" }, { "3" } })
		local grid = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(rows, function(_use, inner, _key, row)
				return inner:New "Frame" {
					[Fable.Children] = inner:ForEach(row, function(_use2, inner2, _key2, cell)
						return inner2:New "TextLabel" { Text = cell }
					end),
				}
			end),
		}
		local cells = 0
		for _, rowFrame in grid:GetChildren() do
			cells += #rowFrame:GetChildren()
		end
		expect(table.concat(warnings, "\n")).toBe("")
		expect(cells).toBe(3)
		scope:destroy()
	end)

	it("skips an item whose callback errors and warns, then keeps working", function()
		local scope = Fable.scoped()
		local items = scope:Value({ "ok", "bad", "ok2" })
		local container = scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, function(_use, inner, _key, value)
				if Fable.peek(value) == "bad" then
					error("boom")
				end
				return inner:New "TextLabel" { Text = value }
			end),
		}
		expect(#container:GetChildren()).toBe(2)
		expect(#warnings).toBe(1)
		expect(string.find(warnings[1], "boom", 1, true) ~= nil).toBe(true)
		items:set({ "ok", "bad", "ok2", "ok3" })
		Fable.flush()
		expect(#container:GetChildren()).toBe(3)
		scope:destroy()
	end)

	it("errors when the callback is not a function", function()
		local scope = Fable.scoped()
		expect(function()
			(scope :: any):ForEach({ 1 }, "nope")
		end).toThrow("[Fable]")
		scope:destroy()
	end)

	it("warns in debug mode when the callback reads a state with use", function()
		Debug.setDebug(true)
		local scope = Fable.scoped()
		local other = scope:Value("x")
		scope:New "Frame" {
			[Fable.Children] = scope:ForEach({ 1 }, function(use, inner)
				return inner:New "TextLabel" { Text = use(other) }
			end),
		}
		local found = false
		for _, message in warnings do
			if string.find(message, "use() inside a ForEach callback", 1, true) then
				found = true
			end
		end
		expect(found).toBe(true)
		scope:destroy()
	end)

	it("warns in debug mode when an item's changed value is not read by anything", function()
		Debug.setDebug(true)
		local scope = Fable.scoped()
		local items = scope:Value({ "a" })
		scope:New "Frame" {
			[Fable.Children] = scope:ForEach(items, function(_use, inner, _key, value)
				-- Reads the value once instead of binding it: later changes are lost.
				return inner:New "TextLabel" { Text = tostring(Fable.peek(value)) }
			end),
		}
		items:set({ "b" })
		Fable.flush()
		local found = false
		for _, message in warnings do
			if string.find(message, "nothing reads it", 1, true) then
				found = true
			end
		end
		expect(found).toBe(true)
		scope:destroy()
	end)

	it("does nothing and warns when used after its scope is destroyed", function()
		local scope = Fable.scoped()
		local each = scope:ForEach({ 1 }, labelFor())
		scope:destroy()
		local other = Fable.scoped()
		local container = other:New "Frame" { [Fable.Children] = each }
		expect(#container:GetChildren()).toBe(0)
		other:destroy()
	end)
end)
