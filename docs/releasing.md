# Releasing Fable

How a release is made. `lune run scripts/release` builds and checks the files and publishes nothing; the steps that
leave this machine (create the repository, push, tag, GitHub release, `wally publish`) are separate commands for the
owner to run, in this order. Names below are the proposal (GitHub account `jaylers`, repository `fable-ui-roblox`,
package `jaylers/fable`); change them in step 1 if you decide otherwise.

## Once: rename the package to your Wally scope

A Wally scope is your GitHub user name in lowercase, so the package name in `wally.toml` has to be
`<your-account>/fable`, not the placeholder `fable/fable`.

```bash
sed -i '' 's|fable/fable|jaylers/fable|' wally.toml README.md README.th.md docs/getting-started.md
git diff --stat && git commit -am "Package name: jaylers/fable"
```

## Each release

1. Bump the version in **three** places: `wally.toml`, `src/init.luau` (`version = "..."`) and a new top entry in
   `CHANGELOG.md`. Commit.
2. Build and check (stops at the first problem, needs a clean tree):

   ```bash
   lune run scripts/release
   ```

   It checks that the three versions agree, runs the Lune tests and the documentation samples, builds
   `dist/Fable-<version>.rbxm` and `dist/fable-<version>.zip` (the Wally package), checks that the package holds only
   `src/`, `default.project.json`, `wally.toml`, `README.md` and `LICENSE`, and prints the SHA-256 of both files.

3. Publish (first time only: create the repository and push; both are outward-facing and cannot be taken back):

   ```bash
   gh repo create jaylers/fable-ui-roblox --public --source . --remote origin --description "Fine-grained reactive UI framework for Roblox with built-in responsive scaling"
   git push -u origin main
   ```

4. Tag and GitHub release with the `.rbxm` attached (the notes are the changelog entry):

   ```bash
   git tag -a v0.1.0 -m "Fable 0.1.0"
   git push origin v0.1.0
   sed -n '/^## \[0.1.0\]/,$p' CHANGELOG.md | sed '1d' > dist/notes.md
   gh release create v0.1.0 dist/Fable-0.1.0.rbxm dist/fable-0.1.0.zip --title "Fable 0.1.0" --notes-file dist/notes.md
   ```

5. Wally (needs a GitHub login with Wally; `wally login` opens a browser flow and stores a token). A published
   version cannot be changed or removed, so run `wally package --list` first and read the list:

   ```bash
   wally package --list
   wally login
   wally publish
   ```

6. After publishing, check as a new user: in an empty folder, `wally init`, add `Fable = "jaylers/fable@0.1.0"`
   under `[dependencies]`, `wally install`, and follow [getting-started.md](getting-started.md) way B.

## What was checked for 0.1.0 before this page was written

See [testing.md](testing.md). The rbxm and the Wally package were built from the committed code and inspected; the
Wally-style layout (`Packages/Fable` linking to the package under `_Index`) was built with Rojo and checked. Not
checked, because they need the published package: a real `wally install` and the registry upload itself.
