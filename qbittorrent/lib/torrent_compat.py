#!/usr/bin/env python3
"""Refuse a libtorrent 2 → 1 switch when the library cannot load every torrent.

libtorrent 1.2 cannot load v2-only torrents, nor hybrid torrents that were
kept under a v2 info-hash. Resume data may live in BT_backup files or in a
SQLite torrents database (libtorrent_resume_data).
"""
from __future__ import annotations

import argparse
import os
import sqlite3
import sys
from typing import Dict, Iterable, List, Optional, Tuple, Union

Bencode = Union[int, bytes, List["Bencode"], Dict[bytes, "Bencode"]]


class BencodeError(ValueError):
    pass


def bdecode(data: bytes, index: int = 0) -> Tuple[Bencode, int]:
    if index >= len(data):
        raise BencodeError("truncated")
    marker = data[index : index + 1]
    if marker == b"i":
        end = data.find(b"e", index)
        if end < 0:
            raise BencodeError("unterminated int")
        return int(data[index + 1 : end]), end + 1
    if marker == b"l":
        items: List[Bencode] = []
        index += 1
        while index < len(data) and data[index : index + 1] != b"e":
            item, index = bdecode(data, index)
            items.append(item)
        if index >= len(data):
            raise BencodeError("unterminated list")
        return items, index + 1
    if marker == b"d":
        mapping: Dict[bytes, Bencode] = {}
        index += 1
        while index < len(data) and data[index : index + 1] != b"e":
            key, index = bdecode(data, index)
            if not isinstance(key, bytes):
                raise BencodeError("dict key is not bytes")
            value, index = bdecode(data, index)
            mapping[key] = value
        if index >= len(data):
            raise BencodeError("unterminated dict")
        return mapping, index + 1
    if marker.isdigit():
        colon = data.find(b":", index)
        if colon < 0:
            raise BencodeError("bad string")
        length = int(data[index:colon])
        start = colon + 1
        end = start + length
        if end > len(data):
            raise BencodeError("truncated string")
        return data[start:end], end
    raise BencodeError("invalid marker")


def as_dict(value: Bencode) -> Optional[Dict[bytes, Bencode]]:
    return value if isinstance(value, dict) else None


def torrent_kind(info: Dict[bytes, Bencode]) -> str:
    meta = info.get(b"meta version")
    has_v2 = meta == 2 or b"file tree" in info
    has_v1 = b"pieces" in info
    if has_v2 and has_v1:
        return "hybrid"
    if has_v2:
        return "v2"
    return "v1"


def resume_is_v2(resume: Dict[bytes, Bencode]) -> bool:
    info_hash2 = resume.get(b"info-hash2")
    if isinstance(info_hash2, bytes) and any(info_hash2):
        info = as_dict(resume.get(b"info", b"")) if isinstance(resume.get(b"info"), dict) else None
        if info is None:
            # A stored v2 hash means the torrent was loaded by libtorrent 2.
            return True
        return torrent_kind(info) != "v1"
    info = resume.get(b"info")
    if isinstance(info, dict):
        return torrent_kind(info) != "v1"
    return False


def torrent_name(info: Optional[Dict[bytes, Bencode]], fallback: str) -> str:
    if info:
        raw = info.get(b"name.utf-8") or info.get(b"name")
        if isinstance(raw, bytes) and raw:
            return raw.decode("utf-8", errors="replace")
    return fallback


def inspect_torrent_bytes(payload: bytes, fallback: str) -> Optional[str]:
    try:
        decoded, _ = bdecode(payload)
    except (BencodeError, ValueError):
        return None
    root = as_dict(decoded)
    if not root:
        return None
    info = as_dict(root.get(b"info", {}))
    if info and torrent_kind(info) != "v1":
        return torrent_name(info, fallback)
    if resume_is_v2(root):
        return torrent_name(info, fallback)
    return None


def inspect_path(path: str) -> Optional[str]:
    try:
        with open(path, "rb") as handle:
            payload = handle.read()
    except OSError:
        return None
    return inspect_torrent_bytes(payload, os.path.basename(path))


def sqlite_resume_names(db_path: str) -> List[str]:
    names: List[str] = []
    try:
        conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    except sqlite3.Error:
        return names
    try:
        tables = {
            row[0]
            for row in conn.execute("SELECT name FROM sqlite_master WHERE type='table'")
        }
        if "torrents" not in tables:
            return names
        columns = {row[1] for row in conn.execute("PRAGMA table_info(torrents)")}
        if "libtorrent_resume_data" not in columns:
            return names
        name_col = "name" if "name" in columns else None
        query = "SELECT libtorrent_resume_data"
        if name_col:
            query += ", name"
        query += " FROM torrents"
        for row in conn.execute(query):
            blob = row[0]
            label = row[1] if name_col and len(row) > 1 and row[1] else db_path
            if not blob:
                continue
            if isinstance(blob, str):
                blob = blob.encode("utf-8", errors="replace")
            found = inspect_torrent_bytes(bytes(blob), str(label))
            if found:
                names.append(found)
    except sqlite3.Error:
        return names
    finally:
        conn.close()
    return names


def candidate_roots(profile: str) -> Iterable[str]:
    yield os.path.join(profile, "qBittorrent", "data", "BT_backup")
    yield os.path.join(profile, "qBittorrent", "BT_backup")
    yield os.path.join(profile, "BT_backup")
    yield os.path.join(profile, "qBittorrent", "data")
    yield os.path.join(profile, "qBittorrent")
    yield profile


def find_incompatible(profile: str) -> List[str]:
    found: List[str] = []
    seen = set()
    scanned_files = set()
    scanned_dbs = set()
    for root in candidate_roots(profile):
        if not os.path.isdir(root):
            continue
        real_root = os.path.realpath(root)
        if real_root in seen:
            continue
        seen.add(real_root)
        for dirpath, _dirnames, filenames in os.walk(root):
            for name in filenames:
                path = os.path.join(dirpath, name)
                real = os.path.realpath(path)
                lower = name.lower()
                if lower.endswith(".torrent") or lower.endswith(".fastresume"):
                    if real in scanned_files:
                        continue
                    scanned_files.add(real)
                    hit = inspect_path(path)
                    if hit:
                        found.append(hit)
                elif lower.endswith(".db") or lower.endswith(".sqlite"):
                    if real in scanned_dbs:
                        continue
                    scanned_dbs.add(real)
                    found.extend(sqlite_resume_names(path))
    # Deduplicate while keeping order.
    unique: List[str] = []
    already = set()
    for name in found:
        if name in already:
            continue
        already.add(name)
        unique.append(name)
    return unique


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("check-v1",))
    parser.add_argument("--profile", required=True)
    args = parser.parse_args(argv)
    names = find_incompatible(args.profile)
    if not names:
        return 0
    for name in names:
        print(name)
    return 2


if __name__ == "__main__":
    sys.exit(main())
