#!/usr/bin/env bash
# Clear SAT checkpoint markers so failed/skipped .laz files are retried.
set -euo pipefail

CKPT="${1:-${SAT_CHECKPOINT_DIR:-${INPUT_DIR:-/input}/checkpoints}}"

if [ ! -d "$CKPT" ]; then
    echo "[WARN] Checkpoint dir does not exist: $CKPT" >&2
    mkdir -p "$CKPT"
fi

_n=0
for _pat in *.done *.skipped skipped_files.log; do
    for _f in "$CKPT"/$_pat; do
        [ -e "$_f" ] || continue
        rm -f "$_f"
        _n=$((_n + 1))
    done
done

echo "[INFO] Cleared checkpoint markers in $CKPT (${_n} file(s) removed)"
