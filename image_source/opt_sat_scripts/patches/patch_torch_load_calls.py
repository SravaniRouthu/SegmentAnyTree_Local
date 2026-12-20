#!/usr/bin/env python3
"""Add weights_only=False to torch.load calls missing it in torch_points3d."""
from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(
    sys.argv[1] if len(sys.argv) > 1 else "/home/nibio/mutable-outside-world/torch_points3d"
)

PATTERN = re.compile(
    r"torch\.load\(([^)]*)\)",
    re.DOTALL,
)


def patch_call(match: re.Match[str]) -> str:
    args = match.group(1)
    if "weights_only" in args:
        return match.group(0)
    args = args.rstrip()
    if args:
        return f"torch.load({args}, weights_only=False)"
    return "torch.load(weights_only=False)"


def patch_file(path: pathlib.Path) -> bool:
    text = path.read_text(encoding="utf-8")
    new_text = PATTERN.sub(patch_call, text)
    if new_text != text:
        path.write_text(new_text, encoding="utf-8")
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
            print(f"[INFO] patched torch.load calls: {path}")
    print(f"[INFO] torch.load patch complete ({count} files)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
