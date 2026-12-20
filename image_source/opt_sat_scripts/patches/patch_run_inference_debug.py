#!/usr/bin/env python3
"""Add SAT_DEBUG_BATCHES Hydra override to run_inference.sh eval step."""
from __future__ import annotations

import pathlib
import sys

MARKER = "SAT_DEBUG_BATCHES"

EVAL_OLD = 'python3 eval.py --config-path="$DEST_DIR" --config-name=eval'
EVAL_NEW = '''EVAL_OVERRIDES=""
if [ -n "${SAT_DEBUG_BATCHES:-}" ]; then
    echo "[SAT_DEBUG_BATCHES] Limiting eval to ${SAT_DEBUG_BATCHES} batch(es) (debugging.profiling=true)"
    EVAL_OVERRIDES="debugging.profiling=true ++debugging.num_batches=${SAT_DEBUG_BATCHES}"
fi
python3 eval.py --config-path="$DEST_DIR" --config-name=eval $EVAL_OVERRIDES'''


def main() -> int:
    path = pathlib.Path(
        sys.argv[1] if len(sys.argv) > 1 else "/home/nibio/mutable-outside-world/run_inference.sh"
    )
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print(f"[INFO] already patched: {path}")
        return 0
    if EVAL_OLD not in text:
        print(f"[WARN] expected eval.py line not found in {path}")
        return 0
    path.write_text(text.replace(EVAL_OLD, EVAL_NEW), encoding="utf-8")
    print(f"[INFO] patched SAT_DEBUG_BATCHES hooks: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
