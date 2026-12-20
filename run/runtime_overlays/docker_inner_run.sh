#!/usr/bin/env bash
# Inside Docker: apply overlays (incl. ground-zero), DIST_TH=0, run SAT, scrub LAZ.
set -euo pipefail

OVERLAYS="${SAT_OVERLAY_DIR:-/sat_overlays}"
INPUT_DIR="${1:-/input}"
OUTPUT_DIR="${2:-/output}"
TEMP_DIR="${3:-/tmp/sat_temp}"

export WANDB_MODE="${WANDB_MODE:-disabled}"
export WANDB_SILENT="${WANDB_SILENT:-true}"
export OMP_NUM_THREADS="${OMP_NUM_THREADS:-1}"
export SAT_INSTANCE_DIST_TH="${SAT_INSTANCE_DIST_TH:-0}"
export MALLOC_ARENA_MAX="${MALLOC_ARENA_MAX:-2}"
export SAT_TREE_SEMANTIC="${SAT_TREE_SEMANTIC:-1}"

echo "[SAT-RECOVERY] overlays=$OVERLAYS"
echo "[SAT-RECOVERY] SAT_INSTANCE_DIST_TH=${SAT_INSTANCE_DIST_TH} OMP_NUM_THREADS=${OMP_NUM_THREADS}"

if [ -f /opt/sat/scripts/sat_select_stack.sh ]; then
  # shellcheck source=/dev/null
  source /opt/sat/scripts/sat_select_stack.sh || true
fi

APPLY=""
if [ -f "$OVERLAYS/apply_runtime_overlays.sh" ]; then
  APPLY="$OVERLAYS/apply_runtime_overlays.sh"
elif [ -f "$OVERLAYS/apply_all.sh" ]; then
  APPLY="$OVERLAYS/apply_all.sh"
fi

if [ -n "$APPLY" ]; then
  export SAT_OVERLAY_DIR="$OVERLAYS"
  sed 's/\r$//' "$APPLY" > /tmp/apply_runtime_overlays.sh
  bash /tmp/apply_runtime_overlays.sh --inplace || {
    echo "[ERROR] overlay apply failed — aborting (ground filter required)" >&2
    exit 1
  }
else
  echo "[ERROR] apply_runtime_overlays.sh missing under $OVERLAYS" >&2
  exit 1
fi

mkdir -p "$TEMP_DIR" "$OUTPUT_DIR"

run_sat() {
  if [ -x /opt/sat/scripts/sat_run_checkpointed.sh ]; then
    echo "[SAT-RECOVERY] using /opt/sat/scripts/sat_run_checkpointed.sh"
    bash /opt/sat/scripts/sat_run_checkpointed.sh "$INPUT_DIR" "$OUTPUT_DIR" "$TEMP_DIR"
    return $?
  fi
  if [ -x /entrypoint_universal.sh ]; then
    echo "[SAT-RECOVERY] using /entrypoint_universal.sh"
    /entrypoint_universal.sh "$INPUT_DIR" "$OUTPUT_DIR"
    return $?
  fi
  if [ -x /entrypoint.sh ]; then
    echo "[SAT-RECOVERY] using /entrypoint.sh"
    /entrypoint.sh "$INPUT_DIR" "$OUTPUT_DIR"
    return $?
  fi
  echo "[ERROR] No SAT entrypoint found in image" >&2
  return 1
}

set +e
run_sat
RC=$?
set -e

# Belt-and-suspenders: scrub any delivered LAZ so ground never keeps tree IDs
if [ -f "$OVERLAYS/scrub_laz_zero_ground.py" ]; then
  echo "[SAT-RECOVERY] post-write ground scrub on $OUTPUT_DIR"
  python3 "$OVERLAYS/scrub_laz_zero_ground.py" "$OUTPUT_DIR" || true
fi

exit "$RC"
