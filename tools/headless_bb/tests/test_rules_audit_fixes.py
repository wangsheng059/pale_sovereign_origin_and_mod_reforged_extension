#!/usr/bin/env python3
"""Comprehensive controlled verification suite for all Battle Brothers + Reforged 0.9.3 + Pale Sovereign
rules fixes audited in `无头引擎规则核查_2026-12-04.xlsx` across BOTH Python (`engine.py`, `crn_search.py`,
`policies/`) AND Rust (`headless_bb_rs`).
"""
from __future__ import annotations

import json
import pathlib
import sys

SCRIPT_DIR = pathlib.Path(__file__).resolve().parent
HB_DIR = SCRIPT_DIR.parent
MOD_SRC = HB_DIR.parent.parent
if str(MOD_SRC) not in sys.path:
    sys.path.insert(0, str(MOD_SRC))

import headless_bb_rs as rs
from tools.headless_bb.ai_policies import CrownJewelsAutopilotPolicy
from tools.headless_bb.crn_search import generate_legal_candidates
from tools.headless_bb.plan_b_policy import serialize_public_live_json
from tools.headless_bb.engine import (
    HeadlessBattle,
    MORALE_BREAKING,
    MORALE_FLEEING,
    MORALE_STEADY,
    MORALE_WAVERING,
    SkillState,
)


def _load_audit_snaps() -> tuple[dict, dict, dict]:
    g65 = json.loads((HB_DIR / "data" / "snapshots_blind_gen65.json").read_text("utf-8"))["snapshots"]
    barb = g65["mirror_Barbarian16_s2101_plains"]
    nomad = g65["mirror_Nomad20_s2101_plains"]
    v3 = json.loads((HB_DIR / "data" / "snapshots_multi_v3.json").read_text("utf-8"))["snapshots"]
    pve = next(v for k, v in sorted(v3.items()) if not k.startswith("mirror_"))
    return barb, nomad, pve


def _find_tile_xy(b: HeadlessBattle, x: int, y: int) -> int:
    for t in range(b.n_tiles):
        if int(b.pos_x[t]) == x and int(b.pos_y[t]) == y:
            return t
    raise AssertionError(f"Tile ({x},{y}) not found")


def _mk_skill(
    sid: str,
    ap: int = 4,
    fat: int = 10,
    min_r: int = 1,
    max_r: int = 1,
    is_atk: bool = True,
    is_ranged: bool = False,
    is_wep: bool = True,
    hit_bonus: int = 0,
    dir_mult: float = 0.25,
) -> SkillState:
    return SkillState(
        id=sid,
        cls=sid.split(".")[-1],
        ap=ap,
        fat=fat,
        min_r=min_r,
        max_r=max_r,
        max_lvl=1,
        is_atk=is_atk,
        is_ranged=is_ranged,
        is_aoe=False,
        is_wep=is_wep,
        is_targeted=True,
        dir_mult=dir_mult,
        hit_bonus=hit_bonus,
        hit_per_tile=0,
        shield_rel=True,
        sw_rel=True,
        spw_rel=True,
        ign_rip=False,
        free_uses_left=0,
        scourge=False,
    )


def _clear_board(b: HeadlessBattle, keep_uids: list[int]) -> None:
    keep = set(keep_uids)
    for t in range(b.n_tiles):
        b.occ_actor[t] = -1
        b.corpse_used[t] = 1
        b.corpse_max_hp[t] = 0
        b.corpse_armor[t] = 0
        b.corpse_actor[t] = -1
        b.corpse_is_guard[t] = 0
        b._sync_corpse_index_tile(t)
    for a in b.actors:
        if a.uid not in keep:
            a.alive = False
            a.hp = 0
            a.tile = -1
    b.mark_pos_dirty()


def test_1_rust_all_controlled_rules():
    barb, _, pve = _load_audit_snaps()
    res = json.loads(rs.audit_rules_fixes_rs(json.dumps(barb)))
    print("[Rules Audit · Rust]", json.dumps(res, indent=2))
    assert res["rooted_reach_ok"], f"Rust rooted reach failed: {res}"
    assert res["net_rdef_ok"], f"Rust net RDef failed: {res}"
    assert res["fatigue_cap_ok"], f"Rust fatigue cap failed: {res}"
    assert res["exude_confidence_ok"], f"Rust Exude Confidence failed: {res}"
    assert res["whip_disarm_zero_dmg_ok"], f"Rust whip disarm failed: {res}"
    assert res["fr_no_corpse_ok"], f"Rust Flesh Reforge no-corpse failed: {res}"
    assert res["fr_with_corpse_ok"], f"Rust Flesh Reforge with-corpse failed: {res}"
    assert res["fr_mastered_ok"], f"Rust Flesh Reforge mastered 3 AP / 11 Fat failed: {res}"
    assert res["bone_thorns_ok"], f"Rust Bone Thorns reflection failed: {res}"
    assert res["bgp_raise_ok"], f"Rust BGP Raise 2/11/99 45% failed: {res}"
    assert res["shield_sgt_ok"], f"Rust Shield Sergeant 2/10 failed: {res}"
    assert res["sb_and_net_ok"], f"Rust Shield Bash immDaze / Net reach<9 failed: {res}"
    assert res["bullseye_ok"], f"Rust Bullseye unobstructed direct dmg failed: {res}"
    assert res["bf_no_floor_ok"], f"Rust Battle Forged no 0.38 floor failed: {res}"
    assert res["pale_unlife_ok"], f"Rust Pale Unlife 30% failed: {res}"
    assert res["throw_dirt_ok"], f"Rust Throw Dirt unlimited failed: {res}"
    assert res["split_shield_fat_ok"], f"Rust Split Shield fatigue failed: {res}"
    assert res["hook_ok"], f"Rust Hook candidate/pull/5AP/19Fat failed: {res}"
    assert res["fr_guard_blocked"], f"Rust R04 guard corpse block failed: {res}"
    assert res["soul_chain_species_fat_ok"], f"Rust R07 soul chain species/16Fat failed: {res}"
    assert res["soul_bind_range99_ok"], f"Rust R08 soul bind range 99/class failed: {res}"
    assert res["fling_elev_ok"], f"Rust R09 fling elevation/no-stagger failed: {res}"
    assert res["possess_mastered_ok"], f"Rust R12 possess mastered failed: {res}"
    assert res["bloodlust_cap_ok"], f"Rust R13 bloodlust 2/2/2 cap failed: {res}"
    assert res["zombie_self_res_45_ok"], f"Rust R14 zombie self-res 45 HP failed: {res}"
    assert res["mortar_delay_reload_ok"], f"Rust R16 mortar delay & eng reload failed: {res}"
    assert res["sand_sgt_phx_ok"], f"Rust pocket sand multi-use / sgt faction / phalanx failed: {res}"
    assert res["all_ok"], f"Rust audit_rules_fixes_rs failed: {res}"

    res_p0 = json.loads(rs.audit_phase0_gen80_rs(json.dumps(pve)))
    assert res_p0["fling_phys_ok"] and res_p0["all_ok"], f"Rust phase0 fling/sym audit failed: {res_p0}"

    # Verify real mastered snapshot (`champ_*` from snapshots_multi_v3.json) parses exact 3 AP / 11 Fat Reforge & 3 AP / 12 Fat Possess!
    res_pve = json.loads(rs.audit_rules_fixes_rs(json.dumps(pve)))
    assert res_pve["fr_mastered_parsed_ap"] == 3 and res_pve["fr_mastered_parsed_fat"] == 11 and res_pve["fr_mastered_ok"], (
        f"Real snapshot mastered Flesh Reforge expected 3 AP / 11 Fat, got: {res_pve}"
    )
    assert res_pve["pos_parsed_ap"] == 3 and res_pve["pos_parsed_fat"] == 12 and res_pve["possess_mastered_ok"], (
        f"Real snapshot mastered Possess expected 3 AP / 12 Fat, got: {res_pve}"
    )
    print("[PASS] Rust 27/27 rules-audit probes (incl. ALL 2026-12-05 audit items) + Phase 0 Fling Back!")


def test_2_python_unhold_fling_back_flat_and_blocked():
    barb, _, _ = _load_audit_snaps()
    b = HeadlessBattle(barb, rng_seed=77)
    u_t = _find_tile_xy(b, 10, 17)
    t_t = _find_tile_xy(b, 10, 18)
    r_t = _find_tile_xy(b, 10, 16)
    unh = next(a for a in b.actors if a.alive and "actives.fling_back" in a.skills)
    tgt = next(a for a in b.actors if a.alive and a.side != unh.side and not a.imm_kb)
    _clear_board(b, [unh.uid, tgt.uid])
    unh.tile = u_t
    tgt.tile = t_t
    b.occ_actor[u_t] = unh.uid
    b.occ_actor[t_t] = tgt.uid
    unh.effects.clear()
    tgt.effects.clear()
    tgt.hp = 100
    tgt.hp_max = 100
    tgt.fat = 10
    tgt.fat_max = 100
    tgt.recv_tot = 1.0
    b.levels[u_t] = 0
    b.levels[t_t] = 0
    b.levels[r_t] = 0
    b.mark_pos_dirty()

    # Flat fling: target -> (10,16), Unhold -> (10,18), HP 100->90, Fat 10->20
    b_flat = b.clone_for_rollout(rng_seed=77, ai_rng_seed=77)
    ok = b_flat.execute_fling_back(b_flat.actors[unh.uid], b_flat.actors[tgt.uid])
    assert ok, "Flat fling_back failed"
    assert (int(b_flat.pos_x[b_flat.actors[tgt.uid].tile]), int(b_flat.pos_y[b_flat.actors[tgt.uid].tile])) == (10, 16)
    assert (int(b_flat.pos_x[b_flat.actors[unh.uid].tile]), int(b_flat.pos_y[b_flat.actors[unh.uid].tile])) == (10, 18)
    assert b_flat.actors[tgt.uid].hp == 90, f"Expected HP 90, got {b_flat.actors[tgt.uid].hp}"
    assert b_flat.actors[tgt.uid].fat == 20, f"Expected Fat 20, got {b_flat.actors[tgt.uid].fat}"

    # Straight rear (10,16) blocked -> side-rear neighbor of Unhold (10,17) + Unhold still steps to (10,18)!
    b_blk = b.clone_for_rollout(rng_seed=77, ai_rng_seed=77)
    blk = next(a for a in b_blk.actors if a.uid not in (unh.uid, tgt.uid))
    blk.alive = True
    blk.hp = 100
    blk.tile = r_t
    b_blk.occ_actor[r_t] = blk.uid
    for d in range(6):
        nb = int(b_blk.neighbors[u_t, d])
        if nb >= 0:
            b_blk.levels[nb] = 0
            b_blk.static_blocked[nb] = 0
    b_blk.mark_pos_dirty()
    ok_side = b_blk.execute_fling_back(b_blk.actors[unh.uid], b_blk.actors[tgt.uid])
    assert ok_side, "Side-rear fling_back fallback failed"
    dest_side = b_blk.actors[tgt.uid].tile
    assert dest_side != r_t and b_blk.tile_dist(u_t, dest_side) == 1
    assert b_blk.actors[unh.uid].tile == t_t
    print("[PASS] Python Unhold fling_back: flat (10,16)+(10,18) HP-10 Fat+10 & side-rear fallback!")


def test_3_python_reach_net_fatigue_exude_disarm_reforge():
    barb, nomad, pve = _load_audit_snaps()

    # 3a. Rooted Reach 8 vs 4 (59% -> 45%) & Net RDef 40 -> 22 & Fatigue Cap 100/5 -> 85 & Exude Confidence 2 -> 3
    b = HeadlessBattle(barb, rng_seed=101)
    u_t = _find_tile_xy(b, 10, 17)
    t_t = _find_tile_xy(b, 10, 18)
    a0 = next(a for a in b.actors if a.alive and a.side == 0)
    e0 = next(a for a in b.actors if a.alive and a.side == 1)
    al0 = next(a for a in b.actors if a.alive and a.side == 0 and a.uid != a0.uid)
    _clear_board(b, [a0.uid, e0.uid])
    a0.tile = u_t
    e0.tile = t_t
    b.occ_actor[u_t] = a0.uid
    b.occ_actor[t_t] = e0.uid
    b.levels[u_t] = 0
    b.levels[t_t] = 0
    a0.effects.clear()
    e0.effects.clear()
    a0.perks.clear()
    e0.perks.clear()
    a0.msk = 55
    a0.r1_msk_unbaked = 55.0
    a0.reach = 8
    a0.base_body_reach = 8
    a0.main = None
    a0.off = None
    a0.aff_reach = True
    a0.off_ri = 0
    a0.def_ri = 0
    a0.bonus_ra = 0
    a0.morale = MORALE_STEADY
    e0.mdef = 10
    e0.r1_mdef_unbaked = 10.0
    e0.rdef = 40
    e0.r1_rdef_unbaked = 40.0
    e0.r1_dodge_bonus = 0
    e0.r1_shield_mdef = 0
    e0.r1_shield_rdef = 0
    e0.reach = 4
    e0.base_body_reach = 4
    e0.main = None
    e0.aff_reach = True
    e0.off_ri = 0
    e0.def_ri = 0
    e0.bonus_ra = 0
    e0.morale = MORALE_STEADY
    e0.off = None
    sk_m = _mk_skill("actives.chop", ap=4, fat=10, min_r=1, max_r=1, is_atk=True, is_ranged=False, is_wep=True, hit_bonus=0, dir_mult=0.25)
    b.mark_pos_dirty()
    hc0 = b.calc_hitchance(a0, e0, sk_m)
    a0.effects.add("effects.net")
    hc1 = b.calc_hitchance(a0, e0, sk_m)
    assert (hc0, hc1) == (59, 45), f"Expected (59, 45), got {(hc0, hc1)}"

    e0.effects.clear()
    assert e0.effective_rdef(0) == 40
    e0.effects.add("effects.net")
    assert e0.effective_rdef(0) == 22, f"Expected Net RDef 22, got {e0.effective_rdef(0)}"

    # Living turn-start fatigue cap: 100/100, fat_rec=5 -> 85
    a0.effects.clear()
    a0.flags.discard("undead")
    a0.fat = 100
    a0.fat_max = 100
    a0.fat_rec = 5
    b.on_actor_turn_start(a0)
    assert a0.fat == 85, f"Expected turn-start fat 85, got {a0.fat}"

    # Exude Confidence: holder steady (3) + adj wavering ally (2) -> ally becomes 3
    a0.perks.add("perk.rf_exude_confidence")
    a0.morale = MORALE_STEADY
    al0.alive = True
    al0.flags.discard("undead")
    al0.perks.clear()
    al0.effects.clear()
    al0.morale = MORALE_WAVERING
    al_t = next(int(b.neighbors[u_t, d]) for d in range(6) if int(b.neighbors[u_t, d]) >= 0 and b.occ_actor[int(b.neighbors[u_t, d])] < 0)
    al0.tile = al_t
    b.occ_actor[al_t] = al0.uid
    b.mark_pos_dirty()
    b.on_actor_turn_start(a0)
    assert al0.morale == MORALE_STEADY, f"Exude Confidence failed: ally morale={al0.morale}"

    # 3b. Whip Disarm across seeds 1..16 deals 0 HP damage on EVERY hit
    n_hits = 0
    for sd in range(1, 17):
        bn = HeadlessBattle(nomad, rng_seed=sd)
        whip_a = next(a for a in bn.actors if a.alive and "actives.disarm" in a.skills)
        tgt_n = next(a for a in bn.actors if a.alive and a.side != whip_a.side)
        _clear_board(bn, [whip_a.uid, tgt_n.uid])
        whip_a.tile = u_t
        tgt_n.tile = t_t
        bn.occ_actor[u_t] = whip_a.uid
        bn.occ_actor[t_t] = tgt_n.uid
        tgt_n.body = None
        tgt_n.head = None
        tgt_n.off = None
        tgt_n.imm_disarm = False
        tgt_n.mdef = 0
        tgt_n.r1_mdef_unbaked = 0.0
        tgt_n.r1_dodge_bonus = 0
        tgt_n.r1_shield_mdef = 0
        tgt_n.hp = 100
        tgt_n.hp_max = 100
        tgt_n.disarm_turns = 0
        bn.mark_pos_dirty()
        dis_sk = whip_a.skills["actives.disarm"]
        bn.execute_attack_hit(whip_a, tgt_n, dis_sk)
        if tgt_n.disarm_turns > 0:
            n_hits += 1
            assert tgt_n.hp == 100, f"Seed {sd}: whip disarm dealt {100 - tgt_n.hp} HP dmg!"
    assert n_hits >= 1, "Expected at least 1 whip disarm hit across seeds 1..16"

    # 3c. Flesh Reforge: Will 40, ally HP 20/100 BodyArm 20/100 (no corpse -> False; with corpse -> 20/20 + 60 bone + 15 thorns)
    bp = HeadlessBattle(pve, rng_seed=77)
    chief = next(a for a in bp.actors if a.alive and "isChief" in a.flags)
    und = next(a for a in bp.actors if a.alive and a.side == chief.side and "undead" in a.flags and not a.is_summon and a.uid != chief.uid)
    _clear_board(bp, [chief.uid, und.uid])
    chief.tile = u_t
    und.tile = t_t
    bp.occ_actor[u_t] = chief.uid
    bp.occ_actor[t_t] = und.uid
    chief.will = 40
    chief.perks.discard("perk.bgp_necro_grandmaster")
    und.hp = 20
    und.hp_max = 100
    und.effects.discard("effects.bgp_graft_bone")
    und.effects.discard("effects.bgp_graft_tendon")
    und.graft_tendon = False
    und.graft_bone_pool = 0
    und.graft_bone_thorns = 0
    if und.body is not None:
        und.body.cond = 20
        und.body.cond_max = 100
    bp.mark_pos_dirty()
    fr_sk = _mk_skill("actives.bgp_necro_flesh_reforge", ap=4, fat=15, min_r=1, max_r=5, is_atk=False, is_wep=False, dir_mult=0.0)
    assert not bp.cast_flesh_reforge(chief, fr_sk, und, t_t), "Flesh Reforge should fail without corpse"
    assert und.hp == 20 and (und.body is None or und.body.cond == 20)
    bp.place_corpse_shot_at(t_t)
    assert bp.cast_flesh_reforge(chief, fr_sk, und, t_t), "Flesh Reforge should succeed with corpse"
    assert not bp.has_usable_corpse(t_t, allow_guard=True)
    assert und.hp == 20 and (und.body is None or und.body.cond == 20)
    assert und.graft_bone_pool == 60 and und.graft_bone_thorns == 15

    # 3d. Pale Soul Chain (R07): rejects ordinary nomad_outlaw at 40% HP; accepts collectible species!
    foe_p = next(a for a in bp.actors if a.side != chief.side)
    foe_p.alive = True
    foe_p.tile = _find_tile_xy(bp, 10, 16)
    bp.occ_actor[foe_p.tile] = foe_p.uid
    foe_p.cls = "nomad_outlaw"
    foe_p.hp = 40
    foe_p.hp_max = 100
    foe_p.morale = MORALE_FLEEING
    bp.soul_chain_marked_uid = -1
    bp.mark_pos_dirty()
    sc_sk = _mk_skill("actives.pale_soul_chain", ap=4, fat=16, min_r=1, max_r=6, is_atk=False, is_wep=False, dir_mult=0.0)
    assert not bp.cast_pale_soul_chain(chief, sc_sk, foe_p), "Soul Chain MUST reject ordinary nomad_outlaw!"
    foe_p.cls = "rf_skeleton_heavy_elite"
    assert bp.cast_pale_soul_chain(chief, sc_sk, foe_p), "Soul Chain MUST accept collectible elite species!"
    assert "effects.pale_bound_soul" in foe_p.effects and foe_p.morale == MORALE_BREAKING

    # CRN Shield Bash & Throw Net filters
    base_pol = CrownJewelsAutopilotPolicy()
    sb_a = next(a for a in b.actors if a.uid == a0.uid)
    sb_a.skills = {
        "actives.rf_shield_bash": _mk_skill("actives.rf_shield_bash", ap=4, fat=15, min_r=1, max_r=1, is_atk=True, is_wep=False, hit_bonus=25, dir_mult=0.0),
        "actives.throw_net": _mk_skill("actives.throw_net", ap=5, fat=15, min_r=1, max_r=2, is_atk=False, is_wep=False, dir_mult=0.0),
    }
    sb_a.ap = 9
    sb_a.fat = 0
    e0.effects.add("effects.net")
    e0.imm_daze = False
    e0.daze_turns = 0
    e0.base_body_reach = 9
    b.refresh_public_observations()
    cands_py = generate_legal_candidates(b, sb_a, base_pol)
    assert any(c.kind == "push_ctrl" and c.skill_id == "actives.rf_shield_bash" and c.target_uid == e0.uid for c in cands_py), f"CRN shield_bash should allow rooted non-imm_daze target: {cands_py}"
    assert not any(c.kind == "qh_net" and c.target_uid == e0.uid for c in cands_py), "CRN qh_net must exclude base_body_reach >= 9"
    e0.imm_daze = True
    cands_py2 = generate_legal_candidates(b, sb_a, base_pol)
    assert not any(c.kind == "push_ctrl" and c.skill_id == "actives.rf_shield_bash" and c.target_uid == e0.uid for c in cands_py2), "CRN shield_bash must exclude imm_daze target"

    # Battle Forged no 0.38 floor & Decisive 3-stack effective_tgt_attr
    a0.perks.add("perk.rf_decisive")
    a0.decisive_stacks = 3
    a0.tgt_attr = 1.0
    assert abs(a0.effective_tgt_attr() - 1.10) < 1e-6
    print("[PASS] Python Reach/Net/FatigueCap/ExudeConfidence/WhipDisarm/FleshReforge/SoulChain/CRN-Filters/Decisive!")


def test_4_audit_2026_12_05_python_and_live_json_roundtrip():
    """Verify EVERY concrete 2026-12-05 audit case on Python AND end-to-end live-JSON -> Rust roundtrip!"""
    barb, nomad, pve = _load_audit_snaps()

    # 4a. R09 Python Unhold fling_back elevation fall formula (0->0=10, 1->0=10, 1->-1=20)
    dmgs = []
    for src_l, dst_l in [(0, 0), (1, 0), (1, -1)]:
        bf = HeadlessBattle(barb, rng_seed=77)
        u_t = _find_tile_xy(bf, 10, 17)
        t_t = _find_tile_xy(bf, 10, 18)
        r_t = _find_tile_xy(bf, 10, 16)
        unh = next(a for a in bf.actors if a.alive and "actives.fling_back" in a.skills)
        tgt = next(a for a in bf.actors if a.alive and a.side != unh.side and not a.imm_kb)
        _clear_board(bf, [unh.uid, tgt.uid])
        unh.tile, tgt.tile = u_t, t_t
        bf.occ_actor[u_t], bf.occ_actor[t_t] = unh.uid, tgt.uid
        tgt.hp, tgt.hp_max, tgt.recv_tot = 100, 100, 1.0
        tgt.effects.clear()
        bf.levels[u_t], bf.levels[t_t], bf.levels[r_t] = 0, src_l, dst_l
        bf.mark_pos_dirty()
        assert bf.execute_fling_back(unh, tgt)
        dmgs.append(100 - tgt.hp)
    assert dmgs == [10, 10, 20], f"Python fling_back elevation damages expected [10, 10, 20], got {dmgs}"

    # 4b. R14 Python natural zombie self-resurrection: 100 max HP -> 45 HP (`config/character.nut:147`)
    bz = HeadlessBattle(barb, rng_seed=88)
    u_t = _find_tile_xy(bz, 10, 17)
    t_t = _find_tile_xy(bz, 10, 18)
    z0 = bz.actors[0]
    p0 = next(a for a in bz.actors if a.side != z0.side)
    _clear_board(bz, [p0.uid])
    p0.tile = u_t
    bz.occ_actor[u_t] = p0.uid
    z0.alive = False
    z0.hp = 0
    z0.hp_max = 100
    z0.cls = "zombie"
    bz.corpse_actor[t_t] = z0.uid
    bz.corpse_used[t_t] = 0
    bz.corpse_max_hp[t_t] = 100
    bz.round = 1
    bz.pending_self_res = [(2, t_t, z0.uid, "zombie", z0.side, z0.faction, False)]
    bz.start_new_round()
    assert z0.alive and z0.hp == 45, f"Python natural zombie self-res expected 45 HP, got alive={z0.alive} hp={z0.hp}"

    # 4c. R05 Depleted Bone Armor + R06 Spent Unlife + R03 Reach hitIds + R12 Mastered Possess via live JSON -> Rust!
    bp = HeadlessBattle(pve, rng_seed=77)
    chief = next(a for a in bp.actors if a.alive and "isChief" in a.flags)
    und = next(a for a in bp.actors if a.alive and a.side == chief.side and "undead" in a.flags and a.uid != chief.uid)
    foe = next(a for a in bp.actors if a.alive and a.side != chief.side)
    u_t = _find_tile_xy(bp, 10, 17)
    t_t = _find_tile_xy(bp, 10, 18)
    r_t = _find_tile_xy(bp, 10, 16)
    _clear_board(bp, [chief.uid, und.uid, foe.uid])
    chief.tile, und.tile, foe.tile = r_t, u_t, t_t
    bp.occ_actor[r_t], bp.occ_actor[u_t], bp.occ_actor[t_t] = chief.uid, und.uid, foe.uid
    # Depleted Bone Armor (Pool=0, Thorns=15) + Spent Unlife + Reach hit_enemies_reach
    und.effects.add("effects.bgp_graft_bone")
    und.graft_bone_pool = 0
    und.graft_bone_thorns = 15
    und.perks.add("perk.pale_ud_unlife")
    und.unlife_spent = True
    und.hit_enemies_reach.add(foe.uid)
    bp.mark_pos_dirty()
    bp.refresh_public_observations()
    js_und, _ = serialize_public_live_json(bp, und)
    rt_und = json.loads(rs.audit_live_json_roundtrip_rs(js_und))
    assert rt_und["bone_pool"] == 0 and rt_und["bone_thorns"] == 0 and rt_und["thorns_dmg_taken"] == 0, (
        f"R05 depleted bone armor live roundtrip failed: {rt_und}"
    )
    assert rt_und["unlife_used"] == 1, f"R06 spent Unlife live roundtrip failed: {rt_und}"
    assert rt_und["hit_enemies_mask"] != 0, f"R03 Reach hit_enemies_mask live roundtrip failed: {rt_und}"

    # Check Chief live JSON preserves mastered Possess 3 AP / 12 Fat
    js_ch, _ = serialize_public_live_json(bp, chief)
    rt_ch = json.loads(rs.audit_live_json_roundtrip_rs(js_ch))
    assert rt_ch["possess_ap"] == 3 and rt_ch["possess_fat"] == 12, f"R12 mastered Possess live roundtrip failed: {rt_ch}"

    # 4d. R15 Real `mirror_Nomad20_s2101_plains` Spear Mastery leader: 0 AP on BOTH full snapshot & live JSON!
    bn = HeadlessBattle(nomad, rng_seed=42)
    spear_ldr = next(
        a for a in bn.actors
        if a.alive and "perk.mastery.spear" in a.perks and a.main is not None and "Spear" in a.main.wep_types
    )
    bn.on_actor_turn_start(spear_ldr)
    bn.refresh_public_observations()
    js_sp, _ = serialize_public_live_json(bn, spear_ldr)
    rt_sp = json.loads(rs.audit_live_json_roundtrip_rs(js_sp))
    assert rt_sp["has_spear_wep"] and rt_sp["spear_spent"] == 0 and rt_sp["pri_ap_eff"] == 0, (
        f"R15 Nomad spear leader live roundtrip expected 0 AP first thrust, got: {rt_sp}"
    )
    # After spending Spear Mastery, live roundtrip must reflect 4 AP (NOT 0 AP!)
    spear_ldr.spear_mastery_spent = True
    js_sp2, _ = serialize_public_live_json(bn, spear_ldr)
    rt_sp2 = json.loads(rs.audit_live_json_roundtrip_rs(js_sp2))
    assert rt_sp2["spear_spent"] == 1 and rt_sp2["pri_ap_eff"] >= 4, (
        f"R15 Nomad spear leader after spent expected >=4 AP, got: {rt_sp2}"
    )
    print("[PASS] 2026-12-05 Audit Python + Live-JSON->Rust Roundtrip (R03/R05/R06/R09/R12/R14/R15)!")


def test_5_v180_ghost_and_staff_rules():
    from tools.headless_bb.engine import MORALE_STEADY

    # One friendly and one hostile adjacent to the spell's primary target.
    # Use the same public wire input for the native simulator audits.
    root, main, splash, ally = (5, 5), (7, 5), (8, 5), (6, 5)
    actors = [
        {"id": idx, "side": side, "x": xy[0], "y": xy[1], "hp": 100, "hpMax": 100,
         "msk": 65 if idx == 0 else 40, "mdef": 15, "ap": 4 if idx == 0 else 9,
         "fatMax": 100, "mor": MORALE_STEADY, "will": 60, "pAp": 4}
        for idx, (side, xy) in enumerate(((0, root), (1, main), (1, splash), (0, ally)))
    ]
    actors[0].update(canWeaken=True, wkAp=4, wkFat=12, wkRng=6, wkAOE=True)
    payload = {"w": 12, "h": 12, "round": 1, "rootId": 0, "actors": actors}
    results = json.loads(rs.audit_v180_rules_rs(json.dumps(payload)))
    failed = [name for name, ok in results.items() if not ok]
    assert not failed, f"Failed V1.8.0 Rust rules: {failed}"
    print(f"[PASS] V1.8.0 Rust {len(results)}/{len(results)} additional rules-audit probes")

    barb, _, _ = _load_audit_snaps()
    b = HeadlessBattle(barb, rng_seed=82)
    caster, target, adjacent, friendly = b.actors[:4]
    _clear_board(b, [a.uid for a in (caster, target, adjacent, friendly)])
    for a, (x, y), side in zip((caster, target, adjacent, friendly), (root, main, splash, ally), (0, 1, 1, 0)):
        a.tile = int(b.grid_lookup[x, y])
        a.side = side
        a.hp = a.hp_max = 100
        a.flags.discard("undead")
        a.morale = MORALE_STEADY
        a.ap = 9
        a.fat = 0
        b.occ_actor[a.tile] = a.uid
    b.round = 1
    b.mark_pos_dirty()

    wk = SkillState.from_dict({"id": "actives.pale_weaken", "scourge": True})
    assert (wk.ap, wk.min_r, wk.max_r) == (4, 2, 6)
    assert b.execute_attack_hit(caster, target, wk)
    assert (100 - target.hp) // 2 == 100 - adjacent.hp and friendly.hp == 100
    assert target.weaken_turns == adjacent.weaken_turns == 2
    assert target.prey_turns == 2 and adjacent.prey_turns == 0
    assert not b.execute_attack_hit(caster, target, wk)
    target.is_turn_done = True
    b.on_actor_turn_end(target)
    assert target.weaken_turns == target.prey_turns == 1

    head, body = target.head, target.body
    if head is not None:
        head.cond = min(13, head.cond_max)
    if body is not None:
        body.cond = min(67, body.cond_max)
    current_parts = target.head_armor, target.body_armor
    b.occ_actor[target.tile] = -1
    target.alive = False
    raised = b.spawn_unit_from_template("zombie", target.tile, is_raised_corpse=True, source_dead=target)
    assert raised is not None and raised.hp == 45
    assert (raised.head_armor, raised.body_armor) == current_parts
    assert SkillState.from_dict({"id": "actives.pale_weaken", "scourge": False}).ap == 5
    print("[PASS] Python V1.8.0 Raise, Weaken AP/range, AoE, prey mark, and expiry")


if __name__ == "__main__":
    test_1_rust_all_controlled_rules()
    test_2_python_unhold_fling_back_flat_and_blocked()
    test_3_python_reach_net_fatigue_exude_disarm_reforge()
    test_4_audit_2026_12_05_python_and_live_json_roundtrip()
    test_5_v180_ghost_and_staff_rules()
    print("=== ALL RULES AUDIT FIXES VERIFIED ON BOTH PYTHON AND RUST ===")
