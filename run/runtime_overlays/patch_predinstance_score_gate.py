#!/usr/bin/env python3
"""Quality-preserving PredInstance overlay for SegmentAnyTree.

Goals (visual/spatial, not just unique-ID counts):
  1) Disable the broken ~1 m finalise wipe via SAT_INSTANCE_DIST_TH (default 0).
  2) Keep stock score gate (min_score=0.6, min_cluster_points=100) — do NOT
     lower to 0.0 (that causes speckles / ground-assigned rainbow IDs).
  3) Filter sentinel 999999 from instance outputs (treeins empty-label guard).
  4) Re-zero stuff/non-tree (semantic class 0) after KNN scatter.

Applies cleanly on:
  - rev-17 (already has SAT-FIX KNN + env DIST_TH) → only quality hardeners
  - June-19 / stock (hardcoded wipe) → inject KNN + env DIST_TH without score drop

Env:
  SAT_INSTANCE_DIST_TH   default "0" (off). Set >0 to re-enable a distance gate.
  SAT_INSTANCE_MIN_SCORE default "0.6" (stock). Only used if signature rewrite needed.
  SAT_INSTANCE_SENTINEL  default "999999"
"""
from __future__ import annotations

import os
import pathlib
import re
import sys

STRUCT = pathlib.Path(
    "/home/nibio/mutable-outside-world/torch_points3d/models/panoptic/structure_3heads.py"
)
TRACKER = pathlib.Path(
    "/home/nibio/mutable-outside-world/torch_points3d/metrics/panoptic_tracker_pointgroup_treeins.py"
)
MARKER = "SAT-FIX PredInstance"
QUALITY = "SAT-FIX PredInstance quality"

MIN_SCORE = os.environ.get("SAT_INSTANCE_MIN_SCORE", "0.6")
MIN_CLUSTER = os.environ.get("SAT_INSTANCE_MIN_CLUSTER", "100")
SENTINEL = os.environ.get("SAT_INSTANCE_SENTINEL", "999999")
DIST_DEFAULT = os.environ.get("SAT_INSTANCE_DIST_TH", "0")


def _has_aggressive_score_gate(text: str) -> bool:
    # Careful: "min_cluster_points=10" is a prefix of "...=100" — match exact params only.
    return bool(
        re.search(r"min_score=0\.0\b", text)
        or re.search(r"min_cluster_points=10\b", text)
        or "do not drop every proposal when scorer is under-confident" in text
        or "keep size-filtered raw clusters if score/NMS removed all" in text
        or "score-net filtered away every proposal" in text
    )


def _stock_get_instances_body() -> str:
    return """        valid_pick_ids = []
        valid_clusters = []
        for i in pick_idxs:
            cl_mask = proposals_idx_filtered[:,0]==i
            cl = proposals_idx_filtered[cl_mask][:,1].long()
            if len(cl) > min_cluster_points and self.cluster_scores[i] > min_score:
                valid_pick_ids.append(i)
                valid_clusters.append(cl)
        return valid_pick_ids, valid_clusters"""


def patch_structure(path: pathlib.Path) -> bool:
    if not path.is_file():
        print(f"[WARN] missing structure: {path}")
        return False

    text = path.read_text(encoding="utf-8")
    changed = False

    # Restore stock score gate if a prior aggressive overlay lowered it.
    if _has_aggressive_score_gate(text):
        text2 = re.sub(
            r"def get_instances\(self, nms_threshold=0\.3, min_cluster_points=\d+, "
            r"min_score=[\d.]+\) -> List:",
            f"def get_instances(self, nms_threshold=0.3, min_cluster_points={MIN_CLUSTER}, "
            f"min_score={MIN_SCORE}) -> List:",
            text,
            count=1,
        )
        if text2 != text:
            text = text2
            changed = True

        # Strip aggressive fallback blocks inserted by older overlays.
        text2 = re.sub(
            r"\n        # " + re.escape(MARKER) + r": do not drop every proposal.*?"
            r"\n        return valid_pick_ids, valid_clusters",
            "\n" + _stock_get_instances_body(),
            text,
            count=1,
            flags=re.DOTALL,
        )
        if text2 != text:
            text = text2
            changed = True

        marker_line = f"        # {MARKER}: stock quality params (min_score={MIN_SCORE})"
        if marker_line not in text and f"min_score={MIN_SCORE}" in text:
            text = text.replace(
                f"def get_instances(self, nms_threshold=0.3, min_cluster_points={MIN_CLUSTER}, "
                f"min_score={MIN_SCORE}) -> List:",
                f"def get_instances(self, nms_threshold=0.3, min_cluster_points={MIN_CLUSTER}, "
                f"min_score={MIN_SCORE}) -> List:\n{marker_line}",
                1,
            )
            changed = True
        print(f"[INFO] restored stock score gate in {path}")
    elif f"min_score={MIN_SCORE}" in text and MARKER in text:
        print(f"[INFO] structure already stock-quality: {path}")
    else:
        # Ensure signature uses stock params when present.
        text2, n = re.subn(
            r"def get_instances\(self, nms_threshold=0\.3, min_cluster_points=\d+, "
            r"min_score=[\d.]+\) -> List:",
            f"def get_instances(self, nms_threshold=0.3, min_cluster_points={MIN_CLUSTER}, "
            f"min_score={MIN_SCORE}) -> List:",
            text,
            count=1,
        )
        if n:
            text = text2
            changed = True
            print(f"[INFO] normalized get_instances signature: {path}")

    if changed:
        path.write_text(text, encoding="utf-8")
        print(f"[INFO] patched structure: {path}")
    return True


def _quality_tail() -> str:
    """Injected after distance gate: sentinel wipe + force semantic-0 unlabeled."""
    return f"""
                    # {QUALITY}: never leave sentinel / junk IDs in PredInstance
                    import os as _sat_os_q
                    _sentinel = int(_sat_os_q.environ.get("SAT_INSTANCE_SENTINEL", "{SENTINEL}"))
                    full_ins_pred[(full_ins_pred >= _sentinel) | (full_ins_pred == _sentinel)] = -1
                    # Force non-tree semantic (class 0) to unlabeled even if stuff_classes odd
                    _sem0 = (pre_sem_labels_full.detach().cpu() == 0)
                    if _sem0.dtype != torch.bool:
                        _sem0 = _sem0.bool()
                    if _sem0.numel() == full_ins_pred.numel():
                        full_ins_pred[_sem0] = -1
"""


def _stock_knn_block() -> str:
    return f"""                    _labeled_pos = test_area_i.pos[has_prediction].detach().cpu()
                    _all_pos = test_area_i.pos.detach().cpu()
                    assign_index = _sat_knn(_labeled_pos, _all_pos, k=1, num_workers=1)

                    print("Done knn")

                    y_idx, x_idx = assign_index

                    full_ins_pred = test_area_i.ins_pre[has_prediction].detach().cpu()[x_idx]

                    full_ins_pred = torch.reshape(full_ins_pred, (-1,))

                    pre_sem_labels_full = torch.argmax(full_pred, 1)
                    for idx, l in enumerate(self._dataset.stuff_classes):
                        idx_in_cur = (pre_sem_labels_full == l).nonzero(as_tuple=True)[0].numpy().astype(int)
                        full_ins_pred[idx_in_cur] = -1

                    # {MARKER}: distance gate (CPU tensors); SAT_INSTANCE_DIST_TH (0=off)
                    mat_pos = (_labeled_pos[x_idx] - _all_pos[y_idx]).pow(2).sum(1).sqrt()
                    import os as _sat_os
                    dist_th = float(_sat_os.environ.get("SAT_INSTANCE_DIST_TH", "{DIST_DEFAULT}"))
                    if dist_th > 0:
                        full_ins_pred[mat_pos > dist_th] = -1
{_quality_tail()}"""


def _ensure_quality_tail(text: str) -> tuple[str, bool]:
    if QUALITY in text and "SAT_INSTANCE_SENTINEL" in text:
        return text, False

    # Insert quality tail just before "remove instance that contains point number less than"
    anchor = "                    # remove instance that contains point number less than 10"
    if anchor not in text:
        # Try after dist gate block
        m = re.search(
            r"(if dist_th > 0:\n(?:.*\n){1,3}\s+full_ins_pred\[.*?\] = -1\n)",
            text,
        )
        if not m:
            print("[WARN] could not find insertion point for quality sentinel filter")
            return text, False
        insert_at = m.end()
        return text[:insert_at] + _quality_tail() + text[insert_at:], True

    return text.replace(anchor, _quality_tail() + anchor, 1), True


def patch_tracker(path: pathlib.Path) -> bool:
    if not path.is_file():
        print(f"[WARN] missing tracker: {path}")
        return False

    text = path.read_text(encoding="utf-8")
    changed = False

    # Undo aggressive track() / _extract_clusters fallbacks from older overlays.
    stock_extract = """    @staticmethod
    def _extract_clusters(outputs, min_cluster_points):
        valid_cluster_idx, clusters = outputs.get_instances(min_cluster_points=min_cluster_points)
        # clusters = [outputs.clusters[i] for i in valid_cluster_idx]
        return clusters, valid_cluster_idx"""

    if "keep size-filtered raw clusters" in text:
        text2, n = re.subn(
            r"    @staticmethod\n    def _extract_clusters\(outputs, min_cluster_points\):.*?"
            r"return clusters, valid_cluster_idx",
            stock_extract,
            text,
            count=1,
            flags=re.DOTALL,
        )
        if n:
            text = text2
            changed = True
            print(f"[INFO] restored stock _extract_clusters: {path}")

    stock_gate = """        # no scorenet
        if outputs.cluster_scores == None:
            c_scores = None
            curins_pre = self.get_cur_ins_pre_label(clusters, c_scores, predicted_labels.cpu().numpy())
            # block merging
            self._test_area[self.cloud_count].ins_pre, self._test_area[
                self.cloud_count].max_instance = self.block_merging(original_input_ids.cpu().numpy(),
                                                                    originids.cpu().numpy(), curins_pre,
                                                                    self._test_area[
                                                                        self.cloud_count].ins_pre.cpu().numpy(),
                                                                    self._test_area[self.cloud_count].max_instance,
                                                                    model.get_opt_mergeTh(), outputs, predicted_labels)
        # if with scorenet and has valid proposals after NMS and score_threshold
        elif clusters:"""

    if "score-net filtered away every proposal" in text:
        text2, n = re.subn(
            r"        # no scorenet OR score-net filtered away every proposal \(.*?\n"
            r"        if outputs\.cluster_scores is None or not clusters:.*?elif clusters:",
            stock_gate,
            text,
            count=1,
            flags=re.DOTALL,
        )
        if n:
            text = text2
            changed = True
            print(f"[INFO] restored stock track() score gate: {path}")

    # Replace broken/legacy KNN wipe with stock quality KNN if needed.
    needs_knn_rewrite = (
        "torch.sub(test_area_i.pos[has_prediction][x_idx], test_area_i.pos[y_idx])" in text
        or "robust KNN scatter" in text
        or "support_idx" in text
        or (
            "mat_pos > 1" in text
            and "SAT_INSTANCE_DIST_TH" not in text
        )
    )

    if needs_knn_rewrite:
        finalise_pat = re.compile(
            r"                    print\(\"Doing knn\"\).*?"
            r"                    # remove instance that contains point number less than 10\n",
            re.DOTALL,
        )
        stock_finalise = (
            "                    print(\"Doing knn\")\n"
            "                    print(\"data is on device: {}\".format(test_area_i.pos.device))\n\n"
            + _stock_knn_block()
            + "                    # remove instance that contains point number less than 10\n"
        )
        text2, n = finalise_pat.subn(stock_finalise, text, count=1)
        if n:
            text = text2
            changed = True
            print(f"[INFO] rewrote finalise KNN to stock-quality: {path}")
        else:
            print(f"[WARN] needed KNN rewrite but pattern not found in {path}")

    # Ensure DIST_TH default is 0 in already-patched rev-17 style blocks.
    if 'environ.get("SAT_INSTANCE_DIST_TH", "1.0")' in text:
        text = text.replace(
            'environ.get("SAT_INSTANCE_DIST_TH", "1.0")',
            f'environ.get("SAT_INSTANCE_DIST_TH", "{DIST_DEFAULT}")',
        )
        changed = True
        print(f"[INFO] DIST_TH default -> {DIST_DEFAULT}: {path}")

    text, q_changed = _ensure_quality_tail(text)
    if q_changed:
        changed = True
        print(f"[INFO] injected sentinel/stuff quality filter: {path}")

    if changed:
        path.write_text(text, encoding="utf-8")
        print(f"[INFO] patched tracker: {path}")
        return True

    if MARKER in text or QUALITY in text:
        print(f"[INFO] tracker already quality-ready: {path}")
        return True

    print(f"[WARN] tracker not updated: {path}")
    return False


def main() -> int:
    ok_s = patch_structure(STRUCT)
    ok_t = patch_tracker(TRACKER)
    return 0 if (ok_s and ok_t) else 1


if __name__ == "__main__":
    raise SystemExit(main())
