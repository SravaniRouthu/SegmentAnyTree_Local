#!/usr/bin/env bash
# Per-backend layout: /output/gpu vs /output/cpu, separate checkpoints + cache.
sat_apply_backend_layout() {
    local backend="${1:-cpu}"
    local input_dir="${2:-/input}"
    local output_base="${3:-/output}"
    local cache_base="${4:-${input_dir}/cache}"
    local checkpoint_base="${5:-${input_dir}/checkpoints}"

    input_dir="${input_dir%/}"
    output_base="${output_base%/}"
    cache_base="${cache_base%/}"
    checkpoint_base="${checkpoint_base%/}"

    if [ "$backend" = "cuda" ] || [ "$backend" = "gpu" ]; then
        SAT_BACKEND_TAG="gpu"
    else
        SAT_BACKEND_TAG="cpu"
    fi
    export SAT_BACKEND_TAG

    OUTPUT_DIR="${output_base}/${SAT_BACKEND_TAG}"
    CHECKPOINT_DIR="${checkpoint_base}/${SAT_BACKEND_TAG}"
    TEMP_DIR="${cache_base}/${SAT_BACKEND_TAG}"
    export OUTPUT_DIR CHECKPOINT_DIR TEMP_DIR SAT_CHECKPOINT_DIR="$CHECKPOINT_DIR"

    mkdir -p "$OUTPUT_DIR" "$CHECKPOINT_DIR" "$TEMP_DIR"
}

# Remove .done when the expected *_out.laz is missing (user deleted output folder).
sat_prune_stale_done_markers() {
    local out_dir="${1:-/output}"
    local ckpt_dir="${2:-/input/checkpoints}"
    local f fname stem outlaz

    out_dir="${out_dir%/}"
    ckpt_dir="${ckpt_dir%/}"

    shopt -s nullglob
    for f in "$ckpt_dir"/*.done; do
        fname=$(basename "$f" .done)
        stem="${fname%.laz}"
        outlaz="$out_dir/final_results/${stem}_out.laz"
        if [ ! -f "$outlaz" ]; then
            rm -f "$f"
            echo "[INFO] Stale .done removed (output missing): $fname -> $outlaz"
        fi
    done
    shopt -u nullglob
}
