# Fable animation: Tween and Spring

```lua check
local Fable = require(ReplicatedStorage.Fable)

local scope = Fable.scoped()
local open = scope:Value(false)

-- Goals are states. A Tween/Spring is itself a state that moves towards its goal.
local fade = scope:Tween(
	scope:Computed(function(use)
		return if use(open) then 0 else 1
	end),
	TweenInfo.new(0.2, Enum.EasingStyle.Quad)
)
local scale = scope:Spring(
	scope:Computed(function(use)
		return if use(open) then 1 else 0.9
	end),
	24, -- speed
	0.8 -- damping
)

scope:New "CanvasGroup" {
	GroupTransparency = fade, -- bind them like any state
	[Fable.Children] = { scope:New "UIScale" { Scale = scale } },
}
open:set(true) -- both start moving; nothing else to do
```

## API

| API | Description |
|---|---|
| `scope:Tween(goal, info)` | Eases towards `goal` (a state or a plain value). `info` is a `TweenInfo` (or a state holding one); default `TweenInfo.new()`. |
| `scope:Spring(goal, speed, damping)` | Follows `goal` like a damped spring. `speed` default 10, `damping` default 1; both may be states. |
| `Fable.setRespectReducedMotion(enabled)` | See "Reduce motion". Default `true`. |

Both return a state: read with `get()`, `use(...)` or `Fable.peek`, bind it to a property, or use it as the
goal of another Tween/Spring.

Supported types: Tween: number, UDim, UDim2, Vector2, Vector3, Color3, CFrame. Spring: the same except
CFrame (use a Tween). Colours are interpolated in plain RGB. UDim/UDim2 offsets are whole pixels in the
engine, so interpolated offsets are rounded.

## How they behave

* They start at the goal's current value: nothing animates on creation.
* A change to the goal is noticed at the next flush (the same deferred batching as bindings), so right after
  `goal:set(x)` the Tween/Spring still has its old value. They start moving the next frame.
* **Tween:** only `TweenInfo.Time`, `EasingStyle` and `EasingDirection` are used (`RepeatCount`,
  `Reverses`, `DelayTime` produce a warning once). The easing curve is `TweenService:GetValue`, so it matches
  Roblox exactly. Changing the goal mid-flight restarts from the current value. `Time = 0` jumps.
* **Spring:** the exact solution of the damped spring equation, so it does not depend on the frame rate.
  `damping = 1` does not overshoot, below 1 it overshoots, above 1 it is sluggish. Changing the goal
  keeps the current velocity. It sleeps (and stops costing anything) once position and velocity are within
  0.001 of rest. A `speed` or `damping` below 0.01 is raised to 0.01 with a warning.
* An unsupported goal type throws when you create the Tween/Spring. If the goal later changes to an
  unsupported type (or to a different supported type) it warns (or just adopts the type) and jumps there.

## One loop

All Tweens and Springs share one `AnimationLoop`. It connects to `RenderStepped` when the first animation
starts and disconnects when none is running; on a machine that is not a client it uses `Heartbeat`.
Each frame it steps every animation and then flushes the Scheduler itself, so the property writes happen
in that frame, before it is rendered, instead of on a later deferred flush.

## Reduce motion

If the player turned on "Reduce motion" (`GuiService.ReducedMotionEnabled`), Tween and Spring jump straight
to their goal. The setting is read each time a goal changes. To animate regardless (for example for motion
the game cannot do without), call `Fable.setRespectReducedMotion(false)`; it affects all animations.

## CanvasGroup: use it sparingly

To fade a whole subtree as one you need a `CanvasGroup` (`GroupTransparency`). A CanvasGroup renders its
content into an offscreen texture, so it **uses extra memory** (more for large groups) and **can make text
look slightly blurry**. Use one only where a group fade is really needed, not for every frame or panel.
Fading individual `BackgroundTransparency` / `TextTransparency` values does not have these costs.
