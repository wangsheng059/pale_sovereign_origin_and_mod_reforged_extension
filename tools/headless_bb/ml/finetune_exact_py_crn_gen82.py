#!/usr/bin/env python3
"""Gen 82 Phase 2: Strict Two-Process (`--gen-only` / `--train-only`) 4-Ecosystem Train-Only
Exact-Python CRN Calibration + Pure-34R Zero-Bias Value Alignment + ~9M (`8.87M`) ONNX Export.

Strictly follows `Gen 82方案.md` Phase 2 & explicit two-process isolation rule:
  - `--gen-only` (100% CPU-only; zero ORT/TRT/PyTorch CUDA):
      1. Collects 4-way balanced Train-only (`s606..s1010`) Exact-Python CRN True Afterstate nodes
         using promoted Gen 82 Plan A (`GEN82_POLICY_VERSION`) & Ironman `Q_sym` (`VALUE_SCALE=175.0`):
         - Cat 0 (`PalePvE`): Train `Track A` + `Track C` + MD5-isolated `live_telemetry_clean.json` Pale/Ghost states.
         - Cat 1 (`LivingPvE`): Train `Living Track B` + `Peasant16` & `GladElite12` + independent ProcGen Living PvE.
         - Cat 2 (`BeastsPvE`): Independent Train ProcGen Beasts (`Unhold` w/ `fling_back`, `Spider+Direwolf`, `Unhold+Hyena`).
         - Cat 3 (`FairMirror`): Train `mirror_*_s606..s1010` (`Noble19` & `Nomad20`, 34R self-play).
      2. Generates 6 CPU-only 100% pure-34R zero-bias calibration shards (`pure34_g82_00..05.zbin`,
         `n_screen=0, v6r_blend=0, dagger=0, mcts_sims=0, eco_mode=4`) so Value Head calibrates
         strictly on unbiased 34-round terminal expectation (`ValMAE <= 0.125` on `val_crn64_g82.zbin`).
  - `--train-only` (100% pure PyTorch CUDA; zero ORT/TRT):
      Warm-starts from EI-2 `--init-ckpt`, calibrates jointly on Exact-Python + Pure34R (`val_pure_mask=1.0`)
      and 4-way balanced EI-2/EI-1 MCTS policy replay (`val_pure_mask=0.0`), refines `1B-vs-2B <= 0.006`,
      clears stale TRT cache, and exports `gen82_afterstate_9m.pt`, `gen82_afterstate_9m.onnx`, `gen82_afterstate_head.bin`.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import copy
import gc
import json
import math
import os
import pathlib
import pickle
import random
import sys
import time
import zlib
from typing import Dict, List, Tuple

import numpy as np
import torch
import torch.nn.functional as F

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.bench_crn_search import _load_track_splits
from tools.headless_bb.build_living_track_b import (
    _build_enemy_camp as _build_ltb_enemy_camp,
    _extract_split_enemy_pool as _extract_ltb_enemy_pool,
    _gen_living_b_map,
    _pick_tiles as _pick_ltb_tiles,
    TRAIN_SEEDS as LTB_TRAIN_SEEDS,
    build_living_b_glad_elite_12,
    build_living_b_peasant_16,
)
from tools.headless_bb.cli_bench import load_gen75_anchor
from tools.headless_bb.crn_search import _advance_rollout, _sync_crn_actor_seed
from tools.headless_bb.engine import HeadlessBattle
from tools.headless_bb.ml.finetune_exact_py_crn_gen79 import (
    _extract_train_only_enemy_pool,
    _generate_proc_hex_map,
    _make_proc_enemy_squad,
    _make_proc_living_squad,
    _pick_deploy_tiles,
)
from tools.headless_bb.ml.ranker_net import (
    F_CAND,
    F_ENT,
    F_GLOBAL,
    HexAfterstateNetGen82,
    build_gen82_afterstate_9m,
    export_afterstate_gen79_to_onnx,
    swap_perspective_tensors,
    unpack_afterstate_binary,
)
from tools.headless_bb.ml.train_afterstate_gen82 import (
    DATA_DIR,
    SOFTMAX_TAU,
    VALUE_SCALE,
    collate_afterstate_microbatch_v3,
    compute_afterstate_losses_gen82,
    evaluate_afterstate_records_v3,
    load_gen82_real_train_pool,
)
from tools.headless_bb.plan_b_policy import (
    PlanBRustGPUISMCTSPolicy,
    is_pale_company,
    serialize_public_live_json,
)
from tools.headless_bb.policies.params import GEN82_POLICY_VERSION

CALIB_DIR = DATA_DIR / "_tmp_g82_calib"
PY_CALIB_CACHE = CALIB_DIR / "exact_py_afterstate_g82_4way.zbin"
CAT_NAMES = ("PalePvE", "LivingPvE", "BeastsPvE", "FairMirror")

_W_SNAPS: Dict[str, dict] = {}
_W_G75: Dict[str, float] = {}


def _init_worker(snaps: Dict[str, dict], g75: Dict[str, float]):
    global _W_SNAPS, _W_G75
    _W_SNAPS = snaps
    _W_G75 = g75


def _build_gen82_proc_exact_py_snapshots(
    v3_raw: Dict[str, dict], early_raw: Dict[str, dict]
) -> Tuple[Dict[str, dict], List[str], List[str]]:
    """Build Train-only Peasant16 + GladElite12 + Living PvE + Beasts PvE Exact-Python snapshots (`seeds 825101 / 826101`)."""
    epool = _extract_train_only_enemy_pool(v3_raw, early_raw)
    ltb_epool = _extract_ltb_enemy_pool(v3_raw, early_raw, LTB_TRAIN_SEEDS)
    tr_tags = ("_s606_", "_s707_", "_s808_", "_s909_", "_s1010_")
    champ_tr_src = next(v for k, v in sorted(v3_raw.items()) if k.startswith("champ_") and any(t in k for t in tr_tags))
    scourge_tr_src = next(v for k, v in sorted(v3_raw.items()) if k.startswith("scourge_") and any(t in k for t in tr_tags))

    snaps: Dict[str, dict] = {}
    liv_pve_keys: List[str] = []
    beast_pve_keys: List[str] = []

    # 1. Explicit Peasant16 (6 maps) & GladElite12 (6 maps) Train-only Exact-Python snapshots
    pg_sched = [
        ("Peasant16", build_living_b_peasant_16, 16, ("Orc_ML18_Heavy", "Necro_ML17", "Noble_ML16")),
        ("GladElite12", build_living_b_glad_elite_12, 12, ("Nomad_ML16", "Southern_ML16", "Noble_ML16")),
    ]
    idx_pg = 0
    for tier_lbl, r_fn, p_cnt, camps in pg_sched:
        for cp in camps:
            for rep in range(2):
                sd = 824801 + idx_pg * 97 + rep * 31
                idx_pg += 1
                rng = random.Random(sd)
                smap, tname = _gen_living_b_map(rng, "desert" if "Nomad" in cp or "Southern" in cp else "hills")
                p_tiles = _pick_ltb_tiles(smap, "P", p_cnt, rng)
                e_tiles = _pick_ltb_tiles(smap, "E", 20, rng)
                p_actors = r_fn(p_tiles)
                e_actors = _build_ltb_enemy_camp(cp, e_tiles, len(p_actors), ltb_epool)
                key = f"g82_py_{tier_lbl}_{cp}_s{sd}_{tname}"
                snaps[key] = {
                    "key": key,
                    "kind": "g82_proc_livpve",
                    "camp": cp,
                    "terrain": tname,
                    "seed": sd,
                    "oath": 0,
                    "corpsePool": 0,
                    "templates": {},
                    "map": smap,
                    "actors": p_actors + e_actors,
                }
                liv_pve_keys.append(key)

    # 2. Standard 14 independent ProcGen Pure-Living PvE snapshots
    e_fams_liv = ("nomad", "noble", "undead", "barbarian")
    for i in range(14):
        sd = 825101 + i * 103
        rng = random.Random(sd)
        smap, tname = _generate_proc_hex_map(rng)
        style = 3 if (i % 2 == 0) else ((i // 2) % 3)
        tier = (i // 4) % 3
        n_p = 9 if tier == 0 else (10 if tier == 1 else 12)
        p_tiles = _pick_deploy_tiles(smap, "P", n_p, rng)
        e_tiles = _pick_deploy_tiles(smap, "E", 20, rng)
        p_actors = _make_proc_living_squad(style, tier, p_tiles, rng)
        ef = e_fams_liv[i % len(e_fams_liv)]
        e_actors = _make_proc_enemy_squad(ef, tier, e_tiles, len(p_actors), epool, rng)
        key = f"g82_proc_livpve_st{style}_t{tier}_{ef}_s{sd}_{tname}"
        snaps[key] = {
            "key": key,
            "kind": "g82_proc_livpve",
            "camp": ef,
            "terrain": tname,
            "seed": sd,
            "oath": 0,
            "corpsePool": 0,
            "templates": {},
            "map": smap,
            "actors": p_actors + e_actors,
        }
        liv_pve_keys.append(key)

    # 3. 32 independent ProcGen Beasts PvE snapshots (Pure Unholds w/ fling_back, Spider+Direwolf, Unhold+Hyena)
    beast_fams = ("beast_unhold", "beast_swarm", "beast_hyena")
    for i in range(32):
        sd = 826101 + i * 107
        rng = random.Random(sd)
        smap, tname = _generate_proc_hex_map(rng)
        bf = beast_fams[i % len(beast_fams)]
        e_tiles = _pick_deploy_tiles(smap, "E", 20, rng)
        if i < 22:
            style = 3 if (i % 3 == 0) else (i % 3)
            tier = (i // 3) % 3
            n_p = 9 if tier == 0 else (10 if tier == 1 else 12)
            p_tiles = _pick_deploy_tiles(smap, "P", n_p, rng)
            p_actors = _make_proc_living_squad(style, tier, p_tiles, rng)
            e_actors = _make_proc_enemy_squad(bf, tier, e_tiles, len(p_actors), epool, rng)
            oath_id = 0
            cpool = 0
            tmpls = {}
            tag = f"liv_st{style}_t{tier}"
        else:
            p_src = champ_tr_src if (i % 2 == 0) else scourge_tr_src
            oath_id = int(p_src.get("oath", 1 if i % 2 == 0 else 2))
            cpool = int(p_src.get("corpsePool", 0))
            tmpls = copy.deepcopy(p_src.get("templates", {}))
            p_actors = [copy.deepcopy(a) for a in p_src["actors"] if a["side"] == "P"]
            p_tiles = _pick_deploy_tiles(smap, "P", len(p_actors), rng)
            for idx, pa in enumerate(p_actors):
                pa["id"] = idx
                pa["slot"] = idx
                pa["x"], pa["y"] = p_tiles[idx]
                pa["hp"] = pa["hpMax"]
                pa["fat"] = 0
            e_actors = _make_proc_enemy_squad(bf, 2, e_tiles, len(p_actors), epool, rng)
            tag = f"pale_o{oath_id}"

        key = f"g82_proc_beastpve_{tag}_{bf}_s{sd}_{tname}"
        snaps[key] = {
            "key": key,
            "kind": "g82_proc_beastpve",
            "camp": bf,
            "terrain": tname,
            "seed": sd,
            "oath": oath_id,
            "corpsePool": cpool,
            "templates": tmpls,
            "map": smap,
            "actors": p_actors + e_actors,
        }
        beast_pve_keys.append(key)

    return snaps, liv_pve_keys, beast_pve_keys


def _collect_py_atomic_map(job: Tuple[str, int, int, int, bool, int]) -> List[Dict[str, object]]:
    """Collect Gen 82 Exact-Python CRN True Afterstate atomic nodes (`GEN82_POLICY_VERSION`, Ironman `Q_sym`, 34R)."""
    snap_key, base_seed, n_seeds, target_nodes, is_mirror, py_cat = job
    snap = _W_SNAPS[snap_key]
    g75 = _W_G75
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
    rng = np.random.default_rng(base_seed ^ 0x82C4)
    max_per_rnd = 2 if is_mirror else 1

    for rnd in range(1, 15):
        if b.is_battle_over()[0] or len(out) >= target_nodes:
            break
        b.start_new_round()
        rnd_kept = 0
        while b.turn_queue and not b.is_battle_over()[0] and len(out) < target_nodes:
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
                    if u.alive
                    and u.side == 1
                    and not u.is_non_combatant
                    and u.tile >= 0
                    and b.is_tile_visible_to_side(u.tile, 0)
                )
                n_tot_e = sum(1 for u in b.actors if u.alive and u.side == 1 and not u.is_non_combatant)
                samp_p = 0.45 if is_mirror else (0.35 if rnd <= 6 else 0.35)
                if (n_vis_e >= 2 or (n_vis_e >= 1 and n_tot_e <= 2)) and rng.random() < samp_p:
                    with b.public_decision_mask():
                        live_json, rs_ruid = serialize_public_live_json(b, a)
                        raw_b, k_rs, cands_meta = rs.extract_afterstate_batch_bytes(live_json, rs_ruid, 0, False)
                    if k_rs >= 2:
                        rec = unpack_afterstate_binary(raw_b)[0]
                        k_eval = min(int(rec["k"]), 10)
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
                        sc_mat = np.zeros((n_seeds, k_eval), dtype=np.float64)
                        r_sum = np.zeros((k_eval, 2), dtype=np.float64)

                        for si in range(n_seeds):
                            sd = (base_seed + rnd * 1009 + uid * 37 + si * 104729) & 0x7FFFFFFF
                            for ci in range(k_eval):
                                cl = b.clone_for_rollout(rng_seed=sd, ai_rng_seed=sd * 2654435761 + 12345)
                                a_cl = cl.actors[uid]
                                _sync_crn_actor_seed(cl, sd, a_cl)
                                kind_i, d_tile, t_local = cands_meta[ci]
                                tgt_ext = int(actors_j[t_local]["id"]) if (0 <= t_local < len(actors_j)) else -1
                                dx = (d_tile // cl.height) if (d_tile >= 0 and cl.height > 0) else -1
                                dy = (d_tile % cl.height) if (d_tile >= 0 and cl.height > 0) else -1
                                with cl.public_decision_mask():
                                    if kind_i == 0:
                                        res_r = base_pol._step_turn_public(cl, a_cl)
                                    else:
                                        res_r = exec_helper._execute_rust_atomic_action(
                                            cl, a_cl, int(kind_i), tgt_ext, dx, dy, base_pol
                                        )
                                sc = _advance_rollout(
                                    cl,
                                    uid,
                                    res_r,
                                    roll_pol,
                                    opp_pol,
                                    max_horizon_rounds=34,
                                    max_plies=9999,
                                    endgame=True,
                                    sync_seed=sd,
                                )
                                sc_mat[si, ci] = sc
                                end_core = sum(
                                    1
                                    for u in cl.actors
                                    if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon
                                )
                                if end_core < init_core:
                                    r_sum[ci, 0] += 1.0
                                if (
                                    sum(
                                        1
                                        for u in cl.actors
                                        if u.alive and u.side == 0 and "undead" not in u.flags and int(u.morale) <= 1
                                    )
                                    > init_brk
                                ):
                                    r_sum[ci, 1] += 1.0

                        q_vals = sc_mat.mean(axis=0).astype(np.float32)
                        sd_vals = (sc_mat.std(axis=0, ddof=1) if n_seeds > 1 else np.zeros(k_eval)).astype(np.float32)
                        se_vals = np.zeros(k_eval, dtype=np.float32)
                        if n_seeds > 1:
                            diffs = sc_mat - sc_mat[:, 0:1]
                            se_vals[1:] = (diffs[:, 1:].std(axis=0, ddof=1) / np.sqrt(float(n_seeds))).astype(np.float32)

                        qm = float(np.max(q_vals))
                        ex = np.exp(np.clip((q_vals - qm) / SOFTMAX_TAU, -20.0, 0.0))
                        pi_vals = (ex / max(1e-9, float(ex.sum()))).astype(np.float32)
                        v_root = float(0.5 * float(q_vals[0]) + 0.5 * float(np.dot(pi_vals, q_vals)))
                        aux_vals = (r_sum / float(n_seeds)).astype(np.float16)

                        rec["k"] = k_eval
                        rec["eco_id"] = eco_id
                        rec["py_cat"] = py_cat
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
            sf = 0
            did_wait = False
            while a.alive and not a.is_turn_done and a.can_continue_turn() and sf < 10:
                sf += 1
                if b.is_battle_over()[0]:
                    break
                r_step = pol_cur.step_turn(b, a)
                if r_step == "WAIT":
                    b.wait_actor_turn(a)
                    did_wait = True
                    break
                if not r_step:
                    a.is_turn_done = True
                    break
            if not did_wait and a.alive and not a.is_turn_done:
                a.is_turn_done = True
            if a.alive and a.is_turn_done:
                b.on_actor_turn_end(a)

    return out


def generate_calib_data_cpu_only(args) -> None:
    """`--gen-only`: 100% CPU-only generation of Exact-Python 4-way nodes + 6 pure-34R zero-bias shards."""
    CALIB_DIR.mkdir(parents=True, exist_ok=True)
    if not PY_CALIB_CACHE.exists() or args.regen:
        all_snaps, (a_tr, _b_tr_retired, c_tr), (a_ho, b_ho, c_ho) = _load_track_splits()
        raw_v3 = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
        raw_early = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
        raw_liv_b = json.loads((DATA_DIR / "snapshots_living_track_b_v1.json").read_text("utf-8"))["snapshots"]
        holdout_set = set(a_ho) | set(b_ho) | set(c_ho)
        tr_seeds = {"606", "707", "808", "909", "1010"}

        pale_keys = list(a_tr[:28]) + list(c_tr[:16])
        liv_b_tr_keys = [
            k for k in sorted(raw_liv_b.keys()) if any(f"_s{s}_" in k or k.endswith(f"_s{s}") for s in tr_seeds)
        ][:24]
        mirror_keys = [
            k for k in sorted(raw_v3.keys()) if k.startswith("mirror_") and any(f"_s{s}_" in k for s in tr_seeds)
        ]

        for k in pale_keys + liv_b_tr_keys + mirror_keys:
            assert k not in holdout_set, f"LEAKAGE BLOCKED: {k}"
            assert "player1" not in k.lower(), f"RETIRED PLAYER 1 LEAKED: {k}"
            for bad_s in ("_s101_", "_s202_", "_s303_", "_s404_", "_s505_"):
                assert bad_s not in k, f"HOLDOUT SEED LEAKAGE BLOCKED: {k}"

        proc_snaps, proc_liv_keys, proc_beast_keys = _build_gen82_proc_exact_py_snapshots(raw_v3, raw_early)
        sel_snaps: Dict[str, dict] = {}
        for k in pale_keys:
            sel_snaps[k] = all_snaps[k]
        for k in liv_b_tr_keys:
            sel_snaps[k] = raw_liv_b[k]
        for k in mirror_keys:
            sel_snaps[k] = raw_v3[k]
        sel_snaps.update(proc_snaps)

        g75 = load_gen75_anchor()
        py_seeds = int(args.py_seeds)
        jobs: List[Tuple[str, int, int, int, bool, int]] = []
        for k in pale_keys:
            sd = (zlib.crc32(f"g82_py_pale:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
            jobs.append((k, sd, py_seeds, 4, False, 0))
        for k in liv_b_tr_keys:
            sd = (zlib.crc32(f"g82_py_livb:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
            jobs.append((k, sd, py_seeds, 4, False, 1))
        for k in proc_liv_keys:
            sd = (zlib.crc32(f"g82_py_livp:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
            jobs.append((k, sd, py_seeds, 5, False, 1))
        for k in proc_beast_keys:
            sd = (zlib.crc32(f"g82_py_bst:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
            jobs.append((k, sd, py_seeds, 6, False, 2))
        for k in mirror_keys:
            for rep in range(2):
                sd = (zlib.crc32(f"g82_py_mir:{k}:{rep}".encode()) & 0x7FFFFFFF) % 800000 + 1000
                jobs.append((k, sd, py_seeds, 8, True, 3))

        t0 = time.perf_counter()
        n_workers = min(22, max(4, (os.cpu_count() or 8) - 2))
        py_recs: List[Dict[str, object]] = []
        with concurrent.futures.ProcessPoolExecutor(
            max_workers=n_workers, initializer=_init_worker, initargs=(sel_snaps, g75)
        ) as ex:
            for res_list in ex.map(_collect_py_atomic_map, jobs):
                py_recs.extend(res_list)

        cnts = [sum(1 for r in py_recs if int(r.get("py_cat", -1)) == c) for c in range(4)]
        assert all(c > 0 for c in cnts), f"4-way balance check failed: {dict(zip(CAT_NAMES, cnts))}"
        PY_CALIB_CACHE.write_bytes(zlib.compress(pickle.dumps(py_recs), level=3))
        print(
            f"[ExactPy Gen82 4-Way] Saved {len(py_recs)} strict Train atomic nodes "
            f"(PalePvE={cnts[0]}, LivingPvE={cnts[1]}, BeastsPvE={cnts[2]}, FairMirror={cnts[3]}, seeds={py_seeds}) "
            f"in {time.perf_counter()-t0:.1f}s -> {PY_CALIB_CACHE.name}",
            flush=True,
        )
    else:
        print(f"[ExactPy Gen82 4-Way] Reusing existing {PY_CALIB_CACHE}", flush=True)

    # Generate 6 CPU-only 100% pure-34R zero-bias calibration shards (`n_screen=0, v6r_blend=0, dagger=0, mcts_sims=0`)
    real_pool, _ = load_gen82_real_train_pool()
    for si in range(args.n_pure34_shards):
        sp = CALIB_DIR / f"pure34_g82_{si:02d}.zbin"
        if sp.exists() and not args.regen:
            continue
        t0 = time.perf_counter()
        raw_b, n_kept, _ = rs.generate_afterstate_dataset_bytes(
            real_pool,
            576,
            6,
            0,      # STRICT ZERO PRE-SCREENING
            28,     # Pure 28-CRN 34R terminal across all K<=24
            0.0,
            1.0,
            8277001 + si * 104729,
            True,   # adv_hvt_min=True matching val_crn64_g82 1:1!
            0.0,
            4,      # eco_mode=4 (Ghost 6-branch + Peasant16 + GladElite12 + gen82_living_tactics=true)
            28,
            0.0,    # ZERO V_H BLEND
            0.0,    # ZERO DAGGER
            6,
            0,      # ZERO NN MCTS SIMS (100% CPU-only!)
        )
        comp = zlib.compress(raw_b, level=2)
        sp.write_bytes(comp)
        print(
            f"  [Pure34R_G82 Shard {si+1:02d}/{args.n_pure34_shards:02d}] kept={n_kept:,} "
            f"zbin={len(comp)/1e6:.1f}MB ({time.perf_counter()-t0:.1f}s)",
            flush=True,
        )


def _sample_4way_from_shards(shard_paths: List[pathlib.Path], n_per_eco: int, pure_val_flag: int, seed: int) -> List[Dict[str, object]]:
    rng = np.random.default_rng(seed)
    buckets: List[List[Dict[str, object]]] = [[], [], [], []]
    per_sh_cap = max(250, (n_per_eco // max(1, len(shard_paths))) + 450)
    for sp in shard_paths:
        recs = unpack_afterstate_binary(zlib.decompress(sp.read_bytes()))
        by_e: List[List[Dict[str, object]]] = [[], [], [], []]
        for r in recs:
            ei = int(r["eco_id"])
            if 0 <= ei < 4:
                r["is_pure_val"] = pure_val_flag
                by_e[ei].append(r)
        for ei in range(4):
            if by_e[ei]:
                take = min(len(by_e[ei]), per_sh_cap)
                idx = rng.choice(len(by_e[ei]), size=take, replace=False)
                buckets[ei].extend(by_e[ei][int(j)] for j in idx)
        del recs
    out: List[Dict[str, object]] = []
    for ei in range(4):
        b = buckets[ei]
        take = min(len(b), n_per_eco)
        if take > 0:
            idx = rng.choice(len(b), size=take, replace=False)
            out.extend(b[int(j)] for j in idx)
    return out


def train_calibration_pure_pytorch(args) -> None:
    """`--train-only`: 100% pure PyTorch CUDA 4-ecosystem Exact-Python + Pure34R calibration & ONNX export."""
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"[Calib Gen82 Pure-PyTorch] Device={device}", flush=True)

    assert PY_CALIB_CACHE.exists(), f"Missing {PY_CALIB_CACHE}; run with --gen-only first!"
    py_recs = pickle.loads(zlib.decompress(PY_CALIB_CACHE.read_bytes()))
    for r in py_recs:
        r["is_pure_val"] = 1

    rng = np.random.default_rng(8282)
    py_tr: List[Dict[str, object]] = []
    py_val: List[Dict[str, object]] = []
    py_by_cat: List[List[Dict[str, object]]] = [[], [], [], []]
    for ci in range(4):
        cat_r = [r for r in py_recs if int(r.get("py_cat", -1)) == ci]
        idx = rng.permutation(len(cat_r))
        n_v = max(20, int(0.18 * len(cat_r)))
        py_val.extend(cat_r[int(j)] for j in idx[:n_v])
        tr_c = [cat_r[int(j)] for j in idx[n_v:]]
        py_by_cat[ci] = tr_c
        py_tr.extend(tr_c)

    pure_shards = sorted(CALIB_DIR.glob("pure34_g82_*.zbin"))[: args.n_pure34_shards]
    assert len(pure_shards) >= 1, f"Missing pure34_g82_*.zbin in {CALIB_DIR}; run with --gen-only first!"
    pure_replay = _sample_4way_from_shards(pure_shards, n_per_eco=args.pure_per_eco, pure_val_flag=1, seed=8283)

    mcts_dir = pathlib.Path(args.mcts_shard_dir)
    mcts_shards = sorted(mcts_dir.glob("shard_*.zbin"))
    mcts_replay = _sample_4way_from_shards(mcts_shards, n_per_eco=args.mcts_per_eco, pure_val_flag=0, seed=8284)

    val_dir = pathlib.Path(args.val_dir)
    val32_recs = unpack_afterstate_binary(zlib.decompress((val_dir / "val_crn32_g82.zbin").read_bytes()))
    val64_recs = unpack_afterstate_binary(zlib.decompress((val_dir / "val_crn64_g82.zbin").read_bytes()))

    ck = torch.load(args.init_ckpt, map_location=device, weights_only=False)
    cfg = ck["cfg"]
    model: HexAfterstateNetGen82 = build_gen82_afterstate_9m(
        dropout=args.dropout,
        f_ent=int(cfg.get("f_ent", F_ENT)),
        shared_pair_bias=bool(cfg.get("shared_pair_bias", True)),
    ).to(device)
    model.load_state_dict(ck["state_dict"])
    n_params = sum(p.numel() for p in model.parameters())

    init_m64 = evaluate_afterstate_records_v3(model, val64_recs, device, microbatch=48)
    print(
        f"[Init PreCal] CRN64={init_m64['pair_auc_10']:.2f}%(snr={init_m64['pair_auc_snr']:.2f}% con={init_m64['pair_auc_10_contested']:.2f}%) "
        f"ValMAE={init_m64['val_mae']:.4f} 1B2B={init_m64['mae_1b_vs_2b']:.4f}",
        flush=True,
    )

    target_py_per_cat = 2800
    est_ep_len = len(pure_replay) + len(mcts_replay) + 4 * target_py_per_cat
    steps_per_ep = max(1, est_ep_len // (args.microbatch * args.grad_accum))
    tot_steps = steps_per_ep * args.epochs
    warm_steps = max(15, int(0.08 * tot_steps))
    opt = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=2e-2, betas=(0.9, 0.98))

    def lr_fn(st: int) -> float:
        if st < warm_steps:
            return float(st + 1) / float(warm_steps)
        pr = min(1.0, float(st - warm_steps) / float(max(1, tot_steps - warm_steps)))
        return 0.05 + 0.95 * 0.5 * (1.0 + math.cos(math.pi * pr))

    sched = torch.optim.lr_scheduler.LambdaLR(opt, lr_fn)
    best_score = -1e9
    best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
    best_m = (init_m64, init_m64)

    for ep in range(1, args.epochs + 1):
        t0 = time.perf_counter()
        model.train()
        py_over: List[Dict[str, object]] = []
        for ci in range(4):
            tr_c = py_by_cat[ci]
            reps = max(1, target_py_per_cat // max(1, len(tr_c)))
            py_over.extend(tr_c * reps)
        mixed = list(pure_replay) + list(mcts_replay) + py_over
        perm = rng.permutation(len(mixed))

        opt.zero_grad(set_to_none=True)
        acc = 0
        l_sum = 0.0
        l_cnt = 0
        for st_i in range(0, len(perm), args.microbatch):
            idxs = perm[st_i : st_i + args.microbatch]
            if len(idxs) < 8:
                continue
            sub = [mixed[int(j)] for j in idxs]
            tot_st = sum(1 + int(r["k"]) for r in sub)
            n_sp = max(1, (tot_st + 447) // 448)
            chunks = (
                [sub[ci : ci + max(1, (len(sub) + n_sp - 1) // n_sp)] for ci in range(0, len(sub), max(1, (len(sub) + n_sp - 1) // n_sp))]
                if n_sp > 1
                else [sub]
            )
            n_sub = max(1, len(sub))
            for ch in chunks:
                if not ch:
                    continue
                batch = collate_afterstate_microbatch_v3(ch, device)
                loss, m = compute_afterstate_losses_gen82(
                    model, batch, use_bf16=(device.type == "cuda"), val_weight=args.val_weight, sym_mult=2.5, z_blend=0.0
                )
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

        m32 = evaluate_afterstate_records_v3(model, val32_recs, device, microbatch=48)
        m64 = evaluate_afterstate_records_v3(model, val64_recs, device, microbatch=48)
        mpy = evaluate_afterstate_records_v3(model, py_val, device, microbatch=48)
        eco_min = min(m64["pale_auc_10"], m64["liv_auc_10"], m64["beast_auc_10"], m64["mirror_auc_10"])
        comb = (
            0.20 * m32["pair_auc_10"]
            + 0.45 * (0.5 * m64["pair_auc_10"] + 0.5 * m64["pair_auc_10_contested"])
            + 0.15 * eco_min
            + 0.20 * mpy["pair_auc_10"]
            - 60.0 * m64["val_mae"]
            - 200.0 * max(0.0, m64["mae_1b_vs_2b"] - 0.0058)
        )
        print(
            f"[Calib Ep {ep}/{args.epochs} {time.perf_counter()-t0:.1f}s] L={l_sum/max(1,l_cnt):.3f} | "
            f"CRN64={m64['pair_auc_10']:.2f}%(snr={m64['pair_auc_snr']:.2f}% con={m64['pair_auc_10_contested']:.2f}% foc={m64['pair_auc_10_focal']:.2f}% "
            f"P={m64['pale_auc_10']:.1f}% L={m64['liv_auc_10']:.1f}% B={m64['beast_auc_10']:.1f}% M={m64['mirror_auc_10']:.1f}%) "
            f"ValMAE={m64['val_mae']:.4f}(1B={m64['val_mae_1b']:.4f}) 1B2B={m64['mae_1b_vs_2b']:.4f} | PyVal={mpy['pair_auc_10']:.2f}%(VMAE={mpy['val_mae']:.4f})",
            flush=True,
        )
        if comb > best_score:
            best_score = comb
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            best_m = (m32, m64)
        gc.collect()

    model.load_state_dict(best_state)
    # Final frozen-backbone val_head polish if needed so `ValMAE <= 0.125` and `1B2B <= 0.006`
    if float(best_m[1]["mae_1b_vs_2b"]) > 0.0052 or float(best_m[1]["val_mae"]) > 0.125:
        print("[1B-ValHead Polish] Running frozen-backbone pure-34R + ExactPy value calibration...", flush=True)
        for nm, p in model.named_parameters():
            p.requires_grad = nm.startswith("val_head.")
        opt_vh = torch.optim.AdamW([p for p in model.parameters() if p.requires_grad], lr=2.0e-4, weight_decay=1e-3)
        model.eval()
        pure_mix = list(pure_replay) + list(py_tr) * 3
        for _ in range(2):
            pm = rng.permutation(len(pure_mix))
            for st_i in range(0, len(pm), 64):
                sub_d = [pure_mix[int(j)] for j in pm[st_i : st_i + 64]]
                if len(sub_d) < 8:
                    continue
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
        m32_f = evaluate_afterstate_records_v3(model, val32_recs, device, microbatch=48)
        m64_f = evaluate_afterstate_records_v3(model, val64_recs, device, microbatch=48)
        best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
        best_m = (m32_f, m64_f)
        print(
            f"  -> After Polish: CRN64={m64_f['pair_auc_10']:.2f}%(snr={m64_f['pair_auc_snr']:.2f}%) "
            f"ValMAE={m64_f['val_mae']:.4f} 1B2B={m64_f['mae_1b_vs_2b']:.4f}",
            flush=True,
        )

    out_ckpt = pathlib.Path(args.out_ckpt)
    out_onnx = pathlib.Path(args.out_onnx)
    out_head = pathlib.Path(args.out_head)
    torch.save(
        {
            "version": 7,
            "gen": 82,
            "arch": "HexAfterstateNetGen82",
            "value_scale": VALUE_SCALE,
            "softmax_tau": SOFTMAX_TAU,
            "cfg": cfg,
            "state_dict": best_state,
            "val_metrics": best_m[0],
            "val64_metrics": best_m[1],
            "n_params": n_params,
            "calib_mode": "gen82_4eco_exact_py_pure34_1b",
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
        f"\n=== GEN 82 EXACT-PYTHON + PURE34R CALIBRATION COMPLETE ===\n"
        f"Saved: {out_ckpt.name} | {out_onnx.name} | {out_head.name}\n"
        f"CRN64: PairAUC={best_m[1]['pair_auc_10']:.2f}% (SNR={best_m[1]['pair_auc_snr']:.2f}%, Contested={best_m[1]['pair_auc_10_contested']:.2f}%) | "
        f"ValMAE={best_m[1]['val_mae']:.4f} | 1B2B={best_m[1]['mae_1b_vs_2b']:.4f}",
        flush=True,
    )


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--gen-only", action="store_true")
    ap.add_argument("--train-only", action="store_true")
    ap.add_argument("--regen", action="store_true")
    ap.add_argument("--py-seeds", type=int, default=8)
    ap.add_argument("--n-pure34-shards", type=int, default=6)
    ap.add_argument("--pure-per-eco", type=int, default=6500)
    ap.add_argument("--mcts-per-eco", type=int, default=5500)
    ap.add_argument("--mcts-shard-dir", type=str, default=str(DATA_DIR / "_tmp_g82_ei2_shards"))
    ap.add_argument("--val-dir", type=str, default=str(DATA_DIR / "_tmp_g82_ei1_shards"))
    ap.add_argument("--init-ckpt", type=str, default=str(DATA_DIR / "gen82_afterstate_9m_precal.pt"))
    ap.add_argument("--out-ckpt", type=str, default=str(DATA_DIR / "gen82_afterstate_9m.pt"))
    ap.add_argument("--out-onnx", type=str, default=str(DATA_DIR / "gen82_afterstate_9m.onnx"))
    ap.add_argument("--out-head", type=str, default=str(DATA_DIR / "gen82_afterstate_head.bin"))
    ap.add_argument("--epochs", type=int, default=4)
    ap.add_argument("--microbatch", type=int, default=64)
    ap.add_argument("--grad-accum", type=int, default=3)
    ap.add_argument("--lr", type=float, default=1.6e-4)
    ap.add_argument("--val-weight", type=float, default=2.6)
    ap.add_argument("--dropout", type=float, default=0.06)
    args = ap.parse_args()

    if args.gen_only == args.train_only:
        raise SystemExit("ERROR: Specify exactly one of --gen-only or --train-only.")

    if args.gen_only:
        generate_calib_data_cpu_only(args)
    else:
        train_calibration_pure_pytorch(args)


if __name__ == "__main__":
    main()
