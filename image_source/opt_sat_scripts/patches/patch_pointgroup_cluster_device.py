#!/usr/bin/env python3
"""Fix cluster index device mismatches in PointGroup3heads GPU inference."""
from __future__ import annotations

import pathlib
import sys

MARKER = "cluster.to(self.input.coords.device)"

REPLACEMENTS = (
    ("x.append(backbone_features[cluster])", "x.append(backbone_features[cluster.to(backbone_features.device)])"),
    ("coords.append(self.input.coords[cluster])", "coords.append(self.input.coords[cluster.to(self.input.coords.device)])"),
    ("pos.append(self.input.pos[cluster])", "pos.append(self.input.pos[cluster.to(self.input.pos.device)])"),
)


def main() -> int:
    path = pathlib.Path(
        sys.argv[1]
        if len(sys.argv) > 1
        else "/home/nibio/mutable-outside-world/torch_points3d/models/panoptic/PointGroup3heads.py"
    )
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print(f"[INFO] already patched: {path}")
        return 0
    changed = False
    for old, new in REPLACEMENTS:
        if old in text:
            text = text.replace(old, new)
            changed = True
    if not changed:
        print(f"[WARN] expected cluster index lines not found in {path}")
        return 0
    path.write_text(text, encoding="utf-8")
    print(f"[INFO] patched PointGroup cluster device indexing: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())