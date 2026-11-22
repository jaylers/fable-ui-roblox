# Fable UI Roblox

Fine-grained reactive UI framework for Roblox (Luau), with built-in responsive scaling.
Status: Phase 1, Milestone 1 (project setup). See `FABLE_SPEC.md`.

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
stylua --check src tests studio scripts
selene src tests studio scripts
luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json src tests studio
```

## Tests

- Reactive core (Milestone 2): `lune run scripts/run-tests`
- Instances / Animation / Responsive: build `rojo build dev.project.json -o build/dev.rbxl`,
  open in Studio and press Play. Output appears in the Output window.
