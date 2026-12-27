#!/usr/bin/env python3
"""Fill Decluttarr YAML from sibling *arr and download-client installs."""
import configparser
import io
import sys
from pathlib import Path

try:
    import yaml
except ImportError:
    sys.exit(2)

path = Path(sys.argv[1])
username = sys.argv[2]
drop_qbt = sys.argv[3] == "1"
home = Path("/home") / username
doc = yaml.safe_load(path.read_text(encoding="utf-8")) or {}
placeholder = {"xxxx", "xxx", "", None}

if drop_qbt:
    clients = doc.get("download_clients")
    if isinstance(clients, dict) and "qbittorrent" in clients:
        del clients["qbittorrent"]
        if not clients:
            doc.pop("download_clients", None)

instances = doc.get("instances")
if isinstance(instances, dict):
    for name in list(instances):
        entries = instances.get(name)
        if not isinstance(entries, list):
            continue
        if all(isinstance(e, dict) and e.get("api_key") in placeholder for e in entries):
            del instances[name]
    if not instances:
        doc.pop("instances", None)


def env_map(app):
    vals = {}
    env_path = home / ".krate" / "applications" / f"{app}.env"
    if not env_path.is_file():
        return vals
    for raw in env_path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        vals[key] = value.strip().strip("'\"")
    return vals


def has_real_instance(entries):
    if not isinstance(entries, list):
        return False
    return any(isinstance(e, dict) and e.get("api_key") not in placeholder for e in entries)


instances = doc.get("instances")
if not isinstance(instances, dict):
    instances = {}

arr_urlbase = {
    "sonarr": "SONARR__SERVER__URLBASE",
    "radarr": "RADARR__SERVER__URLBASE",
    "lidarr": "LIDARR__SERVER__URLBASE",
    "readarr": "READARR__SERVER__URLBASE",
    "whisparr": "WHISPARR__SERVER__URLBASE",
}
for name, url_key in arr_urlbase.items():
    if has_real_instance(instances.get(name)):
        continue
    env = env_map(name)
    port = (env.get("PORT") or "").strip()
    api_key = (env.get("API_KEY") or env.get(f"{name.upper()}__AUTH__APIKEY") or "").strip()
    if not port or not api_key:
        continue
    url_base = (env.get(url_key) or "").rstrip("/")
    instances[name] = [{"base_url": f"http://127.0.0.1:{port}{url_base}", "api_key": api_key}]

if instances:
    doc["instances"] = instances

clients = doc.get("download_clients")
if not isinstance(clients, dict):
    clients = {}

if not clients.get("sabnzbd"):
    env = env_map("sabnzbd")
    port = (env.get("PORT") or "").strip()
    api_key = ""
    url_base = ""
    ini_path = home / ".config" / "sabnzbd" / "sabnzbd.ini"
    if ini_path.is_file():
        text = ini_path.read_text(encoding="utf-8", errors="replace")
        lines = [line for line in text.splitlines() if not (line.startswith("__") and "=" in line and not line.startswith("["))]
        parser = configparser.ConfigParser()
        parser.read_file(io.StringIO("\n".join(lines)))
        if parser.has_section("misc"):
            api_key = (parser.get("misc", "api_key", fallback="") or "").strip()
            url_base = (parser.get("misc", "url_base", fallback="") or "").rstrip("/")
            if not port:
                port = (parser.get("misc", "port", fallback="") or "").strip()
    if port and api_key:
        clients["sabnzbd"] = [{"base_url": f"http://127.0.0.1:{port}{url_base}", "api_key": api_key, "name": "SABnzbd"}]

if clients:
    doc["download_clients"] = clients

path.write_text(yaml.safe_dump(doc, default_flow_style=False, sort_keys=False), encoding="utf-8")
instances = doc.get("instances") or {}
sys.exit(0 if any(
    isinstance(entries, list)
    and any(isinstance(e, dict) and e.get("api_key") not in placeholder for e in entries)
    for entries in instances.values()
) else 2)
