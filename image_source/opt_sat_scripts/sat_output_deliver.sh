#!/usr/bin/env bash
# Deliver SegmentAnyTree LAZ outputs to OUTPUT_DIR/final_results/<stem>_out.laz
set -uo pipefail

sat_final_outlaz_path() {
    local out_dir="${1%/}"
    local stem="$2"
    echo "${out_dir}/final_results/${stem}_out.laz"
}

sat_ensure_final_results_dir() {
    local out_dir="${1%/}"
    mkdir -p "${out_dir}/final_results"
}

sat_deliver_from_temp() {
    local out_dir="${1%/}"
    local temp_dir="${2%/}"
    local stem="$3"
    local dest
    local temp_output="${temp_dir}/output_${stem}"
    local src=""

    dest="$(sat_final_outlaz_path "$out_dir" "$stem")"
    sat_ensure_final_results_dir "$out_dir"

    if [ -f "${temp_output}/final_results/${stem}_out.laz" ]; then
        src="${temp_output}/final_results/${stem}_out.laz"
    elif [ -f "${temp_output}/${stem}_out.laz" ]; then
        src="${temp_output}/${stem}_out.laz"
    elif [ -f "${temp_output}/final_results/${stem}.laz" ]; then
        src="${temp_output}/final_results/${stem}.laz"
    fi

    if [ -n "$src" ] && [ -f "$src" ]; then
        cp -f "$src" "$dest"
        echo "[INFO] Delivered output: $dest"
        return 0
    fi

    return 1
}

sat_recover_misplaced_output() {
    local out_dir="${1%/}"
    local stem="$2"
    local dest misplaced

    dest="$(sat_final_outlaz_path "$out_dir" "$stem")"
    [ -f "$dest" ] && return 0

    sat_ensure_final_results_dir "$out_dir"
    for misplaced in \
        "${out_dir}/${stem}_out.laz" \
        "${out_dir}/${stem}.laz" \
        "${out_dir%/gpu}/${stem}_out.laz" \
        "${out_dir%/cpu}/${stem}_out.laz"; do
        if [ -f "$misplaced" ]; then
            cp -f "$misplaced" "$dest"
            echo "[INFO] Recovered misplaced output -> $dest"
            return 0
        fi
    done
    return 1
}

sat_output_is_delivered() {
    local out_dir="${1%/}"
    local stem="$2"
    local dest
    dest="$(sat_final_outlaz_path "$out_dir" "$stem")"
    [ -f "$dest" ] && [ -s "$dest" ]
}

sat_ensure_output_delivered() {
    local out_dir="${1%/}"
    local temp_dir="${2%/}"
    local stem="$3"

    if sat_output_is_delivered "$out_dir" "$stem"; then
        return 0
    fi
    sat_deliver_from_temp "$out_dir" "$temp_dir" "$stem" && return 0
    sat_recover_misplaced_output "$out_dir" "$stem"
}