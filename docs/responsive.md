# Fable responsive: Screen, ResponsiveGui, Breakpoint, Px

```lua check
local Fable = require(ReplicatedStorage.Fable)
local scope = Fable.scoped()

-- Real pixels on the screen, on every device: 14 is 14 pixels on a desktop and on a phone.
local textSize = scope:Px(14)
-- The layout depends on the device (a state that follows Fable.Screen.Device)...
local windowSize = scope:Px(scope:Breakpoint {
	Phone = UDim2.fromOffset(700, 300),
	Tablet = UDim2.fromOffset(760, 520),
	Desktop = UDim2.fromOffset(900, 640),   -- a device you leave out uses the nearest one
})                                          -- ...and Px keeps it inside the screen

-- Design in 1920x1080; ResponsiveGui scales it to fit the screen, never overflowing.
scope:ResponsiveGui {
	Name = "Inventory",
	Parent = playerGui,
	[Fable.Children] = {
		scope:New "Frame" {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),   -- centred, on every screen
			Size = windowSize,
			[Fable.Children] = {
				scope:New "TextLabel" { Text = "Inventory", TextSize = textSize },
			},
		},
	},
}
```

A complete example is `examples/responsive-inventory.client.luau`.

## `scope:ResponsiveGui { ... }`

A ScreenGui whose content is designed in reference pixels and scaled to fit. Returns the ScreenGui.

| Field | Default | Meaning |
|---|---|---|
| `[Fable.Children]` | | Goes into a `Root` frame inside the ScreenGui. |
| `ReferenceSize` | `Vector2.new(1920, 1080)` | The canvas you design on. A Vector2, a state, or a `Breakpoint` (a reference per device, for advanced use). |
| `ReferenceSizePortrait` | `Vector2.new(1080, 1920)` | Used when the screen is taller than wide. |
| `MaxScale` | `1.5` | The largest scale. |
| `MinScale` | `0.5` | Only a **level for a debug warning** (see below); it never raises the scale. |
| `ScreenInsets` | `Enum.ScreenInsets.CoreUISafeInsets` | Keeps the content clear of the notch and Roblox's top bar. |
| `Parent` | the LocalPlayer's `PlayerGui` | An error where there is no LocalPlayer (a server, a test). |
| anything else | | Other ScreenGui properties (`Name`, `DisplayOrder`, ...) and keys such as `Fable.Ref`. |

* **The scale** is `min(fit, MaxScale)`, with `fit = min(availW / refW, availH / refH)` and the available
  area being `ScreenGui.AbsoluteSize` (it already excludes the insets). It is **never above `fit`**, so the
  content never overflows and the aspect ratio is always kept. It is recomputed only when the AbsoluteSize
  changes, never per frame.
* **Structure:** `ScreenGui > Root (Frame, UIScale)`. The Root is `1 / scale` the size of the ScreenGui and is
  scaled back, so it fills the screen exactly. Inside it `UDim2.fromScale(1, 1)` is the whole available area,
  scale positions mean what they say (a UI with `AnchorPoint = 0.5` and `Position = fromScale(0.5, 0.5)` is
  centred) and offsets are reference pixels. (A UIScale directly under a ScreenGui also shrinks scale
  positions, which is why the Root is there; see "Engine facts" below.)
* **Small screens:** on a phone the whole 1920x1080 canvas is shown at about 0.3, so a layout made for a
  desktop is small there. Do not expect `MinScale` to fix that (it would overflow): give the phone a layout of
  its own with `Breakpoint` (bigger text and buttons, fewer columns, a drawer instead of a side panel).
* **Debug mode** (`Fable.setDebug(true)`) warns, once each: when the scale is below `MinScale` (with the
  advice to use a `Breakpoint`); when text ends up under **12 real pixels** (`TextSize x scale`, not for
  `TextScaled`); and, on a Phone or Tablet, when a button is under **44 real pixels**. There is no cost
  when debug mode is off.

## `scope:Breakpoint { Phone = ..., Tablet = ..., Desktop = ..., Console = ... }`

A Computed over `Fable.Screen.Device`; values can be any type, and you list at least one device. A device you
leave out uses the nearest listed one, going along Phone, Tablet, Desktop, Console; when two are equally
near, the smaller device wins. The fallbacks are worked out once, so a change of device is one table read.

## `scope:Px(value, options?)`: real pixels

`ResponsiveGui` scales the whole canvas, so on a phone (scale about 0.3) a `TextSize` of 14 is 4 real
pixels. `scope:Px(14)` is a state with `14 / scale` (rounded up), so after the scale it is 14 real pixels
again. Use it for what must be a real size: readable text, finger-sized buttons, gaps, a window.

| `value` | Result |
|---|---|
| number | `ceil(n / scale)` |
| `Vector2` | each side divided by the scale, rounded up |
| `UDim2` | its **Offsets** divided by the scale, rounded up; its Scales stay as they are |
| `UDim` | the same, for its Offset |
| a state of one of those | a state that follows it (a Value, a Computed, a `Breakpoint`, another `Px`) |

* **Rounded up**, so a minimum holds: `Px(44)` is never below 44 real pixels (at most one reference pixel more).
* **Fit** (on by default for a `UDim2` or `Vector2`, which have two sides): a size in real pixels is not
  scaled by the gui, so it could be bigger than the screen. It is shrunk, keeping its aspect ratio, until it
  fills at most 95% of `Fable.Screen.Available`, and then rounded down so it cannot overflow. `{ Fit = false }`
  turns it off, `{ Fit = 0.8 }` uses another fraction. Numbers and UDims are never shrunk.
* `{ Scale = state }` and `{ Available = state }` replace `Fable.Screen.Scale` and `Fable.Screen.Available`.
  For a `ResponsiveGui` with its own `ReferenceSize` or `MaxScale`, give it `ScaleRef = scope:Value(1)` and
  pass that Value as `Scale`.
* `TextSize` is limited to 100 by the engine: a larger value (a small `Px` text on a tiny screen) is clamped to
  100, with a warning once.
* Nothing runs per frame: the value changes when the scale or the device does.
* In debug mode a `ResponsiveGui` warns when a direct child of its Root reaches past the available area
  (a `Fit = false` size, or fixed sizes that do not fit).
* The unit is the pixel of the viewport (Roblox points), not the physical pixel of the device.
* `scope:Breakpoint` reads a value that is a state, so `scope:Breakpoint { Phone = scope:Px(52), ... }` and
  `scope:Px(scope:Breakpoint { Phone = 52, ... })` both work and give the same result.

## `Fable.Screen`

| State | Meaning |
|---|---|
| `Fable.Screen.Size` | `Vector2`, the camera's `ViewportSize` |
| `Fable.Screen.Device` | `"Phone"`, `"Tablet"`, `"Desktop"` or `"Console"` |
| `Fable.Screen.Orientation` | `"Landscape"` or `"Portrait"` (taller than wide) |
| `Fable.Screen.Available` | `Vector2`, the area a `ResponsiveGui` with default settings gets (what is left after the insets) |
| `Fable.Screen.Scale` | `number`, the scale of a `ResponsiveGui` with default settings (`min(fit, 1.5)` on the 1920x1080 canvas, 1080x1920 when taller than wide) |
| `Fable.Screen.SafeInsets` | `{ Top, Left, Bottom, Right }` in pixels, from the full screen to what `CoreUISafeInsets` leaves (the notch, the home indicator and the top bar). For a full-screen background with `ScreenInsets = None`. |

They are state objects: `use(Fable.Screen.Device)` inside a Computed, or `scope:Observer(Fable.Screen.Device)`.

* `Fable.Screen.setDevice("Phone")` forces a device (to try a layout); `setDevice(nil)` goes back to automatic.
* `Fable.Screen.setThresholds({ PhoneMaxShortSide = 500, Hysteresis = 20 })` changes the numbers below.
* Lazy and event driven (see the header of `src/Responsive/Screen.luau`): nothing is connected until first
  use, and without a LocalPlayer (server, tests) it holds the defaults (1920x1080, Desktop, Landscape, no
  insets). It reads two probe ScreenGuis in the PlayerGui (`FableScreenProbeNone`, `FableScreenProbeCore`).

How the device is chosen (the first rule that matches):

1. `Screen.setDevice(...)`
2. `GuiService:IsTenFootInterface()` -> Console
3. a gamepad and no touch, keyboard or mouse -> Console
4. touch, and not (keyboard and mouse), and the short side of the viewport < 500 -> Phone
5. touch, and not (keyboard and mouse) -> Tablet
6. everything else -> Desktop

The limit of 500 has a band of 20 points around it (leaving Phone needs 520, going back needs under 480), so a
window being resized around it does not flap. A touch laptop or Chromebook (touch, keyboard and mouse) is
Desktop; a foldable is Phone folded and Tablet unfolded; a PC with a gamepad plugged in stays Desktop; an iPad
with a keyboard and mouse attached counts as Desktop while they are attached.

## Test results (the responsive inventory demo, Studio Device Simulator, landscape)

`scripts/studio/device-matrix.luau` checks each device. Pass criteria: nothing overflows the available area,
which `CoreUISafeInsets` keeps clear of the notch and the top bar; the window is not stretched or squeezed;
every visible text is at least 12 real pixels and no text is cut off; every visible button is at least 44.
The demo is written with `scope:Px` and `scope:Breakpoint` (Milestone 6.6).

| Device | Viewport | Device | Scale | Safe T/L/B/R | Window (real px) | Smallest text | Smallest button | Result |
|---|---|---|---|---|---|---|---|---|
| Desktop 1920x1080 | 1919x1079 | Desktop | 0.945 | 58/0/0/0 | 900x640 | 14.2 | 48.2 | PASS |
| Laptop 1366x768 | 1365x768 | Desktop | 0.657 | 58/0/0/0 | 900x640 | 14.5 | 48.6 | PASS |
| iPad 6th gen 1024x768 | 1023x768 | Tablet | 0.533 | 58/0/0/0 | 760x520 | 14.4 | 48.5 | PASS |
| iPad Pro M5 13in | 1375x1032 | Tablet | 0.716 | 58/0/0/0 | 760x520 | 14.3 | 48.7 | PASS |
| iPhone 17 Pro | 750x381 | Phone | 0.299 | 78/62/0/62 | 700x300 | 14.1 | 48.2 | PASS |
| iPhone 13 | 749x388 | Phone | 0.306 | 58/47/0/47 | 700x300 | 14.1 | 48.3 | PASS |
| Galaxy S25 Ultra | 685x338 | Phone | 0.259 | 58/47/21/47 | 620x266 (fitted) | 14.0 | 48.2 | PASS |
| Galaxy A06 | 705x338 | Phone | 0.259 | 58/47/21/47 | 620x266 (fitted) | 14.0 | 48.2 | PASS |
| Xbox One | 1919x1079 | Console | 0.945 | 58/0/0/0 | 900x640 | 14.2 | 48.2 | PASS |

The window really measures the size that was asked for (900x640 on both desktops, whatever the scale); on
the two smallest phones `Fit` shrinks the 700x300 window to 620x266 so that it stays inside. Screenshots:
`docs/screenshots/responsive-*.jpg`.

**History:** before `Px`, the same demo needed hand-made compensation (a phone window of `1800x1000`, a text
of `52`, a button of `192`, chosen for the smallest scale of each device kind, and it still failed on a
1366x768 laptop until the numbers were enlarged). With `Px`, text is 14 and buttons 48 everywhere.

---

# Engine facts (Milestone 6.0 spike)

Measured in Roblox Studio (Play session, client datamodel) with the Studio Device Simulator, using
`StudioDeviceSimulatorService` from `execute_luau`. These facts shape the Milestone 6 design
(`docs/m6-plan.md`). The API docs of this milestone will be added to this file when it is built.

## How the devices were switched

* `StudioDeviceSimulatorService` (plugin context) can be driven from `execute_luau`, also in the **Client**
  datamodel of a Play session: `SetDeviceAsync(id)`, `SetOrientationAsync(...)`, `StopSimulationAsync()`
  (wait about 0.6 s after each call). So a device matrix needs neither the Studio UI nor computer control.
* `screen_capture` works in a Play session with a simulated device (it shows the real UI, including the
  touch controls of the simulated phone).
* The list has 43 presets: phones 736x414 to 956x440 (short side 360 to 440), tablets 960x600 to
  1376x1032 (short side 600 to 1032), desktops, consoles (all 1920x1080) and VR headsets.

## ScreenInsets (measured, landscape)

Values are the `AbsolutePosition` / `AbsoluteSize` of an empty ScreenGui. iPhone 17 Pro preset (874x402,
Camera viewport 750x381); on desktop presets (1920x1080) only the top bar (58 px) differs.

| `ScreenInsets` | Area |
|---|---|
| `None` | the whole screen: 874x401 at (-62, -78) (it extends past the camera viewport by the notch) |
| `DeviceSafeInsets` | the camera viewport: 750x381 at (0, -58): device cutouts avoided |
| `CoreUISafeInsets` (**our default**) | 750x323 at (0, 0): device cutouts **and** the top bar avoided |
| `TopbarSafeInsets` | the strip beside the top bar buttons: 586x58 at (164, -58) |

* `CoreUISafeInsets` avoids both the notch and the top bar, as the official docs say ("adds core UI insets
  on top of the device insets"). `ClipToDeviceSafeArea` defaults to true and did not change it here.
* `AbsoluteSize` of the ScreenGui **already excludes the insets**, so the scale can be computed from it.
* `Camera.ViewportSize` is the device-safe area (750x381), not the full screen.

## Reading the safe insets

* `GuiService:GetSafeZoneOffsets()` and the `SafeZoneOffsetsChanged` signal need the RobloxScript capability:
  **not usable** from game scripts.
* Public ways: `GuiService:GetGuiInset()` (the top bar: (0, 58)), `GuiService.TopbarInset` (a Rect, with a
  change signal), and the **difference between two probe ScreenGuis** (one `None`, one `CoreUISafeInsets`):
  their positions and sizes give `{Top, Left, Bottom, Right}` exactly, and their `AbsoluteSize` /
  `AbsolutePosition` signals report changes. `Screen.SafeInsets` will use the probes.

## Sizes, signals and UIScale

* `ScreenGui.AbsoluteSize` is valid **right after parenting**, in the same thread (before parenting it is a
  placeholder, 800x600). So the first scale can be computed at creation, with no one-frame flash.
* Changing the device (or the orientation) fires the ScreenGui's `AbsoluteSize` change signal twice and
  `Camera.ViewportSize` once, in one burst.
* Portrait swaps the axes (iPhone 17 Pro: viewport 401x778, ScreenGui 401x720).
* A `UIScale` directly under a ScreenGui **does** scale its children. But it also scales `Position` scales:
  a child at `UDim2.fromScale(0.5, 0.5)` ends up at a quarter of the screen, and a `fromScale(1, 1)` child
  covers only `scale` of the screen. A **root Frame** sized `fromScale(1/scale, 1/scale)` with the `UIScale`
  inside it fills the screen exactly, and `fromScale` positions and sizes inside it mean what they say (a UI
  centred with `AnchorPoint` stays centred). **Decision: root Frame + UIScale** (decision 8).
* `UIScale` also scales its own parent (a root of size `avail / 0.5` with `UIScale 0.5` measures `avail`).

## Input and device signals

| Device | touch | keyboard | mouse | gamepad | `IsTenFootInterface` |
|---|---|---|---|---|---|
| Desktop presets | false | true | true | false | false |
| iPhone / Android phones | true | false | false | false | false |
| iPad / Android tablets | true | false | false | false | false |
| Xbox / consoles | false | false | false | true | **true** |

* `TouchEnabled`, `KeyboardEnabled`, `MouseEnabled` and `GamepadEnabled` fire their `GetPropertyChangedSignal`
  when the device changes; `GamepadConnected` / `GamepadDisconnected` fire too.
* `IsTenFootInterface` has no change signal: read it at start and again when the input flags change.
* The short-side threshold of 500 sits in the gap between phones (at most 440) and tablets (at least 600)
  across all the presets.
