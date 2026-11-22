# Milestone 6 plan: Responsive (decisions confirmed; spike done)

Status: the owner confirmed the decisions (section 10). The M6.0 spike is done; its facts are in
`docs/responsive.md`. Next: M6.1 (Screen).

Base: spec section 5 plus the answers already given (scale from `ScreenGui.AbsoluteSize`; default
`ScreenInsets = CoreUISafeInsets`; "never overflow the screen" beats everything; basic portrait; everything
through a scope; Screen is a lazy singleton, client-first, safe to require on the server and in tests).

## 0. Before M6 starts

1. LayoutOrder ranges for array slots (a separate small change, waiting for the owner's choice).
2. Spike (half a day, no library code): check the engine facts this plan depends on, in Studio, and write
   the results into `docs/responsive.md`:
   * does a `UIScale` directly under a `ScreenGui` scale its children, or is a root Frame needed;
   * what `ScreenGui.ScreenInsets = CoreUISafeInsets / DeviceSafeInsets / TopbarSafeInsets / None` do, and
     whether `CoreUISafeInsets` avoids both the notch and the top bar (to be checked against the current
     documentation, as agreed);
   * is `ScreenGui.AbsoluteSize` correct right after the ScreenGui is parented, and which signal reports
     its changes; what `GuiService` offers for insets and safe zones, and `IsTenFootInterface`;
   * **can the Device Emulator be used from here** (see section 6): does `execute_luau` or a setting
     change it, or must the Studio UI be driven with computer control; can `screen_capture` see a Play
     session or only the Edit viewport.

## 1. API

```lua
Fable.Screen.Size         -- state: Vector2 (the camera's ViewportSize, in points)
Fable.Screen.Device       -- state: "Phone" | "Tablet" | "Desktop" | "Console"
Fable.Screen.Orientation  -- state: "Landscape" | "Portrait"
Fable.Screen.SafeInsets   -- state: { Top, Left, Bottom, Right } in pixels
Fable.Screen.setDevice(nil | "Phone" | ...)      -- override (nil = automatic)
Fable.Screen.setThresholds({ ... })              -- change the numbers in section 3

local gui = scope:ResponsiveGui {
	Name = "Inventory",
	Parent = playerGui,
	ReferenceSize = Vector2.new(1920, 1080),         -- or a state, or a Breakpoint
	ReferenceSizePortrait = Vector2.new(1080, 1920),
	MinScale = 0.5,                                   -- see decision 2
	MaxScale = 1.5,
	ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
	[Fable.Children] = { ... },
}

Size = scope:Breakpoint {                            -- a Computed: bind it to anything
	Phone = UDim2.fromOffset(700, 500),
	Desktop = UDim2.fromOffset(900, 640),
}
```

The `Fable.Screen.*` values are state objects (read them with `use(...)` in a Computed, or bind them).
`scope:ResponsiveGui` accepts what `scope:New "ScreenGui"` accepts, plus the fields above, and returns the
ScreenGui.

## 2. How it works

**Screen** (`src/Responsive/Screen.luau`)
* Lazy: nothing is connected until the first use. On the server (no camera, no player) it returns fixed
  defaults (1920x1080, Desktop, Landscape, zero insets) and connects nothing, so requiring Fable on the
  server or in Lune tests never errors.
* Event driven, **never per frame**: `Camera:GetPropertyChangedSignal("ViewportSize")` (and a change of
  `CurrentCamera`), input-device changes (`UserInputService` TouchEnabled / GamepadEnabled changes), the
  `GuiService` safe-zone/inset signals. Every update goes through the Scheduler, so a burst of events
  is one recompute. Each value is set only if it really changed (an inset table is compared field by field).
* The singleton's own connections live for the whole session (the allowed exception). Listeners that users
  attach through `scope:Observer(Fable.Screen.Device)` are cleaned up by their scope as usual.
* `_setSource(...)` (internal) lets Lune tests and the demo's "device preview" feed any size, input flags
  and insets without touching the engine.

**ResponsiveGui** (`src/Responsive/Scale.luau`)
* Built with `scope:New`: a ScreenGui with a transparent root Frame that carries the `UIScale`; the user's
  children go into the root. The root Frame is sized `available / scale`, so `UDim2.fromScale(1, 1)` inside
  it is exactly the screen and pixels are reference pixels. (If the spike shows that a `UIScale` directly
  under the ScreenGui works, that is used instead, as the spec says.)
* `available` is a Value fed by `ScreenGui:GetPropertyChangedSignal("AbsoluteSize")` (it already excludes
  the insets). The scale is one Computed of (available, reference sizes, orientation), so it recomputes only
  when the screen changes, and `UIScale.Scale` is one binding.
* Formula, with "never overflow" first:
  `fit = min(availW / refW, availH / refH)`; `scale = min(fit, MaxScale)`; **`MinScale` can never push the
  scale above `fit`**. Aspect ratio is always kept.
* Orientation: from the available area (`w < h` is Portrait); Portrait uses `ReferenceSizePortrait`.
* `ReferenceSize` may be a state or a `Breakpoint`, which is how a phone gets a different design unit.

**Breakpoint** (`src/Responsive/Breakpoint.luau`)
* A Computed over `Fable.Screen.Device`. A missing key uses the nearest device in the order
  Phone, Tablet, Desktop, Console; a tie goes to the smaller device. The lookup table is resolved once,
  so the Computed does one table read per change and allocates nothing.

## 3. Proposed device thresholds (for the owner to adjust)

Inputs: `min(w, h)` of the viewport in points, `TouchEnabled`, `KeyboardEnabled`, `MouseEnabled`,
`GamepadEnabled`, `GuiService:IsTenFootInterface()`. Rules in this order:

| # | Rule | Result |
|---|---|---|
| 1 | override set with `Screen.setDevice` | that device |
| 2 | `IsTenFootInterface()` | Console |
| 3 | `GamepadEnabled` and not touch, keyboard or mouse | Console |
| 4 | `TouchEnabled` and not (keyboard and mouse) and `min(w, h) < 500` | Phone |
| 5 | `TouchEnabled` and not (keyboard and mouse) | Tablet |
| 6 | everything else | Desktop |

* 500 splits phones from tablets: phones are about 360 to 430 points on the short side (a large phone in
  landscape is ~430), tablets about 744 to 1024. It is a short-side rule, so it works in both orientations.
* Touch laptops and Chromebooks with keyboard and mouse are Desktop (rule 6). An iPad with a keyboard and
  mouse attached becomes Desktop, and goes back to Tablet when they are removed.
* Foldables: folded = Phone, unfolded (short side >= 500) = Tablet.
* A desktop window resized very small stays Desktop (no touch). A gamepad plugged into a PC stays Desktop.
* A small hysteresis (the rule must hold for the new value for two consecutive events) avoids flapping
  while a window is being resized; it is not applied to input-device changes.

## 4. Files

`src/Responsive/{Screen,Scale,Breakpoint}.luau` (the placeholders now there), `src/init.luau` (`Screen`,
`scope:ResponsiveGui`, `scope:Breakpoint`), `src/Types.luau`, `tests/Responsive/*`, `tests/engine/Responsive*`,
`scripts/studio/*` for the device matrix, `examples/responsive-inventory.client.luau`, `docs/responsive.md`.

## 5. Tests

**Lune** (fast, deterministic, injected `_setSource`)
* Scale math, table driven: 1920x1080, 1366x768, 2560x1440, ultrawide, tall, tiny, portrait; never above
  `fit`; MaxScale; MinScale never above `fit`; aspect ratio kept.
* Device classifier: every rule and edge in section 3 (399/499/500/501, keyboard and mouse present, ten-foot,
  gamepad only, override).
* Breakpoint: exact keys, nearest fallback, ties, one key only, changes when the device changes.
* Lazy init and cleanup: nothing connected until used; `Debug.stats` (edges, live, connections) back to the
  baseline after `scope:destroy()`; nothing recomputed while the screen does not change (counter over
  10,000 idle frames); a burst of resize events gives one recompute.
* Requiring Fable and reading `Fable.Screen` on a server context does not error.

**Studio engine specs** (in `tests/engine/`, import from `Testing`, run with Jest in Edit and with the
Play runner): a real ScreenGui under PlayerGui gets the right `UIScale`; `AbsoluteSize` changes update the
scale; the real `ScreenInsets` shrink the available area; nothing is written while idle.

## 6. Device matrix and screenshots

The pass criteria of spec 5.4, checked on every device below, each with the same Play session of the demo:

| Device | Size (points) | Note |
|---|---|---|
| Desktop 1080p | 1920x1080 | |
| Laptop | 1366x768 | |
| iPad | 1024x768 (landscape) | Tablet |
| iPhone with notch, landscape | about 852x393 | notch + Roblox top bar |
| Android, tall screen | about 915x412 (20:9) | |

Automated checks, run through `execute_luau` in the Client of each device: the window lies inside the safe
area (position and size from `AbsolutePosition` / `AbsoluteSize`), the `UIScale` is uniform, nothing
overflows the screen, the smallest text on a phone is at least N pixels real, the smallest button at least
44 pixels real (the numbers are decision 7). The results go into a table, and a screenshot per device.

How the device is switched is **the spike's job** (section 0): the Studio Device Emulator (Test tab) driven
through computer control, with screenshots taken of the Studio window; if the emulator cannot be driven or
`screen_capture` cannot see a Play session, the fallback is the injected source (`_setSource`) with real
screenshots of the Edit viewport at the same sizes, and the owner decides whether that is enough.

## 7. Demo: responsive inventory (`examples/responsive-inventory.client.luau`)

* Desktop: a 900x640 window, 8-column grid, detail panel on the right.
* Tablet: 800x560, 6 columns, detail panel on the right.
* Phone: a full-width sheet (with a smaller reference size), 4 columns, the detail panel moves below the
  grid, larger text and buttons.
* Built with `ResponsiveGui`, `Breakpoint` (sizes, column count, text size, reference size) and a `ForEach`
  of slots; a small panel shows `Screen.Size / Device / Orientation / SafeInsets` and buttons to preview a
  device (`Screen.setDevice`) and "Auto".

## 8. Order of work (a commit after each step)

M6.0 spike and `docs/responsive.md` facts; M6.1 Screen + tests; M6.2 Scale and `ResponsiveGui` + tests;
M6.3 Breakpoint + tests; M6.4 the demo; M6.5 device matrix, screenshots, final docs; commit "M6".

## 9. Decisions for the owner

1. The thresholds and rules in section 3.
2. **`MinScale` has no effect** once "never above `fit`" is applied (the scale is already `<= fit`, so
   the floor can never raise it). Options: (a) keep it as a warning level only: in debug mode warn once and
   expose `scaleTooSmall`, when `fit < MinScale`, so the developer knows the content is too small there and
   should use a `Breakpoint` (recommended); (b) remove the field; (c) let it override "never overflow" (it
   goes against decision 3).
3. A default `ReferenceSize` per device? With a `Breakpoint` it can differ. Recommended default: Phone
   960x540, everything else 1920x1080, so a phone layout is designed in a 960x540 canvas. The alternative
   keeps 1920x1080 everywhere and makes phone text tiny unless the design is changed.
4. A `Portrait` key in `Breakpoint` (device and orientation)? Not in spec 5.3; recommended: not in Phase 1.
5. Foldable and Chromebook rules and the hysteresis in section 3.
6. `Fable.Screen.*` as state objects (`use(Fable.Screen.Device)`), and the inset table `{Top, Left, Bottom, Right}`
   in pixels.
7. Numbers for the pass criteria: the smallest real text size on a phone (proposal 12 px) and the smallest
   button (spec: 44 px).
8. `ResponsiveGui` uses a root Frame with the `UIScale` (proposal, decided by the spike) or the `UIScale`
   directly under the ScreenGui as the spec writes it.
9. Does `ResponsiveGui` default `Parent` to the PlayerGui (convenient, but a hidden side effect) or require it
   like `scope:New`? Proposal: require it.
10. Which devices are in the matrix (section 6), and whether the fallback without the real emulator is
    acceptable.

## 10. Decisions confirmed by the owner, and what the spike changed

1. Thresholds and the six rules of section 3, hysteresis included: confirmed. (The spike checked them
   against all 43 simulator presets: phones have a short side of at most 440, tablets at least 600.)
2. `MinScale`: kept only as a **warning level** in debug mode (it never raises the scale above `fit`);
   the warning suggests a `Breakpoint`.
3. **`ReferenceSize` is the same for every device: 1920x1080** (portrait 1080x1920). Phone readability is
   solved with `Breakpoint` (layout or content size), not with a smaller canvas. `ResponsiveGui` still
   accepts a `ReferenceSize` per device (a `Breakpoint` or a state) for advanced users, but the default is
   one value.
4. No `Portrait` key in `Breakpoint` in Phase 1.
5. Chromebook / foldable rules: as proposed.
6. `Fable.Screen.*` are states; `SafeInsets` is `{Top, Left, Bottom, Right}` in pixels.
7. Pass criteria: smallest text **12 px** and smallest button **44 px** (real pixels, after scaling), used by
   the demo's check **and** as warnings in debug mode.
8. **Root Frame + UIScale** (spike result, see `docs/responsive.md`): a `UIScale` directly under the
   ScreenGui also shrinks `Position` scales, so a `fromScale(0.5, 0.5)` UI would not be centred and a
   `fromScale(1, 1)` background would not fill the screen; the root Frame keeps scale values meaning what
   they say.
9. `Parent` defaults to the LocalPlayer's `PlayerGui` and can be overridden; without a LocalPlayer
   (server, tests) it raises a clear `[Fable]` error.
10. Device matrix as listed, with **real screenshots of at least three devices**: Desktop 1920x1080, an
    iPhone in landscape and an iPad. Injected values (`_setSource`) only supplement, never replace, the
    real images. If computer control were needed to switch devices, the owner is told first (the spike
    found it is not needed).

### What the spike changed in the plan
* **No computer control needed:** `StudioDeviceSimulatorService` is scriptable from `execute_luau` in the
  Client datamodel, and `screen_capture` sees Play sessions, so the matrix is automated.
* **`Screen.SafeInsets` uses two probe ScreenGuis** (`None` vs `CoreUISafeInsets`): `GetSafeZoneOffsets` and
  `SafeZoneOffsetsChanged` need the RobloxScript capability, and `GuiService.TopbarInset` only covers the
  top bar.
* `AbsoluteSize` is valid right after parenting, so there is no first-frame flash.

## 11. Milestone 6.6: real pixels (added by the owner after M6)

`Fable.Screen.Scale` / `Fable.Screen.Available` (states), `scope:Px(value, { Fit, Scale, Available })`,
`ResponsiveGui { ScaleRef = Value }`, a debug warning for children of the Root that overflow, a `TextSize`
clamp at 100, and `Breakpoint` reading values that are states. Decisions: ceil always; Fit on by default
(95%, shrunk sizes rounded down) for `UDim2`/`Vector2`, `Fit = false` turns it off; the name is `Px`. See
`docs/responsive.md`.
