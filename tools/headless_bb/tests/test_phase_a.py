"""Phase A unit tests: CRN candidate permutation invariance, dirty-flag caches, and 2->8 early-stop screening."""
from __future__ import annotations

import concurrent.futures
import copy
import itertools
import json
import pathlib
import sys
import tempfile
import time
import unittest

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.cli_bench import (
    EARLY_SNAP_FILE,
    PLAYER1_SNAP_FILE,
    V3_SNAP_FILE,
    MatchResultCache,
    _init_worker,
    _run_single_job,
    eval_three_track_once,
    load_gen75_anchor,
    load_hof_anchors,
    screen_candidates_two_stage,
)
from tools.headless_bb.engine import MORALE_CONFIDENT, MORALE_STEADY, HeadlessBattle
from tools.headless_bb.rollout_server import evaluate_candidates_mc, load_tuned_params


class TestPhaseA(unittest.TestCase):
    def test_crn_candidate_permutation_invariance(self):
        """Permuting candidates in any order must yield identical per-candidate scores and best action."""
        p_pol = CrownJewelsAutopilotPolicy(load_tuned_params())
        e_pol = VanillaReforgedPolicy()
        base_cands = [
            {"kind": "move_atk", "dest_x": 8, "dest_y": 8, "target_id": 20, "skill_id": "actives.slash"},
            {"kind": "move_atk", "dest_x": 8, "dest_y": 9, "target_id": 21, "skill_id": "actives.slash"},
            {"kind": "wait", "dest_x": 7, "dest_y": 8, "target_id": -1, "skill_id": ""},
        ]
        sample_base = {
            "crn_seed": 20261202,
            "compact_state": {
                "round": 2,
                "oath": 1,
                "w": 18,
                "h": 18,
                "units": [
                    {"id": 10, "side": 0, "x": 7, "y": 8, "hp": 95, "hp_max": 95, "msk": 85, "mdef": 28, "ap": 9, "is_2h": True, "dmg_min": 65, "dmg_max": 95},
                    {"id": 11, "side": 0, "x": 7, "y": 9, "hp": 110, "hp_max": 110, "msk": 72, "mdef": 42, "ap": 9, "has_shield": True},
                    {"id": 20, "side": 1, "x": 9, "y": 8, "hp": 32, "hp_max": 85, "msk": 78, "mdef": 10, "ap": 9, "is_2h": True, "dmg_min": 70, "dmg_max": 100, "body_arm": 25},
                    {"id": 21, "side": 1, "x": 9, "y": 10, "hp": 90, "hp_max": 90, "msk": 68, "mdef": 38, "ap": 9, "has_shield": True, "body_arm": 210},
                ],
                "turn_queue": [20, 11, 21],
            },
            "actor_id": 10,
            "rollouts": 12,
            "horizon_rounds": 2,
        }
        ref_payload = copy.deepcopy(sample_base)
        ref_payload["candidates"] = copy.deepcopy(base_cands)
        ref_res = evaluate_candidates_mc(ref_payload, p_pol, e_pol, default_rollouts=12, default_horizon=2)
        self.assertTrue(ref_res["ok"])
        ref_scores = ref_res["scores"]
        ref_best_cand = base_cands[ref_res["best_idx"]]

        for perm in itertools.permutations(range(len(base_cands))):
            p_payload = copy.deepcopy(sample_base)
            p_payload["candidates"] = [copy.deepcopy(base_cands[i]) for i in perm]
            res = evaluate_candidates_mc(p_payload, p_pol, e_pol, default_rollouts=12, default_horizon=2)
            self.assertTrue(res["ok"])
            expected_scores = [ref_scores[i] for i in perm]
            self.assertEqual(res["scores"], expected_scores, f"Mismatch on perm={perm}: {res['scores']} != {expected_scores}")
            self.assertEqual(p_payload["candidates"][res["best_idx"]], ref_best_cand)

    def test_dirty_flag_cache_events(self):
        """Verify aura & visibility dirty-flag caches update identically to forced recompute across all trigger events."""
        sn_v3 = json.loads(V3_SNAP_FILE.read_text("utf-8"))["snapshots"]
        key = sorted([k for k in sn_v3 if "champ_Nomad20" in k and "_s606_" in k])[0]
        b = HeadlessBattle(sn_v3[key], rng_seed=101)
        b.start_new_round()

        def _assert_aura_and_vis_exact(label: str):
            b.refresh_auras()
            b.refresh_public_observations()
            snap_auras = [
                (
                    a.uid, a.fly_swarm_adj, a.adj_ally_count, a.adj_phalanx_allies,
                    a.adj_undead_ally, a.adj_undead_count, a.adj_living_ally,
                    a.adj_confident_living, a.adj_former_comrade, a.has_legatus_aura,
                    a.has_centurion_aura, a.has_decanus_aura, a.has_shield_sergeant_aura,
                    a.has_pale_banner_aura, a.has_immortal_guard_aura, a.has_echo_aura,
                    a.has_doom_aura, a.cur_round_surge,
                )
                for a in b.actors
            ]
            snap_vis = (set(b._vis_uids_now[0]), dict(b.pub_disc_alive), dict(b.pub_has_undisc))
            b.refresh_auras(force=True)
            b.refresh_public_observations(force=True)
            forced_auras = [
                (
                    a.uid, a.fly_swarm_adj, a.adj_ally_count, a.adj_phalanx_allies,
                    a.adj_undead_ally, a.adj_undead_count, a.adj_living_ally,
                    a.adj_confident_living, a.adj_former_comrade, a.has_legatus_aura,
                    a.has_centurion_aura, a.has_decanus_aura, a.has_shield_sergeant_aura,
                    a.has_pale_banner_aura, a.has_immortal_guard_aura, a.has_echo_aura,
                    a.has_doom_aura, a.cur_round_surge,
                )
                for a in b.actors
            ]
            forced_vis = (set(b._vis_uids_now[0]), dict(b.pub_disc_alive), dict(b.pub_has_undisc))
            self.assertEqual(snap_auras, forced_auras, f"Aura cache mismatch after {label}")
            self.assertEqual(snap_vis, forced_vis, f"Vis cache mismatch after {label}")

        # 1. Initial & no-op check
        _assert_aura_and_vis_exact("init")
        self.assertFalse(b._aura_dirty)
        self.assertFalse(b._vis_dirty)

        # 2. Movement event
        mover = next(a for a in b.actors if a.alive and a.side == 0)
        empty_nb = next(
            int(b.neighbors[mover.tile, d])
            for d in range(6)
            if b.neighbors[mover.tile, d] >= 0
            and b.occ_actor[b.neighbors[mover.tile, d]] < 0
            and b.static_blocked[b.neighbors[mover.tile, d]] == 0
        )
        b.move_actor_along_path(mover, empty_nb, 2, 4, 1, ignore_zoc_aoo=True)
        _assert_aura_and_vis_exact("move")

        # 3. Vision change event (e.g., night / blind / helm)
        b.set_actor_vision(mover, 2)
        self.assertTrue(b._vis_dirty)
        _assert_aura_and_vis_exact("vision_change")

        # 4. Bush hide & reveal event
        foe = next(a for a in b.actors if a.alive and a.side == 1)
        b.hides_entity[foe.tile] = 1
        b.mark_vis_dirty()
        _assert_aura_and_vis_exact("bush_hide")
        b._mark_bush_reveal(foe)
        self.assertTrue(b._vis_dirty)
        _assert_aura_and_vis_exact("bush_reveal")

        # 5. Morale transition to/from Confident (affects adj_confident_living)
        liv = next(a for a in b.actors if a.alive and a.side == 0 and "undead" not in a.flags)
        liv.morale = MORALE_STEADY
        b.mark_aura_dirty()
        _assert_aura_and_vis_exact("morale_steady")
        liv.morale = MORALE_CONFIDENT
        b.mark_aura_dirty()
        _assert_aura_and_vis_exact("morale_confident")

        # 6. Spawn & Kill events
        spawn_t = next(
            int(b.neighbors[mover.tile, d])
            for d in range(6)
            if b.neighbors[mover.tile, d] >= 0
            and b.occ_actor[b.neighbors[mover.tile, d]] < 0
            and b.static_blocked[b.neighbors[mover.tile, d]] == 0
        )
        summ = b.spawn_unit_from_template("zombie", spawn_t)
        self.assertIsNotNone(summ)
        _assert_aura_and_vis_exact("spawn")
        b._on_actor_killed(mover, summ)
        _assert_aura_and_vis_exact("kill")

        # 7. Equipment swap event
        swapper = next((a for a in b.actors if a.alive and a.side == 0 and len(a.bag) > 0), None)
        if swapper is not None:
            swapper.ap = 9
            b.swap_bag_weapon(swapper, 0)
            _assert_aura_and_vis_exact("swap_bag_weapon")

    def test_two_stage_screening_cache_reuse_and_speedup(self):
        """Verify 2->8 two-stage screening reuses 100% of Stage-1 cache hits and beats brute-force r=8 wall clock."""
        sn_a = json.loads(V3_SNAP_FILE.read_text("utf-8"))["snapshots"]
        sn_b = json.loads(PLAYER1_SNAP_FILE.read_text("utf-8"))["snapshots"]
        sn_c = json.loads(EARLY_SNAP_FILE.read_text("utf-8"))["snapshots"]
        all_sn = {**sn_a, **sn_b, **sn_c}

        # Compact representative 3-track subset (Train split only)
        ka = [
            sorted([k for k in sn_a if "champ_Nomad20" in k and "_s606_" in k])[0],
            sorted([k for k in sn_a if "mirror_Noble19" in k and "_s606_" in k])[0],
        ]
        kb = [sorted([k for k in sn_b if "_s606_" in k])[0]]
        kc = [sorted([k for k in sn_c if "_s606_" in k])[0]]

        anc = load_gen75_anchor()
        hof = load_hof_anchors()[:1]  # 1 HoF opponent for crisp fast unit test
        cands = []
        for i, val in enumerate((0.50, 0.54, 0.58, 0.62, 0.66)):
            cp = dict(anc)
            cp["tank_shieldwall_deprio"] = val
            cands.append((f"cand_{i}", cp))

        with tempfile.TemporaryDirectory() as tmpd:
            db_2s = pathlib.Path(tmpd) / "cache_2stage.sqlite"
            db_bf = pathlib.Path(tmpd) / "cache_bruteforce.sqlite"
            with concurrent.futures.ProcessPoolExecutor(
                max_workers=6,
                initializer=_init_worker,
                initargs=([str(V3_SNAP_FILE), str(PLAYER1_SNAP_FILE), str(EARLY_SNAP_FILE)],),
            ) as pool:
                # Warm up worker processes & Numba JIT outside timing window (mirrors cli_bench.py)
                list(pool.map(_run_single_job, [(ka[0], i + 1, "vanilla", None, "vanilla", None, 2, False, False, "pve") for i in range(6)]))

                mc_2s = MatchResultCache(all_sn, db_path=db_2s, enabled=True)
                try:
                    scr = screen_candidates_two_stage(
                        pool, mc_2s, cands, ka, kb, kc, anc, hof,
                        stage1_rollouts=2, stage2_rollouts=8, top_k=2, s_off=0, anc_ver="gen75",
                    )
                finally:
                    mc_2s.close()

                mc_bf = MatchResultCache(all_sn, db_path=db_bf, enabled=True)
                try:
                    t_bf = time.perf_counter()
                    eval_three_track_once(pool, mc_bf, ka, kb, kc, 8, anc, anc, hof, s_off=0, cand_ver="gen75", anc_ver="gen75")
                    for _, cp in cands:
                        eval_three_track_once(pool, mc_bf, ka, kb, kc, 8, cp, anc, hof, s_off=0, anc_ver="gen75")
                    dt_bf = time.perf_counter() - t_bf
                finally:
                    mc_bf.close()

        print(
            f"\n[2-Stage 2->8 Test] 2-stage={scr['elapsed_s']:.2f}s (jobs={scr['actual_unique_jobs']}/{scr['brute_force_jobs']}, "
            f"s2_reused_hits={scr['s2_reused_hits']}, s2_new_misses={scr['s2_new_misses']}) vs brute_force_r8={dt_bf:.2f}s "
            f"(speedup={dt_bf / max(1e-6, scr['elapsed_s']):.2f}x)",
            flush=True,
        )
        # 100% Stage-1 prefix reuse: Stage 2 must hit at least `top_k * s1_jobs_per_cand` cached matches!
        s1_jobs_per = scr["stage1"][0]["n_jobs"]
        self.assertGreaterEqual(scr["s2_reused_hits"], scr["top_k"] * s1_jobs_per)
        self.assertLess(scr["actual_unique_jobs"], scr["brute_force_jobs"])
        self.assertLess(scr["elapsed_s"], dt_bf)


if __name__ == "__main__":
    unittest.main(verbosity=2)
