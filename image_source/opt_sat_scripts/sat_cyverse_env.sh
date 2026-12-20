#!/usr/bin/env bash
# CyVerse VICE / non-root UID 1000: identity + PyTorch cache dirs only.
export USER="${USER:-jovyan}"
export LOGNAME="${LOGNAME:-jovyan}"
export HOME="${HOME:-/home/jovyan}"

mkdir -p "$HOME" 2>/dev/null || true

export TORCHINDUCTOR_CACHE_DIR="${TORCHINDUCTOR_CACHE_DIR:-/tmp/torch_inductor_cache}"
export TORCH_HOME="${TORCH_HOME:-/tmp/torch_home}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-/tmp/xdg_cache}"
mkdir -p "$TORCHINDUCTOR_CACHE_DIR" "$TORCH_HOME" "$XDG_CACHE_HOME" 2>/dev/null || true

export SAT_TMP_OUT="${SAT_TMP_OUT:-/tmp/sat_tmp_out}"
mkdir -p "$SAT_TMP_OUT/treeinsfused/processed_0.2_test" 2>/dev/null || true

export SAT_WRITABLE_ROOT="${SAT_WRITABLE_ROOT:-/tmp/sat_writable}"
mkdir -p "$SAT_WRITABLE_ROOT/eval_dataroot" \
    "$SAT_WRITABLE_ROOT/processed_data_ready_for_training_sparse_1000_500_100_10" \
    "$SAT_WRITABLE_ROOT/processed_data_full" 2>/dev/null || true

# SAT_EVAL_DATAROOT may be preset; eval.py needs a writable dataroot. run_inference.sh
# (baked) sets SAT_EVAL_DATAROOT="${SAT_EVAL_DATAROOT:-$DEST_DIR/utm2local}" before eval.py.
# BaseDataset + sat_runtime_compat.py redirect read-only /home/nibio/mutable-outside-world paths.

COMPAT="/opt/sat/scripts/patches/sat_runtime_compat.py"
if [ -f "$COMPAT" ]; then
    export PYTHONSTARTUP="$COMPAT"
fi
export PYTHONPATH="/opt/sat/scripts/patches:/home/nibio/mutable-outside-world:${PYTHONPATH:-}"
