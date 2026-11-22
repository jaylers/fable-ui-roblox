--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local JestGlobals = require(ReplicatedStorage.DevPackages.JestGlobals)
local Scale = require(ReplicatedStorage.Fable.Responsive.Scale)

local describe = JestGlobals.describe
local expect = JestGlobals.expect
local it = JestGlobals.it

local REF = Vector2.new(1920, 1080)

local function close(actual: number, expected: number)
	expect(math.abs(actual - expected) < 1e-4).toBe(true)
end

describe("Scale.compute", function()
	local cases: { { any } } = {
		{ "1920x1080 is the reference", Vector2.new(1920, 1080), 1 },
		{ "1366x768 is limited by the height", Vector2.new(1366, 768), 768 / 1080 },
		{ "an ultrawide is limited by the height", Vector2.new(3440, 1440), 1440 / 1080 },
		{ "a tall screen is limited by the width", Vector2.new(1080, 1920), 1080 / 1920 },
		{ "an iPhone in landscape", Vector2.new(750, 323), 323 / 1080 },
		{ "an iPad (limited by the width)", Vector2.new(1024, 710), 1024 / 1920 },
		{
			"a tiny window never overflows, even far below any MinScale",
			Vector2.new(400, 200),
			200 / 1080,
		},
	}
	for _, case in cases do
		it(`gives the largest scale that fits: {case[1]}`, function()
			close(Scale.compute(case[2], REF, 1.5), case[3])
		end)
	end

	it("is capped by MaxScale", function()
		close(Scale.compute(Vector2.new(3840, 2160), REF, 1.5), 1.5)
		close(Scale.compute(Vector2.new(3840, 2160), REF, 1), 1)
		close(Scale.compute(Vector2.new(2560, 1440), REF, 2), 1440 / 1080)
	end)

	it("never goes above fit, whatever the other numbers are", function()
		for width = 100, 4000, 331 do
			for height = 100, 3000, 277 do
				local available = Vector2.new(width, height)
				expect(Scale.compute(available, REF, 5) <= Scale.fit(available, REF) + 1e-9).toBe(
					true
				)
			end
		end
	end)

	it("keeps the aspect ratio: the same scale on both axes (it is one number)", function()
		expect(type(Scale.compute(Vector2.new(1366, 768), REF, 1.5))).toBe("number")
	end)

	it("never returns 0, so a window that is not measured yet does not hide everything", function()
		expect(Scale.compute(Vector2.new(0, 0), REF, 1.5) > 0).toBe(true)
	end)
end)

describe("Scale.reference", function()
	it("uses the portrait reference for a screen taller than wide", function()
		local landscape, portrait = Vector2.new(1920, 1080), Vector2.new(1080, 1920)
		expect(Scale.reference(Vector2.new(852, 393), landscape, portrait)).toBe(landscape)
		expect(Scale.reference(Vector2.new(393, 852), landscape, portrait)).toBe(portrait)
		expect(Scale.reference(Vector2.new(800, 800), landscape, portrait)).toBe(landscape)
	end)
end)
