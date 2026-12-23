#!/usr/bin/env python3
"""Rewrite in-page navigations to quasarrUrl() so KRATE strip_prefix subpaths work.

Idempotent. layout.py and login.py are skipped (0001 injects the JS helper there).
Userscripts run on third-party sites and must keep their original URLs.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ABS_ASSIGN = re.compile(
    r"(window\.location\.href\s*=\s*)(?!quasarrUrl\()(['\"])(/[^'\"]*)\2"
)
# Bare location.href='/…' — not window.location (lookbehind excludes a preceding dot).
LOC_ASSIGN = re.compile(
    r"(?<![\w.])(location\.href\s*=\s*)(?!quasarrUrl\()(['\"])(/[^'\"]*)\2"
)
IDENT_ASSIGN = re.compile(
    r"(window\.location\.href\s*=\s*)(?!quasarrUrl\()((?:url|config\.sites_url))\b"
)
CONCAT_ASSIGN = re.compile(
    r"(?<![\w.])((?:window\.)?location\.href\s*=\s*)(?!quasarrUrl\()((['\"])/[^'\"]*\3\s*\+[^;]+);"
)


def rewrite(text: str, *, editor: bool = False) -> str:
    text = ABS_ASSIGN.sub(r"\1quasarrUrl(\2\3\2)", text)
    text = LOC_ASSIGN.sub(r"\1quasarrUrl(\2\3\2)", text)
    text = IDENT_ASSIGN.sub(r"\1quasarrUrl(\2)", text)
    text = CONCAT_ASSIGN.sub(r"\1quasarrUrl(\2);", text)
    # Keep history.replaceState URLs prefixed; only the editor compares app paths.
    if editor:
        text = text.replace("window.location.pathname", "quasarrPath()")
    return text


def _iter_targets(pkg: Path):
    skip_names = {"layout.py", "login.py"}
    for path in pkg.rglob("*"):
        if not path.is_file():
            continue
        if "userscripts" in path.parts:
            continue
        if path.suffix == ".py" and path.name not in skip_names:
            yield path
        elif path.suffix == ".js" and "static" in path.parts:
            yield path


def main() -> int:
    root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    pkg = root / "quasarr"
    if not pkg.is_dir():
        print(f"missing package dir: {pkg}", file=sys.stderr)
        return 1
    changed = 0
    for path in _iter_targets(pkg):
        original = path.read_text(encoding="utf-8")
        updated = rewrite(original, editor=path.name == "editor.js")
        if updated != original:
            path.write_text(updated, encoding="utf-8")
            changed += 1
    print(f"rewrote {changed} files")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
