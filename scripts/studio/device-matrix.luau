-- Checks the responsive inventory demo on one simulated device (Milestone 6.5).
--
-- Rojo syncs this file as the module `ReplicatedStorage.Benchmarks.DeviceMatrix`. In a Play session that
-- runs examples/responsive-inventory.client.luau (it is in StarterPlayerScripts in dev.project.json), send
-- with the Roblox_Studio MCP tool `execute_luau` (datamodel_type "Client"):
--
--     return require(game.ReplicatedStorage.Benchmarks.DeviceMatrix)("iPhone 17 Pro", true)
--
-- Arguments: a device name from StudioDeviceSimulatorService's list (nil = leave the device as it is) and
-- `landscape` (false = portrait). (`require` caches the module for the Play session: after editing this file
-- use `require(game.ReplicatedStorage.Benchmarks.DeviceMatrix:Clone())`.) The device stays active afterwards, so a screenshot can follow; call
-- `StopSimulationAsync()` when done. The result ends with `RESULT: PASS` or `RESULT: FAIL`.
--
-- Checks (the pass criteria of spec 5.4 and the owner's numbers):
--   * the window, header, body, grid and (if visible) details panel lie inside the available area, which
--     ScreenInsets = CoreUISafeInsets keeps clear of the notch and the top bar;
--   * the window keeps its aspect ratio (it is not stretched or squeezed);
--   * every visible text is at least 12 real pixels (TextSize x UIScale), nothing is cut off (TextFits);
--   * every visible button is at least 44 real pixels in both directions.
local MIN_TEXT = 12
local MIN_BUTTON = 44

return function(DEVICE: string?, landscape: boolean?): string
	local LANDSCAPE = landscape ~= false
	local RS = game:GetService("ReplicatedStorage")
	local Fable = require(RS.Fable)
	local svc = game:GetService("StudioDeviceSimulatorService")
	-- Touch Fable.Screen before the device changes, so it is already listening and sees the change.
	Fable.Screen.Device:get()

	if DEVICE ~= nil then
		local ids = {}
		for _, id in svc:GetDeviceListAsync() do
			ids[svc:GetDeviceInfoAsync(id).Name] = id
		end
		assert(ids[DEVICE], "unknown device " .. DEVICE)
		local wanted = Enum.ScreenOrientation.Portrait
		if LANDSCAPE then
			wanted = Enum.ScreenOrientation.LandscapeLeft
		end
		pcall(function()
			svc:SetOrientationAsync(wanted) -- only phones and tablets can rotate
		end)
		svc:SetDeviceAsync(ids[DEVICE])
		task.wait(1.5)
	end

	local lines = {}
	local failures = 0
	local function add(text)
		table.insert(lines, text)
	end
	local function fail(text)
		failures += 1
		add("  FAIL " .. text)
	end

	local pg = game:GetService("Players").LocalPlayer.PlayerGui
	local gui = pg:FindFirstChild("ResponsiveInventory")
	if not gui then
		return "no ResponsiveInventory ScreenGui in PlayerGui"
	end
	local root = gui:FindFirstChild("Root")
	local uiScale = root:FindFirstChildOfClass("UIScale")
	local scale = uiScale.Scale
	local screen = Fable.Screen
	local viewport = workspace.CurrentCamera.ViewportSize
	local insets = screen.SafeInsets:get()
	add(
		`== {DEVICE or "current device"} | viewport {viewport.X}x{viewport.Y} | Fable: {screen.Device:get()}, {screen.Orientation:get()} | available {gui.AbsoluteSize.X}x{gui.AbsoluteSize.Y} | scale {string.format(
			"%.3f",
			scale
		)} | safe T{insets.Top} L{insets.Left} B{insets.Bottom} R{insets.Right}`
	)

	local origin, area = gui.AbsolutePosition, gui.AbsoluteSize
	local function inside(item: GuiObject, name: string)
		local p, s = item.AbsolutePosition - origin, item.AbsoluteSize
		local ok = p.X >= -1 and p.Y >= -1 and p.X + s.X <= area.X + 1 and p.Y + s.Y <= area.Y + 1
		add(
			`  {if ok then "ok  " else "FAIL"} {name}: {math.floor(p.X)},{math.floor(p.Y)} {math.floor(
				s.X
			)}x{math.floor(s.Y)} inside {math.floor(area.X)}x{math.floor(area.Y)}`
		)
		if not ok then
			failures += 1
		end
	end

	local window = root:FindFirstChild("Window")
	inside(window, "Window")
	for _, name in { "Header", "Body" } do
		inside(window[name], name)
	end
	inside(window.Body.Grid, "Grid")
	if window.Body.Details.Visible then
		inside(window.Body.Details, "Details panel")
	end

	-- Not stretched or squeezed: the window's real size is its design size times the scale.
	local expected = Vector2.new(window.Size.X.Offset, window.Size.Y.Offset) * scale
	local real = window.AbsoluteSize
	if math.abs(real.X - expected.X) > 1 or math.abs(real.Y - expected.Y) > 1 then
		fail(`window is {real} but should be {expected} (design size x scale)`)
	else
		add(
			`  ok   window {math.floor(real.X)}x{math.floor(real.Y)} = design size x {string.format(
				"%.3f",
				scale
			)} (aspect kept)`
		)
	end

	local function shown(item: GuiObject): boolean
		local node: Instance? = item
		while node and node ~= gui do
			if node:IsA("GuiObject") and not node.Visible then
				return false
			end
			node = node.Parent
		end
		return true
	end

	local smallestText, smallestName = math.huge, ""
	local smallestButton, smallestButtonName = math.huge, ""
	local cutOff = {}
	local texts, buttons = 0, 0
	for _, item in window:GetDescendants() do
		if (item:IsA("TextLabel") or item:IsA("TextButton")) and shown(item) then
			texts += 1
			local pixels = (item :: any).TextSize * scale
			if pixels < smallestText then
				smallestText, smallestName = pixels, item.Name
			end
			if not (item :: any).TextFits then
				table.insert(cutOff, item.Name .. ":" .. (item :: any).Text:gsub("\n", " "))
			end
		end
		if item:IsA("TextButton") and shown(item) then
			buttons += 1
			local s = item.AbsoluteSize
			local m = math.min(s.X, s.Y)
			if m < smallestButton then
				smallestButton, smallestButtonName =
					m, item.Name .. "(" .. (item :: any).Text:gsub("\n", " ") .. ")"
			end
		end
	end
	if smallestText < MIN_TEXT then
		fail(
			`smallest text is {string.format("%.1f", smallestText)} px ({smallestName}), under {MIN_TEXT}`
		)
	else
		add(
			`  ok   {texts} texts, smallest {string.format("%.1f", smallestText)} px (>= {MIN_TEXT})`
		)
	end
	if smallestButton < MIN_BUTTON then
		fail(
			`smallest button is {string.format("%.1f", smallestButton)} px {smallestButtonName}, under {MIN_BUTTON}`
		)
	else
		add(
			`  ok   {buttons} buttons, smallest {string.format("%.1f", smallestButton)} px (>= {MIN_BUTTON})`
		)
	end
	if #cutOff > 0 then
		fail("text does not fit: " .. table.concat(cutOff, ", "):sub(1, 200))
	else
		add("  ok   no text is cut off (TextFits)")
	end

	add(if failures == 0 then "RESULT: PASS" else `RESULT: FAIL ({failures})`)
	return table.concat(lines, "\n")
end
