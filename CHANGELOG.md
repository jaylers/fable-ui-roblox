# Changelog

All notable changes to Fable. The format follows [Keep a Changelog](https://keepachangelog.com/) and the project
uses [Semantic Versioning](https://semver.org/); while the version is 0.x the API may still change between
releases.

## [0.1.0]

First release (Phase 1: the core plus responsive UI).

### Added

* **Reactive core:** `Fable.scoped()` scopes with reverse-order cleanup; `scope:Value`, `scope:Computed` (lazy,
  cached, glitch-free, with a per-run scope), `scope:Observer` (deferred and batched), `Fable.peek`,
  `Fable.flush`, `Fable.setDebug`.
* **Instances:** `scope:New` and `scope:Hydrate` with state-bound properties (one deferred, batched write per
  property), `Fable.OnEvent`, `Fable.OnChange`, `Fable.Ref`, `Fable.Children` with automatic `LayoutOrder`,
  structural defaults for `New`, and cleanup of every binding and connection.
* **Animation:** `scope:Tween` and `scope:Spring` (number, UDim, UDim2, Vector2, Vector3, Color3; Tween also
  CFrame) driven by one shared loop, with "reduce motion" support (`Fable.setRespectReducedMotion`).
* **Lists:** `scope:ForEach` for arrays and dictionaries (identity by key, per-item scope and value state,
  automatic `LayoutOrder`).
* **Responsive:** `Fable.Screen` (Size, Device, Orientation, SafeInsets, Available, Scale, `setDevice`,
  `setThresholds`), `scope:ResponsiveGui` (a 1920x1080 canvas that never overflows), `scope:Breakpoint` (a value per
  device) and `scope:Px` (real pixels, with Fit), with debug warnings for text under 12 px and touch buttons under
  44 px.
* **Docs and examples:** README in English and Thai, getting started, API reference, responsive guide, performance
  page, and four examples; the code samples of the documentation run in CI-style checks
  (`lune run scripts/check-docs`).
* **Tooling:** the test suite (Lune, 361 tests; Studio, 374 with the engine specs), benchmarks and a soak test
  (`docs/performance.md`), and `scripts/release` which builds and checks the release files.

### Measured (Roblox Studio, M1 Pro; see `docs/performance.md`)

* A state-to-property update costs about 0.43 microseconds more than a raw write: 1.02x for `Text`, 1.9x to 2.3x for
  the cheapest properties; batched updates are 3x to 150x faster than writing every time.
* Lists of 500 items: 0.85x to 1.48x of a hand-written loop.
* 200 animations run in one loop; building and destroying a UI 1,000 times leaves nothing behind; a 30-minute soak
  with 500 live slots keeps memory flat (+3.9 KB per minute).

### Known limitations

See `docs/known-issues.md`: arrays that mix Instances and states need a `:: { any }` cast with the old Luau type
solver, `ForEach` is typed loosely, and `Fit` does not shrink the content inside a window. Not included in Phase 1:
a component set, themes, server state sync.
