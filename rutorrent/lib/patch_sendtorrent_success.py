#!/usr/bin/env python3
"""Treat torrent add as success when rTorrent already has the hash.

Two failure modes both show addTorrentFailed while the torrent is listed:

1. tinyxml2 void <params/> → run() false, fault unset
2. SCGI/RPC timeout after load → run() false, fault set (transport)

Judge success by: run(), then accept the info-hash when !fault OR the hash
is already in download_list. Idempotent (regex).
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

MARKER = "KRATE: accept load if listed"

SEND_TORRENT_NEW = (
    "\t\t\t$req->addCommand( $cmd );\n"
    "\t\t\t// KRATE: accept load if listed (void tinyxml2 / timeout-after-load)\n"
    "\t\t\t$req->run();\n"
    "\t\t\t$__h = $torrent->hash_info();\n"
    "\t\t\t$__loaded = self::loadedHashes();\n"
    "\t\t\tif($__h && (!$req->fault || isset($__loaded[strtoupper($__h)])))\n"
    "\t\t\t\t$hash = $__h;"
)

SEND_MAGNET_NEW = (
    "\t\t\t\t$req->addCommand( $cmd );\n"
    "\t\t\t\t// KRATE: accept load if listed (void tinyxml2 / timeout-after-load)\n"
    "\t\t\t\t$req->run();\n"
    "\t\t\t\t$__loaded = self::loadedHashes();\n"
    "\t\t\t\tif(!$req->fault || isset($__loaded[strtoupper($hash)]))\n"
    "\t\t\t\t\treturn($hash);"
)

MKDIR_NEW = (
    "\t\t\t$mkdir = new rXMLRPCRequest( new rXMLRPCCommand( 'execute', array('mkdir','-p',$directory) ) );\n"
    "\t\t\t// KRATE: accept load if listed (void tinyxml2 / timeout-after-load)\n"
    "\t\t\t$mkdir->run();\n"
    "\t\t\treturn(!$mkdir->fault ? true : self::directoryFailed());"
)

# Match stock Novik and earlier KRATE variants ( !fault-only / isset(loadedHashes()[]) ).
SEND_TORRENT_RE = re.compile(
    r"\t\t\t\$req->addCommand\(\s*\$cmd\s*\);\n"
    r"(?:"
    r"\t\t\t// KRATE: accept load if listed[^\n]*\n"
    r"\t\t\t\$req->run\(\);\n"
    r"\t\t\t\$__h = \$torrent->hash_info\(\);\n"
    r"\t\t\tif\(\$__h && \(!\$req->fault \|\| isset\(self::loadedHashes\(\)\[strtoupper\(\$__h\)\]\)\)\)\n"
    r"\t\t\t\t\$hash = \$__h;"
    r"|"
    r"\t\t\t// KRATE: judge load success by !fault[^\n]*\n"
    r"\t\t\t\$req->run\(\);\n"
    r"\t\t\tif\(!\$req->fault\)\n"
    r"\t\t\t\t\$hash = \$torrent->hash_info\(\);"
    r"|"
    r"\t\t\tif\(\$req->run\(\) && !\$req->fault\)\n"
    r"\t\t\t\t\$hash = \$torrent->hash_info\(\);"
    r")"
)

SEND_MAGNET_RE = re.compile(
    r"\t\t\t\t\$req->addCommand\(\s*\$cmd\s*\);\n"
    r"(?:"
    r"\t\t\t\t// KRATE: accept load if listed[^\n]*\n"
    r"\t\t\t\t\$req->run\(\);\n"
    r"\t\t\t\tif\(!\$req->fault \|\| isset\(self::loadedHashes\(\)\[strtoupper\(\$hash\)\]\)\)\n"
    r"\t\t\t\t\treturn\(\$hash\);"
    r"|"
    r"\t\t\t\t// KRATE: judge load success by !fault[^\n]*\n"
    r"\t\t\t\t\$req->run\(\);\n"
    r"\t\t\t\tif\(!\$req->fault\)\n"
    r"\t\t\t\t\treturn\(\$hash\);"
    r"|"
    r"\t\t\t\tif\(\$req->success\(\)\)\n"
    r"\t\t\t\t\treturn\(\$hash\);"
    r")"
)

MKDIR_RE = re.compile(
    r"\t\t\t\$mkdir = new rXMLRPCRequest\(\s*new rXMLRPCCommand\(\s*'execute',\s*array\('mkdir','-p',\$directory\)\s*\)\s*\);\n"
    r"(?:"
    r"\t\t\t// KRATE: (?:judge load success by !fault|accept load if listed)[^\n]*\n"
    r"\t\t\t\$mkdir->run\(\);\n"
    r"\t\t\treturn\(!\$mkdir->fault \? true : self::directoryFailed\(\)\);"
    r"|"
    r"\t\t\treturn\(\$mkdir->success\(\) \? true : self::directoryFailed\(\)\);"
    r")"
)

SEND_TORRENT_CURRENT_RE = re.compile(
    r"(?P<indent>[ \t]+)\$req->addCommand\(\s*\$cmd\s*\);\n"
    r"(?P=indent)if \(\$req->run\(\) && !\$req->fault\) \{\n"
    r"(?P=indent)[ \t]+\$hash = \$torrent->hash_info\(\);\n"
    r"(?P=indent)[ \t]+break;\n"
    r"(?P=indent)\}"
)

SEND_MAGNET_CURRENT_RE = re.compile(
    r"(?P<indent>[ \t]+)\$req->addCommand\(\s*\$cmd\s*\);\n"
    r"(?P=indent)if \(\$req->success\(\)\) \{\n"
    r"(?P=indent)[ \t]+return\(\$hash\);\n"
    r"(?P=indent)\}"
)

MKDIR_CURRENT_RE = re.compile(
    r"(?P<indent>[ \t]+)\$mkdir = new rXMLRPCRequest\(new rXMLRPCCommand\('execute', \['mkdir','-p',\$directory\]\)\);\n"
    r"(?P=indent)return\(\$mkdir->success\(\) \? true : self::directoryFailed\(\)\);"
)


def _send_torrent_current(match: re.Match[str]) -> str:
    indent = match.group("indent")
    inner = indent + "    "
    return (
        f"{indent}$req->addCommand($cmd);\n"
        f"{indent}// {MARKER} (void tinyxml2 / timeout-after-load)\n"
        f"{indent}$req->run();\n"
        f"{indent}$__h = $torrent->hash_info();\n"
        f"{indent}$__loaded = self::loadedHashes();\n"
        f"{indent}if ($__h && (!$req->fault || isset($__loaded[strtoupper($__h)]))) {{\n"
        f"{inner}$hash = $__h;\n"
        f"{inner}break;\n"
        f"{indent}}}"
    )


def _send_magnet_current(match: re.Match[str]) -> str:
    indent = match.group("indent")
    inner = indent + "    "
    return (
        f"{indent}$req->addCommand($cmd);\n"
        f"{indent}// {MARKER} (void tinyxml2 / timeout-after-load)\n"
        f"{indent}$req->run();\n"
        f"{indent}$__loaded = self::loadedHashes();\n"
        f"{indent}if (!$req->fault || isset($__loaded[strtoupper($hash)])) {{\n"
        f"{inner}return($hash);\n"
        f"{indent}}}"
    )


def _mkdir_current(match: re.Match[str]) -> str:
    indent = match.group("indent")
    return (
        f"{indent}$mkdir = new rXMLRPCRequest(new rXMLRPCCommand('execute', ['mkdir','-p',$directory]));\n"
        f"{indent}// {MARKER} (void tinyxml2 / timeout-after-load)\n"
        f"{indent}$mkdir->run();\n"
        f"{indent}return(!$mkdir->fault ? true : self::directoryFailed());"
    )


def patch(app_root: Path) -> int:
    path = app_root / "php" / "rtorrent.php"
    if not path.is_file():
        print(f"rutorrent: sendTorrent patch: missing {path}", file=sys.stderr)
        return 1
    text = path.read_text(encoding="utf-8")
    if MARKER in text and text.count(MARKER) >= 3:
        print("rutorrent: sendTorrent listed-hash success already patched")
        return 0

    original = text
    text, n1 = SEND_TORRENT_RE.subn(SEND_TORRENT_NEW, text, count=1)
    text, n2 = SEND_MAGNET_RE.subn(SEND_MAGNET_NEW, text, count=1)
    text, n3 = MKDIR_RE.subn(MKDIR_NEW, text, count=1)
    if n1 != 1:
        text, n1 = SEND_TORRENT_CURRENT_RE.subn(_send_torrent_current, text, count=1)
    if n2 != 1:
        text, n2 = SEND_MAGNET_CURRENT_RE.subn(_send_magnet_current, text, count=1)
    if n3 != 1:
        text, n3 = MKDIR_CURRENT_RE.subn(_mkdir_current, text, count=1)

    if n1 != 1 or n2 != 1 or n3 != 1:
        print(
            f"rutorrent: sendTorrent patch: match failed "
            f"(torrent={n1}, magnet={n2}, mkdir={n3}) in {path}",
            file=sys.stderr,
        )
        return 1
    if text == original:
        print("rutorrent: sendTorrent patch: no change", file=sys.stderr)
        return 1
    path.write_text(text, encoding="utf-8")
    print(f"rutorrent: patched php/rtorrent.php ({MARKER})")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_root", type=Path, help="ruTorrent app root")
    return patch(parser.parse_args().app_root)


if __name__ == "__main__":
    sys.exit(main())
