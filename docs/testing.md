# Testing

Two runners execute the same Jest-Lua suites:

| Runner | How | What it covers |
|---|---|---|
| Lune | `lune run scripts/run-tests` | Everything that does not need the engine. Fast, works in CI. Lune has no Instance events, so `scripts/lib/loader.luau` provides fake signals (`Destroying`, `GetPropertyChangedSignal`, `BindableEvent.Event`, GuiButton events) and fake `TweenService` / `TweenInfo` / `GuiService`; `tests/helpers.luau` fires the signals where the real engine would. |
| Studio | Rojo + the Roblox_Studio MCP tools (below) | The same suites in the real engine (real signals, real property defaults), plus everything under `tests/engine/`, which Lune cannot run. |

## Running the suite in Studio

The code gets into Studio through **Rojo**, and the tests are run with the official **Roblox_Studio MCP**
tools (`execute_luau`, `start_stop_play`). Nothing else talks to Studio, and no place setting is changed
(`HttpService.HttpEnabled` is not touched).

### One-time setup

1. **Rojo plugin:** see "Installing the Rojo plugin" below.
2. **Studio MCP server:** in Studio, Assistant Settings > MCP Servers > turn on "Enable Studio as MCP server"
   and connect Claude Code (quick connect, or add the `StudioMCP` binary as a user-scope MCP server).

### Every session

1. Open a **throwaway place** in Studio. Rojo writes into it (it does not save it).
2. In the project folder run `rojo serve dev.project.json` and leave it running.
3. In Studio, Plugins tab > Rojo > **Connect**, and accept the initial sync. From then on, saving a file in
   the repository updates the place within a moment.
4. In a Claude Code **CLI** session that has the Roblox_Studio MCP server, ask for the Studio tests. The agent
   sends the contents of these files with `execute_luau`:
   * `scripts/studio/check-sync.luau`: must end with `SYNC: READY`;
   * `scripts/studio/run-tests.luau` (Edit datamodel): ends with `RESULT: PASSED` or lists the failures.
5. **Engine specs in a Play session** (real frame rate): Jest-Lua cannot run in Play because it needs
   `loadstring`, which is not available there (and we do not change `LoadStringEnabled`). Use the small
   runner instead: `start_stop_play` with `is_start: true`, wait a few seconds, send
   `return require(game.ReplicatedStorage.Benchmarks.EngineRunner)(nil)` with `datamodel_type: "Client"`
   (Rojo syncs `scripts/studio/run-engine-tests.luau` as that module), then `start_stop_play` with
   `is_start: false`. It ends with `RESULT: PASSED` or lists the failures. The argument is a filter: only
   specs whose name contains that text run (`nil` = all). In Edit mode `RenderStepped` fires at a reduced
   rate (about 15 times a second when measured), so frame-based specs should be confirmed in Play. The
   header line prints the measured `RenderStepped` rate; it can also be low when the Studio window is not
   in front.

### Benchmarks and demos in Studio

* **List benchmark** (500 items; Fable vs. a hand-written loop; Instances created): start a Play session and
  send `scripts/studio/bench-lists.luau` with `datamodel_type: "Client"` (the same measuring code as
  `lune run scripts/bench`, synced as `ReplicatedStorage.Benchmarks.ListBench`). Use a fresh Play session:
  `execute_luau` in Edit keeps the modules it required earlier, so it may still hold an old Fable.
* **Demos**: in `dev.project.json` three demos are LocalScripts in StarterPlayerScripts and only one is enabled
  (`Disabled = false`): the **responsive inventory** (`examples/responsive-inventory.client.luau`, try it with
  the Studio Device Simulator in the Test tab). The basic demo and the **inventory stress test**
  (`examples/inventory-stress.client.luau`, 500 slots: update every frame / 10 per second / off, reverse
  order, +10 / -10 slots, and a panel with FPS, Instance count and updates per second) are
  `Disabled = true`; enable the one you want to run in the Explorer (and disable the other), or swap them in
  `dev.project.json`.
* **Device matrix** (`scripts/studio/device-matrix.luau`): in a Play session with the responsive demo,
  `return require(game.ReplicatedStorage.Benchmarks.DeviceMatrix)("iPhone 17 Pro", true)` switches the Studio
  Device Simulator (`StudioDeviceSimulatorService`, scriptable from `execute_luau`) and checks the demo (not
  overflowing, text >= 12 px, buttons >= 44 px); `screen_capture` then takes the picture. **Stop the
  simulation (`StopSimulationAsync()`) before stopping Play**: a simulated Xbox keeps the ten-foot top bar in
  the next session. Real clicks: `user_mouse_input` takes coordinates of the full device screen (viewport
  position plus the safe insets).

### Benchmarks (Milestone 7)

All run in a Play session through Rojo-synced modules (`execute_luau`, `datamodel_type "Client"`); numbers and
method are in `docs/performance.md`. After editing a file under `scripts/` or `src/`, start a **new** Play
session (the session caches modules, and new files only appear in a new session). A call must finish in about
half a minute: the runners take a case name where a benchmark is long.

| What | Call |
|---|---|
| State -> property, 5 scenarios (benchmark 1) | `return require(game.ReplicatedStorage.Benchmarks.CoreRunner)("updates")` |
| Build and destroy a UI 1,000 times (benchmark 4) | `... CoreRunner)("churn")` |
| Lists of 500 items (benchmark 2) | `... ListRunner)(500, 15, nil, "remove 250")` (the last argument picks a case) |
| pcall / effect granularity / GetValue / chain depth | `... DecisionsRunner)("pcall")`, `"granularity"`, `"getvalue"`, `"chain"` |
| Soak test (10 minutes) | `... SoakRunner)("start", 600)`, then `"status"` every few minutes |
| Animation loop in the MicroProfiler | `... ProfileRunner)(200)` |
| The same on Lune | `lune run scripts/bench` |

Studio must be **rendering**: a Studio window that is on another Space, hidden or on a locked screen draws no frames
(`RenderStepped` fires 0 times a second), which stops animations and the frame-based tests. The runners refuse to
report below 30 frames per second.

### The engine-spec runner (`scripts/studio/run-engine-tests.luau`)

* It runs every `*.spec` ModuleScript under an `engine` folder of `ReplicatedStorage.Tests`, in the
  current datamodel, without Jest. The other suites (everything outside `tests/engine/`) still run with
  Jest in Edit through `run-tests.luau`.
* **Import switch.** Specs in `tests/engine/` import their test functions from `Testing.luau` instead of
  `JestGlobals`:

  ```lua
  local Testing = require(script.Parent.Testing)
  local describe, it, expect = Testing.describe, Testing.it, Testing.expect
  local beforeEach, afterEach = Testing.beforeEach, Testing.afterEach
  ```

  By default `Testing` forwards to Jest-Lua, so the spec runs with Jest in Edit unchanged; the runner calls
  `Testing.use(...)` to put its own implementation in place. Lune skips `tests/engine`.
* **What it supports:** `describe` (nested), `it`, `beforeEach`/`afterEach` (hooks of every enclosing
  describe, also at the top of a file), `expect(x).toBe(y)` and `.toEqual(y)` (deep), each also after
  `.never`. Tests may yield (`task.wait`); a test that does not finish in 30 s fails. Add a matcher to the
  `MATCHERS` table (and to nothing else) when a spec needs one; keep it to what the specs use.
* A spec that registers no tests fails the run (so a broken load cannot look like a pass).
* **For new engine specs** (for example the responsive tests in M6, which need real `AbsoluteSize`, a real
  screen and `ViewportSize`): put the file in `tests/engine/`, import from `Testing`, and use only the
  functions above. The same file then runs with Jest in Edit and with this runner in Play.

What Rojo puts into the place (`dev.project.json`): `ReplicatedStorage.Fable`, `DevPackages` (Jest-Lua),
`Tests`, `Examples`, and the demo as a LocalScript `FableBasicDemo` in `StarterPlayer.StarterPlayerScripts`.
The demo also runs during Play sessions; it is idle unless clicked and does not affect the tests. Remove its
entry from `dev.project.json` if you do not want it.

### Installing the Rojo plugin

The plugin must match the Rojo version in `rokit.toml` (7.7.1). The simplest way is Rojo itself:

```bash
rojo plugin install      # copies the matching plugin into Studio's plugins folder
```

Restart Studio (or reopen the place) and a **Rojo** button appears in the Plugins tab. Studio may ask once whether
to allow the plugin to make HTTP requests (it talks to `rojo serve` on `localhost`); that is a permission for the
plugin, not a setting of the place. The alternative is the Rojo plugin on the Creator Store, but then the plugin
version may not match the CLI. `rojo plugin uninstall` removes it.

## Writing tests that run in both

* Engine events (`Destroying`, property-changed, BindableEvent) are **deferred** in the real engine:
  handlers run after the current thread yields. Use `helpers.settle()` / `helpers.destroy(...)`
  (both yield once) before asserting on their effects. On Lune the fake signals fire synchronously,
  which the extra yield does not disturb.
* Animation tests drive time themselves with `AnimationLoop.step(dt)` so they are deterministic;
  tests that need real frames and real time live in `tests/engine/`.
* Compare datatypes (`Color3`, `UDim2`, ...) with `==`, not `toBe`.
* Some properties cannot be read on Lune (for example `TextLabel.Font`); keep those checks in
  `tests/engine/`.

## Documentation checks (Milestone 8)

* `lune run scripts/check-docs` runs every fenced block marked ` ```lua check ` in `README.md`, `README.th.md` and
  `docs/*.md` on Lune. A block passes when it runs to the end with no error and no `[Fable]` warning. Plain
  ` ```lua ` blocks are fragments and are not run. Run one file with `lune run scripts/check-docs getting-started`.
* The install steps of `docs/getting-started.md` were followed from an empty folder: **way A** (build
  `Fable.rbxm` with `rojo build default.project.json`, map it into ReplicatedStorage like an inserted model) and
  **way B** (the Rojo project JSON of the guide with a copy of `src/` in `vendor/Fable`) both build a place with a
  `Fable` ModuleScript (Animation, Core, Instances, Lists, Responsive, Types) and the first-UI LocalScript. The
  `examples/hello-counter` script then ran in a Studio Play session (through Rojo): two real clicks gave
  "Clicked 2 times".
* **Not verified:** Studio's *File > Insert from File...* dialog itself (the steps are written from how Studio works,
  not tested), and the Wally path, which needs the package published (Milestone 9).

## Release checks (Milestone 9)

* `lune run scripts/release` builds `dist/Fable-<version>.rbxm` and `dist/fable-<version>.zip` from committed code and
  checks them (versions agree, tests and doc samples pass, rbxm root and children, package contents). Details:
  [releasing.md](releasing.md).
* The Wally package was unzipped into the layout `wally install` produces (`Packages/Fable.luau` linking to
  `Packages/_Index/<scope>_fable@0.1.0/fable`) and built with Rojo together with the first-UI script of the
  guide, which requires `ReplicatedStorage.Packages.Fable`: the link is a ModuleScript, the package is a ModuleScript
  with Animation, Core, Instances, Lists, Responsive and Types. **Not checked:** a real `wally install` and
  running that layout in Studio (the package is not published).
