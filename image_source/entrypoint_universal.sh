#!/usr/bin/env bash
# Probe backend, force CPU when unsafe, then run SAT checkpointed pipeline.
set -uo pipefail

# --- Built-in fixes (no extra files / no Hub push required after local build) ---

_sat_fix_cu124_pyg() {
    [ "${SAT_ACTIVE_STACK:-}" = "cu124" ] || return 0
    local _pip="/opt/sat/venvs/cu124/bin/pip"
    local _py="/opt/sat/venvs/cu124/bin/python3"
    [ -x "$_pip" ] && [ -x "$_py" ] || return 0

    if ! "$_py" -c "import torch_geometric as _tg; exit(0 if _tg.__version__.startswith('2.6') else 1)" 2>/dev/null; then
        echo "[INFO] cu124: pinning torch-geometric==2.6.1 (PyG 2.8 needs pyg-lib>=0.6 unavailable on torch 2.4)"
        "$_pip" install -q --force-reinstall 'torch-geometric==2.6.1' \
            pyg-lib torch-scatter torch-sparse torch-cluster \
            -f https://data.pyg.org/whl/torch-2.4.1+cu124.html || true
    fi

    if ! "$_py" -c "import pyg_lib; assert '/opt/sat/venvs/cu124' in pyg_lib.__file__" 2>/dev/null; then
        echo "[INFO] cu124: installing pyg-lib wheel (shadows incompatible cu128 system-site-packages copy)"
        "$_pip" install -q --force-reinstall --no-deps pyg-lib \
            -f https://data.pyg.org/whl/torch-2.4.1+cu124.html || true
    fi

    if ! "$_py" -c "from torch_geometric.nn import knn; import torch; knn(torch.randn(10,3), torch.randn(5,3), k=1)" 2>/dev/null; then
        local _knn="${SAT_KNN_PATCH:-/opt/sat/scripts/patches/patch_pyg_knn_fallback.py}"
        if [ -f "$_knn" ]; then
            python3 "$_knn" || true
        fi
    fi
}

_sat_patch_region_grow() {
    python3 <<'PY'
import pathlib
old = "ind = torch.arange(0, pos.shape[0])"
new = "ind = torch.arange(0, pos.shape[0], device=pos.device)"
for raw in (
    "/opt/sat/venvs/cu124/lib/python3.10/site-packages/torch_points_kernels/cluster.py",
    "/usr/local/lib/python3.10/dist-packages/torch_points_kernels/cluster.py",
):
    p = pathlib.Path(raw)
    if not p.is_file():
        continue
    text = p.read_text(encoding="utf-8")
    if new in text:
        print(f"[INFO] region_grow GPU fix already ok: {p}")
    elif old in text:
        p.write_text(text.replace(old, new), encoding="utf-8")
        print(f"[INFO] region_grow GPU fix applied: {p}")
PY
}

_sat_apply_backend_layout() {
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

_sat_prune_stale_done_markers() {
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
            echo "[INFO] Stale .done removed (output missing): $fname"
        fi
    done
    shopt -u nullglob
}

INPUT_DIR="${1:-/input}"
OUTPUT_DIR="${2:-/output}"
INPUT_DIR="${INPUT_DIR%/}"
OUTPUT_DIR="${OUTPUT_DIR%/}"
SAT_OUTPUT_BASE="$OUTPUT_DIR"
SAT_CHECKPOINT_BASE="${INPUT_DIR}/checkpoints"
export SAT_OUTPUT_BASE SAT_CHECKPOINT_BASE

# Cache + checkpoints live next to the .laz input folder (portable on any machine).
DIR_HELPER="/opt/sat/scripts/sat_input_dirs.sh"
if [ -f "$DIR_HELPER" ]; then
    # shellcheck source=/dev/null
    source "$DIR_HELPER"
    sat_input_derived_dirs "$INPUT_DIR"
fi
: "${SAT_INPUT_CACHE:=${INPUT_DIR}/cache}"
: "${SAT_INPUT_CHECKPOINTS:=${INPUT_DIR}/checkpoints}"

TEMP_DIR="${3:-$SAT_INPUT_CACHE}"
CHECKPOINT_DIR="${4:-$SAT_INPUT_CHECKPOINTS}"
export CHECKPOINT_DIR SAT_CHECKPOINT_DIR="$CHECKPOINT_DIR"

CYVERSE_ENV="/opt/sat/scripts/sat_cyverse_env.sh"
if [ -f "$CYVERSE_ENV" ]; then
    # shellcheck source=/dev/null
    source "$CYVERSE_ENV"
fi

# OMP=1 avoids MinkowskiEngine deadlock (ME defaults to 16 when unset).
: "${OMP_NUM_THREADS:=1}"
: "${MKL_NUM_THREADS:=$OMP_NUM_THREADS}"
: "${OPENBLAS_NUM_THREADS:=$OMP_NUM_THREADS}"
: "${NUMEXPR_NUM_THREADS:=$OMP_NUM_THREADS}"
: "${VECLIB_MAXIMUM_THREADS:=$OMP_NUM_THREADS}"
export OMP_NUM_THREADS MKL_NUM_THREADS OPENBLAS_NUM_THREADS NUMEXPR_NUM_THREADS VECLIB_MAXIMUM_THREADS

APP="/home/nibio/mutable-outside-world"
PROBE="${SAT_PROBE_SCRIPT:-/opt/sat/scripts/sat_universal_probe.py}"
COMPAT="${SAT_RUNTIME_COMPAT:-/opt/sat/scripts/patches/sat_runtime_compat.py}"
APPLY_PATCHES="${SAT_APPLY_PATCHES:-/opt/sat/scripts/sat_apply_patches.sh}"
THREAD_ENV="/opt/sat/scripts/sat_thread_env.sh"

if [ -f "$THREAD_ENV" ]; then
    # shellcheck source=/dev/null
    source "$THREAD_ENV"
fi

mkdir -p "$INPUT_DIR" "$OUTPUT_DIR" "$TEMP_DIR" "$CHECKPOINT_DIR"
echo "[INFO] Input       : $INPUT_DIR"
echo "[INFO] Output      : $OUTPUT_DIR"
echo "[INFO] Cache       : $TEMP_DIR"
echo "[INFO] Checkpoints : $CHECKPOINT_DIR"

TMP_OUT="${SAT_TMP_OUT:-/tmp/sat_tmp_out}"
export SAT_TMP_OUT="$TMP_OUT"
mkdir -p "$TMP_OUT/treeinsfused/processed_0.2_test" 2>/dev/null || true

export SAT_WRITABLE_ROOT="${SAT_WRITABLE_ROOT:-/tmp/sat_writable}"
mkdir -p "$SAT_WRITABLE_ROOT/eval_dataroot" \
    "$SAT_WRITABLE_ROOT/processed_data_ready_for_training_sparse_1000_500_100_10" \
    "$SAT_WRITABLE_ROOT/processed_data_full" 2>/dev/null || true

if [ -f "$APPLY_PATCHES" ]; then
    bash "$APPLY_PATCHES"
fi
if [ -f "$COMPAT" ]; then
    export PYTHONSTARTUP="$COMPAT"
    python3 -c "import runpy; runpy.run_path('${COMPAT}', run_name='sat_runtime_compat')" 2>/dev/null || true
    echo "[INFO] Runtime compat enabled: $COMPAT"
fi

if [ "${SAT_FAST_FAIL:-0}" = "1" ]; then
    echo "[INFO] SAT_FAST_FAIL=1: run_inference.sh will skip UTM/cache when utm2local exists"
fi
if [ -n "${SAT_DEBUG_BATCHES:-}" ]; then
    echo "[INFO] SAT_DEBUG_BATCHES=${SAT_DEBUG_BATCHES}: eval limited via debugging.profiling"
fi
if [ -n "${SAT_UTM_N_JOBS:-}" ]; then
    echo "[INFO] SAT_UTM_N_JOBS=${SAT_UTM_N_JOBS}"
fi
if [ "${SAT_FAST_FAIL:-0}" = "1" ]; then
    for _out in "$TEMP_DIR"/output_*; do
        if [ -d "$_out/utm2local" ]; then
            echo "[INFO] SAT_FAST_FAIL: clearing stale eval artifacts in $_out (keeping utm2local)"
            find "$_out" -mindepth 1 -maxdepth 1 ! -name utm2local -exec rm -rf {} + 2>/dev/null || true
        fi
    done
fi
echo "[INFO] Thread limits: OMP=${OMP_NUM_THREADS:-unset} MKL=${MKL_NUM_THREADS:-unset}"

echo "============================================================"
echo " SegmentAnyTree Universal Entrypoint"
echo "============================================================"

# Force CPU before stack probe (universal: -e SAT_FORCE_CPU=1 -e CUDA_VISIBLE_DEVICES=)
if [ "${SAT_FORCE_GPU:-0}" = "1" ]; then
    unset SAT_FORCE_CPU
    export CUDA_VISIBLE_DEVICES="${CUDA_VISIBLE_DEVICES:-0}"
    export DEVICE=cuda
    echo "[INFO] SAT_FORCE_GPU=1 — requesting CUDA (ensure VICE analysis has GPU enabled)."
elif [ "${SAT_FORCE_CPU:-0}" = "1" ]; then
    export CUDA_VISIBLE_DEVICES=""
    export DEVICE=cpu
    echo "[INFO] SAT_FORCE_CPU=1 — GPU disabled for this run."
fi

SELECT_STACK="${SAT_SELECT_STACK:-/opt/sat/scripts/sat_select_stack.sh}"
if [ -f "$SELECT_STACK" ]; then
    # shellcheck source=/dev/null
    source "$SELECT_STACK"
elif [ "${SAT_UNIVERSAL:-0}" = "1" ]; then
    echo "[WARN] Stack selector missing ($SELECT_STACK); using default Python (cu128)."
fi

# RTX 30xx/40xx (cu124 venv): region_grow GPU index fix — always inline.
_sat_patch_region_grow
RG_PATCH="${SAT_REGION_GROW_PATCH:-/opt/sat/scripts/patches/patch_region_grow_device.py}"
if [ -f "$RG_PATCH" ]; then
    python3 "$RG_PATCH" || true
fi

# cu124 stack: pin PyG + pyg-lib before probe/eval (system-site-packages inherits broken cu128 pyg-lib).
_sat_fix_cu124_pyg
if [ "${SAT_ACTIVE_STACK:-}" = "cu124" ]; then
    if ! python3 -c "from torch_geometric.nn.unpool import knn_interpolate" 2>/dev/null; then
        echo "[WARN] cu124 knn_interpolate import failed; tracker _sat_knn_interpolate fallback active" >&2
    fi
fi

if [ -f "$PROBE" ]; then
    python3 "$PROBE" || true
    BACKEND="$(tr -d '[:space:]' < /tmp/sat_backend_decision.txt 2>/dev/null || echo cpu)"
else
    echo "[WARN] Probe script missing; defaulting to cpu-safe mode."
    BACKEND="cpu"
fi

echo "[BACKEND] $BACKEND (stack: ${SAT_ACTIVE_STACK:-cu128})"

# CPU and GPU: separate output / checkpoint / cache — no cross-skip.
_cache_base="${SAT_INPUT_CACHE:-${INPUT_DIR}/cache}"
_sat_apply_backend_layout "$BACKEND" "$INPUT_DIR" "$SAT_OUTPUT_BASE" "$_cache_base" "$SAT_CHECKPOINT_BASE"
_sat_prune_stale_done_markers "$OUTPUT_DIR" "$CHECKPOINT_DIR"
echo "[INFO] Backend tag  : ${SAT_BACKEND_TAG}"
echo "[INFO] Output       : $OUTPUT_DIR"
echo "[INFO] Checkpoints  : $CHECKPOINT_DIR"
echo "[INFO] Cache        : $TEMP_DIR"

if [ "$BACKEND" = "cpu" ]; then
    export CUDA_VISIBLE_DEVICES=""
    export DEVICE=cpu
    export SAT_UTM_N_JOBS="${SAT_UTM_N_JOBS:-1}"
    export MALLOC_ARENA_MAX="${MALLOC_ARENA_MAX:-2}"
    echo "[INFO] CPU mode: CUDA hidden from PyTorch/MinkowskiEngine."
    echo "[INFO] CPU low-memory: SAT_UTM_N_JOBS=${SAT_UTM_N_JOBS} MALLOC_ARENA_MAX=${MALLOC_ARENA_MAX}"
else
    export DEVICE=cuda
    echo "[INFO] CUDA mode: using GPU when Trainer selects cuda."
fi

export WANDB_MODE="${WANDB_MODE:-disabled}"
export WANDB_SILENT="${WANDB_SILENT:-true}"
export PYTHONPATH="/opt/sat/scripts/patches:${APP}:${PYTHONPATH:-}"

LAZ_COUNT="$(find "$INPUT_DIR" -maxdepth 1 -type f -iname '*.laz' 2>/dev/null | wc -l | tr -d '[:space:]')"
if [ "${LAZ_COUNT:-0}" -eq 0 ]; then
    echo ""
    echo "[ERROR] No .laz files found in: $INPUT_DIR"
    echo ""
    echo "Put .laz files in your input folder. Checkpoints and cache default to:"
    echo "  ${INPUT_DIR}/checkpoints"
    echo "  ${INPUT_DIR}/cache"
    echo ""
    echo "Example:"
    echo "  docker run --rm --shm-size=8g -e OMP_NUM_THREADS=1 \\"
    echo "    -v C:/data/input:/input -v C:/data/output:/output \\"
    echo "    rs3234/segmentanytree:universal"
    echo ""
    echo "Results: C:/data/output/gpu/final_results/<stem>_out.laz (or cpu/ on CPU runs)"
    echo ""
    echo "Or: .\\scripts\\docker_run_sat.ps1 -InputDir C:\\data\\input -OutputDir C:\\data\\output"
    exit 2
fi

# Run pipeline — always rewrite legacy /scratch checkpoint paths (CyVerse read-only app tree).
_sat_run_checkpointed() {
    local _in="$1" _out="$2" _tmp="$3" _ckpt="$4"
    local _app="${SAT_APP_ROOT:-/home/nibio/mutable-outside-world}"
    local _rc="${_app}/run_checkpointed.sh"

    mkdir -p "$_ckpt"
    touch "$_ckpt/skipped_files.log" 2>/dev/null || true

    local _runner="/opt/sat/scripts/sat_run_checkpointed.sh"
    if [ -f "$_runner" ]; then
        exec bash "$_runner" "$_in" "$_out" "$_tmp" "$_ckpt"
    fi

    if [ ! -f "$_rc" ]; then
        echo "[ERROR] Missing $_rc" >&2
        exit 1
    fi

    local _legacy="/scratch/rs3234/checkpoints"
    if grep -qF "$_legacy" "$_rc" 2>/dev/null; then
        echo "[INFO] Rewriting legacy checkpoint path -> $_ckpt"
        local _esc="${_ckpt//\\/\\\\}"
        _esc="${_esc//|/\\|}"
        _esc="${_esc//&/\\&}"
        sed -e "s|${_legacy}|${_esc}|g" \
            -e "s|^[[:space:]]*export[[:space:]]\\+CHECKPOINT_DIR=.*|export CHECKPOINT_DIR=\"${_esc}\"|" \
            -e "s|^[[:space:]]*CHECKPOINT_DIR=.*|CHECKPOINT_DIR=\"${_esc}\"|" \
            "$_rc" | bash -s -- "$_in" "$_out" "$_tmp" "$_ckpt"
        exit $?
    fi

    exec bash "$_rc" "$_in" "$_out" "$_tmp" "$_ckpt"
}

_sat_run_checkpointed "$INPUT_DIR" "$OUTPUT_DIR" "$TEMP_DIR" "$CHECKPOINT_DIR"
