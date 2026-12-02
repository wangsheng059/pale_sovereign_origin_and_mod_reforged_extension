"""Phase B.1 Dual-Window Counterfactual Failure Diagnostics for Nomad20 & Necro19 (Train split only).

Analyzes Gen 75 failure modes on `champ` / `scourge` Nomad20 & Necro19:
  1. Failure attribution: first permanent death round, victim, killer class/skill, remaining enemies,
     damage taken by enemy archetype (Nomad Archers/Stalkers vs Executioners vs ThrowDirt; Necromancer/Ghosts vs Fallen Heroes).
  2. Window 1 (R1-R3 pre-contact) & Window 2 (round before first permanent brother death) CRN counterfactual
     replay testing specific tactical hypotheses with identical RNG seeds.
"""
from __future__ import annotations

import copy
import json
import pathlib
import sys
import time
import zlib
from collections import Counter, defaultdict
from typing import Any, Callable, Dict, List, Optional, Tuple

MOD_SRC = pathlib.Path(__file__).resolve().parents[2]
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy, VanillaReforgedPolicy
from tools.headless_bb.engine import MORALE_FLEEING, ActorState, HeadlessBattle


DATA_DIR = pathlib.Path(__file__).resolve().parent / "data"
V3_SNAP_FILE = DATA_DIR / "snapshots_multi_v3.json"
GEN75_ANCHOR_FILE = DATA_DIR / "gen75_anchor_params.json"
TRAIN_SEEDS = ("606", "707", "808", "909", "1010")


def _snapshot_rng_state(b: HeadlessBattle) -> Tuple[Any, Any]:
    return b.rng.getstate(), b.ai_rng.getstate()


def _clone_battle_exact(b: HeadlessBattle) -> HeadlessBattle:
    """Bit-exact deep clone of an in-progress battle including exact RNG states for CRN branching."""
    rng_st, ai_st = _snapshot_rng_state(b)
    c = b.clone_for_rollout(rng_seed=1, ai_rng_seed=2)
    # Strip any monkey-patched diagnostic wrapper closures so `c` uses clean class methods!
    for attr in ("start_new_round", "_execute_attack_hit_impl", "_on_actor_killed"):
        if attr in c.__dict__:
            del c.__dict__[attr]
    c.rng.setstate(rng_st)
    c.ai_rng.setstate(ai_st)
    c.round = b.round
    c.company_contact = b.company_contact
    c.contact_tile = b.contact_tile
    c.corpse_pool = b.corpse_pool
    c.corpse_shots_used = b.corpse_shots_used
    c.zombie_free_left = b.zombie_free_left
    c.skel_free_left = b.skel_free_left
    c.summon_charges_left = b.summon_charges_left
    c.lich_deployed = b.lich_deployed
    c.lich_uid = b.lich_uid
    c.lich_ward_used_round = b.lich_ward_used_round
    c.pending_guard_revive_tile = b.pending_guard_revive_tile
    c.pending_guard_death_round = b.pending_guard_death_round
    c.last_curse_round = b.last_curse_round
    c._active_persp_side = b._active_persp_side
    c._track_both_sides_obs = b._track_both_sides_obs
    c.mark_pos_dirty()
    c.refresh_auras(force=True)
    c.refresh_public_observations(force=True)
    return c


def run_battle_with_checkpoints(
    snap: dict,
    rng_seed: int,
    params: Dict[str, float],
    max_rounds: int = 32,
) -> dict:
    """Run Gen 75 battle while recording detailed death attribution and cloning Window-1 & Window-2 checkpoints."""
    b = HeadlessBattle(snap, rng_seed=rng_seed)
    p_pol = CrownJewelsAutopilotPolicy(params)
    e_pol = VanillaReforgedPolicy()

    init_perm_uids = {
        a.uid for a in b.actors[: b.init_actor_count]
        if a.side == 0 and not a.is_summon and not a.is_lich and not a.is_non_combatant
    }

    first_death_info: Optional[dict] = None
    death_events: List[dict] = []
    round_start_clones: Dict[int, HeadlessBattle] = {}
    pre_contact_round = -1
    enemy_dmg_by_cls: Counter = Counter()

    orig_kill = b._on_actor_killed
    orig_atk = b._execute_attack_hit_impl
    orig_start_round = b.start_new_round

    def _wrapped_start_round():
        nonlocal pre_contact_round
        # Capture clean state right BEFORE start_new_round() increments round (so cloning starts exact round R)
        next_r = b.round + 1
        if next_r <= 14:
            round_start_clones[next_r] = _clone_battle_exact(b)
        if not b.company_contact and next_r <= 3:
            pre_contact_round = next_r
        orig_start_round()

    def _wrapped_atk(attacker: ActorState, target: ActorState, sk, allow_diversion: bool = True, is_free_aoo: bool = False):
        pre_hp = target.hp
        pre_arm = target.body_armor + target.head_armor
        res = orig_atk(attacker, target, sk, allow_diversion=allow_diversion, is_free_aoo=is_free_aoo)
        if attacker.side == 1 and target.side == 0 and target.uid in init_perm_uids:
            dh = max(0, pre_hp - max(0, target.hp))
            da = max(0, pre_arm - (target.body_armor + target.head_armor))
            if dh + da > 0:
                enemy_dmg_by_cls[attacker.cls] += (dh + da)
        return res

    def _wrapped_kill(killer: Optional[ActorState], victim: ActorState, decapitated: bool = False):
        nonlocal first_death_info
        if victim.uid in init_perm_uids:
            ev = {
                "round": b.round,
                "victim_uid": victim.uid,
                "victim_cls": victim.cls,
                "victim_mh": victim.main.id if victim.main else "none",
                "victim_shield": victim.has_shield,
                "victim_chief": "isChief" in victim.flags,
                "victim_zoc": b.zoc_count_at(victim.tile, victim.side),
                "killer_cls": killer.cls if killer is not None else "hazard_bleed",
                "killer_ranged": bool(killer.is_armed_ranged) if killer is not None else False,
                "killer_champ": bool("racial.champion" in killer.effects) if killer is not None else False,
                "e_alive": sum(1 for a in b.actors if a.alive and a.side == 1 and not a.is_non_combatant),
            }
            death_events.append(ev)
            if first_death_info is None:
                first_death_info = ev
        return orig_kill(killer, victim, decapitated=decapitated)

    b.start_new_round = _wrapped_start_round
    b._execute_attack_hit_impl = _wrapped_atk
    b._on_actor_killed = _wrapped_kill

    res = b.run_battle(p_pol, e_pol, max_rounds=max_rounds)

    # Window 1: pre-contact round (R1 or R2); Window 2: round before first permanent death (or R_death1 if R1)
    w1_r = pre_contact_round if pre_contact_round >= 1 else 1
    w2_r = max(1, (first_death_info["round"] - 1)) if first_death_info is not None else -1

    return {
        "result": res,
        "first_death": first_death_info,
        "death_events": death_events,
        "enemy_dmg_by_cls": dict(enemy_dmg_by_cls),
        "w1_round": w1_r,
        "w1_clone": round_start_clones.get(w1_r),
        "w2_round": w2_r,
        "w2_clone": round_start_clones.get(w2_r) if w2_r >= 1 else None,
        "remaining_enemy_cls": Counter(a.cls for a in b.actors[: b.init_actor_count] if a.alive and a.side == 1),
    }


def continue_from_checkpoint(
    clone_b: HeadlessBattle,
    player_policy: CrownJewelsAutopilotPolicy,
    max_rounds: int = 32,
) -> dict:
    """Resume a cloned HeadlessBattle checkpoint to completion with identical RNG stream (CRN)."""
    b = _clone_battle_exact(clone_b)
    e_pol = VanillaReforgedPolicy()
    return b.run_battle(player_policy, e_pol, max_rounds=max_rounds)


class CounterfactualBranchPolicy(CrownJewelsAutopilotPolicy):
    """Lightweight policy wrapper injecting clean tactical hypotheses for Window-1 / Window-2 diagnosis."""

    def __init__(self, params: Dict[str, float], branch: str, active_until_round: int = 99):
        super().__init__(params)
        self.branch = branch
        self.active_until_round = active_until_round

    def _should_r1_phase1_wait(self, b: HeadlessBattle, actor: ActorState) -> str:
        if self.branch == "immediate_engage" and b.round <= self.active_until_round:
            return "NONE"
        if self.branch == "shield_screen_wait" and b.round <= self.active_until_round:
            # Unshielded non-ranged melee waits in Phase 1 before contact so shields anchor and enemies step into focus-fire!
            if (
                not b.company_contact
                and not actor.wait_spent
                and not actor.has_shield
                and not actor.is_armed_ranged
                and not actor.is_summon
                and not actor.is_lich
                and "isChief" not in actor.flags
                and "perk.rf_decisive" not in actor.perks
                and b.zoc_count_at(actor.tile, actor.side) == 0
                and any(b.actors[q].alive and not b.actors[q].is_turn_done and q != actor.uid for q in b.turn_queue)
            ):
                return "WAIT"
        return super()._should_r1_phase1_wait(b, actor)

    def _step_turn_public(self, b: HeadlessBattle, actor: ActorState):
        if b.round <= self.active_until_round:
            if self.branch == "shield_screen_wait" and actor.has_shield and "actives.shieldwall" in actor.skills:
                # Shieldbearers prioritize advancing 1 step toward enemy ranged/frontline and raising Shieldwall before contact
                if not b.company_contact and "effects.shieldwall" not in actor.effects and actor.ap >= 4 and b.zoc_count_at(actor.tile, actor.side) == 0:
                    sw = actor.skills["actives.shieldwall"]
                    ok, ap_c, fat_c = self._can_afford(b, actor, sw)
                    if ok and actor.ap - ap_c < 4:
                        actor.ap -= ap_c
                        if actor.uses_fatigue():
                            actor.fat = min(actor.fat_max, actor.fat + fat_c)
                        actor.effects.add("effects.shieldwall")
                        b.stats["p_sw"] += 1
                        return True
            elif self.branch == "retreat_out_of_bow_range" and b.round <= 2 and not actor.has_shield and not actor.is_armed_ranged and not actor.is_summon and not actor.is_lich and "isChief" not in actor.flags:
                # Step 2 tiles away from enemy archers/stalkers on R1-R2 so Nomads break cohesion and unshielded 2H don't eat R1 Warbow snipes!
                my_zoc = b.zoc_count_at(actor.tile, actor.side)
                if my_zoc == 0 and actor.tiles_moved_this_turn == 0 and actor.ap >= 4:
                    archers = [e for e in b.actors if e.alive and e.side != actor.side and e.is_armed_ranged]
                    if archers:
                        cur_min_a = min(b.tile_dist(actor.tile, e.tile) for e in archers)
                        if cur_min_a <= 8:
                            best_t = -1
                            best_d = cur_min_a
                            for d1 in range(6):
                                n1 = int(b.neighbors[actor.tile, d1])
                                if n1 < 0 or b.occ_actor[n1] >= 0 or b.static_blocked[n1] != 0 or abs(int(b.levels[n1]) - int(b.levels[actor.tile])) > 1:
                                    continue
                                if b.zoc_count_at(n1, actor.side) > 0:
                                    continue
                                d1_min = min(b.tile_dist(n1, e.tile) for e in archers)
                                if d1_min > best_d:
                                    best_d = d1_min
                                    best_t = n1
                                for d2 in range(6):
                                    n2 = int(b.neighbors[n1, d2])
                                    if n2 < 0 or n2 == actor.tile or b.occ_actor[n2] >= 0 or b.static_blocked[n2] != 0 or abs(int(b.levels[n2]) - int(b.levels[n1])) > 1:
                                        continue
                                    if b.zoc_count_at(n2, actor.side) > 0:
                                        continue
                                    d2_min = min(b.tile_dist(n2, e.tile) for e in archers)
                                    if d2_min > best_d:
                                        best_d = d2_min
                                        best_t = n2
                            if best_t >= 0:
                                steps = b.tile_dist(actor.tile, best_t)
                                if b.move_actor_along_path(actor, best_t, min(actor.ap, steps * 2), steps * 4, steps):
                                    return True
            elif self.branch == "pre_death_save":
                # Emergency defense/control window: wounded brothers raise Shieldwall/Recover/disengage; healthy allies use Net/Stun/KnockBack/Rotation!
                my_zoc = b.zoc_count_at(actor.tile, actor.side)
                if actor.hp_pct < 0.65 and my_zoc >= 1:
                    if actor.has_shield and "actives.shieldwall" in actor.skills and "effects.shieldwall" not in actor.effects:
                        sw = actor.skills["actives.shieldwall"]
                        ok, ap_c, fat_c = self._can_afford(b, actor, sw)
                        if ok:
                            actor.ap -= ap_c
                            if actor.uses_fatigue():
                                actor.fat = min(actor.fat_max, actor.fat + fat_c)
                            actor.effects.add("effects.shieldwall")
                            b.stats["p_sw"] += 1
                            return True
                    if self._try_rotation_rescue(b, actor, my_zoc):
                        return True
                # Proactively unbag & throw net at un-netted Champion/Executioner/FallenHero within range 2
                if my_zoc == 0 and actor.ap >= 5:
                    net_bag_idx = next((i for i, bi in enumerate(actor.bag) if bi.id in ("tool.throwing_net", "tool.reinforced_throwing_net")), -1)
                    has_net_eq = "actives.throw_net" in actor.skills
                    hv_targets = [
                        e for e in b.actors
                        if e.alive and e.side != actor.side and e.morale != MORALE_FLEEING
                        and not e.is_rooted and not e.imm_root
                        and ("racial.champion" in e.effects or e.cls in ("executioner", "desert_devil", "rf_zombie_hero", "rf_zombie_hero_bodyguard", "nomad_leader"))
                        and 1 <= b.tile_dist(actor.tile, e.tile) <= 2
                    ]
                    if hv_targets:
                        if has_net_eq:
                            tn = actor.skills["actives.throw_net"]
                            ok, ap_c, fat_c = self._can_afford(b, actor, tn)
                            if ok:
                                tgt = max(hv_targets, key=lambda x: (100 if "racial.champion" in x.effects else 0) + x.hp)
                                actor.ap -= ap_c
                                if actor.uses_fatigue():
                                    actor.fat = min(actor.fat_max, actor.fat + fat_c)
                                tgt.effects.add("effects.net")
                                actor.off = None
                                actor.skills.pop("actives.throw_net", None)
                                return True
                        elif net_bag_idx >= 0 and ("perk.quick_hands" in actor.perks or "perk.rf_hybridization" in actor.perks or actor.ap >= 9):
                            if b.swap_bag_weapon(actor, net_bag_idx):
                                return True
            elif self.branch == "berserk_indom_and_net":
                # Reforged-legal Berserk follow-up (Indomitable / Shieldwall / Adrenaline after kill) + proactive Net!
                my_zoc = b.zoc_count_at(actor.tile, actor.side)
                if actor.berserk_spent_this_turn:
                    if "actives.indomitable" in actor.skills and "effects.indomitable" not in actor.effects:
                        ind = actor.skills["actives.indomitable"]
                        ok, ap_c, fat_c = self._can_afford(b, actor, ind)
                        if ok and my_zoc >= 1:
                            actor.ap -= ap_c
                            if actor.uses_fatigue():
                                actor.fat = min(actor.fat_max, actor.fat + fat_c)
                            actor.effects.add("effects.indomitable")
                            return True
                    if actor.has_shield and "actives.shieldwall" in actor.skills and "effects.shieldwall" not in actor.effects and my_zoc >= 1:
                        sw = actor.skills["actives.shieldwall"]
                        ok, ap_c, fat_c = self._can_afford(b, actor, sw)
                        if ok:
                            actor.ap -= ap_c
                            if actor.uses_fatigue():
                                actor.fat = min(actor.fat_max, actor.fat + fat_c)
                            actor.effects.add("effects.shieldwall")
                            b.stats["p_sw"] += 1
                            return True
                    if "actives.adrenaline" in actor.skills and "effects.adrenaline" not in actor.effects:
                        adr = actor.skills["actives.adrenaline"]
                        ok, ap_c, fat_c = self._can_afford(b, actor, adr)
                        if ok:
                            actor.ap -= ap_c
                            if actor.uses_fatigue():
                                actor.fat = min(actor.fat_max, actor.fat + fat_c)
                            actor.effects.add("effects.adrenaline")
                            return True
        return super()._step_turn_public(b, actor)

    def query_target_value(self, b: HeadlessBattle, actor: ActorState, target: ActorState, sk, from_tile: Optional[int] = None) -> float:
        val = super().query_target_value(b, actor, target, sk, from_tile=from_tile)
        if b.round <= self.active_until_round:
            if self.branch == "snipe_ranged_archers":
                if target.cls in ("desert_stalker", "nomad_archer", "nomad_slinger"):
                    val *= 1.65 if actor.is_armed_ranged else 1.25
                elif "racial.champion" in target.effects:
                    val *= 1.25
            elif self.branch == "snipe_necro_geist":
                if target.cls in ("necromancer", "rf_banshee", "ghost"):
                    val *= 2.20
                elif target.cls in ("rf_hollenhund",):
                    val *= 1.35
                elif target.cls in ("rf_zombie_hero", "rf_zombie_hero_bodyguard", "zombie_knight") and target.hp_pct > 0.70:
                    val *= 0.78
            elif self.branch == "focus_high_threat_melee":
                if target.cls in ("executioner", "desert_devil", "nomad_leader", "rf_zombie_hero", "rf_zombie_hero_bodyguard"):
                    val *= 1.55
        return val


def analyze_camp(camp_name: str, rollouts: int = 8):
    snaps = json.loads(V3_SNAP_FILE.read_text("utf-8"))["snapshots"]
    g75 = json.loads(GEN75_ANCHOR_FILE.read_text("utf-8"))
    t0 = time.perf_counter()

    for kind in ("champ", "scourge"):
        keys = sorted([
            k for k in snaps
            if snaps[k]["kind"] == kind
            and snaps[k]["camp"] == camp_name
            and any(f"_s{s}_" in k for s in TRAIN_SEEDS)
        ])
        wins = 0
        total = 0
        deaths_tot = 0
        e_killed_tot = 0
        first_death_rounds = []
        first_victims = Counter()
        first_killers = Counter()
        all_killers = Counter()
        dmg_by_cls = Counter()
        rem_enemies = Counter()
        losses_for_cf = []

        for k in keys:
            sn = snaps[k]
            for r in range(rollouts):
                rng_s = zlib.crc32(f"{k}:{r}:0".encode("utf-8")) & 0x7FFFFFFF
                rec = run_battle_with_checkpoints(sn, rng_s, g75, max_rounds=32)
                res = rec["result"]
                total += 1
                wins += int(res["nat_win"])
                deaths_tot += int(res["p_dead"])
                e_killed_tot += int(res["e_killed"])
                for cls_k, dv in rec["enemy_dmg_by_cls"].items():
                    dmg_by_cls[cls_k] += dv
                for ev in rec["death_events"]:
                    all_killers[f"{ev['killer_cls']}{'*' if ev['killer_champ'] else ''}"] += 1
                if rec["first_death"] is not None:
                    fd = rec["first_death"]
                    first_death_rounds.append(fd["round"])
                    first_victims[f"{fd['victim_mh']}(sh={int(fd['victim_shield'])},chf={int(fd['victim_chief'])})"] += 1
                    first_killers[f"{fd['killer_cls']}{'*' if fd['killer_champ'] else ''}"] += 1
                if res["nat_win"] == 0:
                    rem_enemies.update(rec["remaining_enemy_cls"])
                    losses_for_cf.append((k, r, rng_s, rec))

        avg_fdr = sum(first_death_rounds) / max(1, len(first_death_rounds))
        print(f"\n==================== {kind.upper()} {camp_name} (Train n={total}) ====================", flush=True)
        print(
            f"  Gen75 Baseline: Wins={wins}/{total} ({wins/max(1,total)*100:.1f}%) | AvgDead={deaths_tot/max(1,total):.2f} "
            f"| AvgEKill={e_killed_tot/max(1,total):.1f} | FirstDeathRnd={avg_fdr:.2f} (n_fd={len(first_death_rounds)})",
            flush=True,
        )
        print("  Top Enemy Damage Dealers:", dmg_by_cls.most_common(6), flush=True)
        print("  First-Death Victims:", first_victims.most_common(5), flush=True)
        print("  First-Death Killers:", first_killers.most_common(6), flush=True)
        print("  Remaining Enemies in Losses (avg/loss):", [(c, round(v / max(1, len(losses_for_cf)), 2)) for c, v in rem_enemies.most_common(6)], flush=True)

        # Dual-Window CRN Counterfactual Replay on up to 16 representative losses (balanced across all 5 train maps)
        sample_losses = []
        by_map = defaultdict(list)
        for item in losses_for_cf:
            by_map[item[0]].append(item)
        for mk in sorted(by_map.keys()):
            sample_losses.extend(by_map[mk][:4])
        sample_losses = sample_losses[:20]

        if camp_name == "Nomad20":
            w1_branches = ["immediate_engage", "shield_screen_wait", "retreat_out_of_bow_range", "snipe_ranged_archers", "focus_high_threat_melee"]
            w2_branches = ["pre_death_save", "snipe_ranged_archers", "focus_high_threat_melee", "berserk_indom_and_net"]
        else:
            w1_branches = ["immediate_engage", "shield_screen_wait", "snipe_necro_geist", "focus_high_threat_melee"]
            w2_branches = ["pre_death_save", "snipe_necro_geist", "focus_high_threat_melee", "berserk_indom_and_net"]

        print(f"  --- Dual-Window CRN Counterfactual Replay (sample={len(sample_losses)} Gen75 losses) ---", flush=True)
        for win_lbl, clone_key, branches in (
            ("Window-1 (Pre-Contact R1-R3)", "w1_clone", w1_branches),
            ("Window-2 (Pre-First-Death)", "w2_clone", w2_branches),
        ):
            print(f"  [{win_lbl}]", flush=True)
            for br in branches:
                flipped = 0
                d_ekill = 0.0
                d_dead = 0.0
                n_cf = 0
                for k, r, rng_s, rec in sample_losses:
                    cl = rec[clone_key]
                    if cl is None:
                        continue
                    n_cf += 1
                    base_res = rec["result"]
                    mod_pol = CounterfactualBranchPolicy(g75, branch=br, active_until_round=99)
                    cf_res = continue_from_checkpoint(cl, mod_pol, max_rounds=32)
                    if cf_res["nat_win"] == 1:
                        flipped += 1
                    d_ekill += (cf_res["e_killed"] - base_res["e_killed"])
                    d_dead += (cf_res["p_dead"] - base_res["p_dead"])
                if n_cf > 0:
                    print(
                        f"    {br:<26} flipped_wins={flipped:2d}/{n_cf} ({flipped/n_cf*100:5.1f}%) "
                        f"| dEKill={d_ekill/n_cf:+5.2f} | dDead={d_dead/n_cf:+5.2f}",
                        flush=True,
                    )

    print(f"\nDiagnostics finished in {time.perf_counter() - t0:.1f}s.", flush=True)


if __name__ == "__main__":
    for cmp_n in ("Nomad20", "Necro19"):
        analyze_camp(cmp_n, rollouts=8)
