#!/usr/bin/env python3
"""Patch run_inference.sh for Hydra 1.3+ (Py3.10 gpu-cu128)."""
from __future__ import annotations

import pathlib
import sys

OLD = 'python3 eval.py --config-name "$DEST_DIR/eval.yaml"'
NEW = '''for _sub in visualization training debugging models data task lr_scheduler hydra; do
    if [ -e "$SCRIPT_DIR/conf/$_sub" ]; then cp -r "$SCRIPT_DIR/conf/$_sub" "$DEST_DIR/"; fi
done
python3 /opt/sat/scripts/patches/patch_eval_yaml_hydra.py "$DEST_DIR/eval.yaml"
python3 eval.py --config-path="$DEST_DIR" --config-name=eval'''


def main() -> int:
    path = pathlib.Path(
        sys.argv[1] if len(sys.argv) > 1 else "/home/nibio/mutable-outside-world/run_inference.sh"
    )
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    eval_patch = 'python3 /opt/sat/scripts/patches/patch_eval_yaml_hydra.py "$DEST_DIR/eval.yaml"'
    if eval_patch not in text and 'config-path="$DEST_DIR"' in text:
        needle = 'python3 eval.py --config-path="$DEST_DIR" --config-name=eval'
        if needle in text:
            text = text.replace(
                needle,
                f'{eval_patch}\n{needle}',
            )
            path.write_text(text, encoding="utf-8")
            print(f"[INFO] upgraded Hydra patch (eval.yaml step): {path}")
            return 0
    if NEW.splitlines()[0] in text and "training debugging" in text:
        print(f"[INFO] already patched: {path}")
        return 0
    if 'cp -r "$SCRIPT_DIR/conf/visualization" "$DEST_DIR/"' in text:
        text = text.replace(
            'cp -r "$SCRIPT_DIR/conf/visualization" "$DEST_DIR/"',
            '''for _sub in visualization training debugging models data task lr_scheduler hydra; do
    if [ -e "$SCRIPT_DIR/conf/$_sub" ]; then cp -r "$SCRIPT_DIR/conf/$_sub" "$DEST_DIR/"; fi
done''',
        )
        path.write_text(text, encoding="utf-8")
        print(f"[INFO] upgraded Hydra patch (full conf dirs): {path}")
        return 0
    if NEW.splitlines()[0] in text or 'config-path="$DEST_DIR"' in text:
        print(f"[INFO] already patched: {path}")
        return 0
    if OLD not in text:
        print(f"[WARN] expected eval.py line not found in {path}")
        return 0
    path.write_text(text.replace(OLD, NEW), encoding="utf-8")
    print(f"[INFO] patched run_inference.sh for Hydra 1.3+: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
