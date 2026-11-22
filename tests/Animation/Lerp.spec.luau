--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Lerp = require(ReplicatedStorage.Fable.Animation.Lerp)

local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-5
end

local function adapter(value: any): any
	local found = Lerp.adapterFor(value)
	expect(found).never.toBe(nil)
	return found
end

describe("Lerp adapters", function()
	it("knows every animatable type and nothing else", function()
		local animatable: { any } = {
			1,
			UDim.new(0, 1),
			UDim2.new(),
			Vector2.new(),
			Vector3.new(),
			Color3.new(),
			CFrame.new(),
		}
		for _, value in animatable do
			expect(Lerp.adapterFor(value)).never.toBe(nil)
		end
		local notAnimatable: { any } = { "text", true, {}, Instance.new("Folder") }
		for _, value in notAnimatable do
			expect(Lerp.adapterFor(value)).toBe(nil)
		end
	end)

	it("interpolates numbers", function()
		local numbers = adapter(0)
		expect(numbers.lerp(10, 20, 0)).toBe(10)
		expect(numbers.lerp(10, 20, 0.5)).toBe(15)
		expect(numbers.lerp(10, 20, 1)).toBe(20)
	end)

	it("interpolates UDim itself, since the engine has no UDim:Lerp", function()
		local udim = adapter(UDim.new(0, 0))
		local middle = udim.lerp(UDim.new(0, 0), UDim.new(1, 100), 0.5)
		expect(near(middle.Scale, 0.5)).toBe(true)
		expect(middle.Offset).toBe(50)
	end)

	it("interpolates UDim2, Vector2, Vector3 and Color3", function()
		local udim2 =
			adapter(UDim2.new()).lerp(UDim2.new(0, 0, 0, 0), UDim2.new(1, 100, 1, 50), 0.5)
		expect(near(udim2.X.Scale, 0.5) and udim2.X.Offset == 50 and udim2.Y.Offset == 25).toBe(
			true
		)

		local vector2 = adapter(Vector2.new()).lerp(Vector2.new(0, 0), Vector2.new(10, 20), 0.5)
		expect(vector2.X == 5 and vector2.Y == 10).toBe(true)

		local vector3 =
			adapter(Vector3.new()).lerp(Vector3.new(0, 0, 0), Vector3.new(10, 20, 30), 0.5)
		expect(vector3.X == 5 and vector3.Y == 10 and vector3.Z == 15).toBe(true)

		local color = adapter(Color3.new()).lerp(Color3.new(0, 0, 0), Color3.new(1, 0.5, 0), 0.5)
		expect(near(color.R, 0.5) and near(color.G, 0.25) and near(color.B, 0)).toBe(true)
	end)

	it("interpolates CFrame (position here)", function()
		local cframe = adapter(CFrame.new()).lerp(CFrame.new(0, 0, 0), CFrame.new(10, 0, 0), 0.5)
		expect(near(cframe.Position.X, 5)).toBe(true)
	end)

	it("splits types a spring can use into numbers and builds them back", function()
		local cases: { any } = {
			1.5,
			UDim.new(0.25, 10),
			UDim2.new(0.5, 20, 0.75, 30),
			Vector2.new(1, 2),
			Vector3.new(1, 2, 3),
			Color3.new(0.1, 0.2, 0.3),
		}
		for _, value in cases do
			local found = adapter(value)
			local components: { number } = {}
			found.unpack(value, components, 1)
			expect(#components).toBe(found.count)
			expect(found.pack(components, 1) == value).toBe(true)
		end
	end)

	it("packs and unpacks at an offset", function()
		local found = adapter(Vector2.new())
		local components = { 0, 0, 0, 0 }
		found.unpack(Vector2.new(7, 8), components, 3)
		expect(components).toEqual({ 0, 0, 7, 8 })
		expect(found.pack(components, 3) == Vector2.new(7, 8)).toBe(true)
	end)

	it("clamps Color3 components that overshoot", function()
		local found = adapter(Color3.new())
		local color = found.pack({ 1.5, -0.5, 0.5 }, 1)
		expect(color.R == 1 and color.G == 0 and color.B == 0.5).toBe(true)
	end)

	it("cannot split a CFrame", function()
		local found = adapter(CFrame.new())
		expect(found.unpack).toBe(nil)
		expect(found.count).toBe(nil)
	end)
end)
