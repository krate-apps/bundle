#!/usr/bin/env python3
"""Build the Airsonic credentials form that deletes the factory legacy hash."""
import re
import sys
import urllib.parse
from pathlib import Path

html = Path(sys.argv[1]).read_text(errors="replace")
csrf_m = re.search(r'name="_csrf" value="([^"]+)"', html)
if not csrf_m:
    sys.exit(1)
method_m = re.search(r'name="_method"[^>]*value="([^"]+)"', html)
data = [("_csrf", csrf_m.group(1))]
if method_m:
    data.append(("_method", method_m.group(1)))
rows = []
for idx in sorted({int(n) for n in re.findall(r"credentials\[(\d+)\]\.hash", html)}):
    enc_block = re.search(rf'name="credentials\[{idx}\]\.encoder".*?</select>', html, re.S)
    hash_m = re.search(rf'name="credentials\[{idx}\]\.hash"[^>]*value="([^"]*)"', html)
    if not enc_block or not hash_m:
        sys.exit(1)
    enc_m = re.search(r'selected="selected" value="([^"]+)"', enc_block.group(0))
    if not enc_m:
        sys.exit(1)
    rows.append((str(idx), enc_m.group(1), hash_m.group(1)))
if len(rows) < 2:
    sys.exit(1)
legacy = 0
for idx, enc, cred_hash in rows:
    data.extend([
        (f"credentials[{idx}].encoder", enc),
        (f"credentials[{idx}].expiration", ""),
        (f"credentials[{idx}].hash", cred_hash),
        (f"_credentials[{idx}].markedForDeletion", "on"),
    ])
    if enc.startswith("legacy"):
        data.append((f"credentials[{idx}].markedForDeletion", "true"))
        legacy += 1
if legacy < 1:
    sys.exit(1)
Path(sys.argv[2]).write_text(urllib.parse.urlencode(data))
action = "credentialsSettings/update" if "credentialsSettings/update" in html else "credentialsSettings.view"
Path(sys.argv[2] + ".action").write_text(action)
