#!/bin/bash
# Patch NVIDIA MinkowskiEngine for CUDA 12.4 + PyTorch 2.x (Ampere / Ada sm_80-89).
set -euo pipefail

ME_ROOT="${1:-/tmp/MinkowskiEngine}"
cd "$ME_ROOT"

echo "[PATCH] MinkowskiEngine CUDA 12.4 / PyTorch 2.x compatibility"

# 0. Thrust includes for CUDA 12.x (CCCL moved symbols; thrust::device needs execution_policy.h)
python3 <<'PY'
from pathlib import Path

THRUST_HEADERS = [
    "#include <thrust/execution_policy.h>",
    "#include <thrust/sort.h>",
    "#include <thrust/reduce.h>",
    "#include <thrust/remove.h>",
    "#include <thrust/unique.h>",
    "#include <thrust/count.h>",
    "#include <thrust/copy.h>",
]

def inject_includes(path: Path) -> None:
    text = path.read_text(encoding="utf-8", errors="replace")
    if "thrust::" not in text and "thrust/" not in text:
        return
    missing = [h for h in THRUST_HEADERS if h not in text]
    if not missing:
        return
    lines = text.splitlines(keepends=True)
    insert_at = 0
    for i, line in enumerate(lines):
        if line.strip().startswith("#include"):
            insert_at = i + 1
        elif insert_at > 0 and not line.strip().startswith("#include"):
            break
    block = "".join(m + "\n" for m in missing)
    lines.insert(insert_at, block)
    path.write_text("".join(lines), encoding="utf-8")
    print(f"Patched {path}: added {len(missing)} thrust includes")

for pattern in ("src/**/*.cu", "src/**/*.cuh", "src/**/*.hpp", "src/**/*.h"):
    for p in Path(".").glob(pattern):
        inject_includes(p)
PY

# 1. AT_CHECK / AT_ASSERTM -> TORCH_CHECK (removed in PyTorch 2.x)
find . \( -name "*.cpp" -o -name "*.cu" -o -name "*.cuh" \) -print0 | \
    xargs -0 sed -i \
        -e 's/AT_CHECK(/TORCH_CHECK(/g' \
        -e 's/AT_ASSERTM(/TORCH_CHECK(/g'
echo "AT_CHECK -> TORCH_CHECK"

# 2. Remove legacy THC includes (gone in PyTorch 2.x)
find . \( -name "*.cpp" -o -name "*.cu" \) -print0 | \
    xargs -0 sed -i \
        -e '/THCState/d' \
        -e '/THCudaCheck/d' \
        -e '/THC\.h/d' \
        -e '/#include.*THC/d'
echo "THC includes removed"

# 3. cusparse API stubs (CUDA 12 removed some non-generic entry points)
if ls src/3rdparty/*.cpp >/dev/null 2>&1; then
    sed -i \
        -e 's/cusparseSetMatType/\/\/ cusparseSetMatType/g' \
        -e 's/cusparseSetMatIndexBase/\/\/ cusparseSetMatIndexBase/g' \
        src/3rdparty/*.cpp 2>/dev/null || true
    echo "cusparse stubs applied"
fi

# 4. NVTX disable in setup.py
python3 <<'PY'
import pathlib, re
p = pathlib.Path("setup.py")
t = p.read_text()
t = re.sub(r"[ \t]*define_macros=\[.*NVTX_DISABLE.*\],?\n", "", t)
if 'define_macros=[("NVTX_DISABLE", None)]' not in t:
    t = re.sub(
        r"([ \t]*sources=.*BIND_FILES.*\n)",
        lambda m: m.group(0) + '        define_macros=[("NVTX_DISABLE", None)],\n',
        t,
        count=1,
    )
p.write_text(t)
print("NVTX_DISABLE patch applied")
PY

# 5. Avoid numpy.distutils in setup.py (broken in numpy >= 1.23)
if [ -f setup.py ]; then
    sed -i \
        -e 's/from numpy.distutils.misc_util import/from distutils.core import/g' \
        setup.py 2>/dev/null || true
    echo "numpy.distutils workaround applied"
fi

# 6. libstdc++ __to_address ambiguity with cuda::std (CUDA 12.x + nvcc)
for HDR in /usr/include/c++/11/bits/shared_ptr_base.h; do
  if [ -f "$HDR" ]; then
    sed -i 's/auto __raw = __to_address(__r.get());/auto __raw = std::__to_address(__r.get());/g' "$HDR"
    echo "Patched $HDR (std::__to_address)"
  fi
done

echo "[PATCH] Done."
