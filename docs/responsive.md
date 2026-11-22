# Fable responsive: engine facts (Milestone 6.0 spike)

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
