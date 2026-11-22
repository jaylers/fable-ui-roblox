// Runs Luau files in the open Roblox Studio place through Studio's MCP proxy (StudioMCP).
//
//   node scripts/studio/mcp-client.mjs [--datamodel Edit|Client|Server] <file.luau> [<file.luau> ...]
//   node scripts/studio/mcp-client.mjs --tool <toolName> '<json arguments>'   (any Studio MCP tool;
//       studio_id is filled in for you; "datamodel_type" defaults to Edit for execute_luau)
//
// Each file is executed with `execute_luau` in the Edit datamodel of the first connected Studio,
// in order, on one connection; the value it returns is printed. Needs Studio running with a place
// open and "Enable Studio as MCP server" turned on (Assistant Settings > MCP Servers).
//
// This is a tiny stand-alone MCP client so the tests can run from a script, without an agent.
import { spawn } from "node:child_process";
import { readFileSync } from "node:fs";

const BIN = process.env.STUDIO_MCP || "/Applications/RobloxStudio.app/Contents/MacOS/StudioMCP";
const argv = process.argv.slice(2);
let datamodel = "Edit";
if (argv[0] === "--datamodel") {
	datamodel = argv[1];
	argv.splice(0, 2);
}
const toolMode = argv[0] === "--tool";
const files = toolMode ? [] : argv;
if (argv.length === 0 || (toolMode && argv.length < 2)) {
	console.error("usage: node mcp-client.mjs <file.luau> [...]  |  --tool <name> '<json>'");
	process.exit(64);
}

const child = spawn(BIN, ["--stdio"], { stdio: ["pipe", "pipe", "ignore"] });
const pending = new Map();
let buffer = "";
let nextId = 1;

child.stdout.on("data", (data) => {
	buffer += data.toString();
	let newline;
	while ((newline = buffer.indexOf("\n")) >= 0) {
		const line = buffer.slice(0, newline).trim();
		buffer = buffer.slice(newline + 1);
		if (!line) continue;
		try {
			const message = JSON.parse(line);
			if (message.id && pending.has(message.id)) {
				pending.get(message.id)(message);
				pending.delete(message.id);
			}
		} catch {}
	}
});

const request = (method, params) =>
	new Promise((resolve) => {
		const id = nextId++;
		pending.set(id, resolve);
		child.stdin.write(JSON.stringify({ jsonrpc: "2.0", id, method, params }) + "\n");
	});

const textOf = (response) =>
	(response.result?.content ?? []).map((part) => part.text ?? `[${part.type}]`).join("\n") ||
	JSON.stringify(response.error ?? response.result);

const callTool = (name, args) => request("tools/call", { name, arguments: args });

const finish = (code) => {
	child.kill();
	process.exit(code);
};
setTimeout(() => {
	console.error("timed out");
	finish(2);
}, Number(process.env.STUDIO_TIMEOUT_MS || 300000));

await request("initialize", {
	protocolVersion: "2024-11-05",
	capabilities: {},
	clientInfo: { name: "fable-dev", version: "0.0.1" },
});
child.stdin.write(JSON.stringify({ jsonrpc: "2.0", method: "notifications/initialized", params: {} }) + "\n");
await request("tools/list", {});

// The proxy needs a few seconds to link up with Studio, so retry until a studio shows up.
let studio;
for (let attempt = 0; attempt < 30 && !studio; attempt++) {
	try {
		studio = JSON.parse(textOf(await callTool("list_roblox_studios", {}))).studios?.[0];
	} catch {}
	if (!studio) await new Promise((resolve) => setTimeout(resolve, 1000));
}
if (!studio) {
	console.error("No Roblox Studio is connected. Open a place and enable the MCP server.");
	finish(3);
}
const studioId = studio.id;

// Wait until Studio answers tool calls.
let ready = false;
for (let attempt = 0; attempt < 30 && !ready; attempt++) {
	const state = await callTool("get_studio_state", { studio_id: studioId });
	ready = !state.result?.isError;
	if (!ready) await new Promise((resolve) => setTimeout(resolve, 1000));
}
if (!ready) {
	console.error("Studio did not respond. Is the MCP server enabled in Assistant Settings?");
	finish(3);
}

let failed = false;
if (toolMode) {
	const args = { studio_id: studioId, ...(argv[2] ? JSON.parse(argv[2]) : {}) };
	const response = await callTool(argv[1], args);
	console.log(textOf(response));
	finish(response.result?.isError ? 1 : 0);
}
for (const file of files) {
	const code = readFileSync(file, "utf8");
	const response = await callTool("execute_luau", { studio_id: studioId, datamodel_type: datamodel, code });
	if (response.result?.isError) failed = true;
	console.log(textOf(response));
}
finish(failed ? 1 : 0);
