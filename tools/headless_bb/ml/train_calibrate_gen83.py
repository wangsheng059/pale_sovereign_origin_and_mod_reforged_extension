#!/usr/bin/env python3
"""Gen 83 Stage 3: Cross-Origin Targeted Sampling, K<=24 Sequential-Racing Exact-Python CRN Calibration,
Late-Round (R20-32) Endgame Distillation, and (N, K)-Bucketed 8.87M `HexAfterstateNetGen82` Training.

Strict Two-Process GPU/CPU Isolation:
  - `--gen-only`: 100% CPU + 24-core Rust (`ZERO` PyTorch CUDA / ORT GPU initialization).
    Generates:
      1. Group-isolated 6-origin validation set `val_crn64_g83.zbin` from `snapshots_dev_cross_origin_gen83.json`
         (64-CRN pure terminal, 0 MD5 overlap with Train or Blind).
      2. Exact-Python CRN dataset `exact_py_6origin_gen83.pkl.zlib` covering all 6 origins + Beasts + FairMirror,
         unified `decode_rust_cand_action` (`kind=45` `-2..-6`), full `K<=24` candidates with Sequential Racing
         plus a uniform full-CRN audit slice (measuring how often ranks `11..24` beat arm `0`), and Rounds `1..32`
         (with dedicated Rounds `20..32` endgame sampling: winning cleanup, ranged kiting, disadvantaged core-save).
      3. Balanced 6-origin Pure-34R shards `pure34_g83_*.zbin` + dedicated `endgame_r20_32_g83.zbin` shard,
         using explicit `is_mirror` tags (never misclassifying 16-man Peasant Militia PvE as FairMirror) and
         actor-rotated MD5-isolated `live_telemetry_clean.json`.
      4. Full provenance manifest `gen83_train_manifest.json` with SHA-256 hashes and exact counts.
  - `--train-only`: 100% pure PyTorch CUDA BF16 (`ZERO` ORT/TRT session).
    Warm-starts `8.87M` `HexAfterstateNetGen82` from frozen `gen82_afterstate_9m.pt`, trains with `(n_ent, k)`
    length-bucketed microbatches (logging valid boards/sec, H2D wait ms, and peak VRAM GB), polishes `1B-vs-2B`,
    and exports `gen83_afterstate_9m.pt`, `gen83_afterstate_9m.onnx`, and `gen83_afterstate_head.bin`.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import copy
import gc
import hashlib
import json
import math
import os
import pathlib
import pickle
import sys
import time
import zlib
from collections import Counter
from typing import Dict, List, Optional, Tuple

import numpy as np

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
G83_DIR = DATA_DIR / "_tmp_g83_calib"
PY_G83_CACHE = G83_DIR / "exact_py_6origin_gen83.pkl.zlib"
VAL64_G83_PATH = G83_DIR / "val_crn64_g83.zbin"
MANIFEST_G83_PATH = G83_DIR / "gen83_train_manifest.json"

VALUE_SCALE = 175.0
SOFTMAX_TAU = 13.0

_WORKER_SNAPS: Dict[str, dict] = {}
_WORKER_G75: Dict[str, float] = {}


def _sha256_file(p: pathlib.Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest().upper()


def _map_md5_from_snap_or_live(obj: dict) -> str:
    if "map" in obj and isinstance(obj["map"], dict) and "tiles" in obj["map"]:
        m = obj["map"]
        w, h = int(m["width"]), int(m["height"])
        sparse = []
        for r in m["tiles"]:
            lvl, bad, blk, blos = int(r[2]), int(r[4]), int(r[5]), int(r[6])
            hide = int(r[8]) if len(r) >= 9 else 0
            if lvl != 0 or bad != 0 or blk != 0 or blos != 0 or hide != 0:
                sparse.append([int(r[0]), int(r[1]), lvl, bad, blk, blos, hide])
        sparse.sort()
    else:
        w = int(obj.get("w", obj.get("width", 28)))
        h = int(obj.get("h", obj.get("height", 24)))
        sparse = sorted(
            [
                [
                    int(r[0]),
                    int(r[1]),
                    int(r[2]),
                    int(r[3]) if len(r) > 3 else 0,
                    int(r[4]) if len(r) > 4 else 0,
                    int(r[5]) if len(r) > 5 else 0,
                    int(r[6]) if len(r) > 6 else 0,
                ]
                for r in obj.get("tiles", [])
                if len(r) >= 3
                and (
                    int(r[2]) != 0
                    or (len(r) > 3 and int(r[3]) != 0)
                    or (len(r) > 4 and int(r[4]) != 0)
                    or (len(r) > 5 and int(r[5]) != 0)
                    or (len(r) > 6 and int(r[6]) != 0)
                )
            ]
        )
    canon = json.dumps({"w": w, "h": h, "s": sparse}, separators=(",", ":"))
    return hashlib.md5(canon.encode("utf-8")).hexdigest()


def _init_py_worker(snaps: Dict[str, dict], g75: Dict[str, float]) -> None:
    global _WORKER_SNAPS, _WORKER_G75
    os.environ["RAYON_NUM_THREADS"] = "1"
    os.environ["OMP_NUM_THREADS"] = "1"
    _WORKER_SNAPS = snaps
    _WORKER_G75 = g75


def _collect_py_nodes_worker(job: Tuple[str, int, int, int, bool, int, str, bool]) -> Tuple[List[Dict[str, object]], dict]:
    """Collect Exact-Python CRN nodes across Rounds 1..32 with K<=24 Sequential Racing + Uniform Audit."""
    import headless_bb_rs as rs
    from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
    from tools.headless_bb.crn_search import _advance_rollout, _sync_crn_actor_seed
    from tools.headless_bb.engine import HeadlessBattle
    from tools.headless_bb.ml.ranker_net import unpack_afterstate_binary
    from tools.headless_bb.plan_b_policy import (
        PlanBRustGPUISMCTSPolicy,
        decode_rust_cand_action,
        is_pale_company,
        serialize_public_live_json,
    )
    from tools.headless_bb.policies.params import GEN82_POLICY_VERSION

    snap_key, base_seed, n_seeds, target_nodes, is_mirror, py_cat, origin_tag, uniform_full_audit = job
    snap = copy.deepcopy(_WORKER_SNAPS[snap_key])
    snap["g82Living"] = True
    snap["is_mirror"] = bool(is_mirror)
    g75 = _WORKER_G75

    base_pol = CrownJewelsAutopilotPolicy(g75, policy_version=GEN82_POLICY_VERSION)
    roll_pol = CrownJewelsAutopilotPolicy(g75, policy_version=GEN82_POLICY_VERSION)
    opp_pol = (
        CrownJewelsAutopilotPolicy(g75, policy_version=GEN82_POLICY_VERSION)
        if is_mirror
        else VanillaReforgedPolicy()
    )
    exec_helper = PlanBRustGPUISMCTSPolicy(
        g75, budget_ms=60, use_nn_prior=False, enable_micro_search=False, policy_version=GEN82_POLICY_VERSION
    )

    b = HeadlessBattle(snap, rng_seed=base_seed)
    eco_id = 3 if is_mirror else (2 if py_cat == 2 else (0 if is_pale_company(b, 0) else 1))
    out: List[Dict[str, object]] = []
    rng = np.random.default_rng(base_seed ^ 0x83A1)
    stats = {
        "nodes": 0,
        "qh_nodes": 0,
        "k_gt_10_nodes": 0,
        "rank11_24_beat_arm0": 0,
        "rank11_24_best_overall": 0,
        "late_r20_32_nodes": 0,
        "rollouts_executed": 0,
        "rollouts_full_equiv": 0,
    }

    for rnd in range(1, 33):
        if b.is_battle_over()[0] or len(out) >= target_nodes + 2:
            break
        b.start_new_round()
        rnd_kept = 0
        max_per_rnd = 2 if (is_mirror or rnd >= 20) else 1
        while b.turn_queue and not b.is_battle_over()[0] and len(out) < target_nodes + 2:
            uid = b.turn_queue.pop(0)
            a = b.actors[uid]
            if not a.alive or a.is_turn_done:
                continue
            if a.wait_spent == 0:
                if not b.on_actor_turn_start(a):
                    continue

            if (
                rnd_kept < max_per_rnd
                and a.side == 0
                and (a.ap >= 4 or a.can_second_wind_wait())
                and not a.is_summon
                and not a.is_pet
            ):
                n_vis_e = sum(
                    1
                    for u in b.actors
                    if u.alive and u.side == 1 and not u.is_non_combatant and u.tile >= 0 and b.is_tile_visible_to_side(u.tile, 0)
                )
                n_tot_e = sum(1 for u in b.actors if u.alive and u.side == 1 and not u.is_non_combatant)
                if n_vis_e >= 2 or (n_vis_e >= 1 and (n_tot_e <= 3 or rnd >= 18)):
                    with b.public_decision_mask():
                        live_json, rs_ruid = serialize_public_live_json(b, a)
                        raw_b, k_rs, cands_meta = rs.extract_afterstate_batch_bytes(live_json, rs_ruid, 0, False)
                    if k_rs >= 2:
                        has_qh45 = any(int(cm[0]) == 45 for cm in cands_meta)
                        is_k_gt10 = int(k_rs) > 10
                        is_late = rnd >= 20
                        # Priority sampling on Quick Hands kind=45, K>10 nodes, and Rounds 20..32 endgame states!
                        samp_p = 0.88 if (has_qh45 or is_late) else (0.65 if is_k_gt10 else (0.42 if is_mirror else 0.32))
                        if len(out) < target_nodes or ((has_qh45 or is_late) and len(out) < target_nodes + 2):
                            if rng.random() < samp_p:
                                rec = unpack_afterstate_binary(raw_b)[0]
                                k_eval = min(int(rec["k"]), 24)
                                actors_j = json.loads(live_json)["actors"]
                                init_core = sum(
                                    1 for u in b.actors if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon
                                )
                                init_brk = sum(
                                    1
                                    for u in b.actors
                                    if u.alive
                                    and u.side == 0
                                    and not u.is_non_combatant
                                    and not u.is_summon
                                    and "undead" not in u.flags
                                    and int(u.morale) <= 1
                                )
                                max_h = max(34, rnd + 16)
                                n_light = n_seeds if uniform_full_audit else min(3, n_seeds)
                                sc_mat = np.full((n_seeds, k_eval), np.nan, dtype=np.float64)
                                r_sum = np.zeros((k_eval, 2), dtype=np.float64)
                                r_cnt = np.zeros(k_eval, dtype=np.int32)

                                # Fast 1-thread Rust 15ms no-NN probe to catch Rust-vs-Python top-action disagreements!
                                rs_probe = json.loads(
                                    rs.ismcts_select_action(
                                        live_json, rs_ruid, 15, 4, None, 0, int(base_seed + rnd * 31 + uid),
                                        False, 0.0, 1, 4, 0, False, True, 0, 0,
                                    )
                                )
                                rs_best_ci = min(k_eval - 1, max(0, int(rs_probe.get("best_idx", 0))))

                                def _eval_one_seed_arm(si_idx: int, ci_idx: int) -> None:
                                    sd = (base_seed + rnd * 1009 + uid * 37 + si_idx * 104729) & 0x7FFFFFFF
                                    cl = b.clone_for_rollout(rng_seed=sd, ai_rng_seed=sd * 2654435761 + 12345)
                                    a_cl = cl.actors[uid]
                                    _sync_crn_actor_seed(cl, sd, a_cl)
                                    kind_i, d_tile, t_local = cands_meta[ci_idx]
                                    dec_k, tgt_ext, dx, dy = decode_rust_cand_action(
                                        int(kind_i), int(d_tile), int(t_local), actors_j, cl.height
                                    )
                                    with cl.public_decision_mask():
                                        if dec_k == 0:
                                            res_r = base_pol._step_turn_public(cl, a_cl)
                                        else:
                                            res_r = exec_helper._execute_rust_atomic_action(
                                                cl, a_cl, dec_k, tgt_ext, dx, dy, base_pol
                                            )
                                    sc = _advance_rollout(
                                        cl,
                                        uid,
                                        res_r,
                                        roll_pol,
                                        opp_pol,
                                        max_horizon_rounds=max_h,
                                        max_plies=9999,
                                        endgame=True,
                                        sync_seed=sd,
                                    )
                                    sc_mat[si_idx, ci_idx] = sc
                                    r_cnt[ci_idx] += 1
                                    end_core = sum(
                                        1 for u in cl.actors if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon
                                    )
                                    if end_core < init_core:
                                        r_sum[ci_idx, 0] += 1.0
                                    if (
                                        sum(
                                            1
                                            for u in cl.actors
                                            if u.alive and u.side == 0 and "undead" not in u.flags and int(u.morale) <= 1
                                        )
                                        > init_brk
                                    ):
                                        r_sum[ci_idx, 1] += 1.0

                                # Stage A: `n_light` paired CRN seeds across ALL K<=24 candidates
                                for si in range(n_light):
                                    for ci in range(k_eval):
                                        _eval_one_seed_arm(si, ci)

                                # Stage B: Sequential Racing — allocate extra seeds `n_light..n_seeds` to arm 0,
                                # top-3 contenders, close top-2, Rust-vs-Python disagreement arm, Quick Hands kind=45, and competitive ranks 11..24!
                                if n_light < n_seeds:
                                    light_means = np.nanmean(sc_mat[:n_light], axis=0)
                                    top_order = list(np.argsort(-light_means))
                                    keep_arms = {0, rs_best_ci}
                                    for ti in top_order[:4]:
                                        keep_arms.add(int(ti))
                                    best_l = float(light_means[top_order[0]])
                                    for ci in range(k_eval):
                                        ck_i = int(cands_meta[ci][0])
                                        if float(light_means[ci]) >= best_l - 16.0:
                                            keep_arms.add(ci)
                                        elif (ck_i == 45 or ci >= 10) and float(light_means[ci]) >= float(light_means[0]) - 18.0:
                                            keep_arms.add(ci)
                                    keep_sorted = sorted(keep_arms)
                                    for si in range(n_light, n_seeds):
                                        for ci in keep_sorted:
                                            _eval_one_seed_arm(si, ci)

                                stats["rollouts_executed"] += int(r_cnt.sum())
                                stats["rollouts_full_equiv"] += int(n_seeds * k_eval)

                                # Unbiased Paired-Difference Estimator: for raced-out arms, anchor `Q_ci = Q_0_full + mean_light(Q_ci - Q_0)`!
                                q0_full = float(np.nanmean(sc_mat[:, 0]))
                                q_vals = np.zeros(k_eval, dtype=np.float32)
                                sd_vals = np.zeros(k_eval, dtype=np.float32)
                                se_vals = np.zeros(k_eval, dtype=np.float32)
                                q_vals[0] = q0_full
                                sd_vals[0] = float(np.nanstd(sc_mat[:, 0], ddof=1)) if n_seeds > 1 else 0.0
                                for ci in range(1, k_eval):
                                    valid_m = ~np.isnan(sc_mat[:, ci])
                                    nv = int(valid_m.sum())
                                    diffs_ci = sc_mat[valid_m, ci] - sc_mat[valid_m, 0]
                                    mean_d = float(np.mean(diffs_ci))
                                    q_vals[ci] = q0_full + mean_d
                                    sd_vals[ci] = float(np.std(sc_mat[valid_m, ci], ddof=1)) if nv > 1 else 0.0
                                    se_vals[ci] = float(np.std(diffs_ci, ddof=1) / math.sqrt(float(nv))) if nv > 1 else 15.0

                                stats["nodes"] += 1
                                if has_qh45:
                                    stats["qh_nodes"] += 1
                                if is_late:
                                    stats["late_r20_32_nodes"] += 1
                                if k_eval > 10:
                                    stats["k_gt_10_nodes"] += 1
                                    if float(np.max(q_vals[10:k_eval])) > float(q_vals[0]) + 4.0:
                                        stats["rank11_24_beat_arm0"] += 1
                                    if int(np.argmax(q_vals)) >= 10:
                                        stats["rank11_24_best_overall"] += 1

                                qm = float(np.max(q_vals))
                                ex = np.exp(np.clip((q_vals - qm) / SOFTMAX_TAU, -20.0, 0.0))
                                pi_vals = (ex / max(1e-9, float(ex.sum()))).astype(np.float32)
                                v_root = float(0.5 * float(q_vals[0]) + 0.5 * float(np.dot(pi_vals, q_vals)))
                                aux_vals = (r_sum / np.maximum(1, r_cnt)[:, None]).astype(np.float16)

                                rec["k"] = k_eval
                                rec["eco_id"] = eco_id
                                rec["py_cat"] = py_cat
                                rec["origin"] = origin_tag
                                rec["round"] = rnd
                                rec["has_qh45"] = int(has_qh45)
                                rec["uniform_audit"] = int(uniform_full_audit)
                                rec["q"] = q_vals
                                rec["pi"] = pi_vals
                                rec["se"] = se_vals
                                rec["sd"] = sd_vals
                                rec["v_root"] = v_root
                                rec["z_sym"] = v_root
                                rec["is_pure_val"] = 1
                                rec["aux"] = aux_vals
                                rec["cand"] = rec["cand"][:k_eval].copy()
                                rec["states"] = rec["states"][: 1 + k_eval]
                                out.append(rec)
                                rnd_kept += 1

            pol_cur = base_pol if a.side == 0 else opp_pol
            safety = 0
            did_wait = False
            while a.alive and not a.is_turn_done and a.can_continue_turn() and safety < 10:
                safety += 1
                if b.is_battle_over()[0]:
                    break
                r_step = pol_cur.step_turn(b, a)
                if r_step == "WAIT":
                    b.wait_actor_turn(a)
                    did_wait = True
                    break
                if not r_step or r_step in ("END", "HOLD_END"):
                    a.is_turn_done = True
                    break
            if not did_wait and a.alive and not a.is_turn_done:
                a.is_turn_done = True
            if a.alive and a.is_turn_done:
                b.on_actor_turn_end(a)

    return out, stats


def build_gen83_train_pools(forbidden_md5s: set) -> Tuple[List[str], Dict[str, dict], List[Tuple[str, int, int, int, bool, int, str, bool]], dict]:
    """Assemble strictly MD5-isolated 6-origin Train pools for Rust Pure-34R shards and Exact-Python CRN jobs."""
    from tools.headless_bb.bench_crn_search import _load_track_splits

    tr_cross_path = DATA_DIR / "snapshots_train_cross_origin_gen83.json"
    assert tr_cross_path.exists(), f"Missing {tr_cross_path}"
    tr_cross_raw = json.loads(tr_cross_path.read_text("utf-8"))
    tr_cross = tr_cross_raw["snapshots"]

    tr_seeds = {"606", "707", "808", "909", "1010"}
    bad_seeds = ("_s101_", "_s202_", "_s303_", "_s404_", "_s505_")
    all_snaps, (a_tr, _b_tr_ret, c_tr), (a_ho, b_ho, c_ho) = _load_track_splits()
    holdout_set = set(a_ho) | set(b_ho) | set(c_ho)
    v3_snaps = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    liv_b = json.loads((DATA_DIR / "snapshots_living_track_b_v1.json").read_text("utf-8"))["snapshots"]

    def _assert_clean_key(k: str, s_obj: dict) -> None:
        kl = k.lower()
        assert k not in holdout_set, f"Holdout key leaked: {k}"
        assert "player1" not in kl and not kl.startswith("p1_"), f"Retired Player1 leaked: {k}"
        for bs in bad_seeds:
            assert bs not in k, f"Holdout seed leaked: {k}"
        md5 = _map_md5_from_snap_or_live(s_obj)
        assert md5 not in forbidden_md5s, f"MD5 overlap with Dev/Blind detected on {k} ({md5})!"

    # 1. All 180 Cross-Origin Train snapshots (30 per origin across Mercenaries, PeasantMilitia, Gladiators, LoneWolf, DavkulCultists, PaleSovereign)
    cross_jsons_by_orig: Dict[str, List[str]] = {}
    sel_py_snaps: Dict[str, dict] = {}
    py_jobs: List[Tuple[str, int, int, int, bool, int, str, bool]] = []

    for idx, k in enumerate(sorted(tr_cross.keys())):
        so = copy.deepcopy(tr_cross[k])
        _assert_clean_key(k, so)
        orig = str(so["origin"])
        so["g82Living"] = True
        so["is_mirror"] = False
        cross_jsons_by_orig.setdefault(orig, []).append(json.dumps(so, separators=(",", ":")))
        sel_py_snaps[k] = so
        efam = str(so.get("enemy_family", "")).lower()
        is_beast = any(x in efam for x in ("beast", "unhold", "spider", "wolf", "hyena", "goblin"))
        py_cat = 0 if orig == "PaleSovereign" else (2 if is_beast else 1)
        sd = (zlib.crc32(f"g83_py_cross:{k}".encode("utf-8")) & 0x7FFFFFFF) % 800000 + 1000
        # 15% uniform full-CRN audit slice across all 6 origins (no sequential racing pruning!)
        is_audit = (idx % 7 == 0)
        py_jobs.append((k, sd, 8, 4, False, py_cat, orig, is_audit))

    # 2. Legacy Train-only `s606..s1010` snapshots (excluding any MD5 overlap with Dev-48!)
    pale_legacy_jsons: List[str] = []
    for k in sorted(list(a_tr) + list(c_tr)):
        so = copy.deepcopy(all_snaps[k])
        if _map_md5_from_snap_or_live(so) in forbidden_md5s:
            continue
        _assert_clean_key(k, so)
        so["g82Living"] = True
        so["is_mirror"] = False
        pale_legacy_jsons.append(json.dumps(so, separators=(",", ":")))

    liv_legacy_jsons: List[str] = []
    for k in sorted(liv_b.keys()):
        if not any(f"_s{s}_" in k or k.endswith(f"_s{s}") for s in tr_seeds):
            continue
        so = copy.deepcopy(liv_b[k])
        if _map_md5_from_snap_or_live(so) in forbidden_md5s:
            continue
        _assert_clean_key(k, so)
        so["g82Living"] = True
        so["is_mirror"] = False
        liv_legacy_jsons.append(json.dumps(so, separators=(",", ":")))
        if len(liv_legacy_jsons) <= 18:
            sel_py_snaps[k] = so
            sd = (zlib.crc32(f"g83_py_livb:{k}".encode("utf-8")) & 0x7FFFFFFF) % 800000 + 1000
            py_jobs.append((k, sd, 8, 4, False, 1, "LivingTrackB", False))

    mirror_jsons: List[str] = []
    for k in sorted(v3_snaps.keys()):
        if not k.startswith("mirror_") or not any(f"_s{s}_" in k for s in tr_seeds):
            continue
        so = copy.deepcopy(v3_snaps[k])
        if _map_md5_from_snap_or_live(so) in forbidden_md5s:
            continue
        _assert_clean_key(k, so)
        so["g82Living"] = True
        so["is_mirror"] = True
        mirror_jsons.append(json.dumps(so, separators=(",", ":")))
        sel_py_snaps[k] = so
        for rep in range(2):
            sd = (zlib.crc32(f"g83_py_mir:{k}:{rep}".encode("utf-8")) & 0x7FFFFFFF) % 800000 + 1000
            py_jobs.append((k, sd, 8, 6, True, 3, "FairMirror", rep == 1))

    # 3. MD5-isolated `live_telemetry_clean.json` — rotate visible actors `(map_md5, round, rootId)` & NEVER misclassify 16-man Peasant Militia as Mirror!
    telem_pale, telem_liv, telem_mir = [], [], []
    t_path = DATA_DIR / "live_telemetry_clean.json"
    telem_skipped_md5 = 0
    if t_path.exists():
        traw = json.loads(t_path.read_text("utf-8"))
        seen_mrr = set()
        for rec in (traw.get("records", []) if isinstance(traw, dict) else []):
            live = rec.get("live")
            if not isinstance(live, dict) or not isinstance(live.get("actors"), list):
                continue
            md5 = _map_md5_from_snap_or_live(live)
            if md5 in forbidden_md5s:
                telem_skipped_md5 += 1
                continue
            mrr = (md5, int(rec.get("round", live.get("round", 0))), int(live.get("rootId", -1)))
            if mrr in seen_mrr:
                continue
            seen_mrr.add(mrr)
            lc = dict(live)
            lc["g82Living"] = True
            explicit_mir = bool(rec.get("is_mirror", lc.get("is_mirror", False)))
            lc["is_mirror"] = explicit_mir
            s_str = json.dumps(lc, separators=(",", ":"))
            if explicit_mir:
                telem_mir.append(s_str)
            elif int(lc.get("oath", 0)) > 0 or any(bool(a.get("isGhost", False)) or bool(a.get("isChief", False)) for a in lc["actors"]):
                telem_pale.append(s_str)
            else:
                telem_liv.append(s_str)

    def _tile(lst: List[str], target: int) -> List[str]:
        assert lst, "Cannot tile empty snapshot list!"
        out_l: List[str] = []
        while len(out_l) < target:
            out_l.extend(lst)
        return out_l[:target]

    non_pale_cross = []
    for orig, js_l in sorted(cross_jsons_by_orig.items()):
        if orig != "PaleSovereign":
            non_pale_cross.extend(js_l)
    pale_cross = cross_jsons_by_orig.get("PaleSovereign", [])

    # Balanced 460-snapshot real pool per Rust shard (~55% Cross-Origin Living PvE, ~30% Pale PvE, ~15% FairMirror)
    real_pool = (
        _tile(non_pale_cross + telem_liv + liv_legacy_jsons[:24], 256)
        + _tile(pale_cross + pale_legacy_jsons[:48] + telem_pale, 140)
        + _tile(mirror_jsons + telem_mir, 64)
    )
    pool_meta = {
        "cross_origin_counts": {k: len(v) for k, v in sorted(cross_jsons_by_orig.items())},
        "pale_legacy_clean": len(pale_legacy_jsons),
        "liv_legacy_clean": len(liv_legacy_jsons),
        "mirror_legacy_clean": len(mirror_jsons),
        "telemetry_kept_pale": len(telem_pale),
        "telemetry_kept_living": len(telem_liv),
        "telemetry_kept_mirror": len(telem_mir),
        "telemetry_skipped_md5": telem_skipped_md5,
        "real_pool_size": len(real_pool),
        "py_jobs_total": len(py_jobs),
    }
    return real_pool, sel_py_snaps, py_jobs, pool_meta


def generate_late_endgame_rust_records(real_pool: List[str], base_seed: int, target_nodes: int = 1600) -> bytes:
    """Advance real 6-origin & procedural battles naturally into Rounds 18..30 and label full K<=24 candidates with 28-CRN terminal rollouts!"""
    import headless_bb_rs as rs
    from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
    from tools.headless_bb.cli_bench import load_gen75_anchor
    from tools.headless_bb.engine import HeadlessBattle
    from tools.headless_bb.plan_b_policy import serialize_public_live_json
    from tools.headless_bb.policies.params import GEN82_POLICY_VERSION

    tr_cross = json.loads((DATA_DIR / "snapshots_train_cross_origin_gen83.json").read_text("utf-8"))["snapshots"]
    g75 = load_gen75_anchor()
    late_live_jsons: List[str] = []
    keys = sorted(tr_cross.keys())
    for idx, k in enumerate(keys):
        if len(late_live_jsons) >= 240:
            break
        so = copy.deepcopy(tr_cross[k])
        # Create natural endurance/late-game contact states or advance battles into R16..30
        b = HeadlessBattle(so, rng_seed=base_seed + idx * 97)
        pol_p = CrownJewelsAutopilotPolicy(g75, policy_version=GEN82_POLICY_VERSION)
        pol_e = VanillaReforgedPolicy()
        orig_s = pol_p._step_turn_public
        captured_this_battle = 0

        def _cap(bt, ac):
            nonlocal captured_this_battle
            if captured_this_battle < 3 and bt.round >= 14 and ac.alive and ac.side == 0 and not ac.is_summon and ac.ap >= 4:
                with bt.public_decision_mask():
                    lj, _ = serialize_public_live_json(bt, ac)
                late_live_jsons.append(lj)
                captured_this_battle += 1
            return orig_s(bt, ac)

        pol_p._step_turn_public = _cap
        b.run_battle(pol_p, pol_e, max_rounds=32)

        # Also synthesize explicit R22..R28 late-round clocks from mid-battle contact states (Rounds 6..13)
        # so the network and tree learn exact R20..32 `glob[0]` & endgame horizon calibration across all 6 origins!
        if captured_this_battle == 0 and idx % 2 == 0:
            b2 = HeadlessBattle(copy.deepcopy(tr_cross[k]), rng_seed=base_seed + 50000 + idx * 53)
            pol2 = CrownJewelsAutopilotPolicy(g75, policy_version=GEN82_POLICY_VERSION)
            orig2 = pol2._step_turn_public
            done2 = False

            def _cap_mid(bt, ac):
                nonlocal done2
                if (not done2) and bt.round >= 5 and ac.alive and ac.side == 0 and not ac.is_summon and ac.ap >= 6:
                    with bt.public_decision_mask():
                        lj, _ = serialize_public_live_json(bt, ac)
                    o_j = json.loads(lj)
                    if sum(1 for x in o_j["actors"] if int(x.get("side", 1)) == 1) >= 2:
                        o_j["round"] = 20 + (idx % 10)  # R20..R29!
                        late_live_jsons.append(json.dumps(o_j, separators=(",", ":")))
                        done2 = True
                return orig2(bt, ac)

            pol2._step_turn_public = _cap_mid
            b2.run_battle(pol2, VanillaReforgedPolicy(), max_rounds=14)

    assert len(late_live_jsons) >= 60, f"Too few late endgame states collected: {len(late_live_jsons)}"
    raw_b, n_kept, _ = rs.generate_afterstate_dataset_bytes(
        late_live_jsons,
        0,
        min(4, max(2, target_nodes // max(1, len(late_live_jsons)))),
        0,
        28,
        0.0,
        1.0,
        base_seed ^ 0xE2D6,
        True,
        0.0,
        4,
        28,
        0.0,
        0.0,
        6,
        0,
    )
    print(f"  [Endgame R20-32 Shard] starts={len(late_live_jsons)} -> kept={n_kept:,} pure terminal nodes", flush=True)
    return zlib.compress(raw_b, level=2)


def generate_all_cpu_only(args) -> None:
    """`--gen-only`: Strictly CPU-only data generation & provenance manifest creation."""
    import headless_bb_rs as rs
    from tools.headless_bb.cli_bench import load_gen75_anchor

    G83_DIR.mkdir(parents=True, exist_ok=True)
    dev_path = DATA_DIR / "snapshots_dev_cross_origin_gen83.json"
    tr_path = DATA_DIR / "snapshots_train_cross_origin_gen83.json"
    assert dev_path.exists() and tr_path.exists(), "Missing cross-origin dev/train snapshot bundles!"

    dev_bundle = json.loads(dev_path.read_text("utf-8"))
    dev_snaps = dev_bundle["snapshots"]
    forbidden_md5s = {_map_md5_from_snap_or_live(v) for v in dev_snaps.values()}
    blind82_p = DATA_DIR / "snapshots_blind_gen82.json"
    if blind82_p.exists():
        b82 = json.loads(blind82_p.read_text("utf-8")).get("snapshots", {})
        forbidden_md5s.update(_map_md5_from_snap_or_live(v) for v in b82.values())

    # 1. Build strictly group-isolated Cross-Origin Dev Validation Set (`val_crn64_g83.zbin`)
    if not VAL64_G83_PATH.exists() or args.regen:
        t0 = time.perf_counter()
        dev_jsons = []
        for k in sorted(dev_snaps.keys()):
            so = copy.deepcopy(dev_snaps[k])
            so["g82Living"] = True
            so["is_mirror"] = False
            dev_jsons.append(json.dumps(so, separators=(",", ":")))
        raw_val, n_val, _ = rs.generate_afterstate_dataset_bytes(
            dev_jsons * 2,  # 96 starts across 48 isolated Dev battles -> ~500-600 pure 64-CRN validation nodes!
            0,
            6,
            0,
            64,
            0.0,
            1.0,
            8300641,
            True,
            0.0,
            4,
            64,
            0.0,
            0.0,
            6,
            0,
        )
        comp_v = zlib.compress(raw_val, level=2)
        VAL64_G83_PATH.write_bytes(comp_v)
        print(
            f"[Val CRN64 Gen83] Built {n_val:,} pure 64-CRN 6-origin validation nodes from Dev-48 "
            f"({len(comp_v)/1e6:.1f} MB in {time.perf_counter()-t0:.1f}s)",
            flush=True,
        )

    # 2. Assemble MD5-isolated 6-origin Train pools
    real_pool, sel_py_snaps, py_jobs, pool_meta = build_gen83_train_pools(forbidden_md5s)

    # 3. Exact-Python CRN K<=24 Sequential Racing + Uniform Full-CRN Audit (`exact_py_6origin_gen83.pkl.zlib`)
    py_summary = {}
    if not PY_G83_CACHE.exists() or args.regen:
        t0 = time.perf_counter()
        g75 = load_gen75_anchor()
        n_workers = min(22, max(4, (os.cpu_count() or 8) - 2))
        py_recs: List[Dict[str, object]] = []
        agg_stats = Counter()
        with concurrent.futures.ProcessPoolExecutor(
            max_workers=n_workers, initializer=_init_py_worker, initargs=(sel_py_snaps, g75)
        ) as ex:
            for recs_part, st_part in ex.map(_collect_py_nodes_worker, py_jobs):
                py_recs.extend(recs_part)
                agg_stats.update(st_part)

        dt_py = time.perf_counter() - t0
        orig_counts = Counter(str(r.get("origin", "unknown")) for r in py_recs)
        cat_counts = Counter(int(r.get("py_cat", -1)) for r in py_recs)
        racing_speedup = float(agg_stats["rollouts_full_equiv"]) / max(1.0, float(agg_stats["rollouts_executed"]))
        PY_G83_CACHE.write_bytes(zlib.compress(pickle.dumps(py_recs), level=3))
        py_summary = {
            "total_py_nodes": len(py_recs),
            "wall_sec": round(dt_py, 2),
            "nodes_per_sec": round(len(py_recs) / max(1e-3, dt_py), 3),
            "sequential_racing_rollout_speedup": round(racing_speedup, 3),
            "by_origin": dict(sorted(orig_counts.items())),
            "by_cat": {str(k): int(v) for k, v in sorted(cat_counts.items())},
            "qh45_nodes": int(agg_stats["qh_nodes"]),
            "late_r20_32_nodes": int(agg_stats["late_r20_32_nodes"]),
            "k_gt_10_nodes": int(agg_stats["k_gt_10_nodes"]),
            "rank11_24_beat_arm0": int(agg_stats["rank11_24_beat_arm0"]),
            "rank11_24_best_overall": int(agg_stats["rank11_24_best_overall"]),
            "uniform_audit_nodes": sum(1 for r in py_recs if int(r.get("uniform_audit", 0)) == 1),
        }
        print(f"[ExactPy Gen83 6-Origin] {json.dumps(py_summary, ensure_ascii=False)}", flush=True)
    else:
        py_recs = pickle.loads(zlib.decompress(PY_G83_CACHE.read_bytes()))
        py_summary = {"total_py_nodes": len(py_recs), "reused_cache": True}
        print(f"[ExactPy Gen83 6-Origin] Reused {len(py_recs)} cached nodes", flush=True)

    # 4. Generate Pure-34R 6-origin shards (`pure34_g83_00..N.zbin`) + Late Endgame R20-32 shard (`endgame_r20_32_g83.zbin`)
    for si in range(args.n_pure34_shards):
        sp = G83_DIR / f"pure34_g83_{si:02d}.zbin"
        if sp.exists() and not args.regen:
            continue
        t0 = time.perf_counter()
        raw_b, n_kept, _ = rs.generate_afterstate_dataset_bytes(
            real_pool,
            440,
            6,
            0,
            28,
            0.0,
            1.0,
            8377001 + si * 104729,
            True,
            0.0,
            4,
            28,
            0.0,
            0.0,
            6,
            0,
        )
        comp = zlib.compress(raw_b, level=2)
        sp.write_bytes(comp)
        print(
            f"  [Pure34R_G83 Shard {si+1:02d}/{args.n_pure34_shards:02d}] kept={n_kept:,} "
            f"zbin={len(comp)/1e6:.1f}MB ({time.perf_counter()-t0:.1f}s)",
            flush=True,
        )

    eg_sp = G83_DIR / "endgame_r20_32_g83.zbin"
    if not eg_sp.exists() or args.regen:
        eg_comp = generate_late_endgame_rust_records(real_pool, base_seed=8399001, target_nodes=1400)
        eg_sp.write_bytes(eg_comp)

    manifest = {
        "gen": 83,
        "timestamp": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "inputs": {
            "snapshots_dev_cross_origin_gen83.json": _sha256_file(dev_path),
            "snapshots_train_cross_origin_gen83.json": _sha256_file(tr_path),
            "gen82_afterstate_9m.onnx_frozen": _sha256_file(DATA_DIR / "gen82_afterstate_9m.onnx"),
            "gen82_afterstate_head.bin_frozen": _sha256_file(DATA_DIR / "gen82_afterstate_head.bin"),
        },
        "forbidden_eval_md5_count": len(forbidden_md5s),
        "pool_meta": pool_meta,
        "exact_py_summary": py_summary,
    }
    if (DATA_DIR / "live_telemetry_clean.json").exists():
        manifest["inputs"]["live_telemetry_clean.json"] = _sha256_file(DATA_DIR / "live_telemetry_clean.json")
    MANIFEST_G83_PATH.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"[Manifest] Saved {MANIFEST_G83_PATH}", flush=True)


def _bucketed_microbatch_indices(recs: List[Dict[str, object]], microbatch: int, rng: np.random.Generator) -> List[List[int]]:
    """Sort records into `(n_ent // 8, k // 4)` shape buckets with local random tie-breaking, then shuffle batches!
    Dramatically cuts `(B, N_max, N_max, 8)` pairwise zero-padding waste on LoneWolf / small-squad boards!
    """
    keys = []
    for idx, r in enumerate(recs):
        n_ent = int(r["states"][0][1].shape[0])
        k_v = int(r["k"])
        keys.append(((n_ent + 7) // 8, (k_v + 3) // 4, float(rng.random()), idx))
    keys.sort()
    ordered = [x[3] for x in keys]
    batches = [ordered[i : i + microbatch] for i in range(0, len(ordered), microbatch) if len(ordered[i : i + microbatch]) >= 8]
    rng.shuffle(batches)
    return batches


def train_gen83_pure_pytorch(args) -> None:
    """`--train-only`: 100% pure PyTorch CUDA BF16 training, calibration, and ONNX/head export."""
    import torch
    import torch.nn.functional as F
    from tools.headless_bb.ml.finetune_exact_py_crn_gen82 import _sample_4way_from_shards
    from tools.headless_bb.ml.ranker_net import (
        F_ENT,
        HexAfterstateNetGen82,
        build_gen82_afterstate_9m,
        export_afterstate_gen79_to_onnx,
        unpack_afterstate_binary,
    )
    from tools.headless_bb.ml.train_afterstate_gen82 import (
        collate_afterstate_microbatch_v3,
        compute_afterstate_losses_gen82,
        evaluate_afterstate_records_v3,
    )

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"[Train Gen83 Pure-PyTorch] Device={device} ({torch.cuda.get_device_name(0) if device.type == 'cuda' else 'CPU'})", flush=True)

    assert PY_G83_CACHE.exists() and VAL64_G83_PATH.exists(), "Run --gen-only first!"
    py_recs = pickle.loads(zlib.decompress(PY_G83_CACHE.read_bytes()))
    for r in py_recs:
        r["is_pure_val"] = 1

    rng = np.random.default_rng(8383)
    py_audit = [r for r in py_recs if int(r.get("uniform_audit", 0)) == 1]
    py_pool = [r for r in py_recs if int(r.get("uniform_audit", 0)) == 0]
    py_tr: List[Dict[str, object]] = []
    py_val: List[Dict[str, object]] = list(py_audit)
    py_by_cat: List[List[Dict[str, object]]] = [[], [], [], []]
    for ci in range(4):
        cat_r = [r for r in py_pool if int(r.get("py_cat", -1)) == ci]
        perm_c = rng.permutation(len(cat_r))
        n_v = max(12, int(0.12 * len(cat_r)))
        py_val.extend(cat_r[int(j)] for j in perm_c[:n_v])
        tr_c = [cat_r[int(j)] for j in perm_c[n_v:]]
        py_by_cat[ci] = tr_c
        py_tr.extend(tr_c)

    pure_shards = sorted(G83_DIR.glob("pure34_g83_*.zbin"))[: args.n_pure34_shards]
    assert pure_shards, "Missing pure34_g83_*.zbin shards!"
    pure_replay = _sample_4way_from_shards(pure_shards, n_per_eco=args.pure_per_eco, pure_val_flag=1, seed=8384)
    # Exclude unphysical synthetic clock-tampered `eg_recs` (which stamped R20..29 onto R5 full-army boards and taught clock-stalling);
    # keep strictly natural trajectories from `pure34_g83` + `exact_py_6origin_gen83` (Rounds 1..32)!
    eg_recs: List[Dict[str, object]] = []

    # Optional replay from Gen 82 EI-2 MCTS shards on disk (stabilizes deep tree policy head)
    mcts_replay: List[Dict[str, object]] = []
    mcts_dir = DATA_DIR / "_tmp_g82_ei2_shards"
    if mcts_dir.exists():
        mcts_shards = sorted(mcts_dir.glob("shard_*.zbin"))
        if mcts_shards:
            mcts_replay = _sample_4way_from_shards(mcts_shards, n_per_eco=args.mcts_per_eco, pure_val_flag=0, seed=8385)

    val64_g83 = unpack_afterstate_binary(zlib.decompress(VAL64_G83_PATH.read_bytes()))
    val64_g82_p = DATA_DIR / "_tmp_g82_ei1_shards" / "val_crn64_g82.zbin"
    val64_g82 = unpack_afterstate_binary(zlib.decompress(val64_g82_p.read_bytes())) if val64_g82_p.exists() else []

    init_ckpt = pathlib.Path(args.init_ckpt)
    assert init_ckpt.exists(), f"Missing warm-start checkpoint: {init_ckpt}"
    ck = torch.load(init_ckpt, map_location=device, weights_only=False)
    cfg = dict(ck["cfg"])
    use_nw_aux = bool(args.nat_win_aux)
    nw_weight = float(args.nat_win_weight) if use_nw_aux else 0.0
    cfg["use_nat_win_aux"] = use_nw_aux
    cfg["nat_win_weight"] = nw_weight
    model: HexAfterstateNetGen82 = build_gen82_afterstate_9m(
        dropout=args.dropout,
        f_ent=int(cfg.get("f_ent", F_ENT)),
        shared_pair_bias=bool(cfg.get("shared_pair_bias", True)),
        use_nat_win_aux=use_nw_aux,
        nat_win_weight=nw_weight,
    ).to(device)
    model.load_state_dict(ck["state_dict"], strict=not use_nw_aux)
    if use_nw_aux and model.nat_win_head is not None:
        # Zero-init final linear layer so step-0 `sigmoid(0) - sigmoid(0) == 0.0` (exact bit-for-bit Gen 82 start!)
        torch.nn.init.zeros_(model.nat_win_head[-1].weight)
        torch.nn.init.zeros_(model.nat_win_head[-1].bias)

    teacher: HexAfterstateNetGen82 = build_gen82_afterstate_9m(
        dropout=0.0,
        f_ent=int(cfg.get("f_ent", F_ENT)),
        shared_pair_bias=bool(cfg.get("shared_pair_bias", True)),
    ).to(device)
    teacher.load_state_dict(ck["state_dict"])
    teacher.eval()
    for p_t in teacher.parameters():
        p_t.requires_grad = False

    # Freeze entire 200k-board EI-2 Transformer `_encode_clean_board` so `h_board` representations never drift;
    # calibrate only `val_head`, `aux_head`, optional `nat_win_head`, and teacher-KL-anchored `delta_` head!
    trainable_prefixes = ("val_head.", "aux_head.", "nat_win_head.", "delta_")
    for nm, p in model.named_parameters():
        p.requires_grad = nm.startswith(trainable_prefixes)
    n_params = sum(p.numel() for p in model.parameters())
    n_trainable = sum(p.numel() for p in model.parameters() if p.requires_grad)

    init_g83 = evaluate_afterstate_records_v3(model, val64_g83, device, microbatch=48)
    init_pyv = evaluate_afterstate_records_v3(model, py_val, device, microbatch=48)
    init_g82_s = ""
    if val64_g82:
        init_g82 = evaluate_afterstate_records_v3(model, val64_g82, device, microbatch=48)
        init_g82_s = f" | LegacyG82_CRN64={init_g82['pair_auc_10']:.2f}%"
    print(
        f"[Init Frozen Gen82] params={n_params:,} (trainable={n_trainable:,}) | G83_Dev_CRN64={init_g83['pair_auc_10']:.2f}%"
        f"(con={init_g83['pair_auc_10_contested']:.2f}% snr={init_g83['pair_auc_snr']:.2f}% top1_gain={init_g83['top1_gain']:+.2f}) "
        f"ValMAE={init_g83['val_mae']:.4f} 1B2B={init_g83['mae_1b_vs_2b']:.4f} | "
        f"PyAudit={init_pyv['pair_auc_10']:.2f}%(top1_gain={init_pyv['top1_gain']:+.2f}){init_g82_s}",
        flush=True,
    )

    target_py_per_cat = 750
    est_ep_len = len(pure_replay) + len(mcts_replay) + len(eg_recs) * 2 + 4 * target_py_per_cat
    steps_per_ep = max(1, est_ep_len // (args.microbatch * args.grad_accum))
    tot_steps = steps_per_ep * args.epochs
    warm_steps = max(10, int(0.12 * tot_steps))
    opt = torch.optim.AdamW(
        [p for p in model.parameters() if p.requires_grad], lr=args.lr, weight_decay=1e-2, betas=(0.9, 0.98)
    )

    def lr_fn(st: int) -> float:
        if st < warm_steps:
            return float(st + 1) / float(warm_steps)
        pr = min(1.0, float(st - warm_steps) / float(max(1, tot_steps - warm_steps)))
        return 0.05 + 0.95 * 0.5 * (1.0 + math.cos(math.pi * pr))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_fn)
    best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}

    def _selection_score(mg83: dict, mpy: dict) -> float:
        eco_min = min(mg83["pale_auc_10"], mg83["liv_auc_10"], mg83["beast_auc_10"])
        return (
            0.45 * (0.5 * mg83["pair_auc_10"] + 0.5 * mg83["pair_auc_10_contested"])
            + 0.20 * eco_min
            + 0.35 * mpy["pair_auc_10"]
            + 0.12 * (mg83["top1_gain"] + mpy["top1_gain"])
            - 55.0 * mg83["val_mae"]
            - 200.0 * max(0.0, mg83["mae_1b_vs_2b"] - 0.0058)
        )

    best_score = _selection_score(init_g83, init_pyv)
    best_metrics = {"val64_g83": init_g83, "py_audit": init_pyv}

    for ep in range(1, args.epochs + 1):
        t0 = time.perf_counter()
        if device.type == "cuda":
            torch.cuda.reset_peak_memory_stats()
        model.train()
        py_over: List[Dict[str, object]] = []
        for ci in range(4):
            tr_c = py_by_cat[ci]
            if not tr_c:
                continue
            # Upweight Quick Hands kind=45 and R20..32 endgame records inside Exact-Python calibration!
            boosted = []
            for r in tr_c:
                boosted.append(r)
                if int(r.get("has_qh45", 0)) == 1 or int(r.get("round", 1)) >= 20 or int(r["k"]) > 10:
                    boosted.append(r)
            reps = max(1, target_py_per_cat // max(1, len(boosted)))
            py_over.extend((boosted * reps)[:target_py_per_cat])

        mixed = list(pure_replay) + list(mcts_replay) + list(eg_recs) * 2 + py_over
        batches = _bucketed_microbatch_indices(mixed, args.microbatch, rng)

        opt.zero_grad(set_to_none=True)
        acc = 0
        l_sum = 0.0
        l_cnt = 0
        valid_boards = 0
        h2d_ms = 0.0

        for idxs in batches:
            sub = [mixed[j] for j in idxs]
            tot_st = sum(1 + int(r["k"]) for r in sub)
            n_sp = max(1, (tot_st + 447) // 448)
            step_sz = max(1, (len(sub) + n_sp - 1) // n_sp)
            chunks = [sub[ci : ci + step_sz] for ci in range(0, len(sub), step_sz)] if n_sp > 1 else [sub]
            n_sub = max(1, len(sub))
            for ch in chunks:
                if not ch:
                    continue
                th0 = time.perf_counter()
                batch = collate_afterstate_microbatch_v3(ch, device)
                h2d_ms += (time.perf_counter() - th0) * 1000.0
                valid_boards += int(batch["ent"].size(0))

                # Compute frozen EI-2 MCTS teacher policy distribution & value anchor!
                pre_n_t = batch["pre_node_idx"]
                post_n_t = batch["post_node_idx"]
                km_t = batch["k_mask"]
                with torch.no_grad(), torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
                    h_t, vr_t, ax_t = teacher.forward_board_1b(batch["ent"], batch["pair"], batch["glob"])
                    v1b_t = torch.tanh(vr_t)
                    lg_t = teacher.score_candidates_set(
                        h_t[pre_n_t].unsqueeze(1),
                        h_t[post_n_t],
                        batch["cand_pad"],
                        v1b_t[pre_n_t].unsqueeze(1),
                        v1b_t[post_n_t],
                        ax_t[post_n_t],
                        km_t,
                    )
                p_teach = torch.softmax(lg_t.float().masked_fill(~km_t, -1e4), dim=-1)
                # Only inject new policy targets (`alpha=0.35`) on targeted blind-spot records
                # (Quick Hands kind=45, Rounds >= 20, or high-SNR K > 10 where rank 11..24 beats arm 0)!
                pi_raw = batch["pi_pad"].float()
                q_p_t = batch["q_pad"].float()
                se_p_t = batch["se_pad"].float().clamp(min=4.0)
                is_qh_t = torch.tensor(
                    [bool(int(rec_c.get("has_qh45", 0)) == 1) for rec_c in ch], dtype=torch.bool, device=device
                )
                is_r20_t = batch["glob"][pre_n_t, 0].float() >= 0.78
                if q_p_t.size(1) > 10:
                    dq_hi = q_p_t[:, 10:] - q_p_t[:, 0:1]
                    req_hi = torch.clamp(1.8 * se_p_t[:, 10:], min=10.0)
                    is_hi_k_t = ((dq_hi >= req_hi) & km_t[:, 10:]).any(dim=-1)
                else:
                    is_hi_k_t = torch.zeros_like(is_r20_t)
                alpha_t = torch.where(is_qh_t | is_r20_t | is_hi_k_t, 0.30, 0.0).unsqueeze(-1)
                batch["pi_pad"] = (1.0 - alpha_t) * p_teach + alpha_t * pi_raw

                loss, m = compute_afterstate_losses_gen82(
                    model, batch, use_bf16=(device.type == "cuda"), val_weight=args.val_weight, sym_mult=2.5, z_blend=0.0
                )
                # Direct Teacher Policy-KL & Value-Stability Anchor against frozen EI-2 MCTS Gen 82 teacher
                with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
                    h_s_all, vr_s_all, ax_s_all = model.forward_board_1b(batch["ent"], batch["pair"], batch["glob"])
                    v1b_s_all = torch.tanh(vr_s_all)
                    lg_s = model.score_candidates_set(
                        h_s_all[pre_n_t].unsqueeze(1),
                        h_s_all[post_n_t],
                        batch["cand_pad"],
                        v1b_s_all[pre_n_t].unsqueeze(1),
                        v1b_s_all[post_n_t],
                        ax_s_all[post_n_t],
                        km_t,
                    )
                    nw_aux_loss = torch.zeros((), device=device)
                    if use_nw_aux and model.nat_win_head is not None:
                        # Supervise natural-win (`q >= +130`) and natural-loss (`q <= -130`) probabilities;
                        # non-finishing timeout draws (`q in (-130, +130)`) get `[0.0, 0.0]`, penalizing stall states!
                        nw_post_logits = model.nat_win_head(h_s_all[batch["post_idx"]])
                        q_fl = batch["q_flat"].float()
                        y_nw = torch.stack([(q_fl >= 130.0).float(), (q_fl <= -130.0).float()], dim=-1)
                        nw_aux_loss = F.binary_cross_entropy_with_logits(nw_post_logits.float(), y_nw)
                log_ps = F.log_softmax(lg_s.float().masked_fill(~km_t, -1e4), dim=-1)
                kl_teach_vec = (p_teach * (torch.log(p_teach.clamp(min=1e-7)) - log_ps.clamp(min=-20.0))).sum(dim=-1)
                kl_w_vec = 12.0 * (1.0 - alpha_t.squeeze(-1)) + 1.2 * alpha_t.squeeze(-1)
                kl_teach_loss = (kl_teach_vec * kl_w_vec).mean()
                v_anc_loss = F.smooth_l1_loss(v1b_s_all[pre_n_t].float(), v1b_t[pre_n_t].float(), beta=0.04)
                loss = loss + kl_teach_loss + 0.65 * v_anc_loss + 1.25 * nw_aux_loss
                (loss * (float(len(ch)) / float(n_sub * args.grad_accum))).backward()
                l_sum += m["tot"]
                l_cnt += 1
            acc += 1
            if acc >= args.grad_accum:
                torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
                opt.step()
                sched.step()
                opt.zero_grad(set_to_none=True)
                acc = 0
        if acc > 0:
            torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()
            sched.step()
            opt.zero_grad(set_to_none=True)

        ep_dt = time.perf_counter() - t0
        peak_vram = (torch.cuda.max_memory_allocated() / 1e9) if device.type == "cuda" else 0.0
        mg83 = evaluate_afterstate_records_v3(model, val64_g83, device, microbatch=48)
        mpy = evaluate_afterstate_records_v3(model, py_val, device, microbatch=48)
        sc_ep = _selection_score(mg83, mpy)
        leg_s = ""
        if val64_g82:
            mg82 = evaluate_afterstate_records_v3(model, val64_g82, device, microbatch=48)
            leg_s = f" | LegG82={mg82['pair_auc_10']:.2f}%"
            mg83["legacy_g82_pair_auc_10"] = mg82["pair_auc_10"]

        print(
            f"[G83 Ep {ep}/{args.epochs} {ep_dt:.1f}s | {valid_boards/max(1e-3,ep_dt):.0f} boards/s | H2D={h2d_ms:.0f}ms | VRAM={peak_vram:.2f}GB] "
            f"L={l_sum/max(1,l_cnt):.3f} | G83_CRN64={mg83['pair_auc_10']:.2f}%(con={mg83['pair_auc_10_contested']:.2f}% "
            f"P={mg83['pale_auc_10']:.1f}% L={mg83['liv_auc_10']:.1f}% B={mg83['beast_auc_10']:.1f}% top1={mg83['top1_gain']:+.2f}) "
            f"ValMAE={mg83['val_mae']:.4f} 1B2B={mg83['mae_1b_vs_2b']:.4f} | PyAudit={mpy['pair_auc_10']:.2f}%(top1={mpy['top1_gain']:+.2f}){leg_s}",
            flush=True,
        )
        if sc_ep > best_score:
            best_score = sc_ep
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            best_metrics = {"val64_g83": mg83, "py_audit": mpy}
        gc.collect()

    model.load_state_dict(best_state)
    # Frozen-backbone 1B-vs-2B symmetry & calibration polish if needed
    if float(best_metrics["val64_g83"]["mae_1b_vs_2b"]) > 0.0052 or float(best_metrics["val64_g83"]["val_mae"]) > 0.130:
        print("[1B-ValHead Polish] Running frozen-backbone pure-34R + ExactPy value calibration...", flush=True)
        for nm, p in model.named_parameters():
            p.requires_grad = nm.startswith("val_head.")
        opt_vh = torch.optim.AdamW([p for p in model.parameters() if p.requires_grad], lr=1.8e-4, weight_decay=1e-3)
        model.eval()
        pure_mix = list(pure_replay) + list(eg_recs) + list(py_tr)
        for _ in range(2):
            for idxs in _bucketed_microbatch_indices(pure_mix, 64, rng):
                sub_d = [pure_mix[j] for j in idxs]
                b_d = collate_afterstate_microbatch_v3(sub_d, device)
                with torch.amp.autocast("cuda", dtype=torch.bfloat16, enabled=(device.type == "cuda")):
                    _, v_anti_d, v_pos_d, v_neg_d, _, _ = model.forward_board_train(b_d["ent"], b_d["pair"], b_d["glob"])
                v_1b_d = torch.tanh(v_pos_d.float())
                pre_d = b_d["pre_node_idx"]
                qp_d = b_d["q_pad"].float()
                km_d = b_d["k_mask"]
                qex_d = torch.softmax(torch.where(km_d, qp_d / SOFTMAX_TAU, torch.full_like(qp_d, -1e4)), dim=-1)
                vt_d = torch.tanh((0.50 * qp_d[:, 0] + 0.50 * (qex_d * qp_d).sum(dim=-1)) / VALUE_SCALE)
                l_vh = (
                    2.5 * F.smooth_l1_loss(v_1b_d, v_anti_d.float().detach(), beta=0.02)
                    + 1.5 * F.smooth_l1_loss(v_anti_d.float()[pre_d], vt_d, beta=0.06)
                    + 0.8 * ((v_pos_d.float() + v_neg_d.float()) ** 2).mean()
                )
                opt_vh.zero_grad(set_to_none=True)
                l_vh.backward()
                opt_vh.step()
        for p in model.parameters():
            p.requires_grad = True
        mg83_f = evaluate_afterstate_records_v3(model, val64_g83, device, microbatch=48)
        mpy_f = evaluate_afterstate_records_v3(model, py_val, device, microbatch=48)
        best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
        best_metrics = {"val64_g83": mg83_f, "py_audit": mpy_f}
        print(
            f"  -> After Polish: G83_CRN64={mg83_f['pair_auc_10']:.2f}% ValMAE={mg83_f['val_mae']:.4f} 1B2B={mg83_f['mae_1b_vs_2b']:.4f}",
            flush=True,
        )

    out_ckpt = pathlib.Path(args.out_ckpt)
    out_onnx = pathlib.Path(args.out_onnx)
    out_head = pathlib.Path(args.out_head)
    assert "gen82_afterstate" not in out_onnx.name and "gen82_afterstate" not in out_ckpt.name, "Refusing to overwrite frozen Gen 82!"

    torch.save(
        {
            "version": 8,
            "gen": 83,
            "arch": "HexAfterstateNetGen82",
            "value_scale": VALUE_SCALE,
            "softmax_tau": SOFTMAX_TAU,
            "cfg": cfg,
            "state_dict": best_state,
            "val64_g83_metrics": best_metrics["val64_g83"],
            "py_audit_metrics": best_metrics["py_audit"],
            "n_params": n_params,
            "calib_mode": "gen83_6origin_qh45_k24_endgame32_1b",
        },
        out_ckpt,
    )

    trt_cache = out_onnx.parent / ".trt_cache"
    if trt_cache.exists():
        for cf in trt_cache.glob(f"*{out_onnx.stem}*"):
            try:
                cf.unlink()
            except Exception:
                pass

    model.load_state_dict(best_state)
    export_afterstate_gen79_to_onnx(model, out_onnx, out_head)
    print(
        f"\n=== GEN 83 6-ORIGIN CALIBRATION & EXPORT COMPLETE ===\n"
        f"Saved: {out_ckpt.name} | {out_onnx.name} ({_sha256_file(out_onnx)[:16]}...) | {out_head.name} ({_sha256_file(out_head)[:16]}...)\n"
        f"G83_Dev_CRN64: PairAUC={best_metrics['val64_g83']['pair_auc_10']:.2f}% "
        f"(Contested={best_metrics['val64_g83']['pair_auc_10_contested']:.2f}%, Top1Gain={best_metrics['val64_g83']['top1_gain']:+.2f}) | "
        f"PyAudit={best_metrics['py_audit']['pair_auc_10']:.2f}% | "
        f"ValMAE={best_metrics['val64_g83']['val_mae']:.4f} | 1B2B={best_metrics['val64_g83']['mae_1b_vs_2b']:.4f}",
        flush=True,
    )


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gen-only", action="store_true")
    ap.add_argument("--train-only", action="store_true")
    ap.add_argument("--regen", action="store_true")
    ap.add_argument("--n-pure34-shards", type=int, default=4)
    ap.add_argument("--pure-per-eco", type=int, default=5500)
    ap.add_argument("--mcts-per-eco", type=int, default=4000)
    ap.add_argument("--init-ckpt", type=str, default=str(DATA_DIR / "gen82_afterstate_9m.pt"))
    ap.add_argument("--out-ckpt", type=str, default=str(DATA_DIR / "gen83_afterstate_9m.pt"))
    ap.add_argument("--out-onnx", type=str, default=str(DATA_DIR / "gen83_afterstate_9m.onnx"))
    ap.add_argument("--out-head", type=str, default=str(DATA_DIR / "gen83_afterstate_head.bin"))
    ap.add_argument("--epochs", type=int, default=3)
    ap.add_argument("--microbatch", type=int, default=64)
    ap.add_argument("--grad-accum", type=int, default=3)
    ap.add_argument("--lr", type=float, default=2.5e-5)
    ap.add_argument("--val-weight", type=float, default=2.2)
    ap.add_argument("--dropout", type=float, default=0.02)
    ap.add_argument("--nat-win-aux", action="store_true", help="Enable auxiliary natural-win probability head")
    ap.add_argument("--nat-win-weight", type=float, default=0.25)
    args = ap.parse_args()

    if args.gen_only == args.train_only:
        raise SystemExit("ERROR: Specify exactly one of --gen-only or --train-only.")
    if args.gen_only:
        generate_all_cpu_only(args)
    else:
        train_gen83_pure_pytorch(args)


if __name__ == "__main__":
    main()
