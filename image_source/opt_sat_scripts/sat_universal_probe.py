#!/usr/bin/env python3
"""
SegmentAnyTree + MinkowskiEngine universal compatibility probe.

Checks (in order):
  1. System / NVIDIA driver
  2. PyTorch CUDA + basic matmul
  3. MinkowskiEngine import
  4. MinkowskiEngine SparseTensor smoke test (CPU always; CUDA when available)
  5. SAT config / checkpoint paths

Writes:
  SAT_BACKEND_DECISION -> cuda | cpu   (default: /tmp/sat_backend_decision.txt)
  SAT_PROBE_REPORT     -> JSON       (default: /tmp/sat_gpu_probe_report.json)

Always exits 0 so pipelines never break on probe failure.
"""

from __future__ import annotations

import json
import os
import platform
import subprocess
import sys
import traceback
from pathlib import Path
from typing import Any, Dict

DECISION_FILE = os.environ.get("SAT_BACKEND_DECISION", "/tmp/sat_backend_decision.txt")
REPORT_FILE = os.environ.get("SAT_PROBE_REPORT", "/tmp/sat_gpu_probe_report.json")
SAT_APP_ROOT = os.environ.get("SAT_APP_ROOT", "/home/nibio/mutable-outside-world")


def run_cmd(cmd: str, timeout: int = 30) -> str:
    try:
        out = subprocess.check_output(
            cmd, shell=True, stderr=subprocess.STDOUT, text=True, timeout=timeout
        )
        return out.strip()
    except Exception as exc:
        return f"ERROR: {exc!r}"


def system_info() -> Dict[str, Any]:
    return {
        "python": sys.version,
        "executable": sys.executable,
        "platform": platform.platform(),
        "cwd": os.getcwd(),
        "sat_app_root": SAT_APP_ROOT,
        "sat_app_exists": Path(SAT_APP_ROOT).is_dir(),
    }


def gpu_info() -> Dict[str, Any]:
    return {
        "nvidia_smi": run_cmd(
            "nvidia-smi --query-gpu=index,name,compute_cap,driver_version,memory.total "
            "--format=csv,noheader 2>/dev/null || true"
        ),
        "nvcc": run_cmd("nvcc --version 2>/dev/null || true"),
        "cuda_visible_devices": os.environ.get("CUDA_VISIBLE_DEVICES", "(unset)"),
        "device_env": os.environ.get("DEVICE", "(unset)"),
        "torch_cuda_arch_list": os.environ.get("TORCH_CUDA_ARCH_LIST", "(unset)"),
    }


def probe_torch() -> Dict[str, Any]:
    result: Dict[str, Any] = {
        "ok": False,
        "version": None,
        "cuda_version": None,
        "cuda_available": False,
        "device_count": 0,
        "devices": [],
        "matmul_ok": False,
        "error": None,
    }
    try:
        import torch

        result["version"] = torch.__version__
        result["cuda_version"] = torch.version.cuda
        result["cuda_available"] = torch.cuda.is_available()
        result["device_count"] = torch.cuda.device_count()

        for idx in range(result["device_count"]):
            props = torch.cuda.get_device_properties(idx)
            result["devices"].append(
                {
                    "index": idx,
                    "name": torch.cuda.get_device_name(idx),
                    "compute_capability": f"{props.major}.{props.minor}",
                    "sm": f"sm_{props.major}{props.minor}",
                    "memory_gb": round(props.total_memory / 1024**3, 2),
                }
            )

        if result["cuda_available"]:
            x = torch.ones((8, 8), device="cuda")
            y = x @ x
            torch.cuda.synchronize()
            result["matmul_value"] = float(y[0, 0].item())
            result["matmul_ok"] = True

        result["ok"] = True
    except Exception as exc:
        result["error"] = repr(exc)
        result["traceback"] = traceback.format_exc()

    return result


def probe_minkowski() -> Dict[str, Any]:
    result: Dict[str, Any] = {
        "import_ok": False,
        "version": None,
        "cpu_sparse_tensor_ok": False,
        "cuda_sparse_tensor_ok": False,
        "error": None,
    }
    try:
        import torch
        import MinkowskiEngine as ME

        result["import_ok"] = True
        result["version"] = getattr(ME, "__version__", "unknown")

        coords_cpu = torch.IntTensor([[0, 0, 0, 0], [0, 1, 1, 1], [0, 2, 2, 2]])
        feats_cpu = torch.FloatTensor([[1.0], [2.0], [3.0]])
        st_cpu = ME.SparseTensor(features=feats_cpu, coordinates=coords_cpu)
        result["cpu_sparse_tensor_ok"] = float(st_cpu.F.sum().item()) == 6.0

        if torch.cuda.is_available():
            coords = coords_cpu.cuda()
            feats = feats_cpu.cuda()
            st = ME.SparseTensor(features=feats, coordinates=coords)
            val = float(st.F.sum().item())
            torch.cuda.synchronize()
            result["cuda_sparse_tensor_value"] = val
            result["cuda_sparse_tensor_ok"] = val == 6.0

    except Exception as exc:
        result["error"] = repr(exc)
        result["traceback"] = traceback.format_exc()

    return result


def probe_sat_cpu_path() -> Dict[str, Any]:
    result: Dict[str, Any] = {
        "eval_yaml_exists": False,
        "eval_cuda_setting": None,
        "trainer_would_use": None,
        "checkpoint_dir_exists": False,
        "pipeline_scripts": {},
        "notes": [],
    }

    app = Path(SAT_APP_ROOT)
    for name in (
        "run_checkpointed.sh",
        "process_single_file.sh",
        "run_inference.sh",
        "eval.py",
    ):
        p = app / name
        result["pipeline_scripts"][name] = p.is_file()

    eval_yaml = app / "conf" / "eval.yaml"
    if eval_yaml.is_file():
        result["eval_yaml_exists"] = True
        for line in eval_yaml.read_text(encoding="utf-8", errors="replace").splitlines():
            if line.strip().startswith("cuda:"):
                result["eval_cuda_setting"] = line.strip()
                break

    result["checkpoint_dir_exists"] = (app / "model_file").is_dir()

    import torch

    cuda_cfg = 0
    if result["eval_cuda_setting"]:
        try:
            cuda_cfg = int(result["eval_cuda_setting"].split(":", 1)[1].strip())
        except ValueError:
            cuda_cfg = 0

    if cuda_cfg > -1 and torch.cuda.is_available():
        result["trainer_would_use"] = f"cuda:{cuda_cfg}"
    else:
        result["trainer_would_use"] = "cpu"

    result["notes"] = [
        "LAZ -> run_checkpointed.sh -> process_single_file.sh -> run_inference.sh",
        "run_inference.sh: UTM normalize -> eval.py -> Trainer -> PointGroup + Minkowski UNet",
        "Device: Trainer uses cuda if cfg.training.cuda > -1 AND torch.cuda.is_available()",
        "Force CPU: export CUDA_VISIBLE_DEVICES=''",
        "GPU gate: MinkowskiEngine must be compiled for target SM at Docker build (TORCH_CUDA_ARCH_LIST)",
        "Universal image selects cu128/cu124 stack by SM before this probe runs",
    ]
    return result


def decide_backend(torch_info: Dict[str, Any], me_info: Dict[str, Any]) -> str:
    if (
        torch_info.get("cuda_available")
        and torch_info.get("matmul_ok")
        and me_info.get("import_ok")
        and me_info.get("cuda_sparse_tensor_ok")
    ):
        return "cuda"
    return "cpu"


def main() -> int:
    stack_file = Path(os.environ.get("SAT_STACK_FILE", "/tmp/sat_stack_selection.txt"))
    active_stack = (
        stack_file.read_text(encoding="utf-8").strip()
        if stack_file.is_file()
        else os.environ.get("SAT_ACTIVE_STACK", "cu128")
    )

    report: Dict[str, Any] = {
        "system": system_info(),
        "gpu": gpu_info(),
        "active_stack": active_stack,
        "torch": probe_torch(),
        "minkowski": probe_minkowski(),
    }
    report["sat_cpu_path"] = probe_sat_cpu_path()
    report["recommended_backend"] = decide_backend(report["torch"], report["minkowski"])

    Path(DECISION_FILE).write_text(report["recommended_backend"] + "\n", encoding="utf-8")
    Path(REPORT_FILE).write_text(json.dumps(report, indent=2), encoding="utf-8")

    print("=" * 72)
    print("SAT UNIVERSAL PROBE")
    print("=" * 72)
    print(f"Recommended backend : {report['recommended_backend']}")
    print(f"Decision file       : {DECISION_FILE}")
    print(f"Report file         : {REPORT_FILE}")
    print("-" * 72)
    print(json.dumps(report, indent=2))
    print("=" * 72)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
