--!strict
--[=[
	Fable — fine-grained reactive UI framework for Roblox.

	Public API is exported from this file. Phase 1 milestone 1 only exposes
	version metadata; the reactive core arrives in Milestone 2.
]=]

local Types = require(script.Types)

local Fable = {
	version = "0.1.0" :: Types.Version,
}

return Fable
