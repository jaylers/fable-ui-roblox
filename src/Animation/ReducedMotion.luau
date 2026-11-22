--!strict
--[=[
	Internal. Whether the player asked for reduced motion (`GuiService.ReducedMotionEnabled`).

	When it is on, Tween and Spring jump straight to their goal instead of animating. Developers can
	switch that behaviour off with `Fable.setRespectReducedMotion(false)`.
]=]

local ReducedMotion = {}

local respect = true
local override: boolean? = nil
local guiService: any = nil

local function readSetting(): boolean
	if guiService == nil then
		guiService = game:GetService("GuiService")
	end
	return (guiService :: any).ReducedMotionEnabled == true
end

--[=[
	Whether animations should be skipped right now.
]=]
function ReducedMotion.isReduced(): boolean
	if not respect then
		return false
	end
	if override ~= nil then
		return override
	end
	local ok, value = pcall(readSetting)
	return ok and value == true
end

--[=[
	Turns the behaviour on (the default) or off.
]=]
function ReducedMotion.setRespect(enabled: boolean)
	respect = enabled
end

--[=[
	Internal, for tests: pretend the player's setting has this value (nil = read the real one).
]=]
function ReducedMotion.setOverride(value: boolean?)
	override = value
end

return ReducedMotion
