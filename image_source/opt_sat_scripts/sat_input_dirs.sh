#!/usr/bin/env bash
# Default cache/checkpoint dirs beside the LAZ input folder (portable, no /scratch).
sat_input_derived_dirs() {
    local input="${1:-/input}"
    input="${input%/}"
    SAT_INPUT_CACHE="${input}/cache"
    SAT_INPUT_CHECKPOINTS="${input}/checkpoints"
}
