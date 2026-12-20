#!/usr/bin/env python3
"""Ensure torch_points_kernels.points_cuda uses native .so when available."""
from __future__ import annotations

import pathlib
import site
import sys
import textwrap


STUB = textwrap.dedent(
    '''\
    """CPU fallback shim when points_cuda.so was not built (GPU ME + CPU region_grow)."""
    import numpy as np
    import torch
    import torch_points_kernels.points_cpu as _cpu
    from torch_points_kernels.knn import knn


    def furthest_point_sampling(xyz, npoint):
        return _cpu.fps(xyz.cpu(), npoint, True).to(xyz.device)


    def three_nn(unknown, known):
        idx, dist2 = knn(known.cpu(), unknown.cpu(), 3)
        return dist2.to(unknown.device), idx.to(unknown.device)


    def three_interpolate(features, idx, weight):
        out = _cpu.knn_interpolate(features.cpu(), idx.cpu(), weight.cpu())
        return out.to(features.device)


    def three_interpolate_grad(grad_out, idx, weight, m):
        out = _cpu.knn_interpolate_grad(grad_out.cpu(), idx.cpu(), weight.cpu(), m)
        return out.to(grad_out.device)


    def ball_query_dense(new_xyz, xyz, radius, nsample):
        ind, dist = _cpu.dense_ball_query(
            new_xyz.cpu(), xyz.cpu(), radius, nsample, mode=0, sorted=False
        )
        return ind.to(new_xyz.device), dist.to(new_xyz.device)


    def ball_query_partial_dense(x, y, batch_x, batch_y, radius, nsample):
        ind, dist = _cpu.batch_ball_query(
            x.cpu(), y.cpu(), batch_x.cpu(), batch_y.cpu(), radius, nsample, mode=0, sorted=False
        )
        return ind.to(x.device), dist.to(x.device)


    def instance_iou_cuda(
        instance_idx, instance_offsets, gt_instances, gt_instance_sizes, num_gt_instances, batch
    ):
        from torch_points_kernels.metrics import _instance_iou_cpu

        res = _instance_iou_cpu(
            instance_idx.cpu().numpy(),
            np.asarray(instance_offsets.cpu().numpy()),
            gt_instances.cpu().numpy(),
            gt_instance_sizes.cpu().numpy(),
            num_gt_instances.cpu().numpy(),
            batch.cpu().numpy(),
        )
        return torch.tensor(res, dtype=torch.float32, device=instance_idx.device)


    def chamfer_dist(xyz1, xyz2):
        raise NotImplementedError("chamfer_dist requires native points_cuda")


    def chamfer_dist_grad(xyz1, xyz2, idx1, idx2, grad_dist1, grad_dist2):
        raise NotImplementedError("chamfer_dist_grad requires native points_cuda")


    def gridding(*args, **kwargs):
        raise NotImplementedError("gridding requires native points_cuda")


    def gridding_grad(*args, **kwargs):
        raise NotImplementedError("gridding_grad requires native points_cuda")


    def cubic_feature_sampling(*args, **kwargs):
        raise NotImplementedError("cubic_feature_sampling requires native points_cuda")


    def cubic_feature_sampling_grad(*args, **kwargs):
        raise NotImplementedError("cubic_feature_sampling_grad requires native points_cuda")
    '''
)


def package_dir() -> pathlib.Path | None:
    for root in site.getsitepackages() + [site.getusersitepackages()]:
        pkg = pathlib.Path(root) / "torch_points_kernels"
        if pkg.is_dir():
            return pkg
    return None


def is_cpu_stub_py(path: pathlib.Path) -> bool:
    if not path.is_file():
        return False
    text = path.read_text(encoding="utf-8", errors="replace")
    return "CPU fallback shim" in text or "_cpu.dense_ball_query" in text


def has_native_points_cuda(pkg: pathlib.Path) -> bool:
    so_path = pkg / "points_cuda.so"
    return so_path.is_file() and so_path.stat().st_size > 1_000_000


def remove_stub_shadow(pkg: pathlib.Path) -> bool:
    py_path = pkg / "points_cuda.py"
    if not is_cpu_stub_py(py_path):
        return False
    py_path.unlink(missing_ok=True)
    cache = pkg / "__pycache__"
    if cache.is_dir():
        for p in cache.glob("points_cuda*"):
            p.unlink(missing_ok=True)
    print(f"Removed CPU stub shadowing native .so: {py_path}")
    return True


def install_stub(pkg: pathlib.Path) -> None:
    target = pkg / "points_cuda.py"
    target.write_text(STUB, encoding="utf-8")
    cache = pkg / "__pycache__"
    if cache.is_dir():
        for p in cache.glob("points_cuda*"):
            p.unlink(missing_ok=True)
    print(f"Installed CPU fallback module: {target}")


def main() -> int:
    pkg = package_dir()
    if pkg is None:
        print("torch_points_kernels package not found", file=sys.stderr)
        return 1

    if has_native_points_cuda(pkg):
        if remove_stub_shadow(pkg):
            print("Native points_cuda.so present; removed stale CPU stub")
        else:
            print("Native points_cuda.so present; no stub needed")
        return 0

    install_stub(pkg)
    print(
        "WARN: native points_cuda.so missing — region_grow will use slow CPU ball_query",
        file=sys.stderr,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
