#!/usr/bin/env python3
"""Writes <outdir>/{Fable,DevPackages,Tests}.json: every script of the dev tree as nested JSON
({n: name, k: className, s: source, c: children}) for install.luau to rebuild inside Studio.

Usage: build-bundle.py <repo root> <outdir>   (needs `rojo` on PATH)
"""
import json
import os
import subprocess
import sys
import tempfile

repo, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
project = {
    "name": "FableStudioTest",
    "tree": {
        "$className": "Folder",
        "Fable": {"$path": os.path.join(repo, "src")},
        "DevPackages": {"$path": os.path.join(repo, "DevPackages")},
        "Tests": {"$path": os.path.join(repo, "tests")},
    },
}
with tempfile.TemporaryDirectory() as tmp:
    project_file = os.path.join(tmp, "default.project.json")
    sourcemap_file = os.path.join(tmp, "sourcemap.json")
    json.dump(project, open(project_file, "w"))
    subprocess.run(
        ["rojo", "sourcemap", project_file, "-o", sourcemap_file, "--include-non-scripts"],
        check=True,
        stdout=subprocess.DEVNULL,
    )
    sourcemap = json.load(open(sourcemap_file))


def convert(node):
    result = {"n": node["name"], "k": node["className"]}
    if node["className"] in ("ModuleScript", "Script", "LocalScript"):
        paths = [p for p in node.get("filePaths", []) if p.endswith((".lua", ".luau"))]
        if paths:
            path = paths[0] if os.path.isabs(paths[0]) else os.path.join(repo, paths[0])
            result["s"] = open(path, encoding="utf-8").read()
    children = [convert(child) for child in node.get("children", [])]
    if children:
        result["c"] = children
    return result


for child in sourcemap["children"]:
    json.dump(convert(child), open(os.path.join(out, child["name"] + ".json"), "w"))
