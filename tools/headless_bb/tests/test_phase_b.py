"""Phase B.2 & B.3 Unit Tests: Reforged 0.9.3 Hard Constraints, FoW 4/4 Perturbation Invariance, and Mirror Symmetry."""
from __future__ import annotations

import copy
import json
import pathlib
import sys
import unittest
import zlib

MOD_SRC = pathlib.Path(__file__).resolve().parents[3]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy
from tools.headless_bb.cli_bench import _invert_away_result
from tools.headless_bb.crn_search import (
    ActionCandidate,
    OfflineCRNSearchPolicy,
    execute_candidate,
    generate_legal_candidates,
)
from tools.headless_bb.engine import HeadlessBattle, ItemState, SkillState


DATA_DIR = MOD_SRC / "tools" / "headless_bb" / "data"
GEN75_PATH = DATA_DIR / "gen75_anchor_params.json"
SNAP_V3 = DATA_DIR / "snapshots_multi_v3.json"


def _load_snaps_and_params():
    with open(GEN75_PATH, "r", encoding="utf-8") as f:
        params = json.load(f)
    with open(SNAP_V3, "r", encoding="utf-8") as f:
        raw = json.load(f)
    snaps = raw.get("snapshots", raw)
    return snaps, params


class TestPhaseBConstraintsAndSearch(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.snaps, cls.params = _load_snaps_and_params()
        cls.nomad_key = next(k for k in cls.snaps if "champ_nomad20" in k.lower())
        cls.mirror_key = next(k for k in cls.snaps if k.lower().startswith("mirror_"))

    def _pick_living_bro(self, b: HeadlessBattle):
        for a in b.actors:
            if a.alive and a.side == 0 and not a.is_summon and not a.is_lich and "isChief" not in a.flags and a.uses_fatigue():
                return a
        raise AssertionError("No suitable living brother found")

    def test_reforged_recover_hard_constraint(self):
        """Verify Reforged 0.9.3 Recover: TurnStart & Wait->Recover legal; Move/Skill/Berserk->Recover STRICTLY illegal."""
        b = HeadlessBattle(self.snaps[self.nomad_key], rng_seed=101)
        b.start_new_round()
        a = self._pick_living_bro(b)
        b.on_actor_turn_start(a)
        a.skills["actives.recover"] = SkillState(
            "actives.recover", "recover", 9, 0, 0, 0, 0,
            False, False, False, False, False, 0.0, 0, 0, False, False, False, False, 0, False
        )
        a.ap = 9
        a.ap_max = 9
        a.fat_max = 80
        a.fat = 61  # floor(61 / 2) = 30

        # 1. TurnStart -> Recover is legal
        self.assertTrue(b.can_use_recover(a))
        b_copy = b.clone_for_rollout(101)
        ac = b_copy.actors[a.uid]
        self.assertTrue(b_copy.execute_recover(ac))
        self.assertEqual(ac.ap, 0)
        self.assertEqual(ac.fat, 30)
        self.assertTrue(ac.is_turn_done)

        # 2. TurnStart -> Wait -> Recover IS legal
        b_wait = b.clone_for_rollout(101)
        aw = b_wait.actors[a.uid]
        b_wait.wait_actor_turn(aw)
        self.assertTrue(aw.wait_spent)
        self.assertTrue(b_wait.can_use_recover(aw))
        self.assertTrue(b_wait.execute_recover(aw))
        self.assertEqual(aw.fat, 30)
        self.assertEqual(aw.ap, 0)
        self.assertTrue(aw.is_turn_done)

        # 3. Move -> Recover is STRICTLY illegal (even if ap == 9 via modding/haste)
        b_mv = b.clone_for_rollout(101)
        am = b_mv.actors[a.uid]
        am.tiles_moved_this_turn = 1
        am.ap = 9
        self.assertFalse(b_mv.can_use_recover(am))
        self.assertFalse(b_mv.execute_recover(am))
        self.assertEqual(am.fat, 61)

        # 4. Attack kill -> Berserk (+4 AP -> 9 AP) -> Recover is STRICTLY illegal, even after Wait!
        b_bsk = b.clone_for_rollout(101)
        ab = b_bsk.actors[a.uid]
        ab.used_skill_this_turn = True
        ab.berserk_spent_this_turn = True
        ab.ap = 9
        self.assertFalse(b_bsk.can_use_recover(ab))
        self.assertFalse(b_bsk.execute_recover(ab))
        b_bsk.wait_actor_turn(ab)
        self.assertFalse(b_bsk.can_use_recover(ab))
        self.assertFalse(b_bsk.execute_recover(ab))

        # 5. Candidate generator NEVER emits `recover` when Berserk/skill used, but DOES emit legal follow-ups!
        ab.skills["actives.indomitable"] = SkillState(
            "actives.indomitable", "indomitable", 5, 25, 0, 0, 0,
            False, False, False, False, False, 0.0, 0, 0, False, False, False, False, 0, False
        )
        ab.skills["actives.adrenaline"] = SkillState(
            "actives.adrenaline", "adrenaline", 1, 20, 0, 0, 0,
            False, False, False, False, False, 0.0, 0, 0, False, False, False, False, 0, False
        )
        ab.fat = 10
        pol = CrownJewelsAutopilotPolicy(self.params)
        with b_bsk.public_decision_mask():
            cands = generate_legal_candidates(b_bsk, ab, pol, max_candidates=6)
        kinds = [c.kind for c in cands]
        self.assertNotIn("recover", kinds, "Illegal Berserk -> Recover must NEVER be generated!")
        self.assertTrue(
            "indomitable" in kinds or "adrenaline" in kinds,
            f"Legal Berserk follow-ups should be generated, got {kinds}",
        )

    def test_reforged_quick_hands_net_and_whip_constraints(self):
        """Verify Reforged Quick Hands (1/turn, no 2H<->2H melee, no shield), Throw Net (5 AP, r<=2), Whip Disarm (5 AP, r<=3)."""
        b = HeadlessBattle(self.snaps[self.nomad_key], rng_seed=202)
        b.start_new_round()
        a = self._pick_living_bro(b)
        b.on_actor_turn_start(a)
        a.perks.add("perk.quick_hands")
        a.ap = 9
        a.off = None

        w_2h_a = ItemState.from_dict({
            "id": "weapon.greatsword", "script": "weapons/greatsword", "isMelee": True, "is2H": True,
            "rMin": 1, "rMax": 1, "dmgMin": 85, "dmgMax": 100, "wepTypes": ["Sword"],
        })
        w_2h_b = ItemState.from_dict({
            "id": "weapon.billhook", "script": "weapons/billhook", "isMelee": True, "is2H": True,
            "rMin": 1, "rMax": 2, "dmgMin": 55, "dmgMax": 85, "wepTypes": ["Polearm"],
        })
        w_whip = ItemState.from_dict({
            "id": "weapon.battle_whip", "script": "weapons/battle_whip", "isMelee": True, "is2H": False,
            "rMin": 1, "rMax": 3, "dmgMin": 15, "dmgMax": 25, "wepTypes": ["Cleaver"],
        })
        t_net = ItemState.from_dict({
            "id": "tool.throwing_net", "script": "tools/throwing_net", "isTool": True, "isMelee": False, "is2H": False,
        })
        sh_it = ItemState.from_dict({
            "id": "shield.heater_shield", "script": "shields/heater_shield", "isShield": True, "isMelee": False, "is2H": False, "cond": 48, "condMax": 48,
        })

        # 1. Reforged: 2H melee <-> 2H melee CANNOT use free Quick Hands (must cost 4 AP)
        a.main = copy.copy(w_2h_a)
        a.bag = [copy.copy(w_2h_b)]
        a.quick_hands_spent = False
        a.ap = 9
        self.assertTrue(b.swap_bag_weapon(a, 0))
        self.assertEqual(a.ap, 5, "2H melee <-> 2H melee must cost 4 AP in Reforged 0.9.3!")
        self.assertFalse(a.quick_hands_spent)

        # 2. Reforged: Shield from bag CANNOT use free Quick Hands (must cost 4 AP)
        a.main = copy.copy(w_whip)
        a.off = None
        a.bag = [copy.copy(sh_it)]
        a.quick_hands_spent = False
        a.ap = 9
        self.assertTrue(b.swap_bag_weapon(a, 0))
        self.assertEqual(a.ap, 5, "Equipping a shield from bag must cost 4 AP!")
        self.assertFalse(a.quick_hands_spent)

        # 3. 2H melee -> 1H Whip IS free (0 AP) once per turn, builds `actives.disarm` (5 AP, r=1..3); 2nd swap costs 4 AP!
        a.main = copy.copy(w_2h_a)
        a.off = None
        a.bag = [copy.copy(w_whip), copy.copy(t_net)]
        a.quick_hands_spent = False
        a.ap = 9
        self.assertTrue(b.swap_bag_weapon(a, 0))
        self.assertEqual(a.ap, 9, "First valid Quick Hands swap (2H -> 1H Whip) should cost 0 AP!")
        self.assertTrue(a.quick_hands_spent)
        self.assertIn("actives.disarm", a.skills)
        self.assertEqual(a.skills["actives.disarm"].ap, 5)
        self.assertEqual(a.skills["actives.disarm"].max_r, 3)

        # Second swap in SAME turn (equipping net from bag) must cost 4 AP because quick_hands_spent == True
        net_idx = next(i for i, it in enumerate(a.bag) if it.id == "tool.throwing_net")
        self.assertTrue(b.swap_bag_weapon(a, net_idx))
        self.assertEqual(a.ap, 5, "Second swap in same turn must cost 4 AP!")
        self.assertIn("actives.throw_net", a.skills)
        self.assertEqual(a.skills["actives.throw_net"].ap, 5, "Reforged Throw Net must cost 5 AP!")
        self.assertEqual(a.skills["actives.throw_net"].max_r, 2, "Reforged Throw Net max_r must be 2!")

    def test_fow_4of4_perturbation_invariance(self):
        """Perturb hidden fog enemies in 4 distinct ways; OfflineCRNSearchPolicy must produce 100% IDENTICAL decisions."""
        b_base = HeadlessBattle(self.snaps[self.nomad_key], rng_seed=303)
        # Force night-like tight vision from battle start (reset discovered_uids/obs_enemies as in genuine night start!)
        for a in b_base.actors:
            if a.side == 0:
                a.vision = 4
        b_base.discovered_uids = {0: set(), 1: set()}
        b_base.obs_enemies = {0: {}, 1: {}}
        b_base.start_new_round()
        b_base.refresh_public_observations(force=True)

        vis_uids = b_base._vis_uids_now[0]
        hidden_enemies = [e for e in b_base.actors if e.alive and e.side == 1 and e.uid not in vis_uids]
        vis_enemies = [e for e in b_base.actors if e.alive and e.side == 1 and e.uid in vis_uids]
        if not vis_enemies:
            for v_try in (5, 6, 7, 8):
                for a in b_base.actors:
                    if a.side == 0:
                        a.vision = v_try
                b_base.discovered_uids = {0: set(), 1: set()}
                b_base.obs_enemies = {0: {}, 1: {}}
                b_base.refresh_public_observations(force=True)
                vis_uids = b_base._vis_uids_now[0]
                hidden_enemies = [e for e in b_base.actors if e.alive and e.side == 1 and e.uid not in vis_uids]
                vis_enemies = [e for e in b_base.actors if e.alive and e.side == 1 and e.uid in vis_uids]
                if vis_enemies and hidden_enemies:
                    break

        self.assertTrue(len(vis_enemies) >= 3 and len(hidden_enemies) >= 2,
                        f"Expected both visible ({len(vis_enemies)}) and hidden ({len(hidden_enemies)}) enemies")

        actor_uid = next(u for u in b_base.turn_queue if b_base.actors[u].side == 0 and not b_base.actors[u].is_summon)
        b_base.on_actor_turn_start(b_base.actors[actor_uid])

        def _run_search_decision(battle: HeadlessBattle):
            pol = OfflineCRNSearchPolicy(self.params, n_fast=2, n_full=2, max_candidates=4, log_divergences=True)
            a = battle.actors[actor_uid]
            pre_tile = a.tile
            pre_ap = a.ap
            pre_fat = a.fat
            with battle.public_decision_mask():
                cands = generate_legal_candidates(battle, a, pol, max_candidates=4)
                cand_sigs = [c.signature() for c in cands]
                res = pol._step_turn_public(battle, a)
            return (cand_sigs, res, a.tile, a.ap, a.fat, pol.divergences_taken, pol.divergence_log)

        base_out = _run_search_decision(b_base.clone_for_rollout(303, 999))

        # Perturbation 1: Teleport hidden enemies to other hidden tiles
        b1 = b_base.clone_for_rollout(303, 999)
        empty_hidden_tiles = [
            t for t in range(b1.n_tiles)
            if b1.occ_actor[t] < 0 and b1.static_blocked[t] == 0
            and all(b1.tile_dist(t, al.tile) > al.vision + 2 for al in b1.actors if al.alive and al.side == 0)
        ]
        self.assertTrue(len(empty_hidden_tiles) >= len(hidden_enemies))
        for idx, he in enumerate(hidden_enemies):
            he1 = b1.actors[he.uid]
            b1.occ_actor[he1.tile] = -1
            nt = empty_hidden_tiles[-(idx + 1)]
            he1.tile = nt
            b1.occ_actor[nt] = he1.uid
        b1.mark_pos_dirty()
        b1.refresh_public_observations(force=True)
        out1 = _run_search_decision(b1)
        self.assertEqual(base_out, out1, "FoW Perturbation 1 (hidden tile teleport) leaked!")

        # Perturbation 2: Mutate hidden enemies' HP, Armor, Class, Champion effects
        b2 = b_base.clone_for_rollout(303, 999)
        for he in hidden_enemies:
            he2 = b2.actors[he.uid]
            he2.hp = 999
            he2.hp_max = 999
            he2.cls = "necromancer"
            he2.effects.add("racial.champion")
        b2.refresh_public_observations(force=True)
        out2 = _run_search_decision(b2)
        self.assertEqual(base_out, out2, "FoW Perturbation 2 (hidden stats/class/champion mutation) leaked!")

        # Perturbation 3: Kill half the hidden enemies in fog (still unseen!)
        b3 = b_base.clone_for_rollout(303, 999)
        for he in hidden_enemies[: max(1, len(hidden_enemies) // 2)]:
            he3 = b3.actors[he.uid]
            b3.occ_actor[he3.tile] = -1
            he3.alive = False
            he3.hp = 0
        b3.mark_pos_dirty()
        b3.refresh_public_observations(force=True)
        out3 = _run_search_decision(b3)
        self.assertEqual(base_out, out3, "FoW Perturbation 3 (hidden enemy count change) leaked!")

        # Perturbation 4: Reorder hidden enemies in turn_queue
        b4 = b_base.clone_for_rollout(303, 999)
        h_set = {he.uid for he in hidden_enemies}
        h_in_q = [u for u in b4.turn_queue if u in h_set]
        h_in_q.reverse()
        it_h = iter(h_in_q)
        b4.turn_queue = [next(it_h) if u in h_set else u for u in b4.turn_queue]
        b4.refresh_public_observations(force=True)
        out4 = _run_search_decision(b4)
        self.assertEqual(base_out, out4, "FoW Perturbation 4 (hidden turn_queue order) leaked!")

    def test_mirror_symmetry_50_percent(self):
        """Verify Home+Away mirror self-play with OfflineCRNSearchPolicy achieves exact 50.00% antisymmetry."""
        snap = self.snaps[self.mirror_key]
        pair_ok = 0
        wins = 0.0
        n_pairs = 2
        for r in range(n_pairs):
            rng_s = zlib.crc32(f"phaseb_sym:{self.mirror_key}:{r}".encode("utf-8")) & 0x7FFFFFFF
            p_h = OfflineCRNSearchPolicy(self.params, n_fast=1, n_full=1, max_candidates=3, search_max_round=3, enemy_rollout_is_crown=True)
            e_h = OfflineCRNSearchPolicy(self.params, n_fast=1, n_full=1, max_candidates=3, search_max_round=3, enemy_rollout_is_crown=True)
            r_h = HeadlessBattle(snap, rng_seed=rng_s).run_battle(p_h, e_h, max_rounds=16, self_play_mode=True)

            p_a = OfflineCRNSearchPolicy(self.params, n_fast=1, n_full=1, max_candidates=3, search_max_round=3, enemy_rollout_is_crown=True)
            e_a = OfflineCRNSearchPolicy(self.params, n_fast=1, n_full=1, max_candidates=3, search_max_round=3, enemy_rollout_is_crown=True)
            r_a = _invert_away_result(HeadlessBattle(snap, rng_seed=rng_s).run_battle(e_a, p_a, max_rounds=16, self_play_mode=True))

            self.assertAlmostEqual(float(r_h["won"]) + float(r_a["won"]), 1.0, places=6)
            self.assertEqual(r_h["p_dmg"], r_a["e_dmg"])
            self.assertEqual(r_h["e_dmg"], r_a["p_dmg"])
            pair_ok += 1
            wins += float(r_h["won"]) + float(r_a["won"])

        self.assertEqual(pair_ok, n_pairs)
        self.assertAlmostEqual(wins / (2 * n_pairs), 0.5, places=6)


if __name__ == "__main__":
    unittest.main()
