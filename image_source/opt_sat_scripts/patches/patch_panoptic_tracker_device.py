#!/usr/bin/env python3
"""Fix originids/cluster device mismatches in panoptic tracker GPU inference."""
from __future__ import annotations

import pathlib
import sys

MARKER = "originids[cluster.to(originids.device)]"

OLD = "originids[cluster]"
NEW = "originids[cluster.to(originids.device)]"


def main() -> int:
    path = pathlib.Path(
        sys.argv[1]
        if len(sys.argv) > 1
        else "/home/nibio/mutable-outside-world/torch_points3d/metrics/panoptic_tracker_pointgroup_treeins.py"
    )
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print(f"[INFO] already patched: {path}")
        return 0
    count = text.count(OLD)
    if count == 0:
        print(f"[WARN] pattern not found in {path}")
        return 0
    text = text.replace(OLD, NEW)
    path.write_text(text, encoding="utf-8")
    print(f"[INFO] patched tracker device indexing ({count} sites): {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
