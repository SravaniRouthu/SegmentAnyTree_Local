#!/usr/bin/env python3
"""Post-write safety: PredInstance=0 wherever PredSemantic != tree on final LAZ."""
from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

try:
    import laspy
    import numpy as np
except ImportError:
    print("[ERROR] need laspy + numpy", file=sys.stderr)
    raise SystemExit(3)


def scrub_one(path: Path, *, tree_sem: int, sentinel: int, dry_run: bool) -> dict:
    las = laspy.read(str(path))
    names = set(las.point_format.dimension_names)
    if "PredInstance" not in names or "PredSemantic" not in names:
        return {"path": str(path), "error": "missing dims", "changed": False}

    sem = np.asarray(las.PredSemantic)
    inst = np.asarray(las.PredInstance).astype(np.int64, copy=True)
    before = int(((sem != tree_sem) & (inst > 0)).sum())
    before_sent = int((inst >= sentinel).sum())
    inst[sem != tree_sem] = 0
    inst[inst >= sentinel] = 0
    inst[inst < 0] = 0
    after = int(((sem != tree_sem) & (inst > 0)).sum())
    changed = before > 0 or before_sent > 0
    if changed and not dry_run:
        las.PredInstance = inst.astype(las.PredInstance.dtype, copy=False)
        las.write(str(path), do_compress=str(path).lower().endswith(".laz"))
    return {
        "path": str(path),
        "before": before,
        "after": after,
        "sentinel_before": before_sent,
        "changed": changed,
    }


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("paths", nargs="+", type=Path)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--tree-sem", type=int, default=int(os.environ.get("SAT_TREE_SEMANTIC", "1")))
    ap.add_argument("--sentinel", type=int, default=int(os.environ.get("SAT_INSTANCE_SENTINEL", "999999")))
    args = ap.parse_args()
    files: list[Path] = []
    for p in args.paths:
        if p.is_dir():
            files.extend(sorted(p.rglob("*_out.laz")))
        elif p.is_file():
            files.append(p)
    if not files:
        print("[ERROR] no files", file=sys.stderr)
        return 2
    worst = 0
    for f in files:
        r = scrub_one(f, tree_sem=args.tree_sem, sentinel=args.sentinel, dry_run=args.dry_run)
        if "error" in r:
            print(f"[FAIL] {r}")
            worst = 1
            continue
        tag = "DRY" if args.dry_run else ("FIXED" if r["changed"] else "CLEAN")
        print(f"[{tag}] {Path(r['path']).name}: pollution {r['before']}->{r['after']}")
        if r["after"] > 0:
            worst = 1
    return worst


if __name__ == "__main__":
    raise SystemExit(main())
