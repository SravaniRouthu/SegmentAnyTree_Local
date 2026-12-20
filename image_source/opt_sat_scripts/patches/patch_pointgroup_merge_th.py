#!/usr/bin/env python3
"""Default missing block_merge_th for Hydra/OmegaConf strict access."""
from __future__ import annotations

import pathlib
import sys

MARKER = 'getattr(self.opt, "block_merge_th"'

OLD = """    def get_opt_mergeTh(self):
        \"\"\"returns configuration\"\"\"
        if self.opt.block_merge_th:
            return self.opt.block_merge_th
        else:
            return 0.01"""

NEW = """    def get_opt_mergeTh(self):
        \"\"\"returns configuration\"\"\"
        block_merge_th = getattr(self.opt, "block_merge_th", None)
        if block_merge_th:
            return block_merge_th
        return 0.01"""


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
    if OLD not in text:
        print(f"[WARN] get_opt_mergeTh block not found in {path}")
        return 0
    path.write_text(text.replace(OLD, NEW), encoding="utf-8")
    print(f"[INFO] patched get_opt_mergeTh default: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())