# Responsive UI guide

How to make one UI that looks right on a desktop, a tablet and a phone with `ResponsiveGui`, `Px` and
`Breakpoint`. This page is about *when to use what*; the exact rules and the measurements are in
[responsive.md](responsive.md) and the calls are listed in [api.md](api.md#responsive).

![The responsive inventory on a 1920x1080 desktop](screenshots/responsive-desktop-1920x1080.jpg)

## The problem

A button that is 200 pixels wide is fine on a 1920x1080 monitor and fills a quarter of a phone held sideways
(about 750 pixels wide). Scaling the whole UI to fit solves "it overflows" and creates "it is tiny": a
1920x1080 design shown on a phone is at about 0.3, so 14 pixel text is 4 pixels tall.

Fable splits the job in three, from the coarse to the fine:

| Tool | Decides | Think of it as |
|---|---|---|
| `scope:ResponsiveGui` | **How the design canvas fits the screen**: it scales a 1920x1080 canvas so it never overflows, keeps the proportions and stays clear of the notch and the top bar | the frame |
| `scope:Breakpoint` | **Which layout**: a different value for Phone, Tablet, Desktop, Console | the layout switch |
| `scope:Px` | **Real sizes**: "14 pixels, whatever the scale" for text, buttons and windows | the ruler |

## When to use what

| Situation | Use |
|---|---|
| Position and size parts of a screen relative to the whole (a bar along the bottom, something centred) | `ResponsiveGui` with `UDim2.fromScale` and `AnchorPoint`; nothing else needed |
| Text that must be readable, a button that must be finger-sized, a gap that must stay visible | `scope:Px(14)`, `scope:Px(48)` |
| A window that must not be bigger than the screen | `scope:Px(UDim2.fromOffset(900, 640))` (it shrinks to fit) |
| A different arrangement per device (columns, drawer vs side panel, a bigger window on desktop) | `scope:Breakpoint { Phone = ..., Desktop = ... }` |
| Both: a different size per device, in real pixels | `scope:Px(scope:Breakpoint { Phone = ..., Desktop = ... })` (the other order works too) |
| Something full screen that should reach under the notch (a background) | `ResponsiveGui` with `ScreenInsets = Enum.ScreenInsets.None` and `Fable.Screen.SafeInsets` for the margins |
| Reacting to the device in your own logic | `use(Fable.Screen.Device)` in a Computed |

Rule of thumb: **design in the canvas, size what you read or touch with `Px`, and change layout with
`Breakpoint`.** If you find yourself writing numbers like `1800` for a phone window, you want `Px`.

## 1. `ResponsiveGui`: the canvas

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

scope:ResponsiveGui {
	Name = "Hud",
	Parent = playerGui, -- the default is the LocalPlayer's PlayerGui
	[Fable.Children] = {
		scope:New "Frame" { -- a bar along the bottom, on every screen
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 1),
			Size = UDim2.fromScale(1, 0.1),
		},
	},
}
scope:destroy()
```

* Inside it, `UDim2.fromScale(1, 1)` is the whole usable screen and offsets are **canvas pixels** (the 1920x1080
  design).
* The scale is `min(fit, MaxScale)`: never above what makes the canvas fit, never above `MaxScale` (1.5), so
  nothing overflows and nothing is stretched.
* It stays out of the notch and Roblox's top bar by default (`ScreenInsets = CoreUISafeInsets`).
* Use another canvas for a UI designed in other units with `ReferenceSize = Vector2.new(1280, 720)`.

A plain `ResponsiveGui` is all you need for a UI that is made of large shapes. It is not enough for text: on a
phone, a `TextSize` of 14 inside it is about 4 real pixels. That is what `Px` is for.

## 2. `Px`: real pixels

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local text = scope:Px(14) -- 14 real pixels on every device
local buttonHeight = scope:Px(48) -- finger-sized
local window = scope:Px(UDim2.fromOffset(900, 640)) -- real pixels, shrunk to fit the screen

scope:ResponsiveGui {
	Parent = playerGui,
	[Fable.Children] = {
		scope:New "Frame" {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = window,
			[Fable.Children] = {
				scope:New "TextButton" {
					Size = scope:Computed(function(use)
						return UDim2.new(1, 0, 0, use(buttonHeight))
					end),
					Text = "Open",
					TextSize = text,
				},
			},
		},
	},
}
scope:destroy()
```

* `Px` is a state: it changes by itself when the scale or the device changes, and nothing runs per frame.
* A number, a `UDim`, a `UDim2` (its offsets only) and a `Vector2` all work. Values are rounded **up**, so
  `Px(44)` is never under 44 real pixels.
* A size (`UDim2` or `Vector2`) is also **fitted**: shrunk, keeping its proportions, until it fills at most 95% of the
  screen, so a 900x640 window cannot overflow a phone. Turn it off with `{ Fit = false }`, or use another fraction
  with `{ Fit = 0.8 }`. Numbers are never shrunk.
* The unit is the Roblox viewport pixel (what `AbsoluteSize` reports), not the device's physical pixel.
* The minimums that make a UI usable: text at least **12** real pixels, a touch button at least **44**.
  `Fable.setDebug(true)` warns when something goes under them.

## 3. `Breakpoint`: the layout

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

local columns = scope:Breakpoint { Phone = 4, Tablet = 6, Desktop = 8 }
local window = scope:Px(scope:Breakpoint {
	Phone = UDim2.fromOffset(700, 300),
	Tablet = UDim2.fromOffset(760, 520),
	Desktop = UDim2.fromOffset(900, 640),
})

scope:ResponsiveGui {
	Parent = playerGui,
	[Fable.Children] = {
		scope:New "Frame" {
			Size = window,
			[Fable.Children] = {
				scope:New "UIGridLayout" {
					FillDirectionMaxCells = columns, -- a state, like any property
				},
			},
		},
	},
}
scope:destroy()
```

* The value can be of any type. List the devices you care about; one you leave out uses the **nearest** listed
  one (the order is Phone, Tablet, Desktop, Console; on a tie the smaller device wins). `Console` is a TV-style
  interface or a gamepad without touch, keyboard or mouse.
* It is a state, so it works in a Computed: `use(columns)`.
* Layout choices are the point: columns, cell size, side panel on desktop and a **drawer** on a phone. The
  [responsive inventory](../examples/responsive-inventory.client.luau) does exactly that with the details panel.

How the device is chosen: a TV interface or a gamepad with nothing else is Console; touch with no keyboard and mouse is
Phone when the short side of the viewport is under 500 pixels (with a band of 20 around it, so resizing does not
flap) and Tablet otherwise; everything else is Desktop. A touch laptop is Desktop, and a foldable is Phone folded and
Tablet unfolded.

## Try it, without a phone

In Studio, open the **Device Emulator** (Test tab, or View > Device Emulator... depending on the Studio version) and pick a phone, a tablet and a
desktop in landscape and portrait. For a quick look at a layout without it, force the device:

```lua check
local Fable = require(ReplicatedStorage.Fable)

Fable.Screen.setDevice("Phone") -- every Breakpoint now answers for a phone
print(Fable.peek(Fable.Screen.Device))
Fable.Screen.setDevice(nil) -- back to automatic
```

The responsive inventory example was checked on nine emulated devices (a 1920x1080 desktop, a laptop, two iPads, four
phones (two iPhones, two Galaxy models) and a console); nothing overflowed, no text was under 12 pixels and no button
under 44 (the table is in [responsive.md](responsive.md#test-results-the-responsive-inventory-demo-studio-device-simulator-landscape)).

| iPad 1024x768 | iPhone 17 Pro, landscape |
|---|---|
| ![The same inventory on an iPad](screenshots/responsive-ipad-1024x768.jpg) | ![The same inventory on an iPhone](screenshots/responsive-iphone-17-pro-landscape.jpg) |

## Mistakes to avoid

| Mistake | Fix |
|---|---|
| `TextSize = 14` inside a `ResponsiveGui`, unreadable on a phone | `TextSize = scope:Px(14)` |
| One window size in canvas pixels, tuned by trial and error per device | `scope:Px(scope:Breakpoint { ... })` in real pixels |
| Expecting `MinScale` to enlarge the UI on a phone | It never does (it would overflow); it is only a debug-warning level. Give the phone a layout of its own with `Breakpoint` |
| `Fit = false` on a window, then it overflows a small screen | Keep `Fit` on, or make the size a `Breakpoint` |
| `TextSize` over 100 (a small `Px` on a tiny screen) | The engine allows 100 at most; Fable clamps it and warns once |
| Reading `Fable.Screen.Device` with `:get()` in a Computed | Use `use(Fable.Screen.Device)` so the Computed follows it |
| Testing only on the desktop | Check a phone landscape and portrait in the Device Emulator before you ship |

## A phone layout cannot be the desktop layout, smaller

A 700x300 window on a phone still has to hold the same controls. If it cannot, change what is shown (fewer columns, a
drawer for the details), not the scale. Fable keeps the window inside the screen and the text readable; it does not
decide your design. (An idea for a `Fit` that also shrinks the content is in [known-issues.md](known-issues.md#a-fit-that-also-shrinks-the-content-inside-the-window).)
