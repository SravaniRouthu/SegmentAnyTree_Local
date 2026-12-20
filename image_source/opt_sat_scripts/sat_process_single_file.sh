#!/usr/bin/env bash
# Fixed process_single_file wrapper: only succeed when *_out.laz lands in final_results/.
set -eo pipefail

WORK_DIR="${SAT_APP_ROOT:-/home/nibio/mutable-outside-world}"
INPUT_FILE="$1"
OUTPUT_DIR="$2"
TEMP_DIR="$3"

BASENAME="$(basename "$INPUT_FILE" .laz)"
TEMP_INPUT="${TEMP_DIR%/}/input_${BASENAME}"
TEMP_OUTPUT="${TEMP_DIR%/}/output_${BASENAME}"

DELIVER_HELPER="/opt/sat/scripts/sat_output_deliver.sh"
if [ -f "$DELIVER_HELPER" ]; then
    # shellcheck source=/dev/null
    source "$DELIVER_HELPER"
fi

mkdir -p "$TEMP_INPUT" "$TEMP_OUTPUT"
cp "$INPUT_FILE" "$TEMP_INPUT/"

export PYTHONPATH="$WORK_DIR:${PYTHONPATH:-}"

cd "$WORK_DIR"
EXIT_CODE=0
bash run_inference.sh "$TEMP_INPUT" "$TEMP_OUTPUT" false 2>&1 || EXIT_CODE=$?

if [ "$EXIT_CODE" -eq 139 ]; then
    echo "Segfault occurred (common issue) - checking for output files..."
fi

if [ -f "$DELIVER_HELPER" ]; then
    sat_ensure_final_results_dir "$OUTPUT_DIR"
    if sat_deliver_from_temp "$OUTPUT_DIR" "$TEMP_DIR" "$BASENAME"; then
        echo "SUCCESS: Outputs created for $BASENAME"
        exit 0
    fi
    echo "NO_OUTPUT: No final LAZ for $BASENAME (expected ${BASENAME}_out.laz in final_results)"
    exit 2
fi

FINAL_LAZ="${OUTPUT_DIR%/}/final_results/${BASENAME}_out.laz"
mkdir -p "${OUTPUT_DIR%/}/final_results"
if [ -f "${TEMP_OUTPUT}/final_results/${BASENAME}_out.laz" ]; then
    cp -f "${TEMP_OUTPUT}/final_results/${BASENAME}_out.laz" "$FINAL_LAZ"
    echo "SUCCESS: Outputs created for $BASENAME"
    exit 0
fi
echo "NO_OUTPUT: No instances found for $BASENAME"
exit 2