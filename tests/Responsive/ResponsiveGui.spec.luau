--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)
local ResponsiveGui = require(ReplicatedStorage.Fable.Responsive.ResponsiveGui)
local helpers = require(ReplicatedStorage.Tests.helpers)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

local Screen: any = Fable.Screen
local warnings: { string } = {}

-- What the ScreenGui "measures" in these tests (a real AbsoluteSize cannot be set).
local measured = Vector2.new(1920, 1080)
local host: Instance

beforeEach(function()
	warnings = {}
	Debug.setWarnHandler(function(message)
		table.insert(warnings, message)
	end)
	measured = Vector2.new(1920, 1080)
	ResponsiveGui._setMeasure(function()
		return measured
	end)
	host = Instance.new("Folder")
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Debug.setDebug(false)
	ResponsiveGui._setMeasure(nil)
	Screen._reset()
	host:Destroy()
	Fable.flush()
end)

local function close(actual: number, expected: number)
	expect(math.abs(actual - expected) < 1e-4).toBe(true)
end

local function parts(gui: Instance): (any, any)
	local root = gui:FindFirstChild("Root")
	assert(root, "no Root frame")
	return root, root:FindFirstChildOfClass("UIScale")
end

describe("scope:ResponsiveGui structure", function()
	it(
		"is a ScreenGui with a Root frame that has the UIScale, and the children inside the Root",
		function()
			local scope = Fable.scoped()
			local child = scope:New "Frame" { Name = "Window" }
			local gui = scope:ResponsiveGui({ Parent = host, [Fable.Children] = { child } })
			expect(gui.ClassName).toBe("ScreenGui")
			expect(gui.Parent).toBe(host)
			local root, uiScale = parts(gui)
			expect(root.ClassName).toBe("Frame")
			expect(uiScale.ClassName).toBe("UIScale")
			expect(child.Parent).toBe(root)
			expect((gui :: any).ScreenInsets).toBe(Enum.ScreenInsets.CoreUISafeInsets)
			scope:destroy()
		end
	)

	it("keeps the numbering of the user's children (the UIScale is not in their array)", function()
		local scope = Fable.scoped()
		local a = scope:New "Frame" {}
		local b = scope:New "Frame" {}
		scope:ResponsiveGui({ Parent = host, [Fable.Children] = { a, b } })
		expect({ (a :: any).LayoutOrder, (b :: any).LayoutOrder }).toEqual({ 1, 2 })
		scope:destroy()
	end)

	it("passes ScreenGui properties on and lets the user change ScreenInsets", function()
		local scope = Fable.scoped()
		local gui = scope:ResponsiveGui({
			Parent = host,
			Name = "Inventory",
			DisplayOrder = 7,
			ScreenInsets = Enum.ScreenInsets.None,
		})
		expect(gui.Name).toBe("Inventory")
		expect((gui :: any).DisplayOrder).toBe(7)
		expect((gui :: any).ScreenInsets).toBe(Enum.ScreenInsets.None)
		scope:destroy()
	end)

	it("supports OnEvent / Ref style keys of New, such as Fable.Ref", function()
		local scope = Fable.scoped()
		local ref = scope:Value(nil :: Instance?)
		local gui = scope:ResponsiveGui({ Parent = host, [Fable.Ref] = ref })
		expect(ref:get()).toBe(gui)
		scope:destroy()
	end)
end)

describe("scope:ResponsiveGui scale", function()
	it("scales 1920x1080 by 1 and fills the screen with the Root", function()
		local scope = Fable.scoped()
		local gui = scope:ResponsiveGui({ Parent = host })
		local root, uiScale = parts(gui)
		close(uiScale.Scale, 1)
		expect(root.Size).toBe(UDim2.fromScale(1, 1))
		scope:destroy()
	end)

	it("fits a smaller screen: scale = min(width / 1920, height / 1080)", function()
		measured = Vector2.new(1366, 768)
		local scope = Fable.scoped()
		local gui = scope:ResponsiveGui({ Parent = host })
		local root, uiScale = parts(gui)
		close(uiScale.Scale, 768 / 1080)
		-- The Root is 1 / scale of the ScreenGui before it is scaled, so it fills it exactly.
		close(root.Size.X.Scale, 1 / (768 / 1080))
		close(root.Size.Y.Scale, 1 / (768 / 1080))
		scope:destroy()
	end)

	it("never goes above the fit, and MinScale cannot push it up", function()
		measured = Vector2.new(400, 200) -- fit = 0.185, far below the default MinScale of 0.5
		local scope = Fable.scoped()
		local gui = scope:ResponsiveGui({ Parent = host })
		local _, uiScale = parts(gui)
		close(uiScale.Scale, 200 / 1080)
		scope:destroy()
	end)

	it("is capped by MaxScale (default 1.5)", function()
		measured = Vector2.new(3840, 2160)
		local scope = Fable.scoped()
		local gui = scope:ResponsiveGui({ Parent = host })
		local _, uiScale = parts(gui)
		close(uiScale.Scale, 1.5)
		local capped = scope:ResponsiveGui({ Parent = host, MaxScale = 1 })
		local _, cappedScale = parts(capped)
		close(cappedScale.Scale, 1)
		scope:destroy()
	end)

	it("uses the portrait reference size for a tall screen", function()
		measured = Vector2.new(393, 852)
		local scope = Fable.scoped()
		local gui = scope:ResponsiveGui({ Parent = host })
		local _, uiScale = parts(gui)
		close(uiScale.Scale, 393 / 1080) -- width / 1080 is the smaller one
		scope:destroy()
	end)

	it("uses a ReferenceSize given as a state and follows it", function()
		local scope = Fable.scoped()
		local reference = scope:Value(Vector2.new(1920, 1080))
		measured = Vector2.new(960, 540)
		local gui = scope:ResponsiveGui({ Parent = host, ReferenceSize = reference })
		local _, uiScale = parts(gui)
		close(uiScale.Scale, 0.5)
		reference:set(Vector2.new(960, 540))
		Fable.flush()
		close(uiScale.Scale, 1)
		scope:destroy()
	end)

	it("accepts a Breakpoint as ReferenceSize (a reference per device)", function()
		local scope = Fable.scoped()
		Screen._setSource({
			touch = true,
			keyboard = false,
			mouse = false,
			size = Vector2.new(852, 393),
		})
		measured = Vector2.new(852, 323)
		local gui = scope:ResponsiveGui({
			Parent = host,
			ReferenceSize = scope:Breakpoint({
				Phone = Vector2.new(960, 540),
				Desktop = Vector2.new(1920, 1080),
			}),
		})
		local _, uiScale = parts(gui)
		close(uiScale.Scale, math.min(852 / 960, 323 / 540))
		scope:destroy()
	end)

	it(
		"follows a change of the available size (the engine's AbsoluteSize signal) on Lune",
		function()
			if not helpers.isLune() then
				return -- a real AbsoluteSize cannot be changed from a test; tests/engine covers it
			end
			local scope = Fable.scoped()
			local gui = scope:ResponsiveGui({ Parent = host })
			local _, uiScale = parts(gui)
			close(uiScale.Scale, 1)
			measured = Vector2.new(1280, 720)
			local signal: any = (gui :: any):GetPropertyChangedSignal("AbsoluteSize")
			signal:Fire()
			helpers.settle()
			Fable.flush()
			close(uiScale.Scale, 720 / 1080)
			scope:destroy()
		end
	)

	it("does not write anything while the size does not change", function()
		local scope = Fable.scoped()
		local gui = scope:ResponsiveGui({ Parent = host })
		local _, uiScale = parts(gui)
		local before = Debug.stats.writes
		for _ = 1, 50 do
			Fable.flush()
		end
		expect(Debug.stats.writes).toBe(before)
		close(uiScale.Scale, 1)
		scope:destroy()
	end)
end)

describe("scope:ResponsiveGui ScaleRef", function()
	it("keeps a Value equal to the scale of the gui, from the start", function()
		measured = Vector2.new(1366, 768)
		local scope = Fable.scoped()
		local ref = scope:Value(1)
		scope:ResponsiveGui({ Parent = host, ScaleRef = ref })
		close(ref:get(), 768 / 1080)
		scope:destroy()
	end)

	it("follows the scale when the gui's own ReferenceSize changes", function()
		local scope = Fable.scoped()
		local reference = scope:Value(Vector2.new(1920, 1080))
		local ref = scope:Value(0)
		measured = Vector2.new(960, 540)
		scope:ResponsiveGui({ Parent = host, ReferenceSize = reference, ScaleRef = ref })
		close(ref:get(), 0.5)
		reference:set(Vector2.new(960, 540))
		Fable.flush()
		close(ref:get(), 1)
		scope:destroy()
	end)

	it("works when the gui is created inside a Computed (a Value cannot be set there)", function()
		local scope = Fable.scoped()
		local ref = scope:Value(0)
		measured = Vector2.new(960, 540)
		local view = scope:Computed(function(_use, inner)
			return inner:ResponsiveGui({ Parent = host, ScaleRef = ref })
		end)
		view:get()
		Fable.flush()
		close(ref:get(), 0.5)
		scope:destroy()
	end)

	it("lets scope:Px use it as its scale", function()
		measured = Vector2.new(960, 540)
		local scope = Fable.scoped()
		local ref = scope:Value(1)
		scope:ResponsiveGui({ Parent = host, ScaleRef = ref })
		expect(scope:Px(44, { Scale = ref }):get()).toBe(88)
		scope:destroy()
	end)

	it("rejects a ScaleRef that is not a Value", function()
		local scope = Fable.scoped()
		expect(function()
			scope:ResponsiveGui({ Parent = host, ScaleRef = 5 })
		end).toThrow("[Fable]")
		scope:destroy()
	end)
end)

describe("scope:ResponsiveGui errors and cleanup", function()
	it("needs a Parent where there is no LocalPlayer, and says so", function()
		local scope = Fable.scoped()
		local ok, err = pcall(function()
			scope:ResponsiveGui({})
		end)
		expect(ok).toBe(false)
		expect(string.find(tostring(err), "[Fable]", 1, true) ~= nil).toBe(true)
		expect(string.find(tostring(err), "Parent", 1, true) ~= nil).toBe(true)
		scope:destroy()
	end)

	it("validates its own fields", function()
		local scope = Fable.scoped()
		expect(function()
			scope:ResponsiveGui({ Parent = host, ReferenceSize = "big" })
		end).toThrow("[Fable]")
		expect(function()
			scope:ResponsiveGui({ Parent = host, ReferenceSize = Vector2.new(0, 1080) })
		end).toThrow("[Fable]")
		expect(function()
			scope:ResponsiveGui({ Parent = host, MaxScale = 0 })
		end).toThrow("[Fable]")
		expect(function()
			(scope :: any):ResponsiveGui("nope")
		end).toThrow("[Fable]")
		scope:destroy()
	end)

	it("destroys everything with its scope and leaves no state or link behind", function()
		local live, edges, connections =
			Debug.stats.live, Debug.stats.edges, Debug.stats.connections
		local scope = Fable.scoped()
		local gui =
			scope:ResponsiveGui({ Parent = host, [Fable.Children] = { scope:New "Frame" {} } })
		scope:destroy()
		helpers.settle()
		expect(gui.Parent).toBe(nil)
		expect(Debug.stats.live).toBe(live)
		expect(Debug.stats.edges).toBe(edges)
		expect(Debug.stats.connections).toBe(connections)
	end)

	it("hands back an already destroyed ScreenGui from a destroyed scope", function()
		local scope = Fable.scoped()
		scope:destroy()
		local gui = scope:ResponsiveGui({ Parent = host })
		expect(gui.ClassName).toBe("ScreenGui")
		expect(gui.Parent).toBe(nil)
	end)
end)

describe("scope:ResponsiveGui debug warnings", function()
	local function find(needle: string): boolean
		for _, message in warnings do
			if string.find(message, needle, 1, true) then
				return true
			end
		end
		return false
	end

	it("warns once when the scale is below MinScale and points to Breakpoint", function()
		Debug.setDebug(true)
		measured = Vector2.new(852, 323)
		local scope = Fable.scoped()
		scope:ResponsiveGui({ Parent = host })
		task.wait()
		expect(find("MinScale")).toBe(true)
		expect(find("Breakpoint")).toBe(true)
		local count = 0
		for _, message in warnings do
			if string.find(message, "MinScale", 1, true) then
				count += 1
			end
		end
		expect(count).toBe(1)
		scope:destroy()
	end)

	it("warns about text that ends up under 12 real pixels", function()
		Debug.setDebug(true)
		measured = Vector2.new(852, 323) -- scale 0.30: a 24 px text is 7 px
		local scope = Fable.scoped()
		scope:ResponsiveGui({
			Parent = host,
			[Fable.Children] = { scope:New "TextLabel" { Name = "Title", TextSize = 24 } },
		})
		task.wait()
		expect(find("under 12 real pixels")).toBe(true)
		expect(find("Title")).toBe(true)
		scope:destroy()
	end)

	it("says nothing when the text is large enough, or when debug mode is off", function()
		measured = Vector2.new(852, 323)
		local scope = Fable.scoped()
		scope:ResponsiveGui({
			Parent = host,
			[Fable.Children] = { scope:New "TextLabel" { TextSize = 24 } },
		})
		task.wait()
		expect(#warnings).toBe(0) -- debug mode is off
		Debug.setDebug(true)
		measured = Vector2.new(1920, 1080)
		local other = Fable.scoped()
		other:ResponsiveGui({
			Parent = host,
			[Fable.Children] = { other:New "TextLabel" { TextSize = 24 } },
		})
		task.wait()
		expect(#warnings).toBe(0)
		scope:destroy()
		other:destroy()
	end)

	it(
		"warns on a touch device when a button is under 44 real pixels (Lune: AbsoluteSize is 0)",
		function()
			if not helpers.isLune() then
				return -- needs a measured AbsoluteSize; checked in the device matrix in Studio
			end
			Debug.setDebug(true)
			Screen._setSource({
				touch = true,
				keyboard = false,
				mouse = false,
				size = Vector2.new(852, 393),
			})
			local scope = Fable.scoped()
			scope:ResponsiveGui({
				Parent = host,
				[Fable.Children] = { scope:New "TextButton" { Name = "Tiny", TextSize = 40 } },
			})
			task.wait()
			expect(find("buttons under 44 real pixels")).toBe(true)
			scope:destroy()
		end
	)
end)
