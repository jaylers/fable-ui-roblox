--!nocheck
--[=[
	Runs the Jest-Lua test suite under Lune (no Roblox Studio needed).

	Usage:  lune run scripts/run-tests [-- <testPathPattern>]

	How it works:
	  1. `rojo build dev.project.json` produces a place file.
	  2. The place is loaded with @lune/roblox, which gives us real Instance trees.
	  3. A small module loader executes each ModuleScript's source with a
	     Roblox-like environment (`script`, `require(ModuleScript)`, `game`).
	  4. Jest-Lua's `runCLI` is pointed at the Tests folder.

	Only the reactive core (no Instances / RunService / camera) is expected to
	pass here. Engine-dependent suites will live under tests/engine (from
	Milestone 3) and run in Studio.
]=]

local datetime = require("@lune/datetime")
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local task = require("@lune/task")

local PLACE_PATH = "build/dev.rbxl"

-- 1. Build the dev place ------------------------------------------------------
fs.writeDir("build")
local built = process.exec("rojo", { "build", "dev.project.json", "-o", PLACE_PATH })
if not built.ok then
	print("[Fable] rojo build failed:\n" .. built.stderr)
	process.exit(1)
end

-- 2. Load it --------------------------------------------------------------------
local game = roblox.deserializePlace(fs.readFile(PLACE_PATH))

-- 3. Minimal Roblox-like runtime --------------------------------------------------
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
		IsClient = function()
			return false
		end,
		IsServer = function()
			return true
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
}
baseEnv.task = task
baseEnv.DateTime = {
	now = function()
		local now = datetime.now()
		return {
			UnixTimestamp = now.unixTimestamp,
			UnixTimestampMillis = now.unixTimestampMillis,
		}
	end,
}
baseEnv.shared = {}

-- Standard Luau globals (math, string, pcall, ...) stay visible to luau.load chunks on their own.

-- Jest-Lua's runtime falls back to loadstring when debug.loadmodule is unavailable (it is
-- Studio-only). Give it a loadstring whose chunks see the Roblox-like globals (`game`, ...).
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

-- 4. Run Jest -------------------------------------------------------------------------
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local loaded, Jest = pcall(loadModule, ReplicatedStorage.DevPackages.Jest)
if not loaded then
	print("[Fable] Failed to load Jest-Lua:", Jest)
	process.exit(1)
end

local root = ReplicatedStorage.Tests
local options = { verbose = true, ci = true }
if process.args[1] then
	options.testPathPattern = process.args[1]
end

local ok, status, result = pcall(function()
	return Jest.runCLI(root, options, { root }):awaitStatus()
end)

running = false

if not ok then
	print("[Fable] Jest crashed:", status)
	process.exit(1)
end
if status ~= "Resolved" then
	print("[Fable] Test run did not resolve:", status, result)
	process.exit(1)
end

local summary = result.results
if summary.numFailedTests > 0 or summary.numRuntimeErrorTestSuites > 0 then
	process.exit(1)
end
