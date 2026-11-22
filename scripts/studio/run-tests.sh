#!/bin/zsh
# Runs the whole test suite inside Roblox Studio (the open place, Edit datamodel) via Studio's MCP.
#
#   scripts/studio/run-tests.sh [--refresh-packages] [--play]
#
# --play  also runs the suite in a Play session (Client datamodel), where RenderStepped runs at the
#         real frame rate. It starts Play in Studio and stops it again afterwards.
#
# Needs: Studio running with a test place open and the MCP server enabled (Assistant Settings >
# MCP Servers), `rojo`, `python3` and `node`. It copies Fable, the tests (and, the first time or with
# --refresh-packages, the Jest-Lua packages) into ReplicatedStorage of THAT place, so only use a
# throwaway place. HttpService.HttpEnabled is switched on only while the files are fetched.
set -euo pipefail
export PATH="$HOME/.cargo/bin:$HOME/.rokit/bin:$PATH"
cd "$(dirname "$0")/../.."
REPO="$PWD"
PORT="${FABLE_STUDIO_PORT:-8765}"
WORK="$(mktemp -d)"
trap 'kill $SERVER_PID 2>/dev/null || true; rm -rf "$WORK"' EXIT

REFRESH=false
PLAY=false
for arg in "$@"; do
	[[ "$arg" == "--refresh-packages" ]] && REFRESH=true
	[[ "$arg" == "--play" ]] && PLAY=true
done

python3 scripts/studio/build-bundle.py "$REPO" "$WORK/bundle"
(cd "$WORK/bundle" && python3 -m http.server "$PORT" --bind 127.0.0.1 >/dev/null 2>&1) &
SERVER_PID=$!
sleep 1

sed -e "s/^local PORT = .*/local PORT = $PORT/" -e "s/^local REFRESH_DEV_PACKAGES = .*/local REFRESH_DEV_PACKAGES = $REFRESH/" \
	scripts/studio/install.luau > "$WORK/install.luau"
node scripts/studio/mcp-client.mjs "$WORK/install.luau" scripts/studio/run-tests.luau | tee "$WORK/out.txt"
grep -q "^RESULT: PASSED" "$WORK/out.txt"

if [[ "$PLAY" == true ]]; then
	echo "--- Play mode (Client datamodel)"
	stop_play() { node scripts/studio/mcp-client.mjs --tool start_stop_play '{"is_start":false}' >/dev/null 2>&1 || true; }
	trap 'stop_play; kill $SERVER_PID 2>/dev/null || true; rm -rf "$WORK"' EXIT
	node scripts/studio/mcp-client.mjs --tool start_stop_play '{"is_start":true}'
	sleep 8
	node scripts/studio/mcp-client.mjs --datamodel Client scripts/studio/run-tests.luau | tee "$WORK/play.txt"
	stop_play
	grep -q "^RESULT: PASSED" "$WORK/play.txt"
fi
