#!/bin/bash
# Patch torch-points-kernels for CUDA 12.x / sm_120 (replace hardcoded sm_35).
set -euo pipefail
cd "${1:-/tmp/tpk}"

python3 <<'PY'
from pathlib import Path

p = Path("setup.py")
text = p.read_text()
old = 'nvcc_flags += ["-arch=sm_35", "--expt-relaxed-constexpr", "-O2"]'
new = '''arch_list = os.environ.get("TORCH_CUDA_ARCH_LIST", "12.0").split(";")
        for arch_entry in arch_list:
            arch_entry = arch_entry.strip()
            if not arch_entry:
                continue
            add_ptx = "+PTX" in arch_entry.upper()
            arch = arch_entry.split("+")[0].strip().replace(".", "")
            nvcc_flags += [f"-gencode=arch=compute_{arch},code=sm_{arch}"]
            if add_ptx:
                nvcc_flags += [f"-gencode=arch=compute_{arch},code=compute_{arch}"]
        nvcc_flags += ["--expt-relaxed-constexpr", "-O2"]'''

if old not in text:
    if "sm_35" in text:
        text = text.replace('"-arch=sm_35"', 'f"-gencode=arch=compute_{arch},code=sm_{arch}"')
        if "arch_list = os.environ" not in text:
            text = text.replace(
                "nvcc_flags = [] if nvcc_flags == \"\" else nvcc_flags.split(\" \")",
                "nvcc_flags = [] if nvcc_flags == \"\" else nvcc_flags.split(\" \")\n"
                "        arch_list = os.environ.get(\"TORCH_CUDA_ARCH_LIST\", \"12.0\").split(\";\")\n"
                "        for arch_entry in arch_list:\n"
                "            arch_entry = arch_entry.strip()\n"
                "            if not arch_entry:\n"
                "                continue\n"
                "            add_ptx = \"+PTX\" in arch_entry.upper()\n"
                "            arch = arch_entry.split(\"+\")[0].strip().replace(\".\", \"\")\n"
                "            nvcc_flags += [f\"-gencode=arch=compute_{arch},code=sm_{arch}\"]\n"
                "            if add_ptx:\n"
                "                nvcc_flags += [f\"-gencode=arch=compute_{arch},code=compute_{arch}\"]",
            )
    else:
        print("setup.py already patched or unexpected format")
        raise SystemExit(0)
else:
    text = text.replace(old, new)
p.write_text(text)
print("Patched torch-points-kernels setup.py (sm_35 -> TORCH_CUDA_ARCH_LIST)")
PY

sed -i -e "s/'-fPIC'/\"-fPIC\"/g" setup.py
echo "[PATCH] torch-points-kernels done."
