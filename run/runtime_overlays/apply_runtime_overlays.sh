#!/usr/bin/env bash
# Apply ALL recovery overlays inside a running container (Docker writable FS)
# or prepare host overlay files for Singularity --bind.
#
# Usage (in-container):
#   bash /sat_overlays/apply_runtime_overlays.sh
#
# Usage (host prep for Monsoon binds):
#   bash apply_runtime_overlays.sh --extract-from-sif /path/to.sif --overlay-dir /scratch/.../overlay_fixes
set -euo pipefail

# Prefer SAT_OVERLAY_DIR when the script was copied to /tmp (CRLF strip).
OVERLAY_DIR="${SAT_OVERLAY_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
APP_ROOT="${SAT_APP_ROOT:-/home/nibio/mutable-outside-world}"
MODE="inplace"
SIF=""
HOST_OUT=""

while [ $# -gt 0 ]; do
  case "$1" in
    --extract-from-sif) SIF="$2"; MODE="sif"; shift 2 ;;
    --overlay-dir) HOST_OUT="$2"; shift 2 ;;
    --inplace) MODE="inplace"; shift ;;
    *) echo "[ERROR] unknown arg: $1" >&2; exit 2 ;;
  esac
done

echo "[OVERLAY] dir=$OVERLAY_DIR mode=$MODE"

apply_python_patches() {
  local root="$1"
  python3 "$OVERLAY_DIR/patch_pandas_to_las.py" \
    "$root/nibio_inference/pandas_to_las.py" || true
  python3 "$OVERLAY_DIR/patch_treeins_empty.py" \
    "$root/torch_points3d/datasets/panoptic/treeins.py" || true
  if [ -f "$OVERLAY_DIR/patch_predinstance_score_gate.py" ]; then
    # PredInstance patch uses fixed in-container paths; temporarily override by cd
    python3 "$OVERLAY_DIR/patch_predinstance_score_gate.py" || true
  fi
  # CRITICAL: PredInstance=0 where PredSemantic is not tree (rainbow ground fix)
  GROUND_PATCH=""
  if [ -f "$OVERLAY_DIR/patch_merge_zero_ground.py" ]; then
    GROUND_PATCH="$OVERLAY_DIR/patch_merge_zero_ground.py"
  elif [ -f "$OVERLAY_DIR/patch_merge_ground_filter.py" ]; then
    GROUND_PATCH="$OVERLAY_DIR/patch_merge_ground_filter.py"
  fi
  if [ -n "$GROUND_PATCH" ]; then
    python3 "$GROUND_PATCH" \
      "$root/nibio_inference/merge_pt_ss_is.py" \
      "$root/nibio_inference/merge_pt_ss_is_knn.py" || {
        echo "[ERROR] ground-zero merge patch FAILED" >&2
        return 1
      }
  else
    echo "[ERROR] missing patch_merge_zero_ground.py — ground pollution will NOT be fixed" >&2
    return 1
  fi
}

if [ "$MODE" = "inplace" ]; then
  if [ ! -d "$APP_ROOT" ]; then
    echo "[ERROR] APP_ROOT missing: $APP_ROOT" >&2
    exit 1
  fi
  # Writable tree required (Docker run layer). Cyverse may be read-only —
  # runner will bind-mount files instead when inplace fails.
  apply_python_patches "$APP_ROOT"
  echo "[OVERLAY] inplace apply done"
  exit 0
fi

# Singularity host prep
if [ -z "$SIF" ] || [ ! -f "$SIF" ]; then
  echo "[ERROR] --extract-from-sif PATH required and must exist" >&2
  exit 1
fi
HOST_OUT="${HOST_OUT:-${OVERLAY_DIR}/generated}"
mkdir -p "$HOST_OUT"

PANDAS_SRC="${APP_ROOT}/nibio_inference/pandas_to_las.py"
TREEINS_SRC="${APP_ROOT}/torch_points3d/datasets/panoptic/treeins.py"

echo "[OVERLAY] extracting originals from SIF..."
singularity exec "$SIF" cat "$PANDAS_SRC" > "$HOST_OUT/pandas_to_las.py.original"
singularity exec "$SIF" cat "$TREEINS_SRC" > "$HOST_OUT/treeins.py.original"

python3 "$OVERLAY_DIR/patch_pandas_to_las.py" \
  "$HOST_OUT/pandas_to_las.py.original" -o "$HOST_OUT/pandas_to_las.py"
python3 "$OVERLAY_DIR/patch_treeins_empty.py" \
  "$HOST_OUT/treeins.py.original" -o "$HOST_OUT/treeins.py"

# PredInstance patch cannot easily run against extracted tracker alone without
# structure_3heads — for Monsoon SIFs that lack SAT-FIX, extract both and patch.
TRACKER="${APP_ROOT}/torch_points3d/metrics/panoptic_tracker_pointgroup_treeins.py"
STRUCT="${APP_ROOT}/torch_points3d/models/panoptic/structure_3heads.py"
if singularity exec "$SIF" test -f "$TRACKER"; then
  singularity exec "$SIF" cat "$TRACKER" > "$HOST_OUT/panoptic_tracker_pointgroup_treeins.py.original"
  singularity exec "$SIF" cat "$STRUCT" > "$HOST_OUT/structure_3heads.py.original"
  # Apply PredInstance patch in a temp tree that mirrors container layout
  TMP_TREE="$(mktemp -d)"
  mkdir -p "$TMP_TREE/torch_points3d/metrics" "$TMP_TREE/torch_points3d/models/panoptic"
  cp "$HOST_OUT/panoptic_tracker_pointgroup_treeins.py.original" \
     "$TMP_TREE/torch_points3d/metrics/panoptic_tracker_pointgroup_treeins.py"
  cp "$HOST_OUT/structure_3heads.py.original" \
     "$TMP_TREE/torch_points3d/models/panoptic/structure_3heads.py"
  python3 <<PY
from pathlib import Path
import importlib.util
spec = importlib.util.spec_from_file_location(
    "pred", "${OVERLAY_DIR}/patch_predinstance_score_gate.py"
)
mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mod)
root = Path("${TMP_TREE}")
mod.STRUCT = root / "torch_points3d/models/panoptic/structure_3heads.py"
mod.TRACKER = root / "torch_points3d/metrics/panoptic_tracker_pointgroup_treeins.py"
ok_s = mod.patch_structure(mod.STRUCT)
ok_t = mod.patch_tracker(mod.TRACKER)
raise SystemExit(0 if (ok_s and ok_t) else 1)
PY
  cp "$TMP_TREE/torch_points3d/metrics/panoptic_tracker_pointgroup_treeins.py" \
     "$HOST_OUT/panoptic_tracker_pointgroup_treeins.py"
  cp "$TMP_TREE/torch_points3d/models/panoptic/structure_3heads.py" \
     "$HOST_OUT/structure_3heads.py"
  rm -rf "$TMP_TREE"
  echo "[OVERLAY] PredInstance host overlays ready"
else
  echo "[WARN] tracker not in SIF — skip PredInstance host extract"
fi

# Checkpoint runners (Monsoon style)
cp -f "$OVERLAY_DIR/monsoon_process_single_file.sh" "$HOST_OUT/process_single_file.sh"
cp -f "$OVERLAY_DIR/monsoon_run_checkpointed.sh" "$HOST_OUT/run_checkpointed.sh"
chmod +x "$HOST_OUT/process_single_file.sh" "$HOST_OUT/run_checkpointed.sh"

echo "[OVERLAY] host overlays ready in $HOST_OUT"
ls -la "$HOST_OUT"
