#!/usr/bin/env python3
"""Monsoon-era overlay: safe uint16 casting in nibio_inference/pandas_to_las.py.

Never modifies the Singularity/Docker image permanently — write to an overlay
path, or patch a writable copy in-container at runtime.

Pattern (stock):
  las_file[column] = df[column].astype(standard_columns_with_data_types[column])

Patched:
  fillna(0) + clip(0, 65535).round() before astype when dtype is uint16.
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

MARKER = "Safe uint16 casting"
DEFAULT_IN_CONTAINER = pathlib.Path(
    "/home/nibio/mutable-outside-world/nibio_inference/pandas_to_las.py"
)

OLD_PATTERN = re.compile(
    r"(\s+)las_file\[column\] = df\[column\]\.astype\(standard_columns_with_data_types\[column\]\)"
)


def make_replacement(indent: str) -> str:
    return (
        f"{indent}# {MARKER} (SAT recovery / Monsoon overlay)\n"
        f"{indent}target_dtype = standard_columns_with_data_types[column]\n"
        f"{indent}col_data = df[column]\n"
        f"\n"
        f"{indent}if target_dtype == 'uint16':\n"
        f"{indent}    col_data = col_data.fillna(0)\n"
        f"{indent}    col_data = col_data.clip(0, 65535).round()\n"
        f"\n"
        f"{indent}las_file[column] = col_data.astype(target_dtype)"
    )


def patch_text(txt: str) -> tuple[str, bool]:
    if MARKER in txt:
        return txt, False

    def _repl(match: re.Match[str]) -> str:
        return make_replacement(match.group(1))

    patched, n = OLD_PATTERN.subn(_repl, txt, count=1)
    return patched, n > 0


def main() -> int:
    ap = argparse.ArgumentParser(description="Patch pandas_to_las.py uint16 casting")
    ap.add_argument(
        "src",
        nargs="?",
        default=str(DEFAULT_IN_CONTAINER),
        help="Source file (default: in-container path)",
    )
    ap.add_argument(
        "-o",
        "--output",
        default="",
        help="Destination (default: overwrite src)",
    )
    args = ap.parse_args()

    src = pathlib.Path(args.src)
    dst = pathlib.Path(args.output) if args.output else src
    if not src.is_file():
        print(f"[ERROR] missing: {src}", file=sys.stderr)
        return 1

    txt = src.read_text(encoding="utf-8")
    patched, changed = patch_text(txt)
    if MARKER in txt and not changed:
        print(f"[INFO] already patched: {src}")
        if dst != src:
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_text(txt, encoding="utf-8")
        return 0
    if not changed:
        print(f"[WARN] pattern not found in {src} — leave as-is", file=sys.stderr)
        if dst != src:
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_text(txt, encoding="utf-8")
        return 0

    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(patched, encoding="utf-8")
    print(f"[INFO] patched pandas_to_las uint16: {dst}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
