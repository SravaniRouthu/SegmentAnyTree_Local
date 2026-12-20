#!/usr/bin/env python3
"""Verify torch_points_kernels has native CUDA extensions (not CPU fallback stub)."""
from __future__ import annotations

import importlib.util
import pathlib
import site
import sys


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


def verify(require_cuda: bool = True) -> int:
    pkg = package_dir()
    if pkg is None:
        print("FAIL: torch_points_kernels package not found", file=sys.stderr)
        return 1

    so_path = pkg / "points_cuda.so"
    py_path = pkg / "points_cuda.py"
    cpu_so = pkg / "points_cpu.so"

    has_native = so_path.is_file() and so_path.stat().st_size > 1_000_000
    has_stub = is_cpu_stub_py(py_path)

    print(f"package: {pkg}")
    print(f"points_cuda.so: {so_path.stat().st_size if so_path.is_file() else 'MISSING'}")
    print(f"points_cpu.so:  {cpu_so.stat().st_size if cpu_so.is_file() else 'MISSING'}")
    print(f"points_cuda.py: {'CPU stub' if has_stub else ('present' if py_path.is_file() else 'absent')}")

    if has_stub and has_native:
        print("WARN: CPU stub .py shadows native .so — remove points_cuda.py", file=sys.stderr)
        return 1

    if not has_native:
        if require_cuda:
            print(
                "FAIL: native points_cuda.so missing — region_grow uses CPU ball_query. "
                "Rebuild gpu-cu128 with build_gpu_cu128.ps1",
                file=sys.stderr,
            )
            return 1
        print("WARN: CPU-only TPK (no native points_cuda.so)")
        return 0

    spec = importlib.util.find_spec("torch_points_kernels.points_cuda")
    origin = getattr(spec, "origin", None) if spec else None
    if not origin or not origin.endswith(".so"):
        print(f"FAIL: points_cuda import origin is not .so: {origin}", file=sys.stderr)
        return 1

    patch = pathlib.Path("/opt/sat/scripts/patches/patch_region_grow_device.py")
    if patch.is_file():
        import subprocess

        subprocess.run([sys.executable, str(patch)], check=False)

    try:
        import torch
        from torch_points_kernels import region_grow

        if torch.cuda.is_available():
            device = torch.device("cuda")
            n = 64
            pos = torch.randn(n, 3, device=device)
            labels = torch.zeros(n, dtype=torch.long, device=device)
            batch = torch.zeros(n, dtype=torch.long, device=device)
            region_grow(pos, labels, batch, ignore_labels=[], nsample=8, radius=0.5, min_cluster_size=4)
            torch.cuda.synchronize()
            print("OK: native points_cuda.so; region_grow CUDA path verified")
        else:
            print("OK: native points_cuda.so (GPU runtime check skipped — no GPU in build)")
    except Exception as exc:
        print(f"FAIL: region_grow CUDA smoke: {exc!r}", file=sys.stderr)
        return 1

    return 0


if __name__ == "__main__":
    import os

    require = os.environ.get("SAT_REQUIRE_CUDA", "1") != "0"
    raise SystemExit(verify(require_cuda=require))
