#!/usr/bin/env python3
"""Patch run_checkpointed.sh to honor arg 4 / SAT_CHECKPOINT_DIR (legacy /scratch paths in old images)."""
from __future__ import annotations

import pathlib
import sys

DEFAULT_APP = "/home/nibio/mutable-outside-world"
NEW_ASSIGN = 'CHECKPOINT_DIR="${4:-${SAT_CHECKPOINT_DIR:-${1%/}/checkpoints}}"'
OLD_ASSIGN = 'CHECKPOINT_DIR="/scratch/rs3234/checkpoints"'
LEGACY_PATH = "/scratch/rs3234/checkpoints"


def main() -> int:
    target = sys.argv[1] if len(sys.argv) > 1 else f"{DEFAULT_APP}/run_checkpointed.sh"
    path = pathlib.Path(target)
    if path.is_dir():
        path = path / "run_checkpointed.sh"
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0

    text = path.read_text(encoding="utf-8")
    if NEW_ASSIGN in text:
        print(f"[INFO] already patched: {path}")
        return 0

    if OLD_ASSIGN in text:
        text = text.replace(OLD_ASSIGN, NEW_ASSIGN)
    elif LEGACY_PATH in text:
        lines = []
        for line in text.splitlines():
            stripped = line.strip()
            if stripped.startswith("CHECKPOINT_DIR=") or stripped.startswith("export CHECKPOINT_DIR="):
                if stripped.startswith("export "):
                    lines.append("export " + NEW_ASSIGN)
                else:
                    lines.append(NEW_ASSIGN)
            else:
                lines.append(line.replace(LEGACY_PATH, "${CHECKPOINT_DIR}"))
        text = "\n".join(lines)
        if not text.endswith("\n"):
            text += "\n"
    else:
        print(f"[INFO] no legacy checkpoint path in: {path}")
        return 0

    path.write_text(text, encoding="utf-8")
    print(f"[INFO] patched checkpoint dir: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
