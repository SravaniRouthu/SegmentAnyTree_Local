#!/usr/bin/env python3
"""Tune joblib workers in pipeline_utm2local_parallel.py via SAT_UTM_N_JOBS."""
from __future__ import annotations

import pathlib
import sys

APP = "/home/nibio/mutable-outside-world"
PATH = pathlib.Path(APP) / "nibio_inference" / "pipeline_utm2local_parallel.py"

OLD = "    Parallel(n_jobs=4)("
NEW = """    _njobs = int(os.environ.get("SAT_UTM_N_JOBS", os.environ.get("OMP_NUM_THREADS", "8")))
    print(f"[SAT_UTM_N_JOBS] Parallel workers: {_njobs}")
    Parallel(n_jobs=_njobs)("""

MARKER = "SAT_UTM_N_JOBS"


def main() -> int:
    path = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else PATH
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print(f"[INFO] already patched: {path}")
        return 0
    if OLD not in text:
        print(f"[WARN] Parallel(n_jobs=4) not found in {path}")
        return 0
    path.write_text(text.replace(OLD, NEW), encoding="utf-8")
    print(f"[INFO] patched UTM n_jobs: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
