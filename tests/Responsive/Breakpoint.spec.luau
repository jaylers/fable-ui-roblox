--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Breakpoint = require(ReplicatedStorage.Fable.Responsive.Breakpoint)
local Debug = require(ReplicatedStorage.Fable.Core.Debug)
local Fable = require(ReplicatedStorage.Fable)

local afterEach = JestGlobals.afterEach
local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

local Screen: any = Fable.Screen

afterEach(function()
	Screen._reset()
	Fable.flush()
end)

local function device(name: string)
	local sources: { [string]: any } = {
		Phone = { touch = true, keyboard = false, mouse = false, size = Vector2.new(852, 393) },
		Tablet = { touch = true, keyboard = false, mouse = false, size = Vector2.new(1024, 768) },
		Desktop = { size = Vector2.new(1920, 1080) },
		Console = { tenFoot = true, gamepad = true, keyboard = false, mouse = false },
	}
	Screen._setSource(sources[name])
end

describe("Breakpoint.resolve", function()
	it("uses the exact value for a device that is listed", function()
		local resolved = Breakpoint.resolve({ Phone = 1, Tablet = 2, Desktop = 3, Console = 4 })
		expect(resolved).toEqual({ Phone = 1, Tablet = 2, Desktop = 3, Console = 4 })
	end)

	it("uses the nearest listed device for one that is not", function()
		local resolved = Breakpoint.resolve({ Phone = "p", Desktop = "d" })
		expect(resolved.Tablet).toBe("p") -- Phone and Desktop are equally near: the smaller wins
		expect(resolved.Console).toBe("d")
		local other = Breakpoint.resolve({ Tablet = "t", Console = "c" })
		expect(other.Phone).toBe("t")
		expect(other.Desktop).toBe("t") -- Tablet and Console are equally near: the smaller wins
	end)

	it("fills every device from a single value", function()
		local resolved = Breakpoint.resolve({ Tablet = 7 })
		expect(resolved).toEqual({ Phone = 7, Tablet = 7, Desktop = 7, Console = 7 })
	end)

	it("sends Console to Desktop before Tablet", function()
		local resolved = Breakpoint.resolve({ Phone = 1, Tablet = 2, Desktop = 3 })
		expect(resolved.Console).toBe(3)
		local noDesktop = Breakpoint.resolve({ Phone = 1, Tablet = 2 })
		expect(noDesktop.Console).toBe(2)
	end)
end)

describe("scope:Breakpoint", function()
	it("follows Fable.Screen.Device", function()
		local scope = Fable.scoped()
		local size = scope:Breakpoint({
			Phone = UDim2.fromOffset(700, 500),
			Tablet = UDim2.fromOffset(800, 560),
			Desktop = UDim2.fromOffset(900, 640),
		})
		device("Desktop")
		expect(size:get()).toBe(UDim2.fromOffset(900, 640))
		device("Tablet")
		expect(size:get()).toBe(UDim2.fromOffset(800, 560))
		device("Phone")
		expect(size:get()).toBe(UDim2.fromOffset(700, 500))
		device("Console")
		expect(size:get()).toBe(UDim2.fromOffset(900, 640)) -- nearest to Console is Desktop
		scope:destroy()
	end)

	it("can be bound to a property, which changes with the device", function()
		local scope = Fable.scoped()
		local frame = scope:New "Frame" {
			Size = scope:Breakpoint({
				Phone = UDim2.fromOffset(10, 10),
				Desktop = UDim2.fromOffset(20, 20),
			}),
		}
		device("Desktop")
		Fable.flush()
		expect((frame :: any).Size).toBe(UDim2.fromOffset(20, 20))
		device("Phone")
		Fable.flush()
		expect((frame :: any).Size).toBe(UDim2.fromOffset(10, 10))
		scope:destroy()
	end)

	it("holds any kind of value", function()
		local scope = Fable.scoped()
		local text = scope:Breakpoint({ Phone = "small", Desktop = "large" })
		local columns = scope:Breakpoint({ Phone = 4, Desktop = 8 })
		device("Phone")
		local got: { any } = { text:get(), columns:get() }
		expect(got[1]).toBe("small")
		expect(got[2]).toBe(4)
		scope:destroy()
	end)

	it("is read inside another Computed with use", function()
		local scope = Fable.scoped()
		local columns = scope:Breakpoint({ Phone = 4, Desktop = 8 })
		local cell = scope:Computed(function(use)
			return 800 // use(columns)
		end)
		device("Desktop")
		expect(cell:get()).toBe(100)
		device("Phone")
		expect(cell:get()).toBe(200)
		scope:destroy()
	end)

	it("reads a value that is a state, and follows it", function()
		local scope = Fable.scoped()
		local phoneSize = scope:Value(20)
		local text = scope:Breakpoint({ Phone = phoneSize, Desktop = 14 })
		device("Desktop")
		expect(text:get()).toBe(14)
		device("Phone")
		expect(text:get()).toBe(20)
		phoneSize:set(24)
		expect(text:get()).toBe(24)
		scope:destroy()
	end)

	it("rejects a key that is not a device and an empty table", function()
		local scope = Fable.scoped()
		expect(function()
			scope:Breakpoint({ Watch = 1 })
		end).toThrow("[Fable]")
		expect(function()
			scope:Breakpoint({})
		end).toThrow("[Fable]")
		expect(function()
			(scope :: any):Breakpoint(5)
		end).toThrow("[Fable]")
		scope:destroy()
	end)

	it("leaves nothing behind when its scope is destroyed", function()
		device("Desktop")
		local edges, live = Debug.stats.edges, Debug.stats.live
		local scope = Fable.scoped()
		local value = scope:Breakpoint({ Phone = 1, Desktop = 2 })
		value:get()
		scope:destroy()
		expect(Debug.stats.edges).toBe(edges)
		expect(Debug.stats.live).toBe(live)
	end)
end)
