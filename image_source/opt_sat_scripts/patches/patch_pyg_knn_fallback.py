#!/usr/bin/env python3
"""Use torch_cluster.knn when torch_geometric.nn.knn needs pyg-lib."""
from __future__ import annotations

import pathlib
import sys

MARKER = "def _sat_knn("
INTERP_MARKER = "def _sat_knn_interpolate("

IMPORT_OLD = "from torch_geometric.nn import knn"

IMPORT_NEW = """try:
    from torch_geometric.nn import knn as _pyg_knn
except Exception:  # pragma: no cover
    _pyg_knn = None
from torch_cluster import knn as _tc_knn


def _sat_knn(x, y, k=1, num_workers=1, batch_x=None, batch_y=None):
    try:
        if _pyg_knn is not None:
            return _pyg_knn(
                x, y, k=k, num_workers=num_workers, batch_x=batch_x, batch_y=batch_y
            )
    except (ImportError, RuntimeError, TypeError, OSError):
        pass
    return _tc_knn(x, y, k=k, num_workers=num_workers, batch_x=batch_x, batch_y=batch_y)"""

INTERP_IMPORT_OLD = "from torch_geometric.nn.unpool import knn_interpolate"

INTERP_IMPORT_NEW = """try:
    from torch_geometric.nn.unpool import knn_interpolate as _pyg_knn_interpolate
except Exception:  # pragma: no cover
    _pyg_knn_interpolate = None
import torch as _torch
from torch_geometric.utils import scatter as _scatter


def _sat_knn_interpolate(
    x, pos_x, pos_y, batch_x=None, batch_y=None, k=3, num_workers=1
):
    try:
        if _pyg_knn_interpolate is not None:
            return _pyg_knn_interpolate(
                x,
                pos_x,
                pos_y,
                batch_x=batch_x,
                batch_y=batch_y,
                k=k,
                num_workers=num_workers,
            )
    except (ImportError, RuntimeError, TypeError, OSError):
        pass
    with _torch.no_grad():
        assign_index = _sat_knn(
            pos_x,
            pos_y,
            k,
            batch_x=batch_x,
            batch_y=batch_y,
            num_workers=num_workers,
        )
        y_idx, x_idx = assign_index[0], assign_index[1]
        diff = pos_x[x_idx] - pos_y[y_idx]
        squared_distance = (diff * diff).sum(dim=-1, keepdim=True)
        weights = 1.0 / _torch.clamp(squared_distance, min=1e-16)
    y = _scatter(x[x_idx] * weights, y_idx, 0, pos_y.size(0), reduce="sum")
    return y / _scatter(weights, y_idx, 0, pos_y.size(0), reduce="sum")"""


def main() -> int:
    path = pathlib.Path(
        sys.argv[1]
        if len(sys.argv) > 1
        else "/home/nibio/mutable-outside-world/torch_points3d/metrics/panoptic_tracker_pointgroup_treeins.py"
    )
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0

    text = path.read_text(encoding="utf-8")
    changed = False

    if MARKER not in text:
        if IMPORT_OLD not in text:
            print(f"[WARN] knn import not found in {path}")
        else:
            text = text.replace(IMPORT_OLD, IMPORT_NEW)
            text = text.replace("assign_index = knn(", "assign_index = _sat_knn(")
            changed = True
            print(f"[INFO] patched knn fallback (torch_cluster): {path}")

    if INTERP_MARKER not in text:
        if INTERP_IMPORT_OLD not in text:
            print(f"[WARN] knn_interpolate import not found in {path}")
        else:
            text = text.replace(INTERP_IMPORT_OLD, INTERP_IMPORT_NEW)
            text = text.replace("full_pred = knn_interpolate(", "full_pred = _sat_knn_interpolate(")
            changed = True
            print(f"[INFO] patched knn_interpolate fallback: {path}")

    if changed:
        path.write_text(text, encoding="utf-8")
    elif MARKER in text and INTERP_MARKER in text:
        print(f"[INFO] already patched: {path}")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
