--!strict
--[=[
	Internal. How to interpolate each animatable type.

	An adapter has `lerp(a, b, t)`. Types a Spring can animate also have `count`, `unpack(value, out,
	offset)` (writes `count` numbers into `out` starting at `offset`) and `pack(components, offset)`
	(builds the value back). CFrame can be tweened but not sprung.

	Note: UDim and UDim2 offsets are whole pixels in the engine, so an interpolated offset is
	rounded when the value is built.
]=]

export type Adapter = {
	name: string,
	lerp: (a: any, b: any, t: number) -> any,
	count: number?,
	unpack: ((value: any, out: { number }, offset: number) -> ())?,
	pack: ((components: { number }, offset: number) -> any)?,
}

local Lerp = {}

local adapters: { [string]: Adapter } = {
	number = {
		name = "number",
		lerp = function(a: number, b: number, t: number)
			return a + (b - a) * t
		end,
		count = 1,
		unpack = function(value: number, out: { number }, offset: number)
			out[offset] = value
		end,
		pack = function(components: { number }, offset: number)
			return components[offset]
		end,
	},
	UDim = {
		name = "UDim",
		lerp = function(a: UDim, b: UDim, t: number)
			return UDim.new(a.Scale + (b.Scale - a.Scale) * t, a.Offset + (b.Offset - a.Offset) * t)
		end,
		count = 2,
		unpack = function(value: UDim, out: { number }, offset: number)
			out[offset] = value.Scale
			out[offset + 1] = value.Offset
		end,
		pack = function(components: { number }, offset: number)
			return UDim.new(components[offset], components[offset + 1])
		end,
	},
	UDim2 = {
		name = "UDim2",
		lerp = function(a: UDim2, b: UDim2, t: number)
			return a:Lerp(b, t)
		end,
		count = 4,
		unpack = function(value: UDim2, out: { number }, offset: number)
			out[offset] = value.X.Scale
			out[offset + 1] = value.X.Offset
			out[offset + 2] = value.Y.Scale
			out[offset + 3] = value.Y.Offset
		end,
		pack = function(components: { number }, offset: number)
			return UDim2.new(
				components[offset],
				components[offset + 1],
				components[offset + 2],
				components[offset + 3]
			)
		end,
	},
	Vector2 = {
		name = "Vector2",
		lerp = function(a: Vector2, b: Vector2, t: number)
			return a:Lerp(b, t)
		end,
		count = 2,
		unpack = function(value: Vector2, out: { number }, offset: number)
			out[offset] = value.X
			out[offset + 1] = value.Y
		end,
		pack = function(components: { number }, offset: number)
			return Vector2.new(components[offset], components[offset + 1])
		end,
	},
	Vector3 = {
		name = "Vector3",
		lerp = function(a: Vector3, b: Vector3, t: number)
			return a:Lerp(b, t)
		end,
		count = 3,
		unpack = function(value: Vector3, out: { number }, offset: number)
			out[offset] = value.X
			out[offset + 1] = value.Y
			out[offset + 2] = value.Z
		end,
		pack = function(components: { number }, offset: number)
			return Vector3.new(components[offset], components[offset + 1], components[offset + 2])
		end,
	},
	Color3 = {
		name = "Color3",
		-- Plain RGB interpolation.
		lerp = function(a: Color3, b: Color3, t: number)
			return a:Lerp(b, t)
		end,
		count = 3,
		unpack = function(value: Color3, out: { number }, offset: number)
			out[offset] = value.R
			out[offset + 1] = value.G
			out[offset + 2] = value.B
		end,
		pack = function(components: { number }, offset: number)
			return Color3.new(
				math.clamp(components[offset], 0, 1),
				math.clamp(components[offset + 1], 0, 1),
				math.clamp(components[offset + 2], 0, 1)
			)
		end,
	},
	CFrame = {
		name = "CFrame",
		lerp = function(a: CFrame, b: CFrame, t: number)
			return a:Lerp(b, t)
		end,
	},
}

--[=[
	Names of the types that can be tweened, for error messages.
]=]
Lerp.supported = "number, UDim, UDim2, Vector2, Vector3, Color3, CFrame"

--[=[
	Returns the adapter for the type of `value`, or nil if that type cannot be animated.
]=]
function Lerp.adapterFor(value: any): Adapter?
	return adapters[typeof(value)]
end

return Lerp
