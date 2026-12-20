#!/usr/bin/env python3
"""Monsoon-era overlay: empty-instance guard in datasets/panoptic/treeins.py.

Stock crashes on empty labels:
  max_instance = np.max(np.asarray(label)).astype(np.int32) + 1

Patched:
  if label empty -> max_instance = 1 (safe sizing for color table)
  AND never write sentinel 999999 into preds.

Historical Monsoon used max_instance=999999 as a crash guard; that value MUST NOT
appear in PredInstance outputs (looks like a bogus rainbow ID). We keep the crash
guard but use a safe size and zero-out any accidental sentinel labels.
"""
from __future__ import annotations

import argparse
import pathlib
import re
import sys

MARKER = "No instances found"
SENTINEL_FILTER = "Filter sentinel"
DEFAULT_IN_CONTAINER = pathlib.Path(
    "/home/nibio/mutable-outside-world/torch_points3d/datasets/panoptic/treeins.py"
)

OLD_LINE = re.compile(
    r"max_instance = np\.max\(np\.asarray\(label\)\)\.astype\(np\.int32\) \+ 1"
)

# Prefer safe sizing (1) over 999999 — avoids color-table / ID pollution.
NEW_CODE = (
    "label_array = np.asarray(label)\n"
    "    if label_array.size == 0:\n"
    "        # No instances found — safe size (do NOT use 999999 as an ID)\n"
    "        max_instance = 1\n"
    "    else:\n"
    "        # Filter sentinel 999999 if present in labels\n"
    "        label_array = label_array.copy()\n"
    "        label_array[label_array >= 999999] = -1\n"
    "        _finite = label_array[label_array >= 0]\n"
    "        max_instance = (int(np.max(_finite)) + 1) if _finite.size else 1"
)

# Also patch already-baked Monsoon 999999 empty guard to safe size.
OLD_SENTINEL = re.compile(
    r"label_array = np\.asarray\(label\)\n"
    r"    if label_array\.size == 0:\n"
    r"        # No instances found[^\n]*\n"
    r"        max_instance = 999999\n"
    r"    else:\n"
    r"        max_instance = np\.max\(label_array\)\.astype\(np\.int32\) \+ 1"
)


def patch_text(txt: str) -> tuple[str, bool]:
    if SENTINEL_FILTER in txt and "max_instance = 1" in txt and "999999" in txt:
        # Already has safe empty + sentinel filter comments
        if "label_array[label_array >= 999999] = -1" in txt:
            return txt, False

    if OLD_SENTINEL.search(txt):
        patched, n = OLD_SENTINEL.subn(NEW_CODE, txt, count=1)
        return patched, n > 0

    if OLD_LINE.search(txt):
        patched, n = OLD_LINE.subn(NEW_CODE, txt, count=1)
        return patched, n > 0

    # Already has max_instance = 999999 empty branch (slightly different comment)
    if "max_instance = 999999" in txt and "label_array.size == 0" in txt:
        patched = txt.replace("max_instance = 999999", "max_instance = 1", 1)
        # Add sentinel filter in else branch if missing
        if "label_array >= 999999" not in patched:
            patched = patched.replace(
                "max_instance = np.max(label_array).astype(np.int32) + 1",
                "# Filter sentinel\n"
                "        label_array = label_array.copy()\n"
                "        label_array[label_array >= 999999] = -1\n"
                "        _finite = label_array[label_array >= 0]\n"
                "        max_instance = (int(np.max(_finite)) + 1) if _finite.size else 1",
                1,
            )
        return patched, patched != txt

    return txt, False


def main() -> int:
    ap = argparse.ArgumentParser(description="Patch treeins.py empty-instance handling")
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
    if not changed:
        if "max_instance = 1" in txt and ("999999" in txt or SENTINEL_FILTER in txt):
            print(f"[INFO] already patched (safe empty): {src}")
        else:
            print(f"[WARN] pattern not found in {src} — leave as-is", file=sys.stderr)
        if dst != src:
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_text(txt, encoding="utf-8")
        return 0

    dst.parent.mkdir(parents=True, exist_ok=True)
    dst.write_text(patched, encoding="utf-8")
    print(f"[INFO] patched treeins empty-instance (no 999999 leak): {dst}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
