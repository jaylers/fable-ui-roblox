--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Defaults = require(ReplicatedStorage.Fable.Instances.Defaults)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)
local helpers = require(ReplicatedStorage.Tests.helpers)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

-- The real defaults, restored after tests that replace entries.
local originalDefaults = table.clone(Defaults)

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
	for className in Defaults do
		Defaults[className] = nil
	end
	for className, values in originalDefaults do
		Defaults[className] = values
	end
	Fable.flush()
end)

describe("scope:New", function()
	it("creates an Instance of the class with the given properties", function()
		local scope = Fable.scoped()
		local frame = scope:New("Frame")({
			Name = "Box",
			Size = UDim2.fromOffset(100, 50),
		})
		expect(frame.ClassName).toBe("Frame")
		expect(frame.Name).toBe("Box")
		expect((frame :: any).Size.X.Offset).toBe(100)
		expect((frame :: any).Size.Y.Offset).toBe(50)
		expect(frame.Parent).toBe(nil)
		scope:destroy()
	end)

	it('supports the call syntax scope:New "Class" { ... }', function()
		local scope = Fable.scoped()
		local frame = scope:New "Frame" { Name = "Sugar" }
		expect(frame.Name).toBe("Sugar")
		scope:destroy()
	end)

	it("throws a [Fable] error naming an unknown class", function()
		local scope = Fable.scoped()
		expect(function()
			scope:New("NotARealClass")({})
		end).toThrow("[Fable] Cannot create an Instance of class 'NotARealClass'")
		scope:destroy()
	end)

	it("throws an error naming the class and the unknown property, and cleans up", function()
		local scope = Fable.scoped()
		local liveBefore = Debug.stats.live
		local connectionsBefore = Debug.stats.connections
		local size = scope:Value(UDim2.fromOffset(1, 1))
		expect(function()
			scope:New("Frame")({
				Size = size,
				Sise = UDim2.fromOffset(1, 1),
			})
		end).toThrow("'Sise' is not a property of Frame")
		scope:destroy()
		expect(Debug.stats.live).toBe(liveBefore)
		expect(Debug.stats.connections).toBe(connectionsBefore)
		expect(Debug.stats.edges).toBe(0)
	end)

	it("throws an error naming the property when the value has the wrong type", function()
		local scope = Fable.scoped()
		expect(function()
			scope:New("Frame")({
				Size = "not a UDim2",
			})
		end).toThrow("Could not set Frame.Size")
		scope:destroy()
	end)

	it("rejects bad keys in the property table", function()
		local scope = Fable.scoped()
		expect(function()
			scope:New("Frame")({ [{ kind = "Bogus" }] = true })
		end).toThrow("Unknown special key")
		expect(function()
			scope:New("Frame")({ [1] = true })
		end).toThrow("Property table keys must be property names")
		scope:destroy()
	end)

	it("sets Parent last, after properties and children", function()
		local scope = Fable.scoped()
		local folder = Instance.new("Folder")
		local parentWhileAttachingChildren: any = "never attached"
		local provider = {
			_attachChildren = function(_self: any, _inner: any, parent: Instance)
				parentWhileAttachingChildren = parent.Parent
			end,
		}
		local frame = scope:New("Frame")({
			Parent = folder,
			[Fable.Children] = provider,
		})
		expect(parentWhileAttachingChildren).toBe(nil)
		expect(frame.Parent).toBe(folder)
		scope:destroy()
		folder:Destroy()
	end)

	it("destroys the Instance when its scope is destroyed", function()
		local scope = Fable.scoped()
		local folder = Instance.new("Folder")
		scope:New("Frame")({ Parent = folder })
		expect(#folder:GetChildren()).toBe(1)
		scope:destroy()
		expect(#folder:GetChildren()).toBe(0)
		folder:Destroy()
	end)

	it("warns and hands back a destroyed Instance when the scope is already destroyed", function()
		local scope = Fable.scoped()
		scope:destroy()
		local folder = Instance.new("Folder")
		local frame = scope:New("Frame")({ Parent = folder })
		expect(warned("Scope:New() was called after")).toBe(true)
		expect(frame.Parent).toBe(nil)
		expect(#folder:GetChildren()).toBe(0)
		folder:Destroy()
	end)

	it(
		"hands back a destroyed Instance when a saved constructor is called after cleanup",
		function()
			local scope = Fable.scoped()
			local newFrame = scope:New "Frame"
			local parent = Instance.new("Folder")
			scope:destroy()
			local frame = newFrame({ Parent = parent })
			expect(warned("Scope:New() was called after")).toBe(true)
			expect(frame.Parent).toBe(nil)
			expect(#parent:GetChildren()).toBe(0)
			parent:Destroy()
		end
	)

	describe("bound properties", function()
		it(
			"applies the initial value immediately and later changes deferred and batched",
			function()
				local scope = Fable.scoped()
				local text = scope:Value("first")
				local label = scope:New("TextLabel")({ Text = text })
				expect((label :: any).Text).toBe("first")

				text:set("second")
				expect((label :: any).Text).toBe("first") -- not yet: updates are deferred
				Fable.flush()
				expect((label :: any).Text).toBe("second")
				scope:destroy()
			end
		)

		it("writes the property once for many changes in a batch", function()
			local scope = Fable.scoped()
			local text = scope:Value("0")
			local label = scope:New("TextLabel")({ Text = text })
			local writesBefore = Debug.stats.writes
			for i = 1, 100 do
				text:set(tostring(i))
			end
			Fable.flush()
			expect(Debug.stats.writes - writesBefore).toBe(1)
			expect((label :: any).Text).toBe("100")
			scope:destroy()
		end)

		it("does not write when the value is unchanged or returns to where it started", function()
			local scope = Fable.scoped()
			local text = scope:Value("a")
			scope:New("TextLabel")({ Text = text })
			local writesBefore = Debug.stats.writes
			text:set("a")
			Fable.flush()
			text:set("b")
			text:set("a")
			Fable.flush()
			expect(Debug.stats.writes - writesBefore).toBe(0)
			scope:destroy()
		end)

		it("works with a Computed", function()
			local scope = Fable.scoped()
			local count = scope:Value(1)
			local label = scope:New("TextLabel")({
				Text = scope:Computed(function(use)
					return `Count: {use(count)}`
				end),
			})
			expect((label :: any).Text).toBe("Count: 1")
			count:set(2)
			Fable.flush()
			expect((label :: any).Text).toBe("Count: 2")
			scope:destroy()
		end)

		it("creates no binding for plain values", function()
			local scope = Fable.scoped()
			scope:New("TextLabel")({ Text = "plain", Name = "Plain" })
			expect(Debug.stats.edges).toBe(0)
			scope:destroy()
		end)

		it("can bind Parent", function()
			local scope = Fable.scoped()
			local folderA = Instance.new("Folder")
			local folderB = Instance.new("Folder")
			local parent = scope:Value(folderA :: Instance?)
			local frame = scope:New("Frame")({ Parent = parent })
			expect(frame.Parent).toBe(folderA)
			parent:set(folderB)
			Fable.flush()
			expect(frame.Parent).toBe(folderB)
			scope:destroy()
			folderA:Destroy()
			folderB:Destroy()
		end)

		it("warns instead of throwing when a later update has the wrong type", function()
			local scope = Fable.scoped()
			local value = scope:Value(UDim2.fromOffset(1, 1) :: any)
			local frame = scope:New("Frame")({ Size = value })
			value:set("oops")
			Fable.flush()
			expect(warned("Could not update Frame.Size")).toBe(true)
			expect((frame :: any).Size.X.Offset).toBe(1)
			scope:destroy()
		end)

		it("unlinks its bindings when the scope is destroyed", function()
			local scope = Fable.scoped()
			local liveBefore = Debug.stats.live
			local writesBefore = Debug.stats.writes
			local text = scope:Value("a")
			scope:New "TextLabel" { Text = text }
			expect(Debug.stats.edges).toBe(1)
			scope:destroy()
			expect(Debug.stats.edges).toBe(0)
			expect(Debug.stats.live).toBe(liveBefore)
			text:set("b") -- dead Value: warns, nothing else happens
			Fable.flush()
			expect(Debug.stats.writes).toBe(writesBefore)
		end)

		it("cleans up when the Instance is destroyed on its own", function()
			local scope = Fable.scoped()
			local text = scope:Value("a")
			local connectionsBefore = Debug.stats.connections
			local label = scope:New("TextLabel")({ Text = text })
			expect(Debug.stats.connections).toBe(connectionsBefore + 1) -- Destroying
			expect(Debug.stats.edges).toBe(1)
			helpers.destroy(label)
			expect(Debug.stats.edges).toBe(0)
			expect(Debug.stats.connections).toBe(connectionsBefore)
			scope:destroy()
		end)
	end)

	describe("defaults", function()
		it("applies the approved defaults to each class", function()
			local scope = Fable.scoped()
			local expected: { [string]: { [string]: any } } = {
				ScreenGui = { ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling },
				BillboardGui = {
					ResetOnSpawn = false,
					ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
				},
				SurfaceGui = { ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling },
				Frame = { BorderSizePixel = 0 },
				ScrollingFrame = { BorderSizePixel = 0 },
				ViewportFrame = { BorderSizePixel = 0 },
				CanvasGroup = { BorderSizePixel = 0 },
				ImageLabel = { BorderSizePixel = 0 },
				ImageButton = { BorderSizePixel = 0, AutoButtonColor = false },
				TextLabel = { BorderSizePixel = 0, Text = "" },
				TextButton = { BorderSizePixel = 0, AutoButtonColor = false, Text = "" },
				TextBox = { BorderSizePixel = 0, ClearTextOnFocus = false },
			}
			for className, properties in expected do
				local instance = scope:New(className)({})
				for property, value in properties do
					expect((instance :: any)[property]).toBe(value)
				end
			end
			scope:destroy()
		end)

		it("does not default colours or text size", function()
			local scope = Fable.scoped()
			local plain = Instance.new("TextLabel")
			local label = scope:New "TextLabel" {}
			for _, property in { "BackgroundColor3", "BorderColor3", "TextColor3", "TextSize" } do
				-- `==` compares datatypes (Color3, Font, ...) by value; `toBe` would compare identity.
				expect((label :: any)[property] == (plain :: any)[property]).toBe(true)
			end
			plain:Destroy()
			scope:destroy()
		end)

		it("applies defaults before the user's properties, and the user wins", function()
			Defaults.Frame = { BorderSizePixel = 0, BackgroundTransparency = 0.5 }
			local scope = Fable.scoped()
			local frame = scope:New("Frame")({ BackgroundTransparency = 0.25 })
			expect((frame :: any).BorderSizePixel).toBe(0)
			expect((frame :: any).BackgroundTransparency).toBe(0.25)
			scope:destroy()
		end)

		it("does not apply defaults to other classes", function()
			Defaults.Frame = { BorderSizePixel = 3 }
			local scope = Fable.scoped()
			local label = scope:New("TextLabel")({})
			expect((label :: any).BorderSizePixel).never.toBe(3)
			scope:destroy()
		end)
	end)
end)
