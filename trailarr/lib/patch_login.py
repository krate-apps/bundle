#!/usr/bin/env python3
"""Rewrite Trailarr login redirects so they honor the Angular base href."""
import re
import sys
from pathlib import Path

path = Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
replacement = (
    'window.location.href=new URL(p.replace(/^\\//,""),'
    'document.querySelector("base")?.href||location.href).href'
)
updated = text
for pattern in (
    r"window\.location\.href=p",
    r'window\.location\.href=new URL\(p,document\.querySelector\("base"\)\?\.href\|\|location\.href\)\.href',
):
    updated = re.sub(pattern, replacement, updated)
if updated != text:
    path.write_text(updated, encoding="utf-8")
