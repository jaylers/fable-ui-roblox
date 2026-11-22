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

local Screen: any = Fable.Screen
local warnings: { string } = {}

beforeEach(function()
	warnings = {}
	Debug.setWarnHandler(function(message)
		table.insert(warnings, message)
	end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	Screen._reset()
	Fable.flush()
end)

-- A screen whose default scale is `available.Y / 1080` (landscape, height-limited).
local function screenOf(width: number, height: number)
	Screen._setSource({ size = Vector2.new(width, height), available = Vector2.new(width, height) })
end

describe("Fable.Screen.Available and Scale", function()
	it("is the screen size and the scale of a default ResponsiveGui", function()
		screenOf(1366, 768)
		expect(Screen.Available:get()).toBe(Vector2.new(1366, 768))
		expect(math.abs(Screen.Scale:get() - 768 / 1080) < 1e-6).toBe(true)
	end)

	it("keeps Available apart from Size when the source says so (insets)", function()
		Screen._setSource({ size = Vector2.new(750, 381), available = Vector2.new(750, 323) })
		expect(Screen.Size:get()).toBe(Vector2.new(750, 381))
		expect(Screen.Available:get()).toBe(Vector2.new(750, 323))
		expect(math.abs(Screen.Scale:get() - 323 / 1080) < 1e-6).toBe(true)
	end)

	it("never exceeds MaxScale 1.5, and uses the portrait canvas for a tall screen", function()
		screenOf(3840, 2160)
		expect(Screen.Scale:get()).toBe(1.5)
		screenOf(393, 852)
		expect(math.abs(Screen.Scale:get() - 393 / 1080) < 1e-6).toBe(true)
	end)

	it("changes only when the scale does", function()
		local scope = Fable.scoped()
		screenOf(1920, 1080)
		local changes = 0
		scope:Observer(Screen.Scale):onChange(function()
			changes += 1
		end)
		screenOf(1920, 1080)
		Fable.flush()
		expect(changes).toBe(0)
		screenOf(1366, 768)
		Fable.flush()
		expect(changes).toBe(1)
		scope:destroy()
	end)
end)

describe("scope:Px", function()
	local function px(value: any, options: any?): any
		local scope = Fable.scoped()
		local state = scope:Px(value, options)
		local result = state:get()
		scope:destroy()
		return result
	end

	it("is the value divided by the scale, rounded up, for a number", function()
		screenOf(1920, 1080) -- scale 1
		expect(px(44)).toBe(44)
		screenOf(1280, 720) -- scale 0.6667
		expect(px(44)).toBe(66)
		screenOf(1024, 710) -- scale 0.5333 (width-limited)
		expect(px(44)).toBe(83) -- 82.5 rounded up
		expect(px(12)).toBe(23) -- 22.5 rounded up
	end)

	it(
		"never gives fewer real pixels than asked (the scale times the result is at least the value)",
		function()
			for height = 240, 1440, 37 do
				screenOf(height * 2, height)
				local scale = Screen.Scale:get()
				for _, wanted in { 1, 12, 44, 100 } do
					expect(px(wanted) * scale >= wanted - 1e-9).toBe(true)
					expect(px(wanted) * scale < wanted + scale + 1e-9).toBe(true) -- and at most one pixel more
				end
			end
		end
	)

	it("scales a Vector2 on both axes", function()
		screenOf(1280, 720)
		expect(px(Vector2.new(30, 60), { Fit = false })).toBe(Vector2.new(45, 90))
	end)

	it("scales only the Offsets of a UDim2 and keeps its Scales", function()
		screenOf(1280, 720)
		local result = px(UDim2.new(0.5, 30, 1, 60))
		expect(result).toBe(UDim2.new(0.5, 45, 1, 90))
	end)

	it("scales the Offset of a UDim and keeps its Scale", function()
		screenOf(1280, 720)
		expect(px(UDim.new(0.25, 30))).toBe(UDim.new(0.25, 45))
	end)

	it("keeps the sign of a negative number (rounded away from 0)", function()
		screenOf(1024, 710)
		expect(px(-44)).toBe(-83)
	end)

	it("follows a state, and the scale when it changes", function()
		local scope = Fable.scoped()
		screenOf(1920, 1080)
		local base = scope:Value(44)
		local result = scope:Px(base)
		expect(result:get()).toBe(44)
		base:set(88)
		expect(result:get()).toBe(88)
		screenOf(1280, 720)
		expect(result:get()).toBe(132)
		scope:destroy()
	end)

	it("takes the scale from options.Scale (a ResponsiveGui with its own settings)", function()
		local scope = Fable.scoped()
		screenOf(1920, 1080)
		local scale = scope:Value(0.5)
		local result = scope:Px(44, { Scale = scale })
		expect(result:get()).toBe(88)
		scale:set(0.25)
		expect(result:get()).toBe(176)
		scope:destroy()
	end)

	it("rejects other types and bad options, saying what it expects", function()
		local scope = Fable.scoped()
		expect(function()
			scope:Px("big")
		end).toThrow("[Fable]")
		expect(function()
			scope:Px(Color3.new())
		end).toThrow("[Fable]")
		expect(function()
			scope:Px(44, { Fit = 2 })
		end).toThrow("[Fable]")
		expect(function()
			(scope :: any):Px(44, { Fit = "yes" })
		end).toThrow("[Fable]")
		expect(function()
			(scope :: any):Px(44, 5)
		end).toThrow("[Fable]")
		scope:destroy()
	end)

	it("leaves nothing behind when its scope is destroyed", function()
		screenOf(1920, 1080)
		local edges, live = Debug.stats.edges, Debug.stats.live
		local scope = Fable.scoped()
		scope:Px(UDim2.fromOffset(100, 100)):get()
		scope:destroy()
		expect(Debug.stats.edges).toBe(edges)
		expect(Debug.stats.live).toBe(live)
	end)
end)

describe("scope:Px: Fit keeps a size inside the screen", function()
	it("shrinks a UDim2 that is too big, keeping the aspect ratio and rounding down", function()
		-- Available 750x323 (an iPhone), scale 0.2991. 900x640 real pixels: 95% of the height is 306.9,
		-- so the factor is 306.85 / 640 and the width 431.5 real pixels.
		Screen._setSource({ size = Vector2.new(750, 381), available = Vector2.new(750, 323) })
		local scope = Fable.scoped()
		local size = scope:Px(UDim2.fromOffset(900, 640)):get()
		local scale = Screen.Scale:get()
		local realW, realH = size.X.Offset * scale, size.Y.Offset * scale
		expect(realW <= 750 * 0.95 + 1e-6 and realH <= 323 * 0.95 + 1e-6).toBe(true)
		expect(math.abs(realW / realH - 900 / 640) < 0.02).toBe(true) -- aspect kept
		expect(realH > 323 * 0.95 - 2 * scale).toBe(true) -- and it uses the room it has
		scope:destroy()
	end)

	it("leaves a size that fits exactly as asked (rounded up)", function()
		screenOf(1920, 1080)
		local scope = Fable.scoped()
		expect(scope:Px(UDim2.fromOffset(900, 640)):get()).toBe(UDim2.fromOffset(900, 640))
		expect(scope:Px(Vector2.new(900, 640)):get()).toBe(Vector2.new(900, 640))
		scope:destroy()
	end)

	it("can be turned off with Fit = false, and set to another fraction", function()
		Screen._setSource({ size = Vector2.new(750, 381), available = Vector2.new(750, 323) })
		local scope = Fable.scoped()
		local scale = Screen.Scale:get()
		local free = scope:Px(UDim2.fromOffset(900, 640), { Fit = false }):get()
		expect(free.X.Offset * scale >= 900 - 1e-6).toBe(true) -- not shrunk: over the screen
		local tight = scope:Px(UDim2.fromOffset(900, 640), { Fit = 0.5 }):get()
		expect(tight.Y.Offset * scale <= 323 * 0.5 + 1e-6).toBe(true)
		scope:destroy()
	end)

	it("does not shrink numbers or UDims", function()
		Screen._setSource({ size = Vector2.new(750, 381), available = Vector2.new(750, 323) })
		local scope = Fable.scoped()
		local scale = Screen.Scale:get()
		expect(scope:Px(2000):get()).toBe(math.ceil(2000 / scale))
		scope:destroy()
	end)

	it("fits against options.Available", function()
		local scope = Fable.scoped()
		screenOf(1920, 1080)
		local result =
			scope:Px(UDim2.fromOffset(1000, 1000), { Available = Vector2.new(500, 500) }):get()
		expect(result.X.Offset <= 475 and result.Y.Offset <= 475).toBe(true)
		scope:destroy()
	end)

	it("shrinks and grows back as the screen changes", function()
		local scope = Fable.scoped()
		screenOf(1920, 1080)
		local size = scope:Px(UDim2.fromOffset(900, 640))
		expect(size:get()).toBe(UDim2.fromOffset(900, 640))
		Screen._setSource({ size = Vector2.new(750, 381), available = Vector2.new(750, 323) })
		local small = size:get()
		expect(small.X.Offset * Screen.Scale:get() < 900).toBe(true)
		screenOf(1920, 1080)
		expect(size:get()).toBe(UDim2.fromOffset(900, 640))
		scope:destroy()
	end)
end)

describe("scope:Px with scope:Breakpoint, in both orders", function()
	local function device(name: string)
		local sources: { [string]: any } = {
			Phone = { touch = true, keyboard = false, mouse = false, size = Vector2.new(852, 393) },
			Desktop = { size = Vector2.new(1920, 1080) },
		}
		local source = sources[name]
		source.available = source.size
		Screen._setSource(source)
	end

	it("Px(Breakpoint { ... }) follows the device and the scale", function()
		local scope = Fable.scoped()
		device("Desktop")
		local cell = scope:Px(scope:Breakpoint({ Phone = 52, Desktop = 72 }))
		expect(cell:get()).toBe(72) -- scale 1
		device("Phone")
		expect(cell:get()).toBe(math.ceil(52 / Screen.Scale:get()))
		scope:destroy()
	end)

	it("Breakpoint { Phone = Px(...) } reads through the state and follows it", function()
		local scope = Fable.scoped()
		device("Desktop")
		local cell = scope:Breakpoint({ Phone = scope:Px(52), Desktop = scope:Px(72) })
		expect(cell:get()).toBe(72)
		device("Phone")
		expect(cell:get()).toBe(math.ceil(52 / Screen.Scale:get()))
		scope:destroy()
	end)

	it("both orders give the same result", function()
		local scope = Fable.scoped()
		local outside = scope:Px(scope:Breakpoint({ Phone = 52, Desktop = 72 }))
		local inside = scope:Breakpoint({ Phone = scope:Px(52), Desktop = scope:Px(72) })
		for _, name in { "Desktop", "Phone", "Desktop" } do
			device(name)
			expect(inside:get()).toBe(outside:get())
		end
		scope:destroy()
	end)

	it("binds to a property and updates it when the device changes", function()
		local scope = Fable.scoped()
		device("Desktop")
		local label = scope:New "TextLabel" {
			TextSize = scope:Px(scope:Breakpoint({ Phone = 20, Desktop = 14 })),
		}
		expect((label :: any).TextSize).toBe(14)
		device("Phone")
		Fable.flush()
		expect((label :: any).TextSize).toBe(math.ceil(20 / Screen.Scale:get()))
		scope:destroy()
	end)
end)

describe("TextSize above the engine limit", function()
	it("is clamped to 100 with a warning, also for a bound state", function()
		local scope = Fable.scoped()
		local size = scope:Value(40)
		local label = scope:New "TextLabel" { TextSize = size }
		expect((label :: any).TextSize).toBe(40)
		size:set(150)
		Fable.flush()
		expect((label :: any).TextSize).toBe(100)
		local found = false
		for _, message in warnings do
			if string.find(message, "limit of 100", 1, true) then
				found = true
			end
		end
		expect(found).toBe(true)
		scope:destroy()
	end)
end)
