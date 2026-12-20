#!/usr/bin/env bash
# Run run_checkpointed.sh with CHECKPOINT_DIR — rewrites legacy /scratch paths at runtime
# when the app tree is read-only (CyVerse UID 1000).
set -uo pipefail

APP="${SAT_APP_ROOT:-/home/nibio/mutable-outside-world}"
RC="${APP}/run_checkpointed.sh"
CORE_RUNNER="/opt/sat/scripts/sat_run_checkpointed_core.sh"

if [ ! -f "$RC" ] && [ ! -f "$CORE_RUNNER" ]; then
    echo "[ERROR] Missing $RC" >&2
    exit 1
fi

INPUT_DIR="${1:-/input}"
OUTPUT_DIR="${2:-/output}"
TEMP_DIR="${3:-/tmp/sat_temp}"
CHECKPOINT_DIR="${4:-${SAT_CHECKPOINT_DIR:-${1%/}/checkpoints}}"
export CHECKPOINT_DIR SAT_CHECKPOINT_DIR="$CHECKPOINT_DIR"
COMPAT="/opt/sat/scripts/patches/sat_runtime_compat.py"
if [ -f "$COMPAT" ]; then
    export PYTHONSTARTUP="$COMPAT"
fi
export PYTHONPATH="/opt/sat/scripts/patches:${APP}:${PYTHONPATH:-}"
mkdir -p "$CHECKPOINT_DIR" "${OUTPUT_DIR%/}/final_results"
touch "$CHECKPOINT_DIR/skipped_files.log" 2>/dev/null || true

if compgen -G "$CHECKPOINT_DIR"/*.skipped > /dev/null 2>&1; then
    _skip_n=$(find "$CHECKPOINT_DIR" -maxdepth 1 -name '*.skipped' 2>/dev/null | wc -l | tr -d '[:space:]')
    echo "[INFO] Clearing ${_skip_n:-0} .skipped marker(s) in $CHECKPOINT_DIR (retry failed files)"
    rm -f "$CHECKPOINT_DIR"/*.skipped 2>/dev/null || true
fi

PRUNE="/opt/sat/scripts/sat_backend_layout.sh"
if [ -f "$PRUNE" ]; then
    # shellcheck source=/dev/null
    source "$PRUNE"
    sat_prune_stale_done_markers "$OUTPUT_DIR" "$CHECKPOINT_DIR"
fi

if [ "${SAT_FORCE_RERUN:-0}" = "1" ]; then
    echo "[INFO] SAT_FORCE_RERUN=1 — clearing .done markers in $CHECKPOINT_DIR"
    rm -f "$CHECKPOINT_DIR"/*.done 2>/dev/null || true
fi

if [ -f "$CORE_RUNNER" ]; then
    echo "[INFO] Checkpoint runner: $CORE_RUNNER"
    exec bash "$CORE_RUNNER" "$INPUT_DIR" "$OUTPUT_DIR" "$TEMP_DIR" "$CHECKPOINT_DIR"
fi

LEGACY="/scratch/rs3234/checkpoints"
if grep -qF "$LEGACY" "$RC" 2>/dev/null; then
    echo "[INFO] Rewriting legacy checkpoint path -> $CHECKPOINT_DIR"
    CKPT_ESC="${CHECKPOINT_DIR//\\/\\\\}"
    CKPT_ESC="${CKPT_ESC//|/\\|}"
    CKPT_ESC="${CKPT_ESC//&/\\&}"
    sed -e "s|${LEGACY}|${CKPT_ESC}|g" \
        -e "s|^[[:space:]]*export[[:space:]]\\+CHECKPOINT_DIR=.*|export CHECKPOINT_DIR=\"${CKPT_ESC}\"|" \
        -e "s|^[[:space:]]*CHECKPOINT_DIR=.*|CHECKPOINT_DIR=\"${CKPT_ESC}\"|" \
        "$RC" | bash -s -- "$INPUT_DIR" "$OUTPUT_DIR" "$TEMP_DIR" "$CHECKPOINT_DIR"
    exit $?
fi

exec bash "$RC" "$INPUT_DIR" "$OUTPUT_DIR" "$TEMP_DIR" "$CHECKPOINT_DIR"