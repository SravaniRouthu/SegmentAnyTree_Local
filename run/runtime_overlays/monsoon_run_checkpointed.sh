#!/usr/bin/env bash
# Monsoon-style checkpointed batch runner (overlay-bind over run_checkpointed.sh).
# CHECKPOINT_DIR: arg4, or SAT_CHECKPOINT_DIR, or /scratch/rs3234/checkpoints (legacy).
set -eo pipefail

INPUT_DIR="$1"
OUTPUT_DIR="$2"
TEMP_DIR="$3"
CHECKPOINT_DIR="${4:-${SAT_CHECKPOINT_DIR:-/scratch/rs3234/checkpoints}}"
SKIP_LOG="$CHECKPOINT_DIR/skipped_files.log"
APP="${SAT_APP_ROOT:-/home/nibio/mutable-outside-world}"
PROCESS_WRAPPER="${APP}/process_single_file.sh"

mkdir -p "$CHECKPOINT_DIR" "$OUTPUT_DIR" "${OUTPUT_DIR%/}/final_results"
touch "$SKIP_LOG"

TOTAL_FILES=$(ls -1 "$INPUT_DIR"/*.laz 2>/dev/null | wc -l)
PROCESSED=0
SUCCESS=0
SKIPPED=0

echo "=========================================="
echo "Processing $TOTAL_FILES LAZ files"
echo "Checkpoint dir: $CHECKPOINT_DIR"
echo "=========================================="

for laz in "$INPUT_DIR"/*.laz; do
  [ -e "$laz" ] || continue
  fname=$(basename "$laz")
  marker="$CHECKPOINT_DIR/${fname}.done"
  skip_marker="$CHECKPOINT_DIR/${fname}.skipped"

  if [ -f "$marker" ]; then
    echo "[ALREADY DONE]    $fname"
    ((SUCCESS++)) || true
    continue
  fi

  if [ -f "$skip_marker" ]; then
    echo "[ALREADY SKIPPED] $fname"
    ((SKIPPED++)) || true
    continue
  fi

  echo ""
  echo "===================================="
  echo "Processing: $fname  ($((PROCESSED + 1))/$TOTAL_FILES)"
  echo "===================================="

  EXIT_CODE=0
  OUTPUT=$(bash "$PROCESS_WRAPPER" "$laz" "$OUTPUT_DIR" "$TEMP_DIR" 2>&1) || EXIT_CODE=$?
  echo "$OUTPUT" | tail -30

  if echo "$OUTPUT" | grep -qE "zero-size array|no identity|ValueError.*maximum|NO_OUTPUT"; then
    EXIT_CODE=2
  fi

  if [ "$EXIT_CODE" -eq 0 ]; then
    touch "$marker"
    ((SUCCESS++)) || true
    echo "[DONE] $fname"
  elif [ "$EXIT_CODE" -eq 2 ]; then
    echo "[SKIPPED] $fname — no instances (normal for empty tiles)"
    echo "$(date '+%Y-%m-%d %H:%M:%S') | $fname | no instances" >> "$SKIP_LOG"
    touch "$skip_marker"
    ((SKIPPED++)) || true
  else
    echo "[SKIPPED] $fname — error exit=$EXIT_CODE (continuing)"
    echo "$(date '+%Y-%m-%d %H:%M:%S') | $fname | error exit=$EXIT_CODE" >> "$SKIP_LOG"
    touch "$skip_marker"
    ((SKIPPED++)) || true
  fi

  ((PROCESSED++)) || true
  rm -rf "$TEMP_DIR"/input_* "$TEMP_DIR"/output_* 2>/dev/null || true
done

echo ""
echo "=========================================="
echo "SUMMARY"
echo "Total:     $TOTAL_FILES"
echo "Success:   $SUCCESS"
echo "Skipped:   $SKIPPED"
echo "Skip log:  $SKIP_LOG"
echo "=========================================="
