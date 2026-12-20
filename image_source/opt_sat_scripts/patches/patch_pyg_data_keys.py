#!/usr/bin/env python3
"""Patch torch_points3d for PyG 2.x where Data.keys is a method."""
from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(
    sys.argv[1] if len(sys.argv) > 1 else "/home/nibio/mutable-outside-world/torch_points3d"
)

REPLACEMENTS = [
    (re.compile(r"set\(data\.keys\)"), "set(data.keys() if callable(data.keys) else data.keys)"),
    (re.compile(r"for key in data\.keys:"), "for key in (data.keys() if callable(data.keys) else data.keys):"),
    (re.compile(r"for k in data\.keys:"), "for k in (data.keys() if callable(data.keys) else data.keys):"),
    (re.compile(r"extract_matching_key\(data\.keys,"), "extract_matching_key(data.keys() if callable(data.keys) else data.keys,"),
]


def patch_file(path: pathlib.Path) -> bool:
    text = path.read_text(encoding="utf-8")
    original = text
    for pattern, repl in REPLACEMENTS:
        text = pattern.sub(repl, text)
    if text != original:
        path.write_text(text, encoding="utf-8")
        return True
    return False


def main() -> int:
    if not ROOT.is_dir():
        print(f"[WARN] not found: {ROOT}")
        return 0
    count = 0
    for path in ROOT.rglob("*.py"):
        if patch_file(path):
            count += 1
            print(f"[INFO] patched: {path}")
    print(f"[INFO] PyG keys patch complete ({count} files)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
