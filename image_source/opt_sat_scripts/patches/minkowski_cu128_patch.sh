#!/bin/bash
# Patch NVIDIA MinkowskiEngine for CUDA 12.8 + sm_120 (Blackwell).
set -euo pipefail

ME_ROOT="${1:-/tmp/MinkowskiEngine}"
cd "$ME_ROOT"

echo "[PATCH] MinkowskiEngine CUDA 12.8 / sm_120 compatibility"

# 1. Comprehensive Thrust includes for CUDA 12.x (CCCL moved symbols out of thrust root)
python3 <<'PY'
from pathlib import Path

# ME CUDA 12 build requires explicit Thrust headers (issues #601, #607, #626)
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

# 2. NVTX disable in setup.py (CUDA 12.x nvtx3 conflicts)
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

# 3. Stub conflicting nvtx headers in 3rdparty
mkdir -p src/3rdparty/cudf/detail/nvtx
cat > src/3rdparty/cudf/detail/nvtx/nvtx3.hpp <<'EOF'
#pragma once
// SAT: empty stub -- avoid nvtx3 namespace conflicts on CUDA 12.8
EOF

cat > src/3rdparty/cudf/detail/nvtx/ranges.hpp <<'EOF'
#pragma once
namespace cudf { namespace detail { namespace nvtx {
struct libcudf_domain {};
class range { public: template<typename... Args> explicit range(Args&&...) {} ~range() {} };
using thread_range = range;
} } }
#ifndef CUDF_FUNC_RANGE
#define CUDF_FUNC_RANGE()
#endif
EOF

# 4. libstdc++ __to_address ambiguity with cuda::std (CUDA 12.x + nvcc)
for HDR in /usr/include/c++/11/bits/shared_ptr_base.h; do
  if [ -f "$HDR" ]; then
    sed -i 's/auto __raw = __to_address(__r.get());/auto __raw = std::__to_address(__r.get());/g' "$HDR"
    echo "Patched $HDR (std::__to_address)"
  fi
done

echo "[PATCH] Done."
