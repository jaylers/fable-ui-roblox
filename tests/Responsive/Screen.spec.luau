--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)
local Scheduler = require(ReplicatedStorage.Fable.Core.Scheduler)
local helpers = require(ReplicatedStorage.Tests.helpers)

local afterEach = JestGlobals.afterEach
local beforeEach = JestGlobals.beforeEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

local Screen: any = Fable.Screen

beforeEach(function()
	Debug.setWarnHandler(function() end)
end)

afterEach(function()
	Debug.setWarnHandler(nil)
	if Screen._isActive() then
		Screen._reset()
	end
	Fable.flush()
end)

local function source(width: number, height: number, flags: { [string]: any }?)
	local result: { [string]: any } = {
		size = Vector2.new(width, height),
		touch = false,
		keyboard = true,
		mouse = true,
		gamepad = false,
		tenFoot = false,
	}
	if flags then
		for key, value in flags do
			result[key] = value
		end
	end
	return result
end

local TOUCH = { touch = true, keyboard = false, mouse = false }

describe("Fable.Screen: lazy and safe without a player", function()
	-- This must stay the first test: it needs a Screen nobody has touched yet.
	it("connects nothing until it is used, and holds the defaults without a player", function()
		expect(Screen._isActive()).toBe(false)
		expect(Screen._connectionCount()).toBe(0)
		local size = Screen.Size:get()
		expect(Screen._isActive()).toBe(true)
		-- Lune has no camera, so the default is used; the Edit datamodel reports its own viewport.
		if helpers.isLune() then
			expect(size).toBe(Vector2.new(1920, 1080))
		else
			expect(size.X > 0 and size.Y > 0).toBe(true)
		end
		expect(Screen.Device:get()).toBe("Desktop")
		expect(Screen.Orientation:get()).toBe("Landscape")
		expect(Screen.SafeInsets:get()).toEqual({ Top = 0, Left = 0, Bottom = 0, Right = 0 })
		-- No LocalPlayer here (Lune, or the Edit datamodel): nothing is connected.
		expect(Screen._connectionCount()).toBe(0)
	end)
end)

describe("Fable.Screen.Device", function()
	local cases: { { any } } = {
		{ "a desktop", source(1920, 1080), "Desktop" },
		{ "a laptop", source(1366, 768), "Desktop" },
		{ "a small desktop window", source(300, 200), "Desktop" },
		{ "an iPhone in landscape", source(852, 393, TOUCH), "Phone" },
		{ "an Android phone", source(780, 360, TOUCH), "Phone" },
		{ "a phone in portrait", source(393, 852, TOUCH), "Phone" },
		{ "a large phone (short side 499)", source(1000, 499, TOUCH), "Phone" },
		{ "a tablet at the limit (short side 500)", source(1000, 500, TOUCH), "Tablet" },
		{ "an iPad", source(1024, 768, TOUCH), "Tablet" },
		{ "a small tablet", source(960, 600, TOUCH), "Tablet" },
		{ "an iPad in portrait", source(768, 1024, TOUCH), "Tablet" },
		{
			"a touch laptop (touch, keyboard and mouse)",
			source(1366, 768, { touch = true }),
			"Desktop",
		},
		{
			"a phone with only a keyboard attached",
			source(852, 393, { touch = true, keyboard = true, mouse = false }),
			"Phone",
		},
		{ "a console (ten-foot interface)", source(1920, 1080, { tenFoot = true }), "Console" },
		{
			"a console with a gamepad",
			source(1920, 1080, { gamepad = true, keyboard = false, mouse = false, tenFoot = true }),
			"Console",
		},
		{
			"a gamepad and nothing else",
			source(1280, 720, { gamepad = true, keyboard = false, mouse = false }),
			"Console",
		},
		{ "a PC with a gamepad plugged in", source(1920, 1080, { gamepad = true }), "Desktop" },
	}
	for _, case in cases do
		it(`is ${case[3]} for ${case[1]}`, function()
			Screen._setSource(case[2])
			expect(Screen.Device:get()).toBe(case[3])
		end)
	end

	it("can be forced with setDevice and goes back to automatic with nil", function()
		Screen._setSource(source(1920, 1080))
		Screen.setDevice("Phone")
		expect(Screen.Device:get()).toBe("Phone")
		Screen.setDevice("Console")
		expect(Screen.Device:get()).toBe("Console")
		Screen.setDevice(nil)
		expect(Screen.Device:get()).toBe("Desktop")
	end)

	it("rejects a device name it does not know", function()
		expect(function()
			Screen.setDevice("Watch")
		end).toThrow("[Fable]")
	end)

	it("lets setThresholds move the Phone/Tablet limit and validates it", function()
		Screen._setSource(source(1000, 600, TOUCH))
		expect(Screen.Device:get()).toBe("Tablet")
		Screen.setThresholds({ PhoneMaxShortSide = 700 })
		expect(Screen.Device:get()).toBe("Phone")
		expect(function()
			Screen.setThresholds({ Speed = 3 })
		end).toThrow("[Fable]")
		expect(function()
			Screen.setThresholds({ PhoneMaxShortSide = -1 })
		end).toThrow("[Fable]")
	end)

	it("does not flap around the limit: a band of 20 points", function()
		Screen._setSource(source(1000, 480, TOUCH))
		expect(Screen.Device:get()).toBe("Phone")
		Screen._setSource(source(1000, 510, TOUCH)) -- over 500, inside the band
		expect(Screen.Device:get()).toBe("Phone")
		Screen._setSource(source(1000, 519, TOUCH))
		expect(Screen.Device:get()).toBe("Phone")
		Screen._setSource(source(1000, 520, TOUCH)) -- leaves the band
		expect(Screen.Device:get()).toBe("Tablet")
		Screen._setSource(source(1000, 490, TOUCH)) -- under 500, inside the band
		expect(Screen.Device:get()).toBe("Tablet")
		Screen._setSource(source(1000, 479, TOUCH))
		expect(Screen.Device:get()).toBe("Phone")
	end)

	it("changes at once when the input devices change, whatever the size", function()
		Screen._setSource(source(1000, 600, TOUCH))
		expect(Screen.Device:get()).toBe("Tablet")
		Screen._setSource(source(1000, 600)) -- a keyboard and mouse appear
		expect(Screen.Device:get()).toBe("Desktop")
	end)
end)

describe("Fable.Screen: Size, Orientation and SafeInsets", function()
	it("follows the size and the orientation", function()
		Screen._setSource(source(1920, 1080))
		expect(Screen.Size:get()).toBe(Vector2.new(1920, 1080))
		expect(Screen.Orientation:get()).toBe("Landscape")
		Screen._setSource(source(393, 852, TOUCH))
		expect(Screen.Size:get()).toBe(Vector2.new(393, 852))
		expect(Screen.Orientation:get()).toBe("Portrait")
		Screen._setSource(source(800, 800))
		expect(Screen.Orientation:get()).toBe("Landscape") -- a square screen counts as landscape
	end)

	it("follows the safe insets and reports them as a table of pixels", function()
		Screen._setSource({ insets = { Top = 78, Left = 62, Bottom = 0, Right = 62 } })
		expect(Screen.SafeInsets:get()).toEqual({ Top = 78, Left = 62, Bottom = 0, Right = 62 })
	end)

	it("works as a dependency of a Computed and updates it", function()
		local scope = Fable.scoped()
		Screen._setSource(source(1920, 1080))
		local columns = scope:Computed(function(use)
			return if use(Screen.Device) == "Phone" then 4 else 8
		end)
		expect(columns:get()).toBe(8)
		Screen._setSource(source(852, 393, TOUCH))
		expect(columns:get()).toBe(4)
		scope:destroy()
	end)
end)

describe("Fable.Screen: events and cleanup", function()
	it("does nothing while nothing changes and notifies once per real change", function()
		local scope = Fable.scoped()
		Screen._setSource(source(1920, 1080))
		local changes = 0
		scope:Observer(Screen.Device):onChange(function()
			changes += 1
		end)
		Screen._setSource(source(1920, 1080)) -- same values
		Screen._setSource(source(1600, 900)) -- other size, same device
		Fable.flush()
		expect(changes).toBe(0)
		Screen._setSource(source(852, 393, TOUCH))
		Fable.flush()
		expect(changes).toBe(1)
		scope:destroy()
	end)

	it("handles a burst of change events as one update", function()
		local scope = Fable.scoped()
		Screen._setSource(source(1920, 1080))
		local sizeChanges = 0
		scope:Observer(Screen.Size):onChange(function()
			sizeChanges += 1
		end)
		Screen._setSource(source(1000, 700), true) -- changes the source, does not update yet
		expect(Screen.Size:get()).toBe(Vector2.new(1920, 1080))
		for _ = 1, 10 do
			Screen._notify()
		end
		expect(Scheduler.pending()).toBe(1)
		Fable.flush()
		expect(Screen.Size:get()).toBe(Vector2.new(1000, 700))
		expect(sizeChanges).toBe(1)
		expect(Scheduler.pending()).toBe(0)
		scope:destroy()
	end)

	it("leaves nothing behind when the scope of a listener is destroyed", function()
		Screen._setSource(source(1920, 1080))
		local edges, live, connections =
			Debug.stats.edges, Debug.stats.live, Debug.stats.connections
		local scope = Fable.scoped()
		scope:Observer(Screen.Device):onChange(function() end)
		scope:Computed(function(use)
			return use(Screen.Size).X
		end)
		scope:destroy()
		expect(Debug.stats.edges).toBe(edges)
		expect(Debug.stats.live).toBe(live)
		expect(Debug.stats.connections).toBe(connections)
	end)
end)
