#!/usr/bin/env python3
"""Prepare Maintainerr workspace files for a pnpm hoisted production build."""
import json
import sys
from pathlib import Path

root = Path(sys.argv[1])
ws = root / "pnpm-workspace.yaml"
text = ws.read_text(encoding="utf-8") if ws.is_file() else ""
if "packages:" not in text:
    text = 'packages:\n  - "apps/*"\n  - "packages/*"\n' + text
if "nodeLinker:" not in text:
    text = text.rstrip() + "\nnodeLinker: hoisted\nshamefullyHoist: true\n"
ws.write_text(text if text.endswith("\n") else text + "\n", encoding="utf-8")
pkg = json.loads((root / "package.json").read_text(encoding="utf-8"))
pkg["packageManager"] = "pnpm@10.15.0"
(root / "package.json").write_text(json.dumps(pkg, indent=2) + "\n", encoding="utf-8")
server = root / "apps/server/package.json"
if server.is_file():
    sp = json.loads(server.read_text(encoding="utf-8"))
    deps = sp.setdefault("dependencies", {})
    for name, ver in (("cron", "^4.3.0"), ("logform", "^2.7.0"), ("winston-transport", "^4.9.0")):
        deps.setdefault(name, ver)
    scripts = sp.setdefault("scripts", {})
    scripts["build"] = "rm -rf node_modules/cron && nest build"
    server.write_text(json.dumps(sp, indent=2) + "\n", encoding="utf-8")
orm = root / "apps/server/src/app/config/typeOrmConfig.ts"
if orm.is_file():
    orm.write_text(orm.read_text(encoding="utf-8").replace("/opt/app", str(root)), encoding="utf-8")
