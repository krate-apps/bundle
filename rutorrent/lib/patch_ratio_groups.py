#!/usr/bin/env python3
"""Make ruTorrent ratio groups work on rTorrent 0.15.x and 0.16.x.

Older Novik tips picked group2.* for iVersion >= 0x904. Those aliases are
stubbed on 0.15.x and removed on 0.16.x. Current master is version-aware:
group2.* below 0.15, group.* on 0.15 with a bare .set value, and (target,
value) on 0.16+. Apply the older-tree fix after each sync; leave a helper
that already handles 0.15/0.16 unchanged.

Idempotent: exits 0 with no writes when already patched.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path
from typing import Optional

FIXED_HELPER = '''\
\tpublic function getRatioGroupCommand($ratio,$cmd,$args)
\t{
\t\t// KRATE: always use canonical group.* (group2 aliases are stubbed on 0.15 / gone on 0.16).
\t\t// 0.16+ .set needs (target, value); 0.15.x needs the bare value.
\t\tif(($this->iVersion >= 0x1000) && (substr($cmd, -4) === ".set"))
\t\t{
\t\t\tif(!is_array($args)) $args = array($args);
\t\t\tarray_unshift($args, "");
\t\t}
\t\treturn( new rXMLRPCCommand( "group.".$ratio.".".$cmd, $args ) );
\t}
'''

RATIO_CMDS_BLOCK = re.compile(
    r"\n[ \t]*private \$ratioCmds = array\s*\([\s\S]*?\);\s*\n",
    re.MULTILINE,
)

# Match tab-indented and 4-space helpers; the closing brace uses the same indent.
HELPER_RE = re.compile(
    r"^([ \t]*)public function getRatioGroupCommand\(\$ratio,\s*\$cmd,\s*\$args\)\s*\{[\s\S]*?^\1\}",
    re.MULTILINE,
)

# Intermediate upstream shape that always prepends ("", value) in ratio.php.
RATIO_SET_CALLS = (
    (
        re.compile(
            r"getRatioGroupCommand\(\s*\"rat_\"\s*\.\s*\$i\s*,\s*'ratio\.min\.set'\s*,\s*array\(\s*\"\"\s*,\s*\$rat\[\"min\"\]\s*\)\s*\)"
        ),
        'getRatioGroupCommand("rat_".$i,\'ratio.min.set\',$rat["min"])',
    ),
    (
        re.compile(
            r"getRatioGroupCommand\(\s*\"rat_\"\s*\.\s*\$i\s*,\s*'ratio\.max\.set'\s*,\s*array\(\s*\"\"\s*,\s*\$rat\[\"max\"\]\s*\)\s*\)"
        ),
        'getRatioGroupCommand("rat_".$i,\'ratio.max.set\',$rat["max"])',
    ),
    (
        re.compile(
            r"getRatioGroupCommand\(\s*\"rat_\"\s*\.\s*\$i\s*,\s*'ratio\.upload\.set'\s*,\s*array\(\s*\"\"\s*,\s*floatval\(\s*\$rat\[\"upload\"\]\s*\*\s*1024\s*\*\s*1024\s*\*\s*1024\s*\)\s*\)\s*\)"
        ),
        'getRatioGroupCommand("rat_".$i,\'ratio.upload.set\',floatval($rat["upload"]*1024*1024*1024))',
    ),
)


def _compact(text: str) -> str:
    return re.sub(r"\s+", "", text)


def _already_fixed(settings: str) -> bool:
    match = HELPER_RE.search(settings)
    if not match:
        return False
    body = match.group(0)
    compact = _compact(body)
    has_unshift = 'array_unshift($args,"")' in compact or "array_unshift($args,'')" in compact
    has_group = 'group.".$ratio' in compact or "group.\".$ratio" in compact
    if not (has_unshift and has_group):
        return False
    if "$prefix" in body:
        return False
    # Current Novik keeps group2.* for rTorrent 0.9.8 and gates it with 0x0f00.
    if "group2" in compact:
        return "0x0f00" in compact or "0x0F00" in compact
    return True


def patch_settings(path: Path) -> Optional[bool]:
    """Return True if changed, False if already ok, None on hard failure."""
    text = path.read_text(encoding="utf-8")
    if "function getRatioGroupCommand" not in text:
        print(f"rutorrent: ratio patch: getRatioGroupCommand not found in {path}", file=sys.stderr)
        return None
    if _already_fixed(text):
        return False
    new = RATIO_CMDS_BLOCK.sub("\n", text, count=1)
    if not HELPER_RE.search(new):
        print(f"rutorrent: ratio patch: could not locate helper body in {path}", file=sys.stderr)
        return None
    new = HELPER_RE.sub(FIXED_HELPER.rstrip("\n"), new, count=1)
    if new == text:
        return False
    path.write_text(new, encoding="utf-8")
    return True


def patch_ratio_php(path: Path) -> bool:
    if not path.is_file():
        return False
    text = path.read_text(encoding="utf-8")
    new = text
    for pattern, repl in RATIO_SET_CALLS:
        new = pattern.sub(repl, new)
    if new == text:
        return False
    path.write_text(new, encoding="utf-8")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app_root", type=Path, help="ruTorrent app root (contains php/ and plugins/)")
    args = parser.parse_args()
    settings = args.app_root / "php" / "settings.php"
    ratio = args.app_root / "plugins" / "ratio" / "ratio.php"
    if not settings.is_file():
        print(f"rutorrent: ratio patch: missing {settings}", file=sys.stderr)
        return 1
    result = patch_settings(settings)
    if result is None:
        return 1
    changed = bool(result)
    if result:
        print("rutorrent: patched php/settings.php getRatioGroupCommand for 0.15.x/0.16.x")
    if patch_ratio_php(ratio):
        print("rutorrent: patched plugins/ratio/ratio.php .set call shape")
        changed = True
    if not changed:
        print("rutorrent: ratio groups already compatible (no patch needed)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
