--!strict
--[=[
	`Fable.Screen`: the player's screen as states, updated only when something changes.

	```lua
	local device = Fable.Screen.Device       -- state: "Phone" | "Tablet" | "Desktop" | "Console"
	scope:Computed(function(use)
		return if use(Fable.Screen.Device) == "Phone" then 4 else 8
	end)
	```

	* `Available` (Vector2, the area a default ResponsiveGui gets) and `Scale` (the scale such a ResponsiveGui
	  has: `min(fit, 1.5)` on the 1920x1080 canvas, 1080x1920 when taller than wide) are states too.
	* `Size` (Vector2, the camera's ViewportSize), `Device`, `Orientation` ("Landscape" | "Portrait") and
	  `SafeInsets` (`{ Top, Left, Bottom, Right }` in pixels, from the full screen to what
	  `ScreenInsets.CoreUISafeInsets` leaves: device cutouts and Roblox's top bar) are state objects.
	* Lazy: nothing is read or connected until the first use. Without a LocalPlayer (a server, a test)
	  it holds fixed defaults (1920x1080, Desktop, Landscape, no insets) and connects nothing, so
	  requiring Fable there never fails.
	* Event driven, never per frame: ViewportSize, the camera, the input-device flags and two probe
	  ScreenGuis (for the insets) report changes; a burst of events is one update, through the Scheduler.
	  A value is set only if it changed.
	* It is a singleton for the whole session; its own connections live as long as the session. Listeners
	  you attach with `scope:Observer(Fable.Screen.Device)` are cleaned up by your scope as usual.

	How the device is chosen (first rule that matches):
	  1. `Screen.setDevice(...)` override
	  2. `GuiService:IsTenFootInterface()`  -> Console
	  3. gamepad, and no touch, keyboard or mouse -> Console
	  4. touch, and not (keyboard and mouse), short side < `PhoneMaxShortSide` (500) -> Phone
	  5. touch, and not (keyboard and mouse) -> Tablet
	  6. otherwise -> Desktop
	The Phone/Tablet limit has a band of `Hysteresis` (20) points, so a window being resized around
	the limit does not flap: leaving Phone needs 520, going back needs less than 480.
]=]

local Scale = require(script.Parent.Scale)
local Scheduler = require(script.Parent.Parent.Core.Scheduler)
local Types = require(script.Parent.Parent.Types)
local Value = require(script.Parent.Parent.Core.Value)

export type Device = Types.Device
export type Orientation = Types.Orientation
export type Insets = Types.Insets

-- What the screen looks like at one moment. Tests (and the demo's preview) can supply their own.
export type Source = {
	size: Vector2,
	-- The area a default ResponsiveGui gets (what is left after the insets). Default: `size`.
	available: Vector2,
	touch: boolean,
	keyboard: boolean,
	mouse: boolean,
	gamepad: boolean,
	tenFoot: boolean,
	insets: Insets,
}

type Thresholds = { PhoneMaxShortSide: number, Hysteresis: number }

local DEFAULT_THRESHOLDS: Thresholds = { PhoneMaxShortSide = 500, Hysteresis = 20 }
local ZERO_INSETS: Insets = { Top = 0, Left = 0, Bottom = 0, Right = 0 }
local DEVICES: { [string]: boolean } =
	{ Phone = true, Tablet = true, Desktop = true, Console = true }

local function defaultSource(): Source
	return {
		size = Vector2.new(1920, 1080),
		available = Vector2.new(1920, 1080),
		touch = false,
		keyboard = true,
		mouse = true,
		gamepad = false,
		tenFoot = false,
		insets = ZERO_INSETS,
	}
end

local Screen = {}
local api: any = {}

local thresholds: Thresholds = table.clone(DEFAULT_THRESHOLDS)
local override: Device? = nil
local manual: Source? = nil

local state: { size: any, device: any, orientation: any, insets: any, available: any, scale: any }? =
	nil
local connectionCount = 0
local probes: { none: any, core: any }? = nil

-- The scale a ResponsiveGui with the default settings has in an area of this size.
local function defaultScale(available: Vector2): number
	local reference =
		Scale.reference(available, Scale.DEFAULT_REFERENCE, Scale.DEFAULT_REFERENCE_PORTRAIT)
	return Scale.compute(available, reference, Scale.DEFAULT_MAX)
end

--------------------------------------------------------------------------------
-- Classification (pure)
--------------------------------------------------------------------------------

--[=[
	Internal (public for tests). Chooses the device for `source`; `current` is the device chosen
	before, which only matters for the hysteresis band around the Phone/Tablet limit.
]=]
function Screen._classify(
	source: Source,
	current: Device?,
	forced: Device?,
	limits: Thresholds?
): Device
	if forced then
		return forced
	end
	local t = limits or thresholds
	if source.tenFoot then
		return "Console"
	end
	if source.gamepad and not (source.touch or source.keyboard or source.mouse) then
		return "Console"
	end
	if source.touch and not (source.keyboard and source.mouse) then
		local short = math.min(source.size.X, source.size.Y)
		local limit = t.PhoneMaxShortSide
		if current == "Phone" then
			return if short >= limit + t.Hysteresis then "Tablet" else "Phone"
		elseif current == "Tablet" then
			return if short < limit - t.Hysteresis then "Phone" else "Tablet"
		end
		return if short < limit then "Phone" else "Tablet"
	end
	return "Desktop"
end

local function orientationOf(size: Vector2): Orientation
	return if size.X < size.Y then "Portrait" else "Landscape"
end

local function sameInsets(a: Insets, b: Insets): boolean
	return a.Top == b.Top and a.Left == b.Left and a.Bottom == b.Bottom and a.Right == b.Right
end

--------------------------------------------------------------------------------
-- Reading the engine
--------------------------------------------------------------------------------

local function service(name: string): any
	local ok, result = pcall(function()
		return game:GetService(name)
	end)
	return if ok then result else nil
end

local function localPlayer(): any
	local players = service("Players")
	if players == nil then
		return nil
	end
	local ok, player = pcall(function()
		return players.LocalPlayer
	end)
	return if ok then player else nil
end

local function camera(): any
	local workspaceService = service("Workspace")
	if workspaceService == nil then
		return nil
	end
	local ok, current = pcall(function()
		return workspaceService.CurrentCamera
	end)
	return if ok then current else nil
end

local function flag(input: any, name: string, fallback: boolean): boolean
	if input == nil then
		return fallback
	end
	local ok, value = pcall(function()
		return input[name]
	end)
	return if ok and type(value) == "boolean" then value else fallback
end

local function round(n: number): number
	return math.floor(n + 0.5)
end

-- The two probe ScreenGuis give the insets: `None` is the whole screen, `CoreUISafeInsets` what is
-- left after the device cutouts and the top bar. (GuiService:GetSafeZoneOffsets needs a capability
-- that game scripts do not have.)
local function readInsets(): Insets
	local pair = probes
	if pair == nil then
		return ZERO_INSETS
	end
	local ok, result = pcall(function()
		local np, ns = pair.none.AbsolutePosition, pair.none.AbsoluteSize
		local cp, cs = pair.core.AbsolutePosition, pair.core.AbsoluteSize
		return {
			Top = math.max(0, round(cp.Y - np.Y)),
			Left = math.max(0, round(cp.X - np.X)),
			Bottom = math.max(0, round((np.Y + ns.Y) - (cp.Y + cs.Y))),
			Right = math.max(0, round((np.X + ns.X) - (cp.X + cs.X))),
		}
	end)
	return if ok then result else ZERO_INSETS
end

local function readEngine(): Source
	local source = defaultSource()
	local current = camera()
	if current ~= nil then
		local ok, size = pcall(function()
			return current.ViewportSize
		end)
		if ok and typeof(size) == "Vector2" and size.X > 0 and size.Y > 0 then
			source.size = size
		end
	end
	local input = service("UserInputService")
	if input ~= nil then
		source.touch = flag(input, "TouchEnabled", false)
		source.keyboard = flag(input, "KeyboardEnabled", true)
		source.mouse = flag(input, "MouseEnabled", true)
		source.gamepad = flag(input, "GamepadEnabled", false)
	end
	local guiService = service("GuiService")
	if guiService ~= nil then
		local ok, tenFoot = pcall(function()
			return guiService:IsTenFootInterface()
		end)
		source.tenFoot = ok and tenFoot == true
	end
	source.insets = readInsets()
	source.available = source.size
	local pair = probes
	if pair ~= nil then
		local ok, size = pcall(function()
			return pair.core.AbsoluteSize
		end)
		if ok and typeof(size) == "Vector2" and size.X > 0 and size.Y > 0 then
			source.available = size
		end
	end
	return source
end

local function snapshot(): Source
	local source = manual
	if source ~= nil then
		return source
	end
	return readEngine()
end

--------------------------------------------------------------------------------
-- Updating the states
--------------------------------------------------------------------------------

local function recompute()
	local current = state
	if current == nil then
		return
	end
	local source = snapshot()
	if current.size._value ~= source.size then
		current.size:set(source.size)
	end
	local orientation = orientationOf(source.size)
	if current.orientation._value ~= orientation then
		current.orientation:set(orientation)
	end
	local device = Screen._classify(source, current.device._value, override)
	if current.device._value ~= device then
		current.device:set(device)
	end
	if not sameInsets(current.insets._value, source.insets) then
		current.insets:set(table.clone(source.insets))
	end
	if current.available._value ~= source.available then
		current.available:set(source.available)
	end
	local scale = defaultScale(source.available)
	if current.scale._value ~= scale then
		current.scale:set(scale)
	end
end

-- Events only mark the screen as changed; one queued update handles any number of them.
local refresher = {
	_queued = false,
	_run = function()
		recompute()
	end,
}

local function schedule()
	if not refresher._queued then
		refresher._queued = true
		Scheduler.enqueue(refresher)
	end
end

local function listen(signal: any)
	local ok, connection = pcall(function()
		return signal:Connect(schedule)
	end)
	if ok and connection then
		connectionCount += 1
	end
end

local cameraConnection: any = nil

local function bindCamera()
	if cameraConnection ~= nil then
		cameraConnection:Disconnect()
		cameraConnection = nil
		connectionCount -= 1
	end
	local current = camera()
	if current ~= nil then
		cameraConnection = current:GetPropertyChangedSignal("ViewportSize"):Connect(schedule)
		connectionCount += 1
	end
end

local function createProbes(playerGui: any)
	local function make(name: string, insets: any): any
		local gui = Instance.new("ScreenGui")
		gui.Name = name
		gui.ResetOnSpawn = false
		gui.ScreenInsets = insets
		gui.Parent = playerGui
		return gui
	end
	local created = {
		none = make("FableScreenProbeNone", Enum.ScreenInsets.None),
		core = make("FableScreenProbeCore", Enum.ScreenInsets.CoreUISafeInsets),
	}
	probes = created
	for _, gui in { created.none, created.core } do
		listen(gui:GetPropertyChangedSignal("AbsoluteSize"))
		listen(gui:GetPropertyChangedSignal("AbsolutePosition"))
	end
end

-- Connects to the engine. Only done on a client (there is a LocalPlayer).
local function connectEngine()
	local player = localPlayer()
	if player == nil then
		return
	end
	bindCamera()
	local workspaceService = service("Workspace")
	if workspaceService ~= nil then
		-- A new camera needs its own ViewportSize signal.
		pcall(function()
			workspaceService:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
				bindCamera()
				schedule()
			end)
			connectionCount += 1
		end)
	end
	local input = service("UserInputService")
	if input ~= nil then
		for _, name in { "TouchEnabled", "KeyboardEnabled", "MouseEnabled", "GamepadEnabled" } do
			listen(input:GetPropertyChangedSignal(name))
		end
		listen(input.GamepadConnected)
		listen(input.GamepadDisconnected)
	end
	local playerGui = player:FindFirstChild("PlayerGui")
	if playerGui ~= nil then
		createProbes(playerGui)
	else
		task.spawn(function()
			local waited = player:WaitForChild("PlayerGui", 30)
			if waited ~= nil and probes == nil then
				createProbes(waited)
				schedule()
			end
		end)
	end
end

local function ensure()
	if state ~= nil then
		return
	end
	local source = snapshot()
	local scratch: any = {}
	local created = {
		size = Value.new(scratch, source.size),
		device = Value.new(scratch, Screen._classify(source, nil, override)),
		orientation = Value.new(scratch, orientationOf(source.size)),
		insets = Value.new(scratch, table.clone(source.insets)),
		available = Value.new(scratch, source.available),
		scale = Value.new(scratch, defaultScale(source.available)),
	}
	state = created
	rawset(api, "Size", created.size)
	rawset(api, "Device", created.device)
	rawset(api, "Orientation", created.orientation)
	rawset(api, "SafeInsets", created.insets)
	rawset(api, "Available", created.available)
	rawset(api, "Scale", created.scale)
	if manual == nil then
		connectEngine()
		-- The probes (if any) were created just now and have no size yet. Queue an update rather than
		-- calling Value:set from here: this may run inside a Computed.
		if probes ~= nil then
			schedule()
		end
	end
end

--------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------

--[=[
	Forces the device (for testing a layout, or when you know better). `nil` goes back to automatic.
]=]
function api.setDevice(device: Device?)
	if device ~= nil and not DEVICES[device] then
		error(
			`[Fable] Screen.setDevice expects "Phone", "Tablet", "Desktop", "Console" or nil, got {tostring(
				device
			)}`,
			2
		)
	end
	override = device
	ensure()
	recompute()
end

--[=[
	Changes the numbers used to choose the device: `PhoneMaxShortSide` (default 500) and `Hysteresis`
	(default 20). Only the fields you pass change.
]=]
function api.setThresholds(values: { PhoneMaxShortSide: number?, Hysteresis: number? })
	if type(values) ~= "table" then
		error("[Fable] Screen.setThresholds expects a table such as { PhoneMaxShortSide = 500 }", 2)
	end
	for key, value in values do
		if key ~= "PhoneMaxShortSide" and key ~= "Hysteresis" then
			error(`[Fable] Screen.setThresholds: unknown field '{tostring(key)}'`, 2)
		end
		if type(value) ~= "number" or value < 0 then
			error(`[Fable] Screen.setThresholds: '{key}' must be a number >= 0`, 2)
		end
		(thresholds :: any)[key] = value
	end
	ensure()
	recompute()
end

--[=[
	Internal (for tests and the demo's device preview): replaces what is read from the engine by
	`source` (missing fields take the defaults), or restores the engine with `nil`. Updates the
	states at once (unless `quiet`, then call `_notify`).
]=]
function api._setSource(source: any, quiet: boolean?)
	if source == nil then
		manual = nil
	else
		local merged = defaultSource()
		for key, value in source do
			(merged :: any)[key] = value
		end
		if source.available == nil then
			merged.available = merged.size
		end
		manual = merged
	end
	ensure()
	if not quiet then
		recompute()
	end
end

--[=[
	Internal (for tests): reports "something changed", as the engine signals do. Any number of
	calls before the next flush is one update.
]=]
api._notify = schedule

--[=[
	Internal (for tests): back to the engine, no override and the default thresholds.
]=]
function api._reset()
	manual = nil
	override = nil
	thresholds = table.clone(DEFAULT_THRESHOLDS)
	if state ~= nil then
		recompute()
	end
end

--[=[
	Internal (for tests): true once the states exist.
]=]
function api._isActive(): boolean
	return state ~= nil
end

--[=[
	Internal (for tests): how many engine connections the singleton holds.
]=]
function api._connectionCount(): number
	return connectionCount
end

-- Internal (for tests): the pure device rules.
api._classify = Screen._classify

local lazy = {
	Size = true,
	Device = true,
	Orientation = true,
	SafeInsets = true,
	Available = true,
	Scale = true,
}
setmetatable(api, {
	__index = function(_, key: any)
		if lazy[key] then
			ensure()
			return rawget(api, key)
		end
		return nil
	end,
})

return api
