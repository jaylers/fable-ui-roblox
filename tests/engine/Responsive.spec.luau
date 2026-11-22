--!strict
--[=[
	Engine-only tests for Fable.Screen and ResponsiveGui: they need a real client (a LocalPlayer with a
	PlayerGui, real ScreenGuis with an AbsoluteSize, and the Studio Device Simulator). Run them in a Play
	session (Client datamodel) with scripts/studio/run-engine-tests.luau; in the Edit datamodel there is
	no LocalPlayer and every test returns at once.
]=]
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fable = require(ReplicatedStorage.Fable)
local Scale = require(ReplicatedStorage.Fable.Responsive.Scale)
local Testing = require(script.Parent.Testing)

local afterEach = Testing.afterEach
local describe = Testing.describe
local expect = Testing.expect
local it = Testing.it

local Screen: any = Fable.Screen
local player = Players.LocalPlayer

local function waitUntil(predicate: () -> boolean, timeoutSeconds: number): boolean
	local start = os.clock()
	while not predicate() and os.clock() - start < timeoutSeconds do
		task.wait()
	end
	return predicate()
end

local function close(a: number, b: number, tolerance: number?)
	expect(math.abs(a - b) <= (tolerance or 0.01)).toBe(true)
end

local function simulator(): any
	local ok, service = pcall(function()
		return game:GetService("StudioDeviceSimulatorService")
	end)
	return if ok then service else nil
end

local function setDevice(name: string)
	local service = simulator()
	for _, id in service:GetDeviceListAsync() do
		if service:GetDeviceInfoAsync(id).Name == name then
			service:SetDeviceAsync(id)
		end
	end
	task.wait(0.8)
end

afterEach(function()
	local service = simulator()
	if player ~= nil and service ~= nil then
		pcall(function()
			service:StopSimulationAsync()
		end)
		task.wait(0.5)
	end
end)

describe("Fable.Screen in the real engine", function()
	it("reads the camera's ViewportSize and keeps the two probe ScreenGuis", function()
		if player == nil then
			return
		end
		local playerGui = player:WaitForChild("PlayerGui")
		expect(Screen.Size:get()).toBe(workspace.CurrentCamera.ViewportSize)
		expect(playerGui:FindFirstChild("FableScreenProbeNone") ~= nil).toBe(true)
		expect(playerGui:FindFirstChild("FableScreenProbeCore") ~= nil).toBe(true)
		expect(Screen._connectionCount() > 0).toBe(true)
	end)

	it("reports safe insets that add up to the full screen: none = core + insets", function()
		if player == nil then
			return
		end
		task.wait(0.2)
		local playerGui = player:WaitForChild("PlayerGui")
		local none: any = playerGui:WaitForChild("FableScreenProbeNone")
		local core: any = playerGui:WaitForChild("FableScreenProbeCore")
		local insets = Screen.SafeInsets:get()
		close(core.AbsolutePosition.X - none.AbsolutePosition.X, insets.Left, 1)
		close(core.AbsolutePosition.Y - none.AbsolutePosition.Y, insets.Top, 1)
		close(none.AbsoluteSize.X - core.AbsoluteSize.X, insets.Left + insets.Right, 1)
		close(none.AbsoluteSize.Y - core.AbsoluteSize.Y, insets.Top + insets.Bottom, 1)
	end)

	it(
		"follows the Device Simulator: Phone on an iPhone, Desktop on a desktop, and back",
		function()
			if player == nil or simulator() == nil then
				return
			end
			setDevice("iPhone 17 Pro")
			expect(waitUntil(function()
				return Screen.Device:get() == "Phone"
			end, 5)).toBe(true)
			expect(Screen.Orientation:get()).toBe("Landscape")
			local insets = Screen.SafeInsets:get()
			expect(insets.Left > 0 and insets.Right > 0 and insets.Top > 0).toBe(true) -- notch and top bar
			setDevice("iPad 6th Generation")
			expect(waitUntil(function()
				return Screen.Device:get() == "Tablet"
			end, 5)).toBe(true)
			setDevice("Xbox One")
			expect(waitUntil(function()
				return Screen.Device:get() == "Console"
			end, 5)).toBe(true)
			setDevice("HD 1080")
			expect(waitUntil(function()
				return Screen.Device:get() == "Desktop"
			end, 5)).toBe(true)
		end
	)
end)

describe("scope:ResponsiveGui in the real engine", function()
	it("parents itself to the PlayerGui by default and measures the real AbsoluteSize", function()
		if player == nil then
			return
		end
		local scope = Fable.scoped()
		local gui = scope:ResponsiveGui({ Name = "EngineSpecGui" })
		expect(gui.Parent).toBe(player:WaitForChild("PlayerGui"))
		local root: any = gui:FindFirstChild("Root")
		local uiScale: any = root:FindFirstChildOfClass("UIScale")
		local available = (gui :: any).AbsoluteSize
		close(uiScale.Scale, Scale.compute(available, Vector2.new(1920, 1080), 1.5), 0.001)
		-- The Root fills the ScreenGui exactly, whatever the scale.
		close(root.AbsoluteSize.X, available.X, 1)
		close(root.AbsoluteSize.Y, available.Y, 1)
		scope:destroy()
	end)

	it("keeps scale positions meaning what they say: a centred child is centred", function()
		if player == nil then
			return
		end
		local scope = Fable.scoped()
		local child: any = scope:New "Frame" {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(300, 200),
		}
		local gui = scope:ResponsiveGui({ [Fable.Children] = { child } })
		task.wait()
		local available = (gui :: any).AbsoluteSize
		local centre = child.AbsolutePosition
			- (gui :: any).AbsolutePosition
			+ child.AbsoluteSize / 2
		close(centre.X, available.X / 2, 1)
		close(centre.Y, available.Y / 2, 1)
		scope:destroy()
	end)

	it(
		"gives a Px size its real pixels: a Frame of Px(300x200) measures 300x200 on screen",
		function()
			if player == nil then
				return
			end
			local scope = Fable.scoped()
			local frame: any = scope:New "Frame" { Size = scope:Px(UDim2.fromOffset(300, 200)) }
			scope:ResponsiveGui({ [Fable.Children] = { frame } })
			task.wait()
			close(frame.AbsoluteSize.X, 300, 1.5)
			close(frame.AbsoluteSize.Y, 200, 1.5)
			-- Screen.Scale is the scale the gui really has.
			local gui: any = frame:FindFirstAncestorOfClass("ScreenGui")
			close(Screen.Scale:get(), gui.Root:FindFirstChildOfClass("UIScale").Scale, 0.0005)
			scope:destroy()
		end
	)

	it("keeps a Px window inside the screen with Fit, on a phone", function()
		if player == nil or simulator() == nil then
			return
		end
		setDevice("iPhone 17 Pro")
		expect(waitUntil(function()
			return Screen.Device:get() == "Phone"
		end, 5)).toBe(true)
		task.wait(0.3)
		local scope = Fable.scoped()
		local window: any = scope:New "Frame" { Size = scope:Px(UDim2.fromOffset(900, 640)) }
		local gui: any = scope:ResponsiveGui({ [Fable.Children] = { window } })
		task.wait(0.3)
		local available = gui.AbsoluteSize
		expect(window.AbsoluteSize.X <= available.X and window.AbsoluteSize.Y <= available.Y).toBe(
			true
		)
		close(window.AbsoluteSize.X / window.AbsoluteSize.Y, 900 / 640, 0.03)
		-- Without Fit the same size would overflow.
		local free: any =
			scope:New "Frame" { Size = scope:Px(UDim2.fromOffset(900, 640), { Fit = false }) }
		scope:ResponsiveGui({ [Fable.Children] = { free } })
		task.wait(0.3)
		expect(free.AbsoluteSize.Y > available.Y).toBe(true)
		scope:destroy()
	end)

	it("rescales when the device changes (the engine's AbsoluteSize signal)", function()
		if player == nil or simulator() == nil then
			return
		end
		local scope = Fable.scoped()
		local gui = scope:ResponsiveGui({})
		local uiScale: any = (gui :: any).Root:FindFirstChildOfClass("UIScale")
		local before = uiScale.Scale
		setDevice("iPhone 17 Pro")
		expect(waitUntil(function()
			return math.abs(uiScale.Scale - before) > 0.05
		end, 5)).toBe(true)
		local available = (gui :: any).AbsoluteSize
		close(uiScale.Scale, Scale.compute(available, Vector2.new(1920, 1080), 1.5), 0.001)
		-- The window of the phone is far below 1 but never overflows: the whole 1920x1080 fits.
		expect(1920 * uiScale.Scale <= available.X + 1 and 1080 * uiScale.Scale <= available.Y + 1).toBe(
			true
		)
		scope:destroy()
	end)
end)
