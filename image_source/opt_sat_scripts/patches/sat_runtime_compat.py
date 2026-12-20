#!/usr/bin/env python3
"""
SegmentAnyTree runtime compatibility shims.

Import or set as PYTHONSTARTUP before running eval.py / Trainer.

Patches:
  - torch.load: add weights_only=False only when torch >= 2.0
  - torch_geometric: stub for future checkpoint key remapping
"""

from __future__ import annotations

import sys
from typing import Any, Callable, Dict, Optional


def _parse_torch_major_minor(version: str) -> tuple[int, int]:
    base = version.split("+")[0].strip()
    parts = base.split(".")
    major = int(parts[0]) if len(parts) > 0 and parts[0].isdigit() else 0
    minor = int(parts[1]) if len(parts) > 1 and parts[1].isdigit() else 0
    return major, minor


def apply_torch_load_patch() -> None:
    import torch

    major, minor = _parse_torch_major_minor(torch.__version__)
    if (major, minor) < (2, 0):
        print(
            "[SAT RUNTIME COMPAT] torch.load weights_only skipped (torch<2.0)",
            file=sys.stderr,
        )
        return

    original_load: Callable[..., Any] = torch.load

    def patched_load(*args: Any, **kwargs: Any) -> Any:
        if "weights_only" not in kwargs:
            kwargs["weights_only"] = False
        return original_load(*args, **kwargs)

    torch.load = patched_load  # type: ignore[method-assign]
    print(
        "[SAT RUNTIME COMPAT] torch.load weights_only=False enabled",
        file=sys.stderr,
    )


# PyG checkpoint keys that may differ across torch-geometric versions.
_PYG_KEY_ALIASES: Dict[str, str] = {
    # "old_key": "new_key",
}


def _remap_pyg_state_dict(state: Dict[str, Any]) -> Dict[str, Any]:
    if not _PYG_KEY_ALIASES:
        return state
    out: Dict[str, Any] = {}
    for key, value in state.items():
        out[_PYG_KEY_ALIASES.get(key, key)] = value
    return out


def apply_pyg_keys_patch() -> None:
    """Stub: hook for torch_geometric checkpoint key normalization."""
    try:
        import torch_geometric  # noqa: F401
    except ImportError:
        print(
            "[SAT RUNTIME COMPAT] PyG keys patch skipped (torch_geometric missing)",
            file=sys.stderr,
        )
        return

    if not _PYG_KEY_ALIASES:
        print(
            "[SAT RUNTIME COMPAT] PyG keys patch registered (no aliases yet)",
            file=sys.stderr,
        )
        return

    print(
        "[SAT RUNTIME COMPAT] PyG keys patch active",
        file=sys.stderr,
    )


_APP_ROOT = "/home/nibio/mutable-outside-world"
_WRITABLE_REDIRECTS = (
    f"{_APP_ROOT}/processed_data_ready_for_training_sparse_1000_500_100_10",
    f"{_APP_ROOT}/processed_data_full",
)


def _sat_writable_root() -> str:
    import os

    return os.environ.get("SAT_WRITABLE_ROOT", "/tmp/sat_writable")


def _redirect_app_write_path(path: str) -> str:
    import os

    p = os.path.normpath(str(path))
    for prefix in _WRITABLE_REDIRECTS:
        if p == prefix or p.startswith(prefix + os.sep):
            rel = os.path.relpath(p, _APP_ROOT)
            return os.path.join(_sat_writable_root(), rel)
    if p.startswith(_APP_ROOT + os.sep):
        rel = os.path.relpath(p, _APP_ROOT)
        return os.path.join(_sat_writable_root(), rel)
    return p


def apply_os_makedirs_redirect() -> None:
    """Redirect makedirs under read-only app tree to /tmp/sat_writable (CyVerse UID 1000)."""
    import os

    if getattr(os.makedirs, "_sat_patched", False):
        return

    original_makedirs = os.makedirs

    def patched_makedirs(name, mode=0o777, exist_ok=False):  # type: ignore[no-untyped-def]
        target = _redirect_app_write_path(name)
        if target != name:
            print(
                f"[SAT RUNTIME COMPAT] makedirs redirect: {name} -> {target}",
                file=sys.stderr,
            )
        return original_makedirs(target, mode=mode, exist_ok=exist_ok)

    patched_makedirs._sat_patched = True  # type: ignore[attr-defined]
    os.makedirs = patched_makedirs  # type: ignore[assignment]
    print("[SAT RUNTIME COMPAT] os.makedirs app-tree redirect enabled", file=sys.stderr)


def apply_base_dataset_dataroot_patch() -> None:
    """Monkey-patch BaseDataset when bake-time patch is missing (old CyVerse images)."""
    try:
        from torch_points3d.datasets.base_dataset import BaseDataset
    except ImportError:
        print(
            "[SAT RUNTIME COMPAT] BaseDataset dataroot patch skipped (import failed)",
            file=sys.stderr,
        )
        return

    if getattr(BaseDataset.__init__, "_sat_dataroot_patched", False):
        return

    import inspect
    import os

    try:
        source = inspect.getsource(BaseDataset.__init__)
    except (OSError, TypeError):
        source = ""
    if "SAT_EVAL_DATAROOT" in source:
        print(
            "[SAT RUNTIME COMPAT] BaseDataset dataroot patch already baked",
            file=sys.stderr,
        )
        return

    original_init = BaseDataset.__init__

    def patched_init(self, dataset_opt):  # type: ignore[no-untyped-def]
        _sat_dataroot = os.environ.get("SAT_EVAL_DATAROOT")
        if _sat_dataroot:
            dataset_opt.dataroot = _sat_dataroot
        elif str(getattr(dataset_opt, "dataroot", "")).startswith(_APP_ROOT):
            _writable = os.path.join(_sat_writable_root(), "eval_dataroot")
            os.makedirs(_writable, exist_ok=True)
            dataset_opt.dataroot = _writable
        return original_init(self, dataset_opt)

    patched_init._sat_dataroot_patched = True  # type: ignore[attr-defined]
    BaseDataset.__init__ = patched_init  # type: ignore[method-assign]
    print(
        "[SAT RUNTIME COMPAT] BaseDataset dataroot redirect monkey-patch enabled",
        file=sys.stderr,
    )


def apply_visdom_stub() -> None:
    """torchnet imports visdom; SAT inference does not use Visdom logging."""
    if "visdom" in sys.modules:
        return
    import types

    visdom = types.ModuleType("visdom")

    class Visdom:
        def __init__(self, *args: Any, **kwargs: Any) -> None:
            pass

        def line(self, *args: Any, **kwargs: Any) -> None:
            pass

        def scatter(self, *args: Any, **kwargs: Any) -> None:
            pass

        def image(self, *args: Any, **kwargs: Any) -> None:
            pass

        def text(self, *args: Any, **kwargs: Any) -> None:
            pass

        def close(self, *args: Any, **kwargs: Any) -> None:
            pass

    visdom.Visdom = Visdom
    sys.modules["visdom"] = visdom
    print("[SAT RUNTIME COMPAT] visdom stub installed", file=sys.stderr)


def apply_all() -> None:
    apply_os_makedirs_redirect()
    apply_base_dataset_dataroot_patch()
    apply_visdom_stub()
    apply_torch_load_patch()
    apply_pyg_keys_patch()


# PYTHONSTARTUP and direct execution both run patches at import time.
apply_all()
