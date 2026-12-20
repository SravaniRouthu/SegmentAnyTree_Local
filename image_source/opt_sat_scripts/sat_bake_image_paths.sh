#!/usr/bin/env bash
# Bake portable paths + all SAT runtime patches into the app tree at Docker build (root).
# CyVerse runs as UID 1000 on a read-only app tree — everything must be pre-baked here.
set -euo pipefail

APP="${SAT_APP_ROOT:-/home/nibio/mutable-outside-world}"
PATCH_DIR="${SAT_PATCH_DIR:-/opt/sat/scripts/patches}"
CU124_VENV="${SAT_CU124_VENV:-/opt/sat/venvs/cu124}"

NEW_CKPT='CHECKPOINT_DIR="${4:-${SAT_CHECKPOINT_DIR:-${1%/}/checkpoints}}"'
LEGACY_CKPT="/scratch/rs3234/checkpoints"
LEGACY_TMP="/home/datascience/tmp_out_folder"
NEW_TMP="/tmp/sat_tmp_out"

echo "[BAKE] App root: $APP"

if [ ! -d "$APP" ]; then
    echo "[BAKE][ERROR] Missing app directory: $APP" >&2
    exit 1
fi

run_patch() {
    local py="$1"
    shift
    if [ ! -f "$py" ]; then
        echo "[BAKE][WARN] missing patch: $py" >&2
        return 0
    fi
    echo "[BAKE] $(basename "$py") $*"
    python3 "$py" "$@"
}

replace_tree() {
    local _needle="$1" _repl="$2"
    local _f
    while IFS= read -r _f; do
        [ -n "$_f" ] || continue
        sed -i "s|${_needle}|${_repl}|g" "$_f"
    done < <(grep -rlF "$_needle" "$APP" 2>/dev/null || true)
}

# --- Legacy absolute paths (any file under app tree that contains them) ---
replace_tree "$LEGACY_CKPT" '${CHECKPOINT_DIR}'
replace_tree "$LEGACY_TMP" "$NEW_TMP"
replace_tree "/opt/sat/checkpoints" '${CHECKPOINT_DIR}'
replace_tree "See ${LEGACY_CKPT}/skipped_files.log" 'See ${CHECKPOINT_DIR}/skipped_files.log'
replace_tree "See /scratch/rs3234/checkpoints/skipped_files.log" 'See ${CHECKPOINT_DIR}/skipped_files.log'

# Catch-all: oracle Dockerfiles, data yaml, commented scripts, etc.
while IFS= read -r _f; do
    [ -n "$_f" ] || continue
    sed -i 's|/home/datascience|/tmp/sat_home|g' "$_f"
done < <(grep -rlF '/home/datascience' "$APP" 2>/dev/null || true)

# Second pass for extension-filtered scripts (belt and suspenders).
while IFS= read -r -d '' f; do
    sed -i \
        -e "s|${LEGACY_CKPT}|\${CHECKPOINT_DIR}|g" \
        -e "s|${LEGACY_TMP}|${NEW_TMP}|g" \
        -e "s|/opt/sat/checkpoints|\${CHECKPOINT_DIR}|g" \
        "$f"
done < <(find "$APP" -type f \( -name '*.sh' -o -name '*.py' -o -name '*.yaml' -o -name '*.yml' -o -name '*.json' -o -name '*.cfg' -o -name '*.ini' \) -print0 2>/dev/null || true)

# --- Checkpoint dir in run_checkpointed.sh ---
if [ -f "$PATCH_DIR/patch_run_checkpointed_dir.py" ] && [ -f "$APP/run_checkpointed.sh" ]; then
    run_patch "$PATCH_DIR/patch_run_checkpointed_dir.py" "$APP/run_checkpointed.sh"
fi
if [ -f "$APP/run_checkpointed.sh" ]; then
    sed -i \
        -e "s|^[[:space:]]*export[[:space:]]\\+CHECKPOINT_DIR=.*|export ${NEW_CKPT}|" \
        -e "s|^[[:space:]]*CHECKPOINT_DIR=.*|${NEW_CKPT}|" \
        "$APP/run_checkpointed.sh"
    if grep -qF '[ALREADY SKIPPED] $fname"' "$APP/run_checkpointed.sh" 2>/dev/null && \
       ! grep -qF 'marker: $skip_marker' "$APP/run_checkpointed.sh" 2>/dev/null; then
        echo "[BAKE] clearer ALREADY SKIPPED message in run_checkpointed.sh"
        sed -i 's|echo "\[ALREADY SKIPPED\] $fname"|echo "[ALREADY SKIPPED] $fname (marker: $skip_marker)"|g' \
            "$APP/run_checkpointed.sh"
    fi
fi

# --- Same patches as sat_apply_patches.sh (required for CyVerse UID 1000) ---
run_patch "$PATCH_DIR/torch_points_kernels_postinstall.py"
run_patch "$PATCH_DIR/patch_pointgroup_cluster_device.py"
run_patch "$PATCH_DIR/patch_pointgroup_merge_th.py"
run_patch "$PATCH_DIR/patch_panoptic_tracker_device.py"
run_patch "$PATCH_DIR/patch_region_grow_device.py"
run_patch "$PATCH_DIR/patch_run_inference_hydra.py" "$APP/run_inference.sh"
run_patch "$PATCH_DIR/patch_run_inference_fast_fail.py" "$APP/run_inference.sh"
run_patch "$PATCH_DIR/patch_run_inference_debug.py" "$APP/run_inference.sh"
run_patch "$PATCH_DIR/patch_utm_n_jobs.py"
run_patch "$PATCH_DIR/patch_trainer_hydra.py" "$APP/torch_points3d/trainer.py"
run_patch "$PATCH_DIR/patch_trainer_profiling_batches.py" "$APP/torch_points3d/trainer.py"
run_patch "$PATCH_DIR/patch_checkpoint_load.py"
run_patch "$PATCH_DIR/patch_pyg_data_keys.py"
run_patch "$PATCH_DIR/patch_torch_load_calls.py"
run_patch "$PATCH_DIR/patch_pyg_knn_fallback.py"
if [ -f "$APP/conf/eval.yaml" ]; then
    run_patch "$PATCH_DIR/patch_eval_yaml_hydra.py" "$APP/conf/eval.yaml"
fi

# --- Writable dataroot for CyVerse (checkpoint embeds read-only app paths) ---
SAT_WRITABLE=/tmp/sat_writable
mkdir -p "$SAT_WRITABLE/eval_dataroot" \
    "$SAT_WRITABLE/processed_data_ready_for_training_sparse_1000_500_100_10" \
    "$SAT_WRITABLE/processed_data_full"
chmod -R a+rwx "$SAT_WRITABLE" 2>/dev/null || true

for _dst in processed_data_ready_for_training_sparse_1000_500_100_10 processed_data_full; do
    _link="$APP/$_dst"
    if [ -e "$_link" ] && [ ! -L "$_link" ]; then
        rm -rf "$_link"
    fi
    ln -sfn "$SAT_WRITABLE/$_dst" "$_link"
done

if [ -f "$APP/torch_points3d/datasets/base_dataset.py" ]; then
    run_patch "$PATCH_DIR/patch_dataroot_writable.py" "$APP/torch_points3d/datasets/base_dataset.py"
fi

if [ -f "$APP/run_inference.sh" ] && ! grep -q 'SAT_EVAL_DATAROOT' "$APP/run_inference.sh"; then
    echo "[BAKE] SAT_EVAL_DATAROOT hook on run_inference.sh"
    sed -i '/python3 eval.py --config-path="\$DEST_DIR" --config-name=eval/i\
export SAT_EVAL_DATAROOT="${SAT_EVAL_DATAROOT:-$DEST_DIR/utm2local}"\
mkdir -p "$SAT_EVAL_DATAROOT/treeinsfused/processed_0.2_test" 2>/dev/null || true\
' "$APP/run_inference.sh"
fi

_overrides="$APP/model_file/.hydra/overrides.yaml"
if [ -f "$_overrides" ]; then
    if grep -q 'data.dataroot=' "$_overrides"; then
        sed -i 's|data.dataroot=.*|data.dataroot=/tmp/sat_writable/eval_dataroot|g' "$_overrides"
    else
        echo "- data.dataroot=/tmp/sat_writable/eval_dataroot" >> "$_overrides"
    fi
fi

# Sed fallback if Hydra patch script did not match upstream line variants.
if [ -f "$APP/run_inference.sh" ] && ! grep -q 'config-path="\$DEST_DIR"' "$APP/run_inference.sh"; then
    echo "[BAKE] Hydra sed fallback on run_inference.sh"
    sed -i \
        -e 's|python3 eval.py --config-name "$DEST_DIR/eval.yaml"|python3 eval.py --config-path="$DEST_DIR" --config-name=eval|g' \
        -e "s|python3 eval.py --config-name '\$DEST_DIR/eval.yaml'|python3 eval.py --config-path=\"\$DEST_DIR\" --config-name=eval|g" \
        "$APP/run_inference.sh"
fi

# visdom + runtime compat in cu124 venv (universal image secondary stack).
if [ -d "$CU124_VENV/lib/python3.10/site-packages" ]; then
    mkdir -p "$CU124_VENV/lib/python3.10/site-packages/visdom"
    cp "$PATCH_DIR/visdom.py" "$CU124_VENV/lib/python3.10/site-packages/visdom/__init__.py"
    cp "$PATCH_DIR/sat_compat.pth" "$CU124_VENV/lib/python3.10/site-packages/sat_compat.pth"
fi

# Writable tmp dirs for UID 1000.
mkdir -p /tmp/sat_tmp_out/treeinsfused/processed_0.2_test /tmp/sat_temp \
    /tmp/torch_inductor_cache /tmp/torch_home /tmp/xdg_cache
chmod -R a+rwx /tmp/sat_tmp_out /tmp/sat_temp /tmp/torch_inductor_cache /tmp/torch_home /tmp/xdg_cache 2>/dev/null || true

# --- Verify critical CyVerse fixes (fail build if missing) ---
_fail=0
if [ -f "$APP/run_checkpointed.sh" ] && grep -qF "$LEGACY_CKPT" "$APP/run_checkpointed.sh"; then
    echo "[BAKE][ERROR] run_checkpointed.sh still contains $LEGACY_CKPT" >&2
    _fail=1
fi
if [ -f "$APP/run_inference.sh" ] && ! grep -q 'config-path="\$DEST_DIR"' "$APP/run_inference.sh"; then
    echo "[BAKE][ERROR] run_inference.sh missing Hydra --config-path=\"\$DEST_DIR\" fix" >&2
    _fail=1
fi
if grep -rqF "/home/datascience" "$APP" 2>/dev/null; then
    echo "[BAKE][ERROR] app tree still contains /home/datascience:" >&2
    grep -rnF "/home/datascience" "$APP" 2>/dev/null | head -20 >&2 || true
    _fail=1
fi
if grep -rqF "$LEGACY_TMP" "$APP" 2>/dev/null; then
    echo "[BAKE][ERROR] app tree still contains $LEGACY_TMP:" >&2
    grep -rnF "$LEGACY_TMP" "$APP" 2>/dev/null | head -20 >&2 || true
    _fail=1
fi
_bd="$APP/torch_points3d/datasets/base_dataset.py"
if [ -f "$_bd" ] && ! grep -q 'SAT_EVAL_DATAROOT' "$_bd"; then
    echo "[BAKE][ERROR] base_dataset.py missing SAT_EVAL_DATAROOT writable redirect" >&2
    _fail=1
fi
if [ ! -L "$APP/processed_data_ready_for_training_sparse_1000_500_100_10" ]; then
    echo "[BAKE][ERROR] missing symlink $APP/processed_data_ready_for_training_sparse_1000_500_100_10" >&2
    _fail=1
fi
_cu124_cluster="$CU124_VENV/lib/python3.10/site-packages/torch_points_kernels/cluster.py"
if [ -f "$_cu124_cluster" ] && ! grep -q 'device=pos.device' "$_cu124_cluster"; then
    echo "[BAKE][ERROR] cu124 cluster.py missing region_grow GPU fix: $_cu124_cluster" >&2
    _fail=1
fi
_cu124_pip="$CU124_VENV/bin/pip"
_cu124_python="$CU124_VENV/bin/python3"
if [ -x "$_cu124_pip" ] && [ -x "$_cu124_python" ]; then
    echo "[BAKE] cu124 PyG pin (torch-geometric==2.6.1 + pyg-lib for torch 2.4+cu124)"
    "$_cu124_pip" install -q --force-reinstall 'torch-geometric==2.6.1' \
        pyg-lib torch-scatter torch-sparse torch-cluster \
        -f https://data.pyg.org/whl/torch-2.4.1+cu124.html || {
        echo "[BAKE][WARN] cu124 PyG pip install failed; entrypoint runtime fix will retry" >&2
    }
    if ! "$_cu124_python" -c "import torch_geometric as _tg; assert _tg.__version__.startswith('2.6')" 2>/dev/null; then
        echo "[BAKE][ERROR] cu124 venv torch-geometric not pinned to 2.6.x" >&2
        _fail=1
    fi
    if ! "$_cu124_python" -c "from torch_geometric.nn import knn; from torch_geometric.nn.unpool import knn_interpolate; import torch; knn(torch.randn(10,3), torch.randn(5,3), k=1)" 2>/dev/null; then
        echo "[BAKE][ERROR] cu124 venv knn/knn_interpolate import failed after PyG pin" >&2
        _fail=1
    fi
fi
_tracker="$APP/torch_points3d/metrics/panoptic_tracker_pointgroup_treeins.py"
if [ -f "$_tracker" ] && ! grep -q 'def _sat_knn_interpolate(' "$_tracker"; then
    echo "[BAKE][ERROR] panoptic tracker missing knn_interpolate fallback patch" >&2
    _fail=1
fi

if [ "$_fail" -ne 0 ]; then
    exit 1
fi

echo "[BAKE] OK — CyVerse-ready (paths, Hydra, visdom, all runtime patches)"
