#!/usr/bin/env python3
"""Unit tests for qBittorrent conf layout and libtorrent v1 compatibility."""
from __future__ import annotations

import os
import sqlite3
import sys
import tempfile
import unittest

LIB = os.path.join(os.path.dirname(__file__), "..", "lib")
sys.path.insert(0, os.path.abspath(LIB))

import conf_layout  # noqa: E402
import torrent_compat  # noqa: E402


def bencode_bytes(value) -> bytes:
    if isinstance(value, int):
        return b"i" + str(value).encode("ascii") + b"e"
    if isinstance(value, bytes):
        return str(len(value)).encode("ascii") + b":" + value
    if isinstance(value, str):
        return bencode_bytes(value.encode("utf-8"))
    if isinstance(value, list):
        return b"l" + b"".join(bencode_bytes(item) for item in value) + b"e"
    if isinstance(value, dict):
        items = []
        for key in sorted(value):
            raw_key = key if isinstance(key, bytes) else str(key).encode("utf-8")
            items.append(bencode_bytes(raw_key) + bencode_bytes(value[key]))
        return b"d" + b"".join(items) + b"e"
    raise TypeError(type(value))


V1_INFO = {
    b"length": 1,
    b"name": b"alpha",
    b"piece length": 16384,
    b"pieces": b"x" * 20,
}
V2_INFO = {
    b"file tree": {b"alpha": {b"": {b"length": 1, b"pieces root": b"y" * 32}}},
    b"meta version": 2,
    b"name": b"bravo",
    b"piece length": 16384,
}
HYBRID_INFO = {
    b"file tree": {b"charlie": {b"": {b"length": 1, b"pieces root": b"z" * 32}}},
    b"length": 1,
    b"meta version": 2,
    b"name": b"charlie",
    b"piece length": 16384,
    b"pieces": b"w" * 20,
}


class ConfLayoutTests(unittest.TestCase):
    def test_rollback_restores_preferences_success(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            conf = os.path.join(tmp, "qBittorrent.conf")
            with open(conf, "w", encoding="utf-8") as handle:
                handle.write(
                    "[Meta]\nMigrationVersion=12\n\n"
                    "[WebUI]\nPort=18080\nUsername=alice\nPassword_PBKDF2=hash\n"
                    "HTTPS\\Enabled=false\n\n"
                    "[BitTorrent]\nSession\\TorrentBackupDirectory=/tmp/export\n"
                    "Session\\TorrentBackupEnabled=true\n"
                )
            self.assertTrue(conf_layout.align_file(conf, "5.2.4"))
            with open(conf, encoding="utf-8") as handle:
                text = handle.read()
            self.assertIn(r"WebUI\Port=18080", text)
            self.assertIn(r"WebUI\Username=alice", text)
            self.assertIn(r"WebUI\Password_PBKDF2=hash", text)
            self.assertIn(r"WebUI\HTTPS\Enabled=false", text)
            self.assertIn("MigrationVersion=8", text)
            self.assertIn(r"Session\TorrentExportDirectory=/tmp/export", text)
            self.assertNotIn("[WebUI]", text)

    def test_forward_keeps_preferences_for_native_migration(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            conf = os.path.join(tmp, "qBittorrent.conf")
            original = "[Meta]\nMigrationVersion=8\n\n[Preferences]\nWebUI\\Port=18080\n"
            with open(conf, "w", encoding="utf-8") as handle:
                handle.write(original)
            self.assertFalse(conf_layout.align_file(conf, "5.3.1"))
            with open(conf, encoding="utf-8") as handle:
                self.assertEqual(handle.read(), original)

    def test_missing_file_is_noop(self) -> None:
        self.assertFalse(conf_layout.align_file("/no/such/qBittorrent.conf", "5.2.4"))


class TorrentCompatTests(unittest.TestCase):
    def _write_torrent(self, directory: str, name: str, info: dict) -> str:
        path = os.path.join(directory, name)
        with open(path, "wb") as handle:
            handle.write(bencode_bytes({b"info": info}))
        return path

    def test_v1_library_is_compatible(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            backup = os.path.join(tmp, "qBittorrent", "data", "BT_backup")
            os.makedirs(backup)
            self._write_torrent(backup, "alpha.torrent", V1_INFO)
            self.assertEqual(torrent_compat.find_incompatible(tmp), [])

    def test_v2_and_hybrid_are_refused(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            backup = os.path.join(tmp, "qBittorrent", "data", "BT_backup")
            os.makedirs(backup)
            self._write_torrent(backup, "bravo.torrent", V2_INFO)
            self._write_torrent(backup, "charlie.torrent", HYBRID_INFO)
            names = torrent_compat.find_incompatible(tmp)
            self.assertIn("bravo", names)
            self.assertIn("charlie", names)

    def test_sqlite_resume_v2_hash_is_refused(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            data = os.path.join(tmp, "qBittorrent", "data")
            os.makedirs(data)
            db = os.path.join(data, "torrents.db")
            conn = sqlite3.connect(db)
            conn.execute(
                "CREATE TABLE torrents (name TEXT, libtorrent_resume_data BLOB)"
            )
            resume = bencode_bytes({b"info-hash2": b"\x01" * 32, b"name": b"delta"})
            conn.execute(
                "INSERT INTO torrents(name, libtorrent_resume_data) VALUES (?, ?)",
                ("delta", resume),
            )
            conn.commit()
            conn.close()
            self.assertIn("delta", torrent_compat.find_incompatible(tmp))

    def test_empty_profile_is_compatible(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            self.assertEqual(torrent_compat.find_incompatible(tmp), [])


if __name__ == "__main__":
    unittest.main()
