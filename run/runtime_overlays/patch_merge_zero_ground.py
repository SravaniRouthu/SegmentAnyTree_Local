#!/usr/bin/env python3
"""CRITICAL overlay: PredInstance=0 wherever PredSemantic is not tree.

Rainbow ground bug: KNN/outer-join merge leaves tree IDs on PredSemantic==0.
Enforce at merge time (and again in save() right before LAZ write):

  PredSemantic != tree  =>  PredInstance = 0
  PredInstance >= 999999 => 0

Patches:
  merge_pt_ss_is.py
  merge_pt_ss_is_knn.py
"""
from __future__ import annotations

import argparse
import pathlib
import sys

MARKER = "SAT-FIX PredInstance ground filter"
SAVE_MARKER = "SAT-FIX PredInstance ground filter (save)"
DEFAULTS = [
    pathlib.Path("/home/nibio/mutable-outside-world/nibio_inference/merge_pt_ss_is.py"),
    pathlib.Path("/home/nibio/mutable-outside-world/nibio_inference/merge_pt_ss_is_knn.py"),
]

ANCHOR = "merged_df['PredInstance'] = merged_df['PredInstance'].fillna(0)"

FILTER_BLOCK = """
        # {marker}: non-tree / sentinel must not keep tree IDs
        import os as _sat_os_g
        _tree_sem = int(_sat_os_g.environ.get("SAT_TREE_SEMANTIC", "1"))
        _sentinel = int(_sat_os_g.environ.get("SAT_INSTANCE_SENTINEL", "999999"))
        if "PredSemantic" in merged_df.columns and "PredInstance" in merged_df.columns:
            _sem = merged_df["PredSemantic"]
            try:
                _sem = _sem.fillna(-999).astype(int)
            except Exception:
                pass
            merged_df.loc[_sem != _tree_sem, "PredInstance"] = 0
            merged_df.loc[merged_df["PredInstance"] >= _sentinel, "PredInstance"] = 0
            merged_df.loc[merged_df["PredInstance"] < 0, "PredInstance"] = 0
""".replace("{marker}", MARKER)

INJECT = (
    "merged_df['PredInstance'] = merged_df['PredInstance'].fillna(0)\n"
    + FILTER_BLOCK
)

SAVE_ANCHOR = "        pandas_to_las("
SAVE_INJECT = f"""        # {SAVE_MARKER}: belt-and-suspenders before LAZ write
        if "PredSemantic" in merged_df.columns and "PredInstance" in merged_df.columns:
            import os as _sat_os_gs
            _tree_sem = int(_sat_os_gs.environ.get("SAT_TREE_SEMANTIC", "1"))
            _sentinel = int(_sat_os_gs.environ.get("SAT_INSTANCE_SENTINEL", "999999"))
            _sem = merged_df["PredSemantic"]
            try:
                _sem = _sem.fillna(-999).astype(int)
            except Exception:
                pass
            merged_df.loc[_sem != _tree_sem, "PredInstance"] = 0
            merged_df.loc[merged_df["PredInstance"] >= _sentinel, "PredInstance"] = 0
            merged_df.loc[merged_df["PredInstance"] < 0, "PredInstance"] = 0

        pandas_to_las("""


def patch_file(path: pathlib.Path) -> bool:
    if not path.is_file():
        print(f"[WARN] missing: {path}")
        return False
    text = path.read_text(encoding="utf-8")
    changed = False

    if MARKER in text:
        print(f"[INFO] merge() already patched: {path}")
    elif ANCHOR in text:
        text = text.replace(ANCHOR, INJECT, 1)
        changed = True
        print(f"[INFO] patched merge() ground filter: {path}")
    else:
        alt = "        return merged_df"
        if "def merge" in text and alt in text:
            knn_fix = f"""
        # {MARKER}: ensure instance columns are present and ground-cleaned
        if "preds_semantic_segmentation" in merged_df.columns:
            merged_df.rename(columns={{"preds_semantic_segmentation": "PredSemantic"}}, inplace=True)
        if "preds_instance_segmentation" in merged_df.columns:
            merged_df.rename(columns={{"preds_instance_segmentation": "PredInstance"}}, inplace=True)
        if "PredInstance" in merged_df.columns:
            merged_df["PredInstance"] = merged_df["PredInstance"].fillna(0)
{FILTER_BLOCK}
"""
            text2 = text.replace(
                "# merged_df = pd.concat([merged_df, df_instance_segmentation_matched.drop(columns=['x', 'y', 'z'])], axis=1)",
                "merged_df = pd.concat([merged_df, df_instance_segmentation_matched.drop(columns=['x', 'y', 'z'])], axis=1)",
                1,
            )
            idx = text2.find(alt)
            if idx >= 0:
                text = text2[:idx] + knn_fix + "\n" + text2[idx:]
                changed = True
                print(f"[INFO] patched knn merge() ground filter: {path}")
            else:
                print(f"[WARN] no merge insertion point in {path}")
                return False
        else:
            print(f"[WARN] fillna anchor not found in {path}")
            return False

    # Also patch save() path
    if SAVE_MARKER in text:
        print(f"[INFO] save() already patched: {path}")
    elif SAVE_ANCHOR in text:
        text = text.replace(SAVE_ANCHOR, SAVE_INJECT, 1)
        changed = True
        print(f"[INFO] patched save() ground filter: {path}")
    else:
        print(f"[WARN] pandas_to_las anchor not found in {path} (merge-only OK)")

    if changed:
        path.write_text(text, encoding="utf-8")
    return True


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("paths", nargs="*", type=pathlib.Path, default=DEFAULTS)
    args = ap.parse_args()
    ok = True
    for p in args.paths:
        ok = patch_file(p) and ok
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
