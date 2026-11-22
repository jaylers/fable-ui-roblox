# Examples

Every example is a LocalScript for `StarterPlayer > StarterPlayerScripts`. Each one needs Fable as a
ModuleScript named `Fable` in `ReplicatedStorage` (see [docs/getting-started.md](../docs/getting-started.md)).
With Rojo, `rojo serve dev.project.json` already places all of them; only the responsive inventory is enabled,
the others are `Disabled` so they do not share the screen. Enable one in the Explorer and disable the rest.

| File | What it shows | Read it for |
|---|---|---|
| [hello-counter.client.luau](hello-counter.client.luau) | A button that counts clicks (about 35 lines) | The first UI: `scoped`, `Value`, `Computed`, `New`, `OnEvent` |
| [basic-demo.client.luau](basic-demo.client.luau) | A dark window with a counter, hover Tweens, a Spring-scaled open/close, and a panel that pops in | `Tween`, `Spring`, a Computed that builds Instances, cleanup |
| [responsive-inventory.client.luau](responsive-inventory.client.luau) | One inventory window for desktop, tablet and phone | `ResponsiveGui`, `Px`, `Breakpoint`, `ForEach` ([responsive guide](../docs/responsive-guide.md)) |
| [inventory-stress.client.luau](inventory-stress.client.luau) | 500 slots, 50 of them changing every frame, with a frame-rate panel | `ForEach` at scale; the numbers are in [performance.md](../docs/performance.md) |

The code samples in the documentation are checked by `lune run scripts/check-docs`.
