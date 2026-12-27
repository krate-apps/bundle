#!/usr/bin/env python3
"""Pick a Jellyfin playback key for a named app from /Auth/Keys JSON."""
import json
import os
import re

raw = os.environ.get("KEYS_JSON") or ""
label = os.environ.get("APP_LABEL") or ""
try:
    data = json.loads(raw) if raw else []
except json.JSONDecodeError:
    data = []
items = data if isinstance(data, list) else data.get("Items") or data.get("items") or []
for item in items:
    if not isinstance(item, dict):
        continue
    name = item.get("AppName") or item.get("appName") or ""
    if name != label:
        continue
    token = item.get("AccessToken") or item.get("accessToken") or ""
    token = re.sub(r"\s+", "", token)
    if re.fullmatch(r"[a-fA-F0-9]{32}", token):
        print(token)
        break
