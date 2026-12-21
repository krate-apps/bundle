#!/usr/bin/env python3
"""Align qBittorrent.conf with the layout a given qBittorrent version reads.

qBittorrent 5.3 stores Web UI keys under [WebUI] and torrent copy folders as
Session\\TorrentBackupDirectory. Versions below 5.3 still read
[Preferences] WebUI\\* and Session\\TorrentExportDirectory. A rollback that
leaves the 5.3 layout loses the listen port and login.

Forward upgrades keep the Preferences layout so qBittorrent 5.3 can run its
own MigrationVersion steps (8 → 12).
"""
from __future__ import annotations

import argparse
import os
import sys
from typing import Dict, List, Optional, Tuple


WEBUI_KEYS = (
    "Enabled",
    "LocalHostAuth",
    "AuthSubnetWhitelistEnabled",
    "AuthSubnetWhitelist",
    "ServerDomains",
    "Address",
    "Port",
    "UseUPnP",
    "Username",
    "Password_PBKDF2",
    "APIKey",
    "MaxAuthenticationFailCount",
    "BanDuration",
    "SessionTimeout",
    "ClickjackingProtection",
    "CSRFProtection",
    "SecureCookie",
    "HostHeaderValidation",
    r"HTTPS\Enabled",
    r"HTTPS\CertificatePath",
    r"HTTPS\KeyPath",
    "AlternativeUIEnabled",
    "RootFolder",
    "CustomHTTPHeadersEnabled",
    "CustomHTTPHeaders",
    "ReverseProxySupportEnabled",
    "TrustedReverseProxiesList",
)

EXPORT_FOLDER_KEYS = (
    (r"Session\TorrentBackupDirectory", r"Session\TorrentExportDirectory"),
    (r"Session\FinishedTorrentBackupDirectory", r"Session\FinishedTorrentExportDirectory"),
)

PRE_53_MIGRATION_VERSION = "8"
WEBUI_LAYOUT_SINCE = "5.3.0"


def version_tuple(raw: str) -> Tuple[int, ...]:
    parts: List[int] = []
    token = ""
    for ch in raw.strip():
        if ch.isdigit():
            token += ch
        elif token:
            parts.append(int(token))
            token = ""
            if ch not in ".-_":
                break
    if token:
        parts.append(int(token))
    return tuple(parts) if parts else (0,)


def version_at_least(raw: str, floor: str) -> bool:
    left = version_tuple(raw)
    right = version_tuple(floor)
    width = max(len(left), len(right))
    left += (0,) * (width - len(left))
    right += (0,) * (width - len(right))
    return left >= right


def uses_webui_section(qbt_version: str) -> bool:
    return version_at_least(qbt_version, WEBUI_LAYOUT_SINCE)


class IniFile:
    def __init__(self) -> None:
        self.lines: List[str] = []
        self.sections: Dict[str, Dict[str, str]] = {}
        self.section_order: List[str] = []

    @classmethod
    def load(cls, path: str) -> "IniFile":
        ini = cls()
        current = ""
        with open(path, encoding="utf-8", errors="replace") as handle:
            for raw in handle.read().splitlines():
                ini.lines.append(raw)
                stripped = raw.strip()
                if not stripped or stripped.startswith("#") or stripped.startswith(";"):
                    continue
                if stripped.startswith("[") and stripped.endswith("]"):
                    current = stripped[1:-1]
                    if current not in ini.sections:
                        ini.sections[current] = {}
                        ini.section_order.append(current)
                    continue
                if "=" not in raw or not current:
                    continue
                key, value = raw.split("=", 1)
                ini.sections.setdefault(current, {})[key] = value
                if current not in ini.section_order:
                    ini.section_order.append(current)
        return ini

    def get(self, section: str, key: str) -> Optional[str]:
        return self.sections.get(section, {}).get(key)

    def has(self, section: str, key: str) -> bool:
        return key in self.sections.get(section, {})

    def set(self, section: str, key: str, value: str) -> None:
        if section not in self.sections:
            self.sections[section] = {}
            self.section_order.append(section)
        self.sections[section][key] = value

    def remove(self, section: str, key: str) -> None:
        bucket = self.sections.get(section)
        if bucket and key in bucket:
            del bucket[key]

    def dump(self) -> str:
        out: List[str] = []
        for section in self.section_order:
            keys = self.sections.get(section) or {}
            if not keys and section != "WebUI":
                # Keep empty leftover sections except a fully reversed [WebUI].
                if section == "WebUI":
                    continue
            if section == "WebUI" and not keys:
                continue
            out.append(f"[{section}]")
            for key, value in keys.items():
                out.append(f"{key}={value}")
            out.append("")
        text = "\n".join(out).rstrip() + "\n"
        return text


def reverse_to_preferences(ini: IniFile) -> bool:
    changed = False
    webui_keys = list(WEBUI_KEYS)
    for key in list((ini.sections.get("WebUI") or {}).keys()):
        if key not in webui_keys:
            webui_keys.append(key)
    for key in webui_keys:
        if ini.has("WebUI", key) and not ini.has("Preferences", f"WebUI\\{key}"):
            ini.set("Preferences", f"WebUI\\{key}", ini.get("WebUI", key) or "")
            changed = True
        if ini.has("WebUI", key):
            ini.remove("WebUI", key)
            changed = True
    if "WebUI" in ini.sections and not ini.sections["WebUI"]:
        del ini.sections["WebUI"]
        ini.section_order = [name for name in ini.section_order if name != "WebUI"]
        changed = True

    for new_key, old_key in EXPORT_FOLDER_KEYS:
        if ini.has("BitTorrent", new_key) and not ini.has("BitTorrent", old_key):
            ini.set("BitTorrent", old_key, ini.get("BitTorrent", new_key) or "")
            changed = True
        if ini.has("BitTorrent", new_key):
            ini.remove("BitTorrent", new_key)
            changed = True
        enabled_key = new_key.replace("Directory", "Enabled")
        if ini.has("BitTorrent", enabled_key):
            ini.remove("BitTorrent", enabled_key)
            changed = True

    current = ini.get("Meta", "MigrationVersion")
    if current is None or not current.isdigit() or int(current) > int(PRE_53_MIGRATION_VERSION):
        ini.set("Meta", "MigrationVersion", PRE_53_MIGRATION_VERSION)
        changed = True
    return changed


def align_file(path: str, qbt_version: str) -> bool:
    if not os.path.isfile(path):
        return False
    ini = IniFile.load(path)
    if uses_webui_section(qbt_version):
        return False
    changed = reverse_to_preferences(ini)
    if not changed:
        return False
    tmp = path + ".krate-layout"
    with open(tmp, "w", encoding="utf-8") as handle:
        handle.write(ini.dump())
    os.replace(tmp, path)
    return True


def align_profile(conf_path: str, qbt_version: str) -> int:
    changed = 0
    for candidate in (conf_path, conf_path.replace("qBittorrent.conf", "qBittorrent_new.conf")):
        if align_file(candidate, qbt_version):
            changed += 1
    return changed


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("align",))
    parser.add_argument("--conf", required=True)
    parser.add_argument("--qbt-version", required=True)
    args = parser.parse_args(argv)
    align_profile(args.conf, args.qbt_version)
    return 0


if __name__ == "__main__":
    sys.exit(main())
