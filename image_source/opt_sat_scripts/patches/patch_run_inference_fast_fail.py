#!/usr/bin/env python3
"""Add SAT_FAST_FAIL skips to run_inference.sh (UTM + cache when reusing data)."""
from __future__ import annotations

import pathlib
import sys

APP = "/home/nibio/mutable-outside-world"
PATH = pathlib.Path(APP) / "run_inference.sh"

UTM_OLD = '''# UTM normalization 
python3 "$SCRIPT_DIR/nibio_inference/pipeline_utm2local_parallel.py" -i "$DEST_DIR/input_data" -o "$DEST_DIR/utm2local"
'''

UTM_NEW = '''# UTM normalization
if [ "${SAT_FAST_FAIL:-0}" = "1" ] && [ -d "$DEST_DIR/utm2local" ] && [ "$(find "$DEST_DIR/utm2local" -type f 2>/dev/null | head -1)" ]; then
    echo "[SAT_FAST_FAIL] Reusing existing utm2local; skipping pipeline_utm2local_parallel.py"
else
    python3 "$SCRIPT_DIR/nibio_inference/pipeline_utm2local_parallel.py" -i "$DEST_DIR/input_data" -o "$DEST_DIR/utm2local"
fi
'''

CACHE_OLD = '''# clear cache
python3 "$SCRIPT_DIR/nibio_inference/clear_cache.py" --eval_yaml "$DEST_DIR/eval.yaml"
'''

CACHE_NEW = '''# clear cache
if [ "${SAT_FAST_FAIL:-0}" = "1" ]; then
    echo "[SAT_FAST_FAIL] Skipping clear_cache.py"
else
    python3 "$SCRIPT_DIR/nibio_inference/clear_cache.py" --eval_yaml "$DEST_DIR/eval.yaml"
fi
'''

CLEAN_OLD = '''# Clear the output directory if requested
if [ "$CLEAN_OUTPUT_DIR" = "true" ]; then
    rm -rf "$DEST_DIR"/*
fi'''

CLEAN_NEW = '''# Clear the output directory if requested
if [ "$CLEAN_OUTPUT_DIR" = "true" ]; then
    if [ "${SAT_FAST_FAIL:-0}" = "1" ] && [ -d "$DEST_DIR/utm2local" ] && [ "$(find "$DEST_DIR/utm2local" -type f 2>/dev/null | head -1)" ]; then
        echo "[SAT_FAST_FAIL] Preserving utm2local; cleaning other output files only"
        find "$DEST_DIR" -mindepth 1 -maxdepth 1 ! -name utm2local -exec rm -rf {} +
    else
        rm -rf "$DEST_DIR"/*
    fi
fi'''

MARKER = "SAT_FAST_FAIL"


def main() -> int:
    path = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 else PATH
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    if MARKER in text and "Preserving utm2local" in text:
        print(f"[INFO] already patched: {path}")
        return 0
    changed = False
    if UTM_OLD in text:
        text = text.replace(UTM_OLD, UTM_NEW)
        changed = True
    if CACHE_OLD in text:
        text = text.replace(CACHE_OLD, CACHE_NEW)
        changed = True
    if CLEAN_OLD in text and "Preserving utm2local" not in text:
        text = text.replace(CLEAN_OLD, CLEAN_NEW)
        changed = True
    if not changed:
        print(f"[WARN] expected blocks not found in {path}")
        return 0
    path.write_text(text, encoding="utf-8")
    print(f"[INFO] patched SAT_FAST_FAIL hooks: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
