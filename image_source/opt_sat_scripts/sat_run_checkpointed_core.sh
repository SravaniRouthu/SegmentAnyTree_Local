#!/usr/bin/env bash
# Checkpointed LAZ batch runner with correct output delivery and completion checks.
set -eo pipefail

INPUT_DIR="$1"
OUTPUT_DIR="$2"
TEMP_DIR="$3"
CHECKPOINT_DIR="${4:-${SAT_CHECKPOINT_DIR:-${1%/}/checkpoints}}"
SKIP_LOG="$CHECKPOINT_DIR/skipped_files.log"
PROCESS_WRAPPER="${SAT_PROCESS_SINGLE:-/opt/sat/scripts/sat_process_single_file.sh}"
LEGACY_PROCESS="${SAT_APP_ROOT:-/home/nibio/mutable-outside-world}/process_single_file.sh"

DELIVER_HELPER="/opt/sat/scripts/sat_output_deliver.sh"
if [ -f "$DELIVER_HELPER" ]; then
    # shellcheck source=/dev/null
    source "$DELIVER_HELPER"
fi

mkdir -p "$CHECKPOINT_DIR" "${OUTPUT_DIR%/}/final_results"
touch "$SKIP_LOG"

TOTAL_FILES=$(ls -1 "$INPUT_DIR"/*.laz 2>/dev/null | wc -l)
PROCESSED=0
SKIPPED=0
SUCCESS=0

echo "=========================================="
echo "Processing $TOTAL_FILES LAZ files"
echo "=========================================="

for laz in "$INPUT_DIR"/*.laz; do
    fname=$(basename "$laz")
    stem="${fname%.laz}"
    marker="$CHECKPOINT_DIR/$fname.done"
    skip_marker="$CHECKPOINT_DIR/$fname.skipped"

    if [ -f "$marker" ]; then
        if sat_output_is_delivered "$OUTPUT_DIR" "$stem"; then
            echo "[ALREADY DONE] $fname"
            ((SUCCESS++)) || true
            continue
        fi
        echo "[INFO] Stale .done for $fname — output missing, re-processing"
        rm -f "$marker"
    fi

    if [ -f "$skip_marker" ]; then
        echo "[ALREADY SKIPPED] $fname (marker: $skip_marker)"
        ((SKIPPED++)) || true
        continue
    fi

    echo ""
    echo "===================================="
    echo "Processing $fname ($((PROCESSED + 1))/$TOTAL_FILES)"
    echo "===================================="

    EXIT_CODE=0
    _runner="$PROCESS_WRAPPER"
    if [ ! -f "$_runner" ]; then
        _runner="$LEGACY_PROCESS"
    fi
    OUTPUT=$(bash "$_runner" "$laz" "$OUTPUT_DIR" "$TEMP_DIR" 2>&1) || EXIT_CODE=$?

    echo "$OUTPUT" | tail -20

    if echo "$OUTPUT" | grep -q "zero-size array\|no identity\|ValueError.*maximum"; then
        EXIT_CODE=2
    fi

    if [ $EXIT_CODE -eq 0 ]; then
        if ! sat_output_is_delivered "$OUTPUT_DIR" "$stem"; then
            sat_ensure_output_delivered "$OUTPUT_DIR" "$TEMP_DIR" "$stem" || true
        fi
        if sat_output_is_delivered "$OUTPUT_DIR" "$stem"; then
            touch "$marker"
            ((SUCCESS++)) || true
            echo "[COMPLETED] $fname -> $(sat_final_outlaz_path "$OUTPUT_DIR" "$stem")"
        else
            echo "[INCOMPLETE] $fname - missing $(sat_final_outlaz_path "$OUTPUT_DIR" "$stem")"
            echo "$(date '+%Y-%m-%d %H:%M:%S') - $fname - Missing final LAZ after processing" >> "$SKIP_LOG"
            touch "$skip_marker"
            ((SKIPPED++)) || true
        fi
    elif [ $EXIT_CODE -eq 2 ]; then
        echo "[SKIP] $fname - no instances detected (this is normal)"
        echo "$(date '+%Y-%m-%d %H:%M:%S') - $fname - No instances detected" >> "$SKIP_LOG"
        touch "$skip_marker"
        ((SKIPPED++)) || true
    else
        echo "[SKIP] $fname - processing error (continuing)"
        echo "$(date '+%Y-%m-%d %H:%M:%S') - $fname - Processing error (exit code: $EXIT_CODE)" >> "$SKIP_LOG"
        touch "$skip_marker"
        ((SKIPPED++)) || true
    fi

    ((PROCESSED++)) || true
    rm -rf "$TEMP_DIR"/input_* "$TEMP_DIR"/output_* 2>/dev/null || true
done

echo ""
echo "=========================================="
echo "Processing Summary:"
echo "Total files: $TOTAL_FILES"
echo "Successfully processed: $SUCCESS"
echo "Skipped (no instances/errors): $SKIPPED"
echo "See $SKIP_LOG for details on skipped files"
echo "=========================================="

if [ "$SUCCESS" -eq 0 ] && [ "$TOTAL_FILES" -gt 0 ]; then
    exit 1
fi