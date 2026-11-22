--!nocheck
--[=[
	Builds the release files into dist/ and checks them. Publishes nothing and pushes nothing.

	Usage:  lune run scripts/release

	Steps (it stops at the first failure):
	  1. the version is the same in wally.toml, src/init.luau and the top entry of CHANGELOG.md
	  2. the working tree is clean (a release is built from committed code)
	  3. the Lune test suite and the documentation samples pass
	  4. dist/Fable-<version>.rbxm is built with Rojo from default.project.json, and loaded back to check that the
	     root is a ModuleScript named Fable with the expected children
	  5. dist/fable-<version>.zip is built with `wally package`, and its file list is checked: nothing but src/,
	     default.project.json, wally.toml, README.md and LICENSE
	  6. the SHA-256 of both files is printed (to put in the release notes)
]=]

local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local function fail(message: string)
	print("RELEASE CHECK FAILED: " .. message)
	process.exit(1)
end

local function run(program: string, args: { string }): string
	local result = process.exec(program, args)
	if not result.ok then
		fail(`{program} {table.concat(args, " ")}\n{result.stdout}\n{result.stderr}`)
	end
	return result.stdout .. result.stderr
end

-- 1. versions ----------------------------------------------------------------------------------------
local wallyVersion = string.match(fs.readFile("wally.toml"), 'version%s*=%s*"([^"]+)"')
local sourceVersion = string.match(fs.readFile("src/init.luau"), 'version = "([^"]+)"')
local changelogVersion = string.match(fs.readFile("CHANGELOG.md"), "\n## %[?(%d+%.%d+%.%d+)%]?")
if wallyVersion ~= sourceVersion or wallyVersion ~= changelogVersion then
	fail(
		`versions differ: wally.toml {wallyVersion}, src/init.luau {sourceVersion}, CHANGELOG.md {changelogVersion}`
	)
end
local version = wallyVersion
print(`version {version}`)

-- 2. clean tree ---------------------------------------------------------------------------------------
local status = run("git", { "status", "--porcelain" })
if status ~= "" then
	fail("the working tree has uncommitted changes:\n" .. status)
end
print(
	"working tree clean, commit "
		.. string.gsub(run("git", { "rev-parse", "--short", "HEAD" }), "%s+$", "")
)

-- 3. tests and docs -----------------------------------------------------------------------------------
local tests = run("lune", { "run", "scripts/run-tests" })
print((string.gsub(string.match(tests, "Tests:[^\n]*") or "tests: ?", "\27%[[%d;]*m", "")))
local docs = run("lune", { "run", "scripts/check-docs" })
print((string.match(docs, "doc samples:[^\n]*")))

-- 4. rbxm ---------------------------------------------------------------------------------------------
fs.writeDir("dist")
local rbxmPath = `dist/Fable-{version}.rbxm`
run("rojo", { "build", "default.project.json", "-o", rbxmPath })
local instances = roblox.deserializeModel(fs.readFile(rbxmPath))
local root = instances[1]
if #instances ~= 1 or root.ClassName ~= "ModuleScript" or root.Name ~= "Fable" then
	fail("the rbxm root is not one ModuleScript named Fable")
end
local expected = { "Animation", "Core", "Instances", "Lists", "Responsive", "Types" }
local names = {}
for _, child in root:GetChildren() do
	table.insert(names, child.Name)
end
table.sort(names)
if table.concat(names, ",") ~= table.concat(expected, ",") then
	fail("the rbxm children are " .. table.concat(names, ","))
end
print(
	`built {rbxmPath} ({#fs.readFile(rbxmPath)} bytes), root Fable with {table.concat(names, ", ")}`
)

-- 5. wally package ------------------------------------------------------------------------------------
local zipPath = `dist/fable-{version}.zip`
run("wally", { "package", "--output", zipPath })
local listing = run("unzip", { "-Z1", zipPath })
local allowed =
	{ "^src/", "^default%.project%.json$", "^wally%.toml$", "^README%.md$", "^LICENSE$" }
local count = 0
for line in string.gmatch(listing, "[^\n]+") do
	count += 1
	local ok = false
	for _, pattern in allowed do
		if string.find(line, pattern) then
			ok = true
		end
	end
	if not ok then
		fail("the Wally package contains an unexpected file: " .. line)
	end
end
print(`built {zipPath} ({#fs.readFile(zipPath)} bytes, {count} entries, only the allowed files)`)

-- 6. checksums ----------------------------------------------------------------------------------------
for _, path in { rbxmPath, zipPath } do
	print(`sha256 {serde.hash("sha256", fs.readFile(path))}  {path}`)
end
print("RELEASE CHECK PASSED (nothing was published)")
