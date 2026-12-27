#!/usr/bin/env python3
"""Rewrite Muxarr.Web links and PathBase for a Krate URL prefix."""
from pathlib import Path
import re
import sys

src = Path(sys.argv[1])
base = sys.argv[2].rstrip("/")
if not base or base == "/":
    sys.exit(0)

web = src / "Muxarr.Web"
program = web / "Program.cs"
text = program.read_text(encoding="utf-8")
needle = f'app.UsePathBase("{base}");'
if needle not in text:
    text = text.replace("var app = b.Build();", f"var app = b.Build();\n\n {needle}", 1)
    program.write_text(text, encoding="utf-8")

subs = [
    ('href="/', f'href="{base}/'),
    ('action="/', f'action="{base}/'),
    ('src="/', f'src="{base}/'),
    ('NavigateTo("/', f'NavigateTo("{base}/'),
    ('NavigateTo($"/', f'NavigateTo($"{base}/'),
    ('Redirect("/', f'Redirect("{base}/'),
]
for path in list(web.rglob("*.razor")) + list(web.rglob("*.cs")):
    body = path.read_text(encoding="utf-8")
    updated = body
    for old, new in subs:
        updated = updated.replace(old, new)
    if updated != body:
        path.write_text(updated, encoding="utf-8")

if needle not in program.read_text(encoding="utf-8"):
    raise SystemExit("pathbase missing")
app_razor = (web / "Components/App.razor").read_text(encoding="utf-8")
if f'<base href="{base}/"/>' not in app_razor:
    raise SystemExit("base href missing")
leftover = re.compile(r'(href|action|src)="/|NavigateTo\(\$?"/|Redirect\("/')
for path in list(web.rglob("*.razor")) + list(web.rglob("*.cs")):
    for line in path.read_text(encoding="utf-8").splitlines():
        if leftover.search(line) and f"{base}/" not in line:
            raise SystemExit(f"unpatched {path}")
