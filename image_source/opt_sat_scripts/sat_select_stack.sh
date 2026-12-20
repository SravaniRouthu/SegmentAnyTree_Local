#!/usr/bin/env bash
# Select PyTorch/CUDA stack by GPU compute capability (universal image).
# Exports SAT_ACTIVE_STACK (cu128 | cu124) and activates cu124 venv when needed.
#
# sm_120+ (compute major >= 12) -> cu128 (default system Python)
# sm_80-89 (compute major == 8) -> cu124 venv at /opt/sat/venvs/cu124
# no GPU / forced CPU            -> cu128 with CUDA hidden (ME CPU path)

SAT_CU124_VENV="${SAT_CU124_VENV:-/opt/sat/venvs/cu124}"
STACK_FILE="${SAT_STACK_FILE:-/tmp/sat_stack_selection.txt}"

_detect_compute_major() {
    local cap major
    cap="$(nvidia-smi --query-gpu=compute_cap --format=csv,noheader 2>/dev/null | head -1 | tr -d '[:space:]')"
    if [ -z "$cap" ] || [ "$cap" = "N/A" ]; then
        echo "none"
        return
    fi
    major="${cap%%.*}"
    echo "$major"
}

_select_stack_name() {
    local requested="${SAT_STACK:-auto}"
    local major

    if [ "${SAT_FORCE_CPU:-0}" = "1" ]; then
        echo "cu128"
        return
    fi
    if [ -n "${CUDA_VISIBLE_DEVICES+x}" ] && [ -z "$CUDA_VISIBLE_DEVICES" ]; then
        echo "cu128"
        return
    fi

    case "$requested" in
        cu128|cu124)
            echo "$requested"
            return
            ;;
        auto)
            ;;
        *)
            echo "[WARN] Unknown SAT_STACK=$requested; using auto" >&2
            ;;
    esac

    major="$(_detect_compute_major)"
    case "$major" in
        none)
            echo "cu128"
            ;;
        12|13|14)
            echo "cu128"
            ;;
        8)
            echo "cu124"
            ;;
        6|7)
            # Pascal / Volta / pre-Ampere (e.g. GTX 1080 Ti sm_61) — not in cu128/cu124 ME builds
            export SAT_FORCE_CPU=1
            export SAT_GPU_UNSUPPORTED=1
            echo "[WARN] GPU compute ${major}.x (e.g. GTX 1080 Ti) is not supported by this image." >&2
            echo "[WARN] MinkowskiEngine is built for sm_80+ (Ampere/Ada) or sm_120+ (Blackwell). Using CPU." >&2
            echo "cu128"
            ;;
        9|10|11)
            echo "cu128"
            ;;
        *)
            echo "cu128"
            ;;
    esac
}

_apply_stack() {
    local stack="$1"

    case "$stack" in
        cu124)
            if [ -f "${SAT_CU124_VENV}/bin/activate" ]; then
                # shellcheck source=/dev/null
                source "${SAT_CU124_VENV}/bin/activate"
                export SAT_ACTIVE_STACK=cu124
                echo "[STACK] cu124 (Ampere/Ada sm_80-sm_89) via ${SAT_CU124_VENV}"
            else
                export SAT_ACTIVE_STACK=cu128
                echo "[WARN] cu124 venv missing at ${SAT_CU124_VENV}; falling back to cu128" >&2
            fi
            ;;
        cu128|*)
            export SAT_ACTIVE_STACK=cu128
            echo "[STACK] cu128 (Blackwell+ sm_120+ or CPU fallback)"
            ;;
    esac

    if [ "${SAT_FORCE_CPU:-0}" = "1" ] || { [ -n "${CUDA_VISIBLE_DEVICES+x}" ] && [ -z "$CUDA_VISIBLE_DEVICES" ]; }; then
        export CUDA_VISIBLE_DEVICES=""
        export DEVICE=cpu
        echo "[STACK] CPU mode (CUDA hidden)"
    fi

    printf '%s\n' "$SAT_ACTIVE_STACK" > "$STACK_FILE"
}

_stack="$(_select_stack_name)"
_apply_stack "$_stack"
