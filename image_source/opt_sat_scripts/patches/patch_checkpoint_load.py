#!/usr/bin/env python3
"""Patch checkpoint loader for PyTorch 2.6+ weights_only default."""
from __future__ import annotations

import pathlib
import sys

OLD = 'objects = torch.load(checkpoint_file, map_location="cpu")'
NEW = 'objects = torch.load(checkpoint_file, map_location="cpu", weights_only=False)'


def main() -> int:
    path = pathlib.Path(
        sys.argv[1]
        if len(sys.argv) > 1
        else "/home/nibio/mutable-outside-world/torch_points3d/metrics/model_checkpoint.py"
    )
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    if NEW in text:
        print(f"[INFO] already patched: {path}")
        return 0
    if OLD not in text:
        print(f"[WARN] torch.load line not found in {path}")
        return 0
    path.write_text(text.replace(OLD, NEW), encoding="utf-8")
    print(f"[INFO] patched checkpoint torch.load: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
