# Fable UI Roblox

Fine-grained reactive UI framework for Roblox (Luau), with built-in responsive scaling.
Status: Phase 1, Milestone 7 done (benchmarks and profiling, see `docs/performance.md`). See `FABLE_SPEC.md`, `docs/core-reactivity.md`, `docs/instances.md`, `docs/animation.md`, `docs/lists.md`, `docs/responsive.md`, `docs/performance.md`, `docs/testing.md`.

## Development setup

```bash
rokit install              # rojo, wally, stylua, selene, luau-lsp, lune
wally install              # installs dev dependencies (Jest-Lua) into DevPackages/
rojo sourcemap dev.project.json -o sourcemap.json
```

> Apple Silicon: Wally 0.3.2 ships no arm64 macOS binary, so `rokit install` cannot run it
> (needs Rosetta). Build it once with
> `cargo install --git https://github.com/UpliftGames/wally --tag v0.3.2 --locked wally`
> and make sure `~/.cargo/bin` comes before `~/.rokit/bin` on PATH.

Generated, git-ignored helpers used by the checks below:

```bash
selene generate-roblox-std
curl -sSfLO https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/main/scripts/globalTypes.d.luau
```

## Checks

```bash
stylua --check src tests scripts examples
selene src tests scripts examples
luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json src tests examples
```

## Tests

- Reactive core: `lune run scripts/run-tests`
- Core micro-benchmarks (Lune): `lune run scripts/bench`
- Everything, in the real engine: sync the code into a throwaway Studio place with Rojo
  (`rojo serve dev.project.json` + the Rojo plugin) and run `scripts/studio/run-tests.luau` with the
  Roblox_Studio MCP tool `execute_luau`. Details: `docs/testing.md`.
