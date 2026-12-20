#!/usr/bin/env python3
"""Redirect dataset dataroot to writable paths for CyVerse UID 1000."""
from __future__ import annotations

import pathlib
import sys

MARKER = "SAT_EVAL_DATAROOT"
OLD = """    def __init__(self, dataset_opt):
        self.dataset_opt = dataset_opt

        # Default dataset path
        dataset_name = dataset_opt.get("dataset_name", None)"""
NEW = """    def __init__(self, dataset_opt):
        self.dataset_opt = dataset_opt

        # SAT: writable dataroot for CyVerse UID 1000 (read-only app tree)
        _sat_dataroot = os.environ.get("SAT_EVAL_DATAROOT")
        if _sat_dataroot:
            dataset_opt.dataroot = _sat_dataroot
        elif str(getattr(dataset_opt, "dataroot", "")).startswith("/home/nibio/mutable-outside-world"):
            _writable = os.path.join(
                os.environ.get("SAT_WRITABLE_ROOT", "/tmp/sat_writable"),
                "eval_dataroot",
            )
            os.makedirs(_writable, exist_ok=True)
            dataset_opt.dataroot = _writable

        # Default dataset path
        dataset_name = dataset_opt.get("dataset_name", None)"""


def main() -> int:
    path = pathlib.Path(
        sys.argv[1]
        if len(sys.argv) > 1
        else "/home/nibio/mutable-outside-world/torch_points3d/datasets/base_dataset.py"
    )
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print(f"[INFO] already patched: {path}")
        return 0
    if OLD not in text:
        print(f"[WARN] BaseDataset.__init__ block not found in {path}")
        return 0
    path.write_text(text.replace(OLD, NEW), encoding="utf-8")
    print(f"[INFO] patched writable dataroot redirect: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
