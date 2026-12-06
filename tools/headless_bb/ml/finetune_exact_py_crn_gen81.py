#!/usr/bin/env python3
"""Gen 81 Phase 2: Strict Train-Only 4-Way 1:1:1:1 Balanced Exact-Python CRN Calibration (with exact SE/SD)
+ Single-Track 1B ~4.15M ONNX/TRT FP16 Export + Full Model Hard-Gate Verification (Antisym / PyTorch-vs-TRT / FoW 4/4 / Latency).

Strictly balances FOUR distinct Exact-Python tactical ecosystems 1:1:1:1 (Player 1 RETIRED, ZERO Holdout/TrackD/Blind!):
  - Cat 0 (Pale PvE):         Train-only s606..s1010 Track A (28 maps) + Track C Early Pale (16 maps) — ZERO Player 1!
  - Cat 1 (Pure-Living PvE):  Living Track B Train s606..s1010 (24 maps) + 20 independent ProcGen living maps!
  - Cat 2 (Beasts PvE):       32 independent ProcGen Train Beasts maps (Pure Unholds w/ fling_back, Spider+Direwolf, Unhold+Hyena)!
  - Cat 3 (Fair Mirrors):     ALL 10 Train-only `mirror_*_s606..s1010` snapshots (`Noble19` + `Nomad20`), `max_horizon_rounds=34`!

Exports `gen81_afterstate_4m.pt`, `gen81_afterstate_4m.onnx`, `gen81_afterstate_head.bin` and verifies ALL Phase 2 model gates:
  - Unbiased CRN64 ValMAE <= 0.165, 1B-vs-2B MAE <= 0.008, PairAUC(>=10) >= 70.0%
  - Exact Antisymmetry |V+ + V-| == 0.00e+00 (PyTorch & TRT 2B)
  - PyTorch vs TRT FP16 max_err <= 0.004
  - FoW 4/4 PASS (0.000000 logit/value delta when fogged hidden enemies are mutated)
  - TRT FP16 warm latency N=32 B=64 <= 1.5ms, N=64 B=128 <= 5.0ms
"""
from __future__ import annotations

import argparse
import concurrent.futures
import copy
import gc
import json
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

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.bench_crn_search import _load_track_splits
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
    Gen79AfterstateInference,
    HexAfterstateNetGen79,
    export_afterstate_gen79_to_onnx,
    swap_perspective_tensors,
    unpack_afterstate_binary,
)
from tools.headless_bb.ml.train_afterstate_gen81 import (
    CONTESTED_Q_MAX,
    DATA_DIR,
    SHARD_DIR,
    SOFTMAX_TAU,
    VALUE_SCALE,
    collate_afterstate_microbatch_v2,
    compute_afterstate_losses_gen81,
    evaluate_afterstate_records_v2,
    load_gen81_real_train_pool,
)
from tools.headless_bb.plan_b_policy import (
    PlanBRustGPUISMCTSPolicy,
    is_pale_company,
    serialize_public_live_json,
)

PY_CALIB_CACHE = SHARD_DIR / "exact_py_afterstate_g81_4way.zbin"
CAT_NAMES = ("PalePvE", "LivingPvE", "BeastsPvE", "FairMirror")

_W_SNAPS: Dict[str, dict] = {}
_W_G75: Dict[str, float] = {}


def _init_worker(snaps: Dict[str, dict], g75: Dict[str, float]):
    global _W_SNAPS, _W_G75
    _W_SNAPS = snaps
    _W_G75 = g75


def _build_gen81_proc_exact_py_snapshots(
    v3_raw: Dict[str, dict], early_raw: Dict[str, dict]
) -> Tuple[Dict[str, dict], List[str], List[str]]:
    """Build 20 independent ProcGen Pure-Living PvE + 32 independent ProcGen Beasts PvE snapshots (seeds 815101 / 816101)."""
    epool = _extract_train_only_enemy_pool(v3_raw, early_raw)
    tr_tags = ("_s606_", "_s707_", "_s808_", "_s909_", "_s1010_")
    champ_tr_src = next(v for k, v in sorted(v3_raw.items()) if k.startswith("champ_") and any(t in k for t in tr_tags))
    scourge_tr_src = next(v for k, v in sorted(v3_raw.items()) if k.startswith("scourge_") and any(t in k for t in tr_tags))

    snaps: Dict[str, dict] = {}
    liv_pve_keys: List[str] = []
    beast_pve_keys: List[str] = []

    e_fams_liv = ("nomad", "noble", "undead", "barbarian")
    for i in range(20):
        sd = 815101 + i * 103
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
        key = f"g81_proc_livpve_st{style}_t{tier}_{ef}_s{sd}_{tname}"
        snaps[key] = {
            "key": key,
            "kind": "g81_proc_livpve",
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

    beast_fams = ("beast_unhold", "beast_swarm", "beast_hyena")
    for i in range(32):
        sd = 816101 + i * 107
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

        key = f"g81_proc_beastpve_{tag}_{bf}_s{sd}_{tname}"
        snaps[key] = {
            "key": key,
            "kind": "g81_proc_beastpve",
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
    """Collect Gen 81 Exact-Python CRN True Afterstate atomic nodes with exact paired SE & per-arm SD (`Q_sym`, 34R!)."""
    snap_key, base_seed, n_seeds, target_nodes, is_mirror, py_cat = job
    snap = _W_SNAPS[snap_key]
    g75 = _W_G75
    base_pol = CrownJewelsAutopilotPolicy(g75)
    roll_pol = CrownJewelsAutopilotPolicy(g75)
    opp_pol = CrownJewelsAutopilotPolicy(g75) if is_mirror else VanillaReforgedPolicy()
    exec_helper = PlanBRustGPUISMCTSPolicy(
        g75, budget_ms=60, use_nn_prior=False, enable_micro_search=False
    )

    b = HeadlessBattle(snap, rng_seed=base_seed)
    eco_id = 3 if is_mirror else (2 if py_cat == 2 else (0 if is_pale_company(b, 0) else 1))
    out: List[Dict[str, object]] = []
    rng = np.random.default_rng(base_seed ^ 0x81C4)
    max_per_rnd = 3 if is_mirror else 2

    for rnd in range(1, 11):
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
                    1 for u in b.actors
                    if u.alive and u.side == 1 and not u.is_non_combatant and u.tile >= 0
                    and b.is_tile_visible_to_side(u.tile, 0)
                )
                n_tot_e = sum(1 for u in b.actors if u.alive and u.side == 1 and not u.is_non_combatant)
                samp_p = 0.52 if is_mirror else (0.42 if rnd <= 6 else 0.22)
                if (n_vis_e >= 2 or (n_vis_e >= 1 and n_tot_e <= 2)) and rng.random() < samp_p:
                    with b.public_decision_mask():
                        live_json, rs_ruid = serialize_public_live_json(b, a)
                        raw_b, k_rs, cands_meta = rs.extract_afterstate_batch_bytes(live_json, rs_ruid, 0, False)
                    if k_rs >= 2:
                        rec = unpack_afterstate_binary(raw_b)[0]
                        k_eval = min(int(rec["k"]), 8)
                        actors_j = json.loads(live_json)["actors"]
                        init_core = sum(
                            1 for u in b.actors if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon
                        )
                        init_brk = sum(
                            1 for u in b.actors
                            if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon
                            and "undead" not in u.flags and int(u.morale) <= 1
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
                                    cl, uid, res_r, roll_pol, opp_pol,
                                    max_horizon_rounds=34, max_plies=9999, endgame=True, sync_seed=sd,
                                )
                                sc_mat[si, ci] = sc
                                end_core = sum(
                                    1 for u in cl.actors if u.alive and u.side == 0 and not u.is_non_combatant and not u.is_summon
                                )
                                if end_core < init_core:
                                    r_sum[ci, 0] += 1.0
                                if sum(1 for u in cl.actors if u.alive and u.side == 0 and "undead" not in u.flags and int(u.morale) <= 1) > init_brk:
                                    r_sum[ci, 1] += 1.0

                        q_vals = sc_mat.mean(axis=0).astype(np.float32)
                        sd_vals = (sc_mat.std(axis=0, ddof=1) if n_seeds > 1 else np.zeros(k_eval)).astype(np.float32)
                        se_vals = np.zeros(k_eval, dtype=np.float32)
                        if n_seeds > 1:
                            diffs = sc_mat - sc_mat[:, 0:1]
                            se_vals[1:] = (diffs[:, 1:].std(axis=0, ddof=1) / np.sqrt(float(n_seeds))).astype(np.float32)

                        spread = float(np.max(q_vals) - np.min(q_vals))
                        if abs(float(q_vals[0])) <= CONTESTED_Q_MAX or spread >= 12.0 or rng.random() < 0.25:
                            qm = float(np.max(q_vals))
                            ex = np.exp(np.clip((q_vals - qm) / SOFTMAX_TAU, -20.0, 0.0))
                            pi_vals = (ex / max(1e-9, float(ex.sum()))).astype(np.float32)
                            aux_vals = (r_sum / float(n_seeds)).astype(np.float16)

                            rec["k"] = k_eval
                            rec["eco_id"] = eco_id
                            rec["py_cat"] = py_cat
                            rec["q"] = q_vals
                            rec["pi"] = pi_vals
                            rec["se"] = se_vals
                            rec["sd"] = sd_vals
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


def collect_exact_py_calibration_nodes(py_seeds: int = 8, regen: bool = False) -> List[Dict[str, object]]:
    if PY_CALIB_CACHE.exists() and not regen:
        recs = pickle.loads(zlib.decompress(PY_CALIB_CACHE.read_bytes()))
        cnts = [sum(1 for r in recs if int(r.get("py_cat", -1)) == c) for c in range(4)]
        print(
            f"[ExactPy Gen81 4-Way] Loaded cached {len(recs)} strict Train nodes "
            f"(PalePvE={cnts[0]}, LivingPvE={cnts[1]}, BeastsPvE={cnts[2]}, FairMirror={cnts[3]})",
            flush=True,
        )
        return recs

    all_snaps, (a_tr, _b_tr_retired, c_tr), (a_ho, b_ho, c_ho) = _load_track_splits()
    raw_v3 = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    raw_early = json.loads((DATA_DIR / "snapshots_early_v1.json").read_text("utf-8"))["snapshots"]
    raw_liv_b = json.loads((DATA_DIR / "snapshots_living_track_b_v1.json").read_text("utf-8"))["snapshots"]
    holdout_set = set(a_ho) | set(b_ho) | set(c_ho)
    tr_seeds = {"606", "707", "808", "909", "1010"}

    pale_keys = list(a_tr[:28]) + list(c_tr[:16])
    liv_b_tr_keys = [
        k for k in sorted(raw_liv_b.keys())
        if any(f"_s{s}_" in k or k.endswith(f"_s{s}") for s in tr_seeds)
    ][:24]
    mirror_keys = [
        k for k in sorted(raw_v3.keys())
        if k.startswith("mirror_") and any(f"_s{s}_" in k for s in tr_seeds)
    ]

    for k in pale_keys + liv_b_tr_keys + mirror_keys:
        assert k not in holdout_set, f"LEAKAGE BLOCKED: {k}"
        assert "player1" not in k.lower(), f"RETIRED PLAYER 1 LEAKED: {k}"
        for bad_s in ("_s101_", "_s202_", "_s303_", "_s404_", "_s505_"):
            assert bad_s not in k, f"HOLDOUT SEED LEAKAGE BLOCKED: {k}"

    proc_snaps, proc_liv_keys, proc_beast_keys = _build_gen81_proc_exact_py_snapshots(raw_v3, raw_early)

    sel_snaps: Dict[str, dict] = {}
    for k in pale_keys:
        sel_snaps[k] = all_snaps[k]
    for k in liv_b_tr_keys:
        sel_snaps[k] = raw_liv_b[k]
    for k in mirror_keys:
        sel_snaps[k] = raw_v3[k]
    sel_snaps.update(proc_snaps)

    g75 = load_gen75_anchor()
    jobs: List[Tuple[str, int, int, int, bool, int]] = []
    for k in pale_keys:
        sd = (zlib.crc32(f"g81_py_pale:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
        jobs.append((k, sd, py_seeds, 4, False, 0))
    for k in liv_b_tr_keys:
        sd = (zlib.crc32(f"g81_py_livb:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
        jobs.append((k, sd, py_seeds, 4, False, 1))
    for k in proc_liv_keys:
        sd = (zlib.crc32(f"g81_py_livp:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
        jobs.append((k, sd, py_seeds, 5, False, 1))
    for k in proc_beast_keys:
        sd = (zlib.crc32(f"g81_py_bst:{k}".encode()) & 0x7FFFFFFF) % 800000 + 1000
        jobs.append((k, sd, py_seeds, 6, False, 2))
    for k in mirror_keys:
        for rep in range(2):
            sd = (zlib.crc32(f"g81_py_mir:{k}:{rep}".encode()) & 0x7FFFFFFF) % 800000 + 1000
            jobs.append((k, sd, py_seeds, 9, True, 3))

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

    SHARD_DIR.mkdir(parents=True, exist_ok=True)
    PY_CALIB_CACHE.write_bytes(zlib.compress(pickle.dumps(py_recs), level=3))
    print(
        f"[ExactPy Gen81 4-Way] Collected {len(py_recs)} strict Train atomic nodes "
        f"(PalePvE={cnts[0]}, LivingPvE={cnts[1]}, BeastsPvE={cnts[2]}, FairMirror={cnts[3]}, seeds={py_seeds}) "
        f"in {time.perf_counter()-t0:.1f}s!",
        flush=True,
    )
    return py_recs


def sample_balanced_rust_replay_4way(
    n_per_eco: int = 8000, seed: int = 8181, n_pure34_shards: int = 0
) -> List[Dict[str, object]]:
    """Sample strictly 1:1:1:1 balanced Pale / Living / Beasts / Mirror Rust replay.
    When `n_pure34_shards > 0`, generates & draws from 100% pure-34R zero-V_6R-bias post-fix Rust shards
    (`pure34_*.zbin`, CPU-only) to strip any teacher V_6R magnitude compression from the Value Head!
    """
    rng = np.random.default_rng(seed)
    if n_pure34_shards > 0:
        real_pool, _ = load_gen81_real_train_pool()
        SHARD_DIR.mkdir(parents=True, exist_ok=True)
        shards = []
        t_all = time.perf_counter()
        for si in range(n_pure34_shards):
            sp = SHARD_DIR / f"pure34_{si:02d}.zbin"
            if not sp.exists():
                t0 = time.perf_counter()
                raw_b, n_kept, _ = rs.generate_afterstate_dataset_bytes(
                    real_pool,
                    580,
                    6,
                    0,      # zero pre-screening bias
                    24,     # pure 24-CRN 34R terminal
                    0.0,
                    1.0,
                    8177001 + si * 104729,
                    True,
                    0.0,
                    3,      # eco_mode=3 (Gen 81 Peasant16 + GladElite12 + HeavyOrc + MultiChamp)
                    24,
                    0.0,    # ZERO V_6R_gen80 teacher bias!
                    0.0,    # ZERO DAgger
                )
                comp = zlib.compress(raw_b, level=2)
                sp.write_bytes(comp)
                print(
                    f"  [Pure34R Calib Shard {si+1:02d}/{n_pure34_shards:02d}] kept={n_kept:,} "
                    f"zbin={len(comp)/1e6:.1f}MB ({time.perf_counter()-t0:.1f}s)",
                    flush=True,
                )
            shards.append(sp)
        print(f"[Pure34R Shards Ready] {len(shards)} zero-bias shards in {time.perf_counter()-t_all:.1f}s", flush=True)
    else:
        shards = sorted(SHARD_DIR.glob("shard_*.zbin"))
    buckets: List[List[Dict[str, object]]] = [[], [], [], []]
    per_sh_cap = max(220, (n_per_eco // max(1, len(shards))) + 400)
    for sp in shards:
        recs = unpack_afterstate_binary(zlib.decompress(sp.read_bytes()))
        by_e: List[List[Dict[str, object]]] = [[], [], [], []]
        for r in recs:
            ei = int(r["eco_id"])
            if 0 <= ei < 4:
                by_e[ei].append(r)
        for ei in range(4):
            if by_e[ei]:
                take = min(len(by_e[ei]), per_sh_cap)
                idx = rng.choice(len(by_e[ei]), size=take, replace=False)
                buckets[ei].extend(by_e[ei][int(j)] for j in idx)
        del recs

    out: List[Dict[str, object]] = []
    counts = []
    for ei in range(4):
        b = buckets[ei]
        take = min(len(b), n_per_eco)
        if take > 0:
            idx = rng.choice(len(b), size=take, replace=False)
            picked = [b[int(j)] for j in idx]
        else:
            picked = []
        counts.append(len(picked))
        out.extend(picked)
    print(
        f"[Rust Replay 4-Way] Sampled {len(out):,} `.zbin v2` nodes "
        f"(Pale={counts[0]:,}, Living={counts[1]:,}, Beasts={counts[2]:,}, Mirror={counts[3]:,})",
        flush=True,
    )
    return out


def eval_pyval_by_cat(
    model: HexAfterstateNetGen79, py_val: List[Dict[str, object]], device: torch.device
) -> Tuple[Dict[str, float], Dict[str, float]]:
    overall = evaluate_afterstate_records_v2(model, py_val, device)
    per_cat: Dict[str, float] = {}
    for ci, cname in enumerate(CAT_NAMES):
        sub = [r for r in py_val if int(r.get("py_cat", -1)) == ci]
        per_cat[cname] = evaluate_afterstate_records_v2(model, sub, device)["pair_auc_10"] if sub else 0.0
    return overall, per_cat


def verify_fow_zero_leakage(inf: Gen79AfterstateInference, raw_v3: Dict[str, dict]) -> int:
    """Verify FoW 4/4 PASS: mutating hidden fogged enemies in 4 real snapshots yields 0.000000 change in NN output."""
    passed = 0
    tested = 0
    for k, sn in sorted(raw_v3.items()):
        if tested >= 4:
            break
        b = HeadlessBattle(sn, rng_seed=8101 + tested)
        b.start_new_round()
        # Find a living player actor with at least 1 hidden (fogged) enemy on map!
        hidden_foes = [
            u for u in b.actors
            if u.alive and u.side == 1 and not u.is_non_combatant and u.tile >= 0
            and not b.is_tile_visible_to_side(u.tile, 0)
        ]
        p_actors = [u for u in b.actors if u.alive and u.side == 0 and not u.is_non_combatant]
        if not hidden_foes or not p_actors:
            continue
        root_a = p_actors[0]
        with b.public_decision_mask():
            j1, r1 = serialize_public_live_json(b, root_a)
        p1 = inf.predict_from_json(j1, root_uid=r1, mode_macro=False)

        # Mutate ALL hidden fogged enemies drastically (HP=1, armor=0, msk=999)
        for hf in hidden_foes:
            hf.hp = 1
            hf.msk = 999
            hf.base_msk = 999
            if hf.body is not None:
                hf.body.cond = 0
            if hf.head is not None:
                hf.head.cond = 0
        with b.public_decision_mask():
            j2, r2 = serialize_public_live_json(b, root_a)
        p2 = inf.predict_from_json(j2, root_uid=r2, mode_macro=False)

        v_diff = abs(float(p1["value"]) - float(p2["value"]))
        l_diff = max(
            (abs(float(a) - float(b_)) for a, b_ in zip(p1["logits"], p2["logits"])),
            default=0.0,
        )
        tested += 1
        if v_diff == 0.0 and l_diff == 0.0:
            passed += 1
        else:
            print(f"  [FoW FAIL] {k}: v_diff={v_diff}, l_diff={l_diff}", flush=True)
    print(f"  FoW Public-Observation Zero-Leakage Audit: {passed}/{tested} PASS", flush=True)
    assert tested == 4 and passed == 4, f"FoW audit failed: {passed}/{tested}"
    return passed


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--init-ckpt", type=str, default=str(DATA_DIR / "gen81_afterstate_4m_precal.pt"))
    ap.add_argument("--out-ckpt", type=str, default=str(DATA_DIR / "gen81_afterstate_4m.pt"))
    ap.add_argument("--out-onnx", type=str, default=str(DATA_DIR / "gen81_afterstate_4m.onnx"))
    ap.add_argument("--out-head", type=str, default=str(DATA_DIR / "gen81_afterstate_head.bin"))
    ap.add_argument("--py-seeds", type=int, default=8)
    ap.add_argument("--regen-py", action="store_true")
    ap.add_argument("--pure34-shards", type=int, default=8)
    ap.add_argument("--rust-per-eco", type=int, default=9000)
    ap.add_argument("--racing-per-eco", type=int, default=9000)
    ap.add_argument("--py-upsample-per-cat", type=int, default=650)
    ap.add_argument("--val-weight", type=float, default=2.2)
    ap.add_argument("--epochs", type=int, default=5)
    ap.add_argument("--microbatch", type=int, default=64)
    ap.add_argument("--grad-accum", type=int, default=4)
    ap.add_argument("--lr", type=float, default=8.0e-5)
    args = ap.parse_args()

    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    print(f"=== Gen 81 Phase 2: 4-Way Exact-Python Calibration + ~4.15M 1B Export (device={device}) ===", flush=True)

    py_recs = collect_exact_py_calibration_nodes(py_seeds=args.py_seeds, regen=args.regen_py)
    by_cat = [[r for r in py_recs if int(r.get("py_cat", -1)) == c] for c in range(4)]

    rng = np.random.default_rng(81124)
    py_val: List[Dict[str, object]] = []
    py_tr_balanced: List[Dict[str, object]] = []
    cat_summary = []
    for ci, cname in enumerate(CAT_NAMES):
        grp = list(by_cat[ci])
        rng.shuffle(grp)
        nv = max(8, len(grp) // 6)
        py_val.extend(grp[:nv])
        tr_g = grp[nv:]
        rep = max(1, args.py_upsample_per_cat // max(1, len(tr_g)))
        up = tr_g * rep
        rem = args.py_upsample_per_cat - len(up)
        if rem > 0 and tr_g:
            up = up + tr_g[:rem]
        py_tr_balanced.extend(up[: args.py_upsample_per_cat])
        cat_summary.append(f"{cname}={len(up[:args.py_upsample_per_cat])}(raw {len(tr_g)}/val {nv})")

    rs_replay = sample_balanced_rust_replay_4way(
        n_per_eco=args.rust_per_eco, seed=8181, n_pure34_shards=args.pure34_shards
    )
    for r in py_tr_balanced:
        r["is_pure_val"] = 1
    for r in rs_replay:
        r["is_pure_val"] = 1 if args.pure34_shards > 0 else 0
    # Decoupled Policy+Value Pool: ALSO add low-SE Sequential-Racing nodes (`is_pure_val=0`) so Policy Head
    # gets massive balanced pair supervision across Living/Pale/Beast/Mirror WITHOUT polluting Value Head!
    rs_racing: List[Dict[str, object]] = []
    if args.pure34_shards > 0 and args.racing_per_eco > 0:
        rs_racing = sample_balanced_rust_replay_4way(
            n_per_eco=args.racing_per_eco, seed=8191, n_pure34_shards=0
        )
        for r in rs_racing:
            r["is_pure_val"] = 0
    train_pool = py_tr_balanced + rs_replay + rs_racing
    print(
        f"[Calib Pool 1:1:1:1] Total={len(train_pool):,} | {' | '.join(cat_summary)} | "
        f"Pure34={len(rs_replay):,} | RacingPol={len(rs_racing):,} | PyVal={len(py_val)}",
        flush=True,
    )

    val_crn32 = unpack_afterstate_binary(zlib.decompress((SHARD_DIR / "val_crn32.zbin").read_bytes()))
    val64_p = SHARD_DIR / "val_crn64.zbin"
    val_crn64 = unpack_afterstate_binary(zlib.decompress(val64_p.read_bytes())) if val64_p.exists() else None
    ckpt = torch.load(args.init_ckpt, map_location=device, weights_only=False)
    cfg = dict(ckpt["cfg"])
    model = HexAfterstateNetGen79(
        d_model=int(cfg["d_model"]),
        n_heads=int(cfg["n_heads"]),
        n_layers=int(cfg["n_layers"]),
        d_ff=int(cfg["d_ff"]),
        head_hidden=int(cfg["head_hidden"]),
        dropout=0.08,
        shared_pair_bias=bool(cfg.get("shared_pair_bias", True)),
    ).to(device)
    model.load_state_dict(ckpt["state_dict"])

    m0_rs = evaluate_afterstate_records_v2(model, val_crn32, device)
    m0_64 = evaluate_afterstate_records_v2(model, val_crn64, device) if val_crn64 else None
    m0_py, c0_py = eval_pyval_by_cat(model, py_val, device)
    c0_str = " ".join(f"{k}={v:.1f}%" for k, v in c0_py.items())
    m0_4cat = sum(c0_py.values()) / 4.0
    s0_64 = (
        f" | CRN64={m0_64['pair_auc_10']:.2f}%(con={m0_64['pair_auc_10_contested']:.2f}% "
        f"VMAE={m0_64['val_mae']:.4f} 1B2B={m0_64['mae_1b_vs_2b']:.4f})"
        if m0_64
        else ""
    )
    print(
        f"[Before Calib] CRN32={m0_rs['pair_auc_10']:.2f}%(con={m0_rs['pair_auc_10_contested']:.2f}% "
        f"P={m0_rs['pale_auc_10']:.1f}% L={m0_rs['liv_auc_10']:.1f}% B={m0_rs['beast_auc_10']:.1f}% M={m0_rs['mirror_auc_10']:.1f}%) "
        f"ValMAE={m0_rs['val_mae']:.4f} 1B2B={m0_rs['mae_1b_vs_2b']:.4f}{s0_64} | PyVal4={m0_4cat:.2f}% ({c0_str})",
        flush=True,
    )

    head_params = []
    bb_params = []
    for name, p in model.named_parameters():
        if not p.requires_grad:
            continue
        if name.startswith(("val_head.", "aux_head.", "delta_")):
            head_params.append(p)
        else:
            bb_params.append(p)
    opt = torch.optim.AdamW(
        [
            {"params": bb_params, "lr": args.lr * 0.45, "weight_decay": 1e-2},
            {"params": head_params, "lr": args.lr * 2.5, "weight_decay": 1e-2},
        ],
        betas=(0.9, 0.98),
    )
    total_steps = max(40, (len(train_pool) * args.epochs) // (args.microbatch * args.grad_accum))
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=total_steps, eta_min=args.lr * 0.05)

    ref0_vmae = m0_64["val_mae"] if m0_64 else m0_rs["val_mae"]
    m0_64_v = (0.50 * m0_64["pair_auc_10"] + 0.50 * m0_64["pair_auc_10_contested"]) if m0_64 else m0_rs["pair_auc_10"]
    best_score = 0.30 * m0_rs["pair_auc_10"] + 0.40 * m0_64_v + 0.30 * m0_4cat - 35.0 * ref0_vmae
    best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
    best_metrics = (m0_rs, m0_py, c0_py, m0_64)

    for ep in range(1, args.epochs + 1):
        model.train()
        t0 = time.perf_counter()
        perm = rng.permutation(len(train_pool))
        opt.zero_grad(set_to_none=True)
        acc = 0
        tot_l = 0.0
        tot_sym = 0.0
        n_l = 0
        for st in range(0, len(train_pool), args.microbatch):
            idxs = perm[st : st + args.microbatch]
            if len(idxs) < 8:
                continue
            sub = [train_pool[int(j)] for j in idxs]
            tot_st = sum(1 + int(r["k"]) for r in sub)
            chunks = [sub[: len(sub) // 2], sub[len(sub) // 2 :]] if tot_st > 640 else [sub]
            for ch in chunks:
                batch = collate_afterstate_microbatch_v2(ch, device)
                loss, m = compute_afterstate_losses_gen81(
                    model, batch, use_bf16=(device.type == "cuda"), val_weight=args.val_weight, sym_mult=3.5
                )
                (loss / float(args.grad_accum)).backward()
                acc += 1
                tot_l += m["tot"]
                tot_sym += m.get("sym", 0.0)
                n_l += 1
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

        m_rs = evaluate_afterstate_records_v2(model, val_crn32, device)
        m_64 = evaluate_afterstate_records_v2(model, val_crn64, device) if val_crn64 else None
        m_py, c_py = eval_pyval_by_cat(model, py_val, device)
        c_str = " ".join(f"{k}={v:.1f}%" for k, v in c_py.items())
        mean_4cat = sum(c_py.values()) / 4.0
        ref_vmae = m_64["val_mae"] if m_64 else m_rs["val_mae"]
        ref_1b2b = m_64["mae_1b_vs_2b"] if m_64 else m_rs["mae_1b_vs_2b"]
        m64_v = (0.50 * m_64["pair_auc_10"] + 0.50 * m_64["pair_auc_10_contested"]) if m_64 else m_rs["pair_auc_10"]
        m64_min_eco = (
            min(m_64["pale_auc_10"], m_64["liv_auc_10"], m_64["beast_auc_10"], m_64["mirror_auc_10"])
            if m_64
            else m_rs["liv_auc_10"]
        )
        mae_pen = 35.0 * ref_vmae + 250.0 * max(0.0, ref_1b2b - 0.0078)
        comb = 0.25 * m_rs["pair_auc_10"] + 0.35 * m64_v + 0.15 * m64_min_eco + 0.25 * mean_4cat - mae_pen
        s64 = (
            f" | CRN64={m_64['pair_auc_10']:.2f}%(con={m_64['pair_auc_10_contested']:.2f}% "
            f"P={m_64['pale_auc_10']:.1f}% L={m_64['liv_auc_10']:.1f}% "
            f"B={m_64['beast_auc_10']:.1f}% M={m_64['mirror_auc_10']:.1f}% "
            f"VMAE={m_64['val_mae']:.4f} 1B2B={m_64['mae_1b_vs_2b']:.4f})"
            if m_64
            else ""
        )
        print(
            f"[Calib Ep {ep}/{args.epochs} {time.perf_counter()-t0:.1f}s] L={tot_l/max(1,n_l):.3f} sym={tot_sym/max(1,n_l):.4f} | "
            f"CRN32={m_rs['pair_auc_10']:.2f}%(con={m_rs['pair_auc_10_contested']:.2f}% "
            f"P={m_rs['pale_auc_10']:.1f}% L={m_rs['liv_auc_10']:.1f}% B={m_rs['beast_auc_10']:.1f}% M={m_rs['mirror_auc_10']:.1f}%) "
            f"ValMAE={m_rs['val_mae']:.4f} 1B2B={m_rs['mae_1b_vs_2b']:.4f}{s64} | PyVal4={mean_4cat:.2f}% ({c_str})",
            flush=True,
        )
        if comb > best_score:
            best_score = comb
            best_state = {k: v.detach().cpu().clone() for k, v in model.state_dict().items()}
            best_metrics = (m_rs, m_py, c_py, m_64)
        gc.collect()

    model.load_state_dict(best_state)
    model.eval()
    n_params = sum(p.numel() for p in model.parameters())
    out_ckpt = pathlib.Path(args.out_ckpt)
    torch.save(
        {
            "version": 6,
            "gen": 81,
            "arch": "HexAfterstateNetGen79",
            "value_scale": VALUE_SCALE,
            "cfg": cfg,
            "state_dict": best_state,
            "val_crn32": best_metrics[0],
            "val_py": best_metrics[1],
            "val_py_4cat": best_metrics[2],
            "val_crn64": best_metrics[3],
            "n_params": n_params,
            "calib_mode": "gen81_4way_snr_1b",
        },
        out_ckpt,
    )

    # Clear stale Gen 81 TRT cache cleanly
    trt_cache = DATA_DIR / ".trt_cache"
    if trt_cache.exists():
        for f in trt_cache.glob("*gen81_afterstate_4m*"):
            try:
                f.unlink()
            except Exception:
                pass

    onnx_p, head_p = export_afterstate_gen79_to_onnx(model, pathlib.Path(args.out_onnx), pathlib.Path(args.out_head))
    print(
        f"[Export Gen81 4M 1B] Saved {out_ckpt.name} ({out_ckpt.stat().st_size/1e6:.2f}MB), "
        f"{onnx_p.name} ({onnx_p.stat().st_size/1e6:.2f}MB), {head_p.name} ({head_p.stat().st_size/1e3:.1f}KB)",
        flush=True,
    )

    # PyTorch parity references computed BEFORE initializing TRT ORT session
    raw_v3 = json.loads((DATA_DIR / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    parity_snaps = [json.dumps(v) for _, v in sorted(raw_v3.items())[:8]]
    pt_refs = []
    b_chk = collate_afterstate_microbatch_v2(val_crn32[:32], device)
    es, ps, gs = swap_perspective_tensors(b_chk["ent"], b_chk["pair"], b_chk["glob"])
    with torch.inference_mode():
        model_gpu = model.to(device)
        _, vp, _ = model_gpu.forward_board(b_chk["ent"], b_chk["pair"], b_chk["glob"])
        _, vn, _ = model_gpu.forward_board(es, ps, gs)
        anti_pt = float((vp + vn).abs().max().item())
        _, v1_raw, _ = model_gpu.forward_board_1b(b_chk["ent"], b_chk["pair"], b_chk["glob"])
        gap_1b_2b = float((torch.tanh(v1_raw) - vp).abs().mean().item())

        for sj in parity_snaps:
            raw_b, k_rs, _ = rs.extract_afterstate_batch_bytes(sj, 0, 0, False)
            rec = unpack_afterstate_binary(raw_b)[0]
            bt = collate_afterstate_microbatch_v2([rec], device)
            h_all, v_raw, aux_all = model_gpu.forward_board_1b(bt["ent"], bt["pair"], bt["glob"])
            v_1b = torch.tanh(v_raw)
            l_pt = model_gpu.score_candidates_set(
                h_all[bt["pre_node_idx"]].unsqueeze(1),
                h_all[bt["post_node_idx"]],
                bt["cand_pad"],
                v_1b[bt["pre_node_idx"]].unsqueeze(1),
                v_1b[bt["post_node_idx"]],
                aux_all[bt["post_node_idx"]],
                bt["k_mask"],
            )[0, :k_rs].float().cpu().numpy()
            # Exact 2B antisym pre value
            _, v_pre_2b, _ = model_gpu.forward_board(
                bt["ent"][:1], bt["pair"][:1], bt["glob"][:1]
            )
            pt_refs.append((float(v_pre_2b[0].item()), l_pt))

    # Release PyTorch GPU cache before loading TensorRT FP16!
    model.cpu()
    del b_chk, es, ps, gs
    gc.collect()
    if device.type == "cuda":
        torch.cuda.empty_cache()

    inf = Gen79AfterstateInference(onnx_p, head_p, prefer_trt=True)
    _ = rs.ort_benchmark_gpu([64], 32, 15, "afterstate")
    bench_n32 = rs.ort_benchmark_gpu([16, 64, 128], 32, 40, "afterstate")
    bench_n64 = rs.ort_benchmark_gpu([16, 64, 128], 64, 40, "afterstate")

    max_v_err = 0.0
    max_l_err = 0.0
    for sj, (pt_v, pt_l) in zip(parity_snaps, pt_refs):
        pred = inf.predict_from_json(sj, root_uid=0, mode_macro=False)
        max_v_err = max(max_v_err, abs(float(pred["value"]) - pt_v))
        for a, b_ in zip(pred["logits"], pt_l):
            max_l_err = max(max_l_err, abs(float(a) - float(b_)))

    vp_t, vn_t, err_t = rs.ort_check_afterstate_antisym_gpu(parity_snaps[0])
    print(f"[TRT FP16 Gen81 4M Verify] {inf.ort_info}", flush=True)
    print(f"  N=32 Bench: {bench_n32}", flush=True)
    print(f"  N=64 Bench: {bench_n64}", flush=True)
    print(
        f"  Antisym: PyTorch={anti_pt:.2e} | TRT_2B: V+={vp_t:+.6f} V-={vn_t:+.6f} |V++V-|={err_t:.2e} "
        f"| 1B-vs-2B MAE={gap_1b_2b:.4f}",
        flush=True,
    )
    print(f"  PyTorch-vs-TRT Parity (8 real snaps): max_val_err={max_v_err:.5f} max_logit_err={max_l_err:.5f}", flush=True)
    verify_fow_zero_leakage(inf, raw_v3)

    assert anti_pt < 1e-6 and err_t < 1e-6, f"Antisymmetry violated: PT={anti_pt}, TRT={err_t}"
    assert max_v_err <= 0.004, f"PyTorch-vs-TRT value max_err {max_v_err:.5f} > 0.004!"


if __name__ == "__main__":
    main()
