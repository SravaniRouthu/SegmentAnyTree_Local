#!/usr/bin/env python3
"""Patch Trainer for flat eval.yaml configs under Hydra/OmegaConf 2.3+."""
from __future__ import annotations

import pathlib
import sys

OLD = "        return getattr(self._cfg.training, \"enable_cudnn\", True)"
NEW = "        training = self._cfg.training if OmegaConf.select(self._cfg, \"training\") is not None else self._cfg\n        return getattr(training, \"enable_cudnn\", True)"


def main() -> int:
    path = pathlib.Path(
        sys.argv[1]
        if len(sys.argv) > 1
        else "/home/nibio/mutable-outside-world/torch_points3d/trainer.py"
    )
    if not path.is_file():
        print(f"[WARN] not found: {path}")
        return 0
    text = path.read_text(encoding="utf-8")
    if NEW.splitlines()[0] in text:
        print(f"[INFO] already patched: {path}")
        return 0
    if OLD not in text:
        print(f"[WARN] enable_cudnn line not found in {path}")
        return 0
    if "from omegaconf import OmegaConf" not in text:
        text = text.replace(
            "import torch",
            "import torch\nfrom omegaconf import OmegaConf",
            1,
        )
    path.write_text(text.replace(OLD, NEW), encoding="utf-8")
    print(f"[INFO] patched Trainer.enable_cudnn: {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
