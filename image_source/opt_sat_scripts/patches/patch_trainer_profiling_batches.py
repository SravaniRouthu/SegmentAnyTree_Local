#!/usr/bin/env python3
"""Fix Trainer profiling early-exit to count dataloader batches, not voting_runs index."""
from __future__ import annotations

import pathlib
import sys

MARKER = "_sat_batch_idx"

LOOP_OLD = """            for i in range(voting_runs):
                with Ctq(loader) as tq_loader:
                    for data in tq_loader:"""

LOOP_NEW = """            for i in range(voting_runs):
                with Ctq(loader) as tq_loader:
                    _sat_batch_idx = 0
                    for data in tq_loader:"""

PROF_OLD = """                        if self.profiling:
                            if i > self.num_batches:
                                return 0"""

PROF_NEW = """                        if self.profiling:
                            _sat_batch_idx += 1
                            if _sat_batch_idx >= self.num_batches:
                                return 0"""


def main() -> int:
    path = pathlib.Path(
        sys.argv[1]
        if len(sys.argv) > 1
        else "/home/nibio/mutable-outside-world/torch_points3d/trainer.py"
    )
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print(f"[INFO] already patched: {path}")
        return 0
    changed = False
    if LOOP_OLD in text:
        text = text.replace(LOOP_OLD, LOOP_NEW)
        changed = True
    if PROF_OLD in text:
        text = text.replace(PROF_OLD, PROF_NEW)
        changed = True
    if not changed:
        print(f"[WARN] expected profiling blocks not found in {path}")
        return 0
    path.write_text(text, encoding="utf-8")
    print(f"[INFO] patched Trainer profiling batch limit: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())