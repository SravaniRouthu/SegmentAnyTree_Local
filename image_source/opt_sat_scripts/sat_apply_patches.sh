#!/usr/bin/env bash
# Apply runtime patches shared by universal entrypoint and GPU smoke test.
set -uo pipefail

APP="${SAT_APP_ROOT:-/home/nibio/mutable-outside-world}"
COMPAT="${SAT_RUNTIME_COMPAT:-/opt/sat/scripts/patches/sat_runtime_compat.py}"

REGION_GROW_PATCH="/opt/sat/scripts/patches/patch_region_grow_device.py"
# cu124 venv cluster.py is separate from cu128 — patch even on read-only CyVerse app tree.
if [ -f "$REGION_GROW_PATCH" ]; then
    python3 "$REGION_GROW_PATCH" || true
fi

# CyVerse / non-root: image is pre-patched at build; skip writes to read-only app tree.
if [ "${SAT_SKIP_RUNTIME_PATCHES:-0}" = "1" ]; then
    echo "[INFO] SAT_SKIP_RUNTIME_PATCHES=1; skipping runtime file patches"
    exit 0
fi
if [ -f "$APP/run_inference.sh" ] && [ ! -w "$APP/run_inference.sh" ]; then
    echo "[INFO] Using pre-baked image (uid=$(id -u); app tree read-only — normal on CyVerse)"
    exit 0
fi

if [ -f "$COMPAT" ]; then
    export PYTHONSTARTUP="$COMPAT"
    python3 -c "import runpy; runpy.run_path('${COMPAT}', run_name='sat_runtime_compat')"
fi

# pyg-lib required by torch_geometric.nn.knn (PyG 2.8+); cu124 uses PyG 2.6.1 + pyg-lib 0.4 wheels.
if ! python3 -c "import pyg_lib" 2>/dev/null; then
    echo "[INFO] Installing pyg-lib for torch_geometric.nn.knn..."
    python3 -m pip install -q pyg-lib \
        -f https://data.pyg.org/whl/torch-2.11.0+cu128.html || {
        echo "[WARN] pyg-lib install failed; knn fallback patch will be used" >&2
    }
fi
python3 -c "from torch_geometric.nn import knn" 2>/dev/null || true

TPK_PATCH="/opt/sat/scripts/patches/torch_points_kernels_postinstall.py"
[ -f "$TPK_PATCH" ] && python3 "$TPK_PATCH" || true

POINTGROUP_PATCH="/opt/sat/scripts/patches/patch_pointgroup_cluster_device.py"
[ -f "$POINTGROUP_PATCH" ] && python3 "$POINTGROUP_PATCH" || true

POINTGROUP_MERGE_PATCH="/opt/sat/scripts/patches/patch_pointgroup_merge_th.py"
[ -f "$POINTGROUP_MERGE_PATCH" ] && python3 "$POINTGROUP_MERGE_PATCH" || true

TRACKER_DEVICE_PATCH="/opt/sat/scripts/patches/patch_panoptic_tracker_device.py"
[ -f "$TRACKER_DEVICE_PATCH" ] && python3 "$TRACKER_DEVICE_PATCH" || true

TPK_VERIFY="/opt/sat/scripts/verify_tpk_cuda.py"
if [ -f "$TPK_VERIFY" ] && [ "${SAT_REQUIRE_CUDA:-0}" = "1" ]; then
    python3 "$TPK_VERIFY" || true
fi

HYDRA_PATCH="/opt/sat/scripts/patches/patch_run_inference_hydra.py"
[ -f "$HYDRA_PATCH" ] && python3 "$HYDRA_PATCH" "$APP/run_inference.sh" || true

FAST_FAIL_PATCH="/opt/sat/scripts/patches/patch_run_inference_fast_fail.py"
[ -f "$FAST_FAIL_PATCH" ] && python3 "$FAST_FAIL_PATCH" "$APP/run_inference.sh" || true

DEBUG_PATCH="/opt/sat/scripts/patches/patch_run_inference_debug.py"
[ -f "$DEBUG_PATCH" ] && python3 "$DEBUG_PATCH" "$APP/run_inference.sh" || true

UTM_JOBS_PATCH="/opt/sat/scripts/patches/patch_utm_n_jobs.py"
[ -f "$UTM_JOBS_PATCH" ] && python3 "$UTM_JOBS_PATCH" || true

TRAINER_PATCH="/opt/sat/scripts/patches/patch_trainer_hydra.py"
[ -f "$TRAINER_PATCH" ] && python3 "$TRAINER_PATCH" "$APP/torch_points3d/trainer.py" || true

TRAINER_PROF_PATCH="/opt/sat/scripts/patches/patch_trainer_profiling_batches.py"
[ -f "$TRAINER_PROF_PATCH" ] && python3 "$TRAINER_PROF_PATCH" "$APP/torch_points3d/trainer.py" || true

RUN_CHECKPOINTED_PATCH="/opt/sat/scripts/patches/patch_run_checkpointed_dir.py"
[ -f "$RUN_CHECKPOINTED_PATCH" ] && python3 "$RUN_CHECKPOINTED_PATCH" "$APP/run_checkpointed.sh" || true

CHECKPOINT_PATCH="/opt/sat/scripts/patches/patch_checkpoint_load.py"
[ -f "$CHECKPOINT_PATCH" ] && python3 "$CHECKPOINT_PATCH" || true

PYG_PATCH="/opt/sat/scripts/patches/patch_pyg_data_keys.py"
[ -f "$PYG_PATCH" ] && python3 "$PYG_PATCH" || true

TORCH_LOAD_PATCH="/opt/sat/scripts/patches/patch_torch_load_calls.py"
[ -f "$TORCH_LOAD_PATCH" ] && python3 "$TORCH_LOAD_PATCH" || true

KNN_PATCH="/opt/sat/scripts/patches/patch_pyg_knn_fallback.py"
[ -f "$KNN_PATCH" ] && python3 "$KNN_PATCH" || true

EVAL_YAML_PATCH="/opt/sat/scripts/patches/patch_eval_yaml_hydra.py"
if [ -f "$EVAL_YAML_PATCH" ] && [ -f "$APP/conf/eval.yaml" ]; then
    python3 "$EVAL_YAML_PATCH" "$APP/conf/eval.yaml" || true
fi

# --- Writable dataroot (laptops / universal without baked symlinks) ---
DATAROOT_PATCH="/opt/sat/scripts/patches/patch_dataroot_writable.py"
SAT_WRITABLE="${SAT_WRITABLE_ROOT:-/tmp/sat_writable}"

mkdir -p "$SAT_WRITABLE/eval_dataroot" \
    "$SAT_WRITABLE/processed_data_ready_for_training_sparse_1000_500_100_10" \
    "$SAT_WRITABLE/processed_data_full" 2>/dev/null || true
chmod -R a+rwx "$SAT_WRITABLE" 2>/dev/null || true

if [ -w "$APP" ] 2>/dev/null; then
    for _dst in processed_data_ready_for_training_sparse_1000_500_100_10 processed_data_full; do
        _link="$APP/$_dst"
        if [ ! -L "$_link" ]; then
            if [ -e "$_link" ] && [ ! -L "$_link" ]; then
                rm -rf "$_link" 2>/dev/null || true
            fi
            ln -sfn "$SAT_WRITABLE/$_dst" "$_link" 2>/dev/null || true
        fi
    done
fi

_bd="$APP/torch_points3d/datasets/base_dataset.py"
if [ -f "$DATAROOT_PATCH" ] && [ -f "$_bd" ] && [ -w "$_bd" ]; then
    python3 "$DATAROOT_PATCH" "$_bd" || true
fi

if [ -f "$APP/run_inference.sh" ] && [ -w "$APP/run_inference.sh" ] && ! grep -q 'SAT_EVAL_DATAROOT' "$APP/run_inference.sh"; then
    echo "[INFO] SAT_EVAL_DATAROOT hook on run_inference.sh"
    sed -i '/python3 eval.py --config-path="\$DEST_DIR" --config-name=eval/i\
export SAT_EVAL_DATAROOT="${SAT_EVAL_DATAROOT:-$DEST_DIR/utm2local}"\
mkdir -p "$SAT_EVAL_DATAROOT/treeinsfused/processed_0.2_test" 2>/dev/null || true\
' "$APP/run_inference.sh"
fi
