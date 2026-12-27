#!/usr/bin/env python3
"""Drop Scraparr service sections whose API key is still a placeholder."""
from pathlib import Path
import sys
import yaml

path = Path(sys.argv[1])
data = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
placeholders = {"", "key", "xxxx", "xxx"}
changed = False
for name in list(data):
    section = data.get(name)
    if not isinstance(section, dict) or "api_key" not in section:
        continue
    value = str(section.get("api_key") or "").strip()
    if value in placeholders:
        del data[name]
        changed = True
if changed:
    path.write_text(yaml.safe_dump(data, sort_keys=False), encoding="utf-8")
