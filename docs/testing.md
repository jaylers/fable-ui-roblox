# Testing

Two runners execute the same Jest-Lua suites:

| Runner | Command | What it covers |
|---|---|---|
| Lune | `lune run scripts/run-tests` | Everything that does not need the engine. Fast, works in CI. Lune has no Instance events, so `scripts/lib/loader.luau` provides fake signals (`Destroying`, `GetPropertyChangedSignal`, `BindableEvent.Event`, GuiButton events); `tests/helpers.luau` fires them where the real engine would. |
| Studio | `scripts/studio/run-tests.sh` | The same suites in the real engine (real signals, real property defaults), plus anything under `tests/engine/` that Lune cannot run. |

## Running the Studio suite

Prerequisites: Studio running with a **throwaway** place open, "Enable Studio as MCP server" turned on
(Assistant Settings > MCP Servers), and `rojo`, `python3`, `node` available.

```bash
scripts/studio/run-tests.sh                    # Fable + tests are refreshed on every run
scripts/studio/run-tests.sh --refresh-packages # also re-copy the Jest-Lua packages
scripts/studio/run-tests.sh --play             # also run the suite in a Play session (Client datamodel)
```

`--play` starts a Play session in Studio (and stops it afterwards). In Edit mode `RenderStepped` fires
at a reduced rate (about 15 times a second when measured), so use `--play` to see real frame rates.

The script builds a JSON bundle of every script, serves it on `127.0.0.1`, and runs
`scripts/studio/install.luau` and `scripts/studio/run-tests.luau` in the place through Studio's
MCP `execute_luau` tool (`scripts/studio/mcp-client.mjs`, a small stand-alone MCP client).
`HttpService.HttpEnabled` is switched on only while the files are fetched and restored afterwards.
The place is not saved or published by the script.

## Writing tests that run in both

* Engine events (`Destroying`, property-changed, BindableEvent) are **deferred** in the real engine:
  handlers run after the current thread yields. Use `helpers.settle()` / `helpers.destroy(...)`
  (both yield once) before asserting on their effects. On Lune the fake signals fire synchronously,
  which the extra yield does not disturb.
* Compare datatypes (`Color3`, `UDim2`, ...) with `==`, not `toBe`.
* Animation tests drive time themselves with `AnimationLoop.step(dt)` so they are deterministic;
  tests that need real frames and real time live in `tests/engine/`.
* Some properties cannot be read on Lune (for example `TextLabel.Font`); keep those checks in
  `tests/engine/`.
