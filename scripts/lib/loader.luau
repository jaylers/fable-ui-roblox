--!nocheck
--[=[
	Shared Lune runtime for Fable's scripts (test runner, benchmarks).

	Builds the dev place with Rojo, loads it with @lune/roblox and provides a small
	module loader that executes each ModuleScript's source with a Roblox-like
	environment (`script`, `require(ModuleScript)`, `game`, `task`, ...).

	Only things that do not need the Roblox engine work here (reactive core).
]=]

local datetime = require("@lune/datetime")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local task = require("@lune/task")

local PLACE_PATH = "build/dev.rbxl"

local Loader = {}

local function newSignal()
	local listeners = {}
	local signal = {}

	function signal.Connect(_, callback)
		local connection = { Connected = true }
		listeners[connection] = callback
		function connection.Disconnect()
			connection.Connected = false
			listeners[connection] = nil
		end
		connection.disconnect = connection.Disconnect
		return connection
	end

	function signal.Once(self, callback)
		local connection
		connection = self:Connect(function(...)
			connection:Disconnect()
			callback(...)
		end)
		return connection
	end

	function signal.Wait()
		local thread = coroutine.running()
		local connection
		connection = signal:Connect(function(...)
			connection:Disconnect()
			task.spawn(thread, ...)
		end)
		return coroutine.yield()
	end

	function signal.Fire(_, ...)
		for _, callback in listeners do
			task.spawn(callback, ...)
		end
	end

	return signal
end

--[=[
	Builds and loads the dev place, and returns a runtime:
	  { game, loadModule(moduleScript), stop() }
	Call `stop()` when finished so the Heartbeat driver does not keep Lune alive.
]=]
function Loader.create()
	-- 1. Build and load the dev place ---------------------------------------------
	fs.writeDir("build")
	local built = process.exec("rojo", { "build", "dev.project.json", "-o", PLACE_PATH })
	if not built.ok then
		print("[Fable] rojo build failed:\n" .. built.stderr)
		process.exit(1)
	end
	local game = roblox.deserializePlace(fs.readFile(PLACE_PATH))

	-- 2. Roblox-like runtime pieces ------------------------------------------------
	local runtimeFlags = { isClient = true }
	local Heartbeat = newSignal()
	local fakeServices = {
		-- Studio-only service; Jest uses it just to label test files.
		CoreScriptSyncService = {
			GetScriptFilePath = function(_, instance)
				return instance:GetFullName()
			end,
		},
		HttpService = {
			JSONEncode = function(_, value)
				return serde.encode("json", value)
			end,
			JSONDecode = function(_, text)
				return serde.decode("json", text)
			end,
			GenerateGUID = function()
				return "00000000-0000-0000-0000-000000000000"
			end,
		},
		RunService = {
			Heartbeat = Heartbeat,
			Stepped = newSignal(),
			RenderStepped = newSignal(),
			IsStudio = function()
				return false
			end,
			-- Behaves like a client, so Fable uses RenderStepped; tests flip this to check the server path.
			IsClient = function()
				return runtimeFlags.isClient
			end,
			IsServer = function()
				return not runtimeFlags.isClient
			end,
		},
		-- Only the setting Fable reads. The real property is read-only; tests use Fable's own override.
		GuiService = {
			ReducedMotionEnabled = false,
		},
		-- Just GetValue, with the common styles. The real engine values are checked in Studio.
		TweenService = {
			GetValue = function(_, alpha, style, direction)
				local function ease(a)
					local name = style.Name
					if name == "Quad" then
						return a * a
					elseif name == "Cubic" then
						return a * a * a
					elseif name == "Sine" then
						return 1 - math.cos(a * math.pi / 2)
					end
					return a
				end
				local d = direction.Name
				if d == "In" then
					return ease(alpha)
				elseif d == "Out" then
					return 1 - ease(1 - alpha)
				end
				if alpha < 0.5 then
					return ease(alpha * 2) / 2
				end
				return 1 - ease((1 - alpha) * 2) / 2
			end,
		},
	}

	local gameProxy = setmetatable({
		GetService = function(_, name)
			return fakeServices[name] or game:GetService(name)
		end,
	}, {
		__index = function(_, key)
			return game[key]
		end,
	})

	local baseEnv = {
		Instance = roblox.Instance,
		Enum = roblox.Enum,
		CFrame = roblox.CFrame,
		Color3 = roblox.Color3,
		UDim = roblox.UDim,
		UDim2 = roblox.UDim2,
		Vector2 = roblox.Vector2,
		Vector3 = roblox.Vector3,
		Rect = roblox.Rect,
		BrickColor = roblox.BrickColor,
		NumberRange = roblox.NumberRange,
		NumberSequence = roblox.NumberSequence,
		ColorSequence = roblox.ColorSequence,
		game = gameProxy,
		unpack = table.unpack,
		tick = os.clock,
		time = os.clock,
		_G = {},
		_VERSION = "Luau",
		task = task,
		shared = {},
		-- Only the fields Fable reads.
		TweenInfo = {
			new = function(time, style, direction, repeatCount, reverses, delayTime)
				return {
					Time = time or 1,
					EasingStyle = style or roblox.Enum.EasingStyle.Quad,
					EasingDirection = direction or roblox.Enum.EasingDirection.Out,
					RepeatCount = repeatCount or 0,
					Reverses = reverses or false,
					DelayTime = delayTime or 0,
				}
			end,
		},
		DateTime = {
			now = function()
				local now = datetime.now()
				return {
					UnixTimestamp = now.unixTimestamp,
					UnixTimestampMillis = now.unixTimestampMillis,
				}
			end,
		},
	}

	-- Jest-Lua's runtime falls back to loadstring when debug.loadmodule is unavailable (it is
	-- Studio-only). Give it a loadstring whose chunks see the Roblox-like globals (`game`, ...).
	-- Standard Luau globals (math, string, pcall, ...) are visible to luau.load chunks on their own.
	baseEnv.loadstring = function(source, chunkName)
		local chunk, loadError = luau.load(source, {
			debugName = chunkName,
			environment = table.clone(baseEnv),
		})
		if not chunk then
			return nil, loadError
		end
		return chunk
	end

	-- Lune's Instance lacks WaitForChild; everything is already loaded, so find immediately.
	roblox.implementMethod("Instance", "WaitForChild", function(self, name)
		local child = self:FindFirstChild(name)
		if child == nil then
			error(`[Fable] {name} is not a valid member of {self:GetFullName()}`)
		end
		return child
	end)

	-- Jest-Lua uses the deprecated lowercase alias.
	roblox.implementMethod("Instance", "isA", function(self, className)
		return self:IsA(className)
	end)

	-- Fake engine signals. Lune's Instances have no events at all, so the pieces Fable relies on
	-- are provided here: Instance.Destroying, GetPropertyChangedSignal, BindableEvent.Event/Fire
	-- and a few GuiButton events. They are real signal objects (Connect/Disconnect) with an extra
	-- `Fire` that tests use to simulate the engine; `typeof` reports them as "RBXScriptSignal".
	-- Lune cannot hook Instance:Destroy() or property writes, so the engine never fires them by
	-- itself here: tests/helpers.luau fires them where a real engine would.
	local signalStore = setmetatable({}, { __mode = "k" })
	local fakeSignals = setmetatable({}, { __mode = "k" })

	local function getSignal(instance, key)
		local perInstance = signalStore[instance]
		if perInstance == nil then
			perInstance = {}
			signalStore[instance] = perInstance
		end
		local signal = perInstance[key]
		if signal == nil then
			signal = newSignal()
			perInstance[key] = signal
			fakeSignals[signal] = true
		end
		return signal
	end

	roblox.implementProperty("Instance", "Destroying", function(self)
		return getSignal(self, "Destroying")
	end)
	roblox.implementMethod("Instance", "GetPropertyChangedSignal", function(self, name)
		return getSignal(self, "changed:" .. name)
	end)
	roblox.implementProperty("BindableEvent", "Event", function(self)
		return getSignal(self, "Event")
	end)
	roblox.implementMethod("BindableEvent", "Fire", function(self, ...)
		getSignal(self, "Event"):Fire(...)
	end)
	for _, eventName in { "Activated", "MouseButton1Click", "MouseButton1Down", "MouseButton1Up" } do
		roblox.implementProperty("GuiButton", eventName, function(self)
			return getSignal(self, eventName)
		end)
	end

	-- Lune knows AbsoluteSize / AbsolutePosition of GUI objects but has no default for them (the
	-- engine computes them), so reading one fails until it is set. Every GUI object starts at 0 here;
	-- tests set them with tests/helpers.luau setAndNotify, which also fires the changed signal.
	local realNew = roblox.Instance.new
	baseEnv.Instance = setmetatable({
		new = function(className, parent)
			local instance = realNew(className, parent)
			if instance:IsA("GuiBase2d") then
				instance.AbsoluteSize = roblox.Vector2.new(0, 0)
				instance.AbsolutePosition = roblox.Vector2.new(0, 0)
			end
			return instance
		end,
	}, {
		__index = roblox.Instance,
	})

	local realTypeof = typeof
	baseEnv.typeof = function(value)
		if fakeSignals[value] ~= nil then
			return "RBXScriptSignal"
		end
		return realTypeof(value)
	end

	-- 3. Module loader ------------------------------------------------------------------
	local cache = {}

	local function loadModule(moduleScript)
		local cached = cache[moduleScript]
		if cached then
			if cached.loading then
				error(`[Fable] Cyclic require detected at {moduleScript:GetFullName()}`)
			end
			return cached.value
		end

		local entry = { loading = true }
		cache[moduleScript] = entry

		-- luau.load copies raw keys only (metatable __index is ignored), so flatten the env.
		local env = table.clone(baseEnv)
		env.script = moduleScript
		env.require = function(target)
			if typeof(target) ~= "Instance" or not target:IsA("ModuleScript") then
				error(`[Fable] require expects a ModuleScript instance, got {typeof(target)}`)
			end
			return loadModule(target)
		end

		local chunk, loadError = luau.load(moduleScript.Source, {
			debugName = moduleScript:GetFullName(),
			environment = env,
		})
		if not chunk then
			error(`[Fable] Failed to compile {moduleScript:GetFullName()}: {loadError}`)
		end

		entry.value = chunk()
		entry.loading = false
		return entry.value
	end

	-- Drive Heartbeat so Promise-based code in Jest can make progress.
	local running = true
	task.spawn(function()
		while running do
			task.wait()
			Heartbeat:Fire(1 / 60)
		end
	end)

	-- Runs a chunk of source (a snippet from the documentation) with the same Roblox-like globals as the
	-- modules, plus `extra` (for example ReplicatedStorage). Returns the chunk's error, or nil.
	local function runSnippet(source, debugName, extra)
		local env = table.clone(baseEnv)
		for key, value in extra do
			env[key] = value
		end
		env.require = function(target)
			if typeof(target) ~= "Instance" or not target:IsA("ModuleScript") then
				error(`[Fable] require expects a ModuleScript instance, got {typeof(target)}`)
			end
			return loadModule(target)
		end
		local chunk, loadError = luau.load(source, { debugName = debugName, environment = env })
		if not chunk then
			return loadError
		end
		local ok, runError = pcall(chunk)
		if not ok then
			return tostring(runError)
		end
		return nil
	end

	return {
		game = game,
		runSnippet = runSnippet,
		runtimeFlags = runtimeFlags,
		-- The fake services Fable sees (RunService, TweenService, GuiService, ...).
		services = fakeServices,
		loadModule = loadModule,
		stop = function()
			running = false
		end,
	}
end

return Loader
