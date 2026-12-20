#!/usr/bin/env bash
# Monsoon-style single-file wrapper (overlay-bind over process_single_file.sh).
# Succeeds when output LAZ/PLY appears; treats exit 139 (segfault) as soft.
set -eo pipefail

WORK_DIR="${SAT_APP_ROOT:-/home/nibio/mutable-outside-world}"
INPUT_FILE="$1"
OUTPUT_DIR="$2"
TEMP_DIR="$3"

BASENAME="$(basename "$INPUT_FILE" .laz)"
TEMP_INPUT="${TEMP_DIR%/}/input_${BASENAME}"
TEMP_OUTPUT="${TEMP_DIR%/}/output_${BASENAME}"

mkdir -p "$TEMP_INPUT" "$TEMP_OUTPUT" "${OUTPUT_DIR%/}/final_results"
cp "$INPUT_FILE" "$TEMP_INPUT/"

export PYTHONPATH="${WORK_DIR}:${PYTHONPATH:-}"

cd "$WORK_DIR"
EXIT_CODE=0
bash run_inference.sh "$TEMP_INPUT" "$TEMP_OUTPUT" false 2>&1 || EXIT_CODE=$?

if [ "$EXIT_CODE" -eq 139 ]; then
  echo "NOTE: Segfault after processing (common) — checking for outputs..."
fi

# Prefer final_results layout
if [ -d "$TEMP_OUTPUT/final_results" ] && [ "$(ls -A "$TEMP_OUTPUT/final_results" 2>/dev/null || true)" ]; then
  mkdir -p "${OUTPUT_DIR%/}/final_results"
  cp -f "$TEMP_OUTPUT/final_results"/* "${OUTPUT_DIR%/}/final_results/" 2>/dev/null || \
    cp -f "$TEMP_OUTPUT/final_results"/* "$OUTPUT_DIR/" 2>/dev/null || true
  # Also copy to OUTPUT_DIR root for older Monsoon expectations
  cp -f "$TEMP_OUTPUT/final_results"/* "$OUTPUT_DIR/" 2>/dev/null || true
  echo "SUCCESS: $BASENAME (from final_results)"
  exit 0
fi

if ls "$TEMP_OUTPUT"/*.laz "$TEMP_OUTPUT"/*.ply >/dev/null 2>&1; then
  cp -f "$TEMP_OUTPUT"/*.laz "$OUTPUT_DIR/" 2>/dev/null || true
  cp -f "$TEMP_OUTPUT"/*.ply "$OUTPUT_DIR/" 2>/dev/null || true
  echo "SUCCESS: $BASENAME (from temp root)"
  exit 0
fi

echo "NO_OUTPUT: $BASENAME"
exit 2
