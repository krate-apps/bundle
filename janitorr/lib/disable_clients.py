#!/usr/bin/env python3
"""Keep first-install media clients off until the instance owner fills real endpoints."""
import sys
from pathlib import Path

path = Path(sys.argv[1])
clients = {
    "sonarr", "radarr", "bazarr", "jellyfin", "emby",
    "jellyseerr", "seerr", "jellystat", "streamystats", "janitorr-stats",
}
out, section = [], ""
for line in path.read_text(encoding="utf-8").splitlines(True):
    stripped = line.lstrip(" ")
    indent = len(line) - len(stripped)
    body = stripped.rstrip("\n")
    if indent == 0 and body and not body.startswith("#"):
        section = ""
    elif indent == 2 and body.endswith(":"):
        name = body[:-1].strip()
        section = name if name in clients else ""
    if section and indent >= 4 and body.lstrip().startswith("enabled:"):
        prefix = line[: len(line) - len(stripped)]
        comment = "  #" + body.split("#", 1)[1] if "#" in body else ""
        nl = "\n" if line.endswith("\n") else ""
        line = f"{prefix}enabled: false{comment}{nl}"
    out.append(line)
path.write_text("".join(out), encoding="utf-8")
