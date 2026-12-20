#!/usr/bin/env python3
"""Fix eval.yaml for Hydra 1.3+ default composition."""
from __future__ import annotations

import pathlib
import sys



def apply_gpu_eval_tuning(text: str) -> tuple[str, bool]:
    changed = False
    for old, new in (
        ("precompute_multi_scale: false", "precompute_multi_scale: true"),
        ("shuffle: true", "shuffle: false"),
        ("enable_cudnn: true", "enable_cudnn: false"),
    ):
        if old in text:
            text = text.replace(old, new)
            changed = True
    
    return text, changed
def patch_eval_yaml(path: pathlib.Path) -> None:
    text = path.read_text(encoding="utf-8")
    changed = False
    if "pretty_print:" not in text:
        text = text.replace("defaults:", "pretty_print: false\ndefaults:", 1)
        changed = True
    if "debugging:" not in text:
        text = text.replace(
            "pretty_print: false\n",
            "pretty_print: false\ndebugging:\n  profiling: false\n  num_batches: 50\n",
            1,
        )
        if "debugging:" not in text:
            text = text.replace("defaults:", "debugging:\n  profiling: false\n  num_batches: 50\ndefaults:", 1)
        changed = True
    elif "num_batches:" not in text.split("debugging:")[1].split("\n\n")[0]:
        text = text.replace(
            "debugging:\n  profiling: false\n",
            "debugging:\n  profiling: false\n  num_batches: 50\n",
            1,
        )
        changed = True
    if "shuffle:" not in text:
        if "batch_size:" in text:
            text = text.replace("batch_size:", "shuffle: true\nbatch_size:", 1)
        else:
            text = text.replace("pretty_print: false\n", "pretty_print: false\nshuffle: true\n", 1)
        changed = True
        text = text.replace(
            "defaults: \n  - visualization: eval",
            "defaults:\n  - _self_\n  - visualization: eval",
        )
        if "- _self_" not in text:
            text = text.replace("defaults:\n  - visualization: eval",
                                "defaults:\n  - _self_\n  - visualization: eval")
        changed = True
    text, gpu_changed = apply_gpu_eval_tuning(text)
    changed = changed or gpu_changed
    if changed:
        path.write_text(text, encoding="utf-8")
        print(f"[INFO] patched eval.yaml for Hydra 1.3+: {path}")
    else:
        print(f"[INFO] eval.yaml already Hydra-ready: {path}")


def main() -> int:
    if len(sys.argv) < 2:
        print("usage: patch_eval_yaml_hydra.py EVAL_YAML", file=sys.stderr)
        return 1
    path = pathlib.Path(sys.argv[1])
    if not path.is_file():
        print(f"[WARN] not found: {path}", file=sys.stderr)
        return 0
    patch_eval_yaml(path)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
