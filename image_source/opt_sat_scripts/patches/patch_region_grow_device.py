#!/usr/bin/env python3
"""Fix region_grow index device for GPU inference (cu128 + cu124 venv TPK copies)."""
from __future__ import annotations

import os
import pathlib
import sys

OLD = "ind = torch.arange(0, pos.shape[0])"
NEW = "ind = torch.arange(0, pos.shape[0], device=pos.device)"

DEFAULT_PATHS = (
    "/usr/local/lib/python3.10/dist-packages/torch_points_kernels/cluster.py",
    "/opt/sat/venvs/cu124/lib/python3.10/site-packages/torch_points_kernels/cluster.py",
)


def patch_one(path: pathlib.Path) -> bool:
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return False
    text = path.read_text(encoding="utf-8")
    if NEW in text:
        print(f"[INFO] already patched: {path}")
        return True
    if OLD not in text:
        print(f"[WARN] arange line not found in {path}")
        return False
    path.write_text(text.replace(OLD, NEW), encoding="utf-8")
    print(f"[INFO] patched region_grow device: {path}")
    return True


def all_targets(argv: list[str]) -> list[pathlib.Path]:
    if len(argv) > 1:
        return [pathlib.Path(p) for p in argv[1:]]
    cu124 = os.environ.get("SAT_CU124_VENV", "/opt/sat/venvs/cu124")
    paths = list(DEFAULT_PATHS)
    extra = f"{cu124}/lib/python3.10/site-packages/torch_points_kernels/cluster.py"
    if extra not in paths:
        paths.append(extra)
    return [pathlib.Path(p) for p in paths]


def main() -> int:
    patched = 0
    for path in all_targets(sys.argv):
        if patch_one(path):
            patched += 1
    return 0 if patched else 0


if __name__ == "__main__":
    raise SystemExit(main())
