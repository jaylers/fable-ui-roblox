--!nocheck
--[=[
	Runs the code samples of the documentation, so the docs cannot drift from the code.

	Usage:  lune run scripts/check-docs [-- <path substring>]

	Every fenced block whose first line is ```lua check (in README.md, README.th.md and docs/*.md, examples
	included) is run on Lune with the Roblox-like runtime of scripts/lib/loader.luau. A block passes when it
	runs to the end without an error and without a `[Fable]` warning. Blocks fenced as plain ```lua are
	fragments or Studio-only code and are not run (they are counted, so a doc with no checked block shows up).

	What a checked block can use besides Luau and the Roblox datatypes: `ReplicatedStorage` (so that
	`require(ReplicatedStorage.Fable)` works), `playerGui` (a Folder to parent UI to), and `game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")` returns that same folder.
	A block is run on its own: it has to be complete (it requires Fable itself).
]=]

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local Loader = require("./lib/loader")

local runtime = Loader.create()
local ReplicatedStorage = runtime.game:GetService("ReplicatedStorage")
local Debug = runtime.loadModule(ReplicatedStorage.Fable.Core.Debug)
local Scheduler = runtime.loadModule(ReplicatedStorage.Fable.Core.Scheduler)

local filter = process.args[1] ~= "--" and process.args[1] or process.args[2]

local files = { "README.md", "README.th.md" }
for _, name in fs.readDir("docs") do
	if string.match(name, "%.md$") then
		table.insert(files, "docs/" .. name)
	end
end
for _, name in fs.readDir("examples") do
	if string.match(name, "%.md$") then
		table.insert(files, "examples/" .. name)
	end
end
table.sort(files)

-- `game:GetService("Players").LocalPlayer:WaitForChild("PlayerGui")` gives the folder of the current block.
local currentGui = nil
local fakePlayers = {
	LocalPlayer = {
		WaitForChild = function()
			return currentGui
		end,
	},
}
local fakeGame = setmetatable({
	GetService = function(_, name)
		if name == "Players" then
			return fakePlayers
		end
		return runtime.game:GetService(name)
	end,
}, {
	__index = runtime.game,
})

local warnings = {}
Debug.setWarnHandler(function(message)
	table.insert(warnings, message)
end)

local checked, skipped, failed = 0, 0, 0
for _, path in files do
	if not fs.isFile(path) or (filter and not string.find(path, filter, 1, true)) then
		continue
	end
	local text = fs.readFile(path)
	local line = 1
	local position = 1
	while true do
		local fenceStart, fenceEnd, info = string.find(text, "```lua([^\n]*)\n", position)
		if not fenceStart then
			break
		end
		local bodyEnd = string.find(text, "\n```", fenceEnd, true)
		if not bodyEnd then
			break
		end
		local body = string.sub(text, fenceEnd + 1, bodyEnd)
		local _, newlinesBefore = string.gsub(string.sub(text, 1, fenceStart), "\n", "")
		line = newlinesBefore + 1
		position = bodyEnd + 4
		if string.match(info, "^%s*check%s*$") then
			checked += 1
			table.clear(warnings)
			local playerGui = roblox.Instance.new("Folder")
			currentGui = playerGui
			local problem = runtime.runSnippet(body, `{path}:{line}`, {
				game = fakeGame,
				ReplicatedStorage = ReplicatedStorage,
				playerGui = playerGui,
			})
			Scheduler.flush()
			if problem == nil and #warnings > 0 then
				problem = "warning: " .. warnings[1]
			end
			if problem then
				failed += 1
				print(`FAIL {path}:{line}\n  {problem}`)
			end
		else
			skipped += 1
		end
	end
end

runtime.stop()
print(`doc samples: {checked} checked, {skipped} not run (fragments), {failed} failed`)
if failed > 0 or checked == 0 then
	process.exit(1)
end
