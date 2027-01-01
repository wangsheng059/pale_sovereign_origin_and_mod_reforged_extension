//! Reachability for control effects, break free and forced movement.

use super::actions::{SM_STANCE_HALF_SWORD, SM_STANCE_MEISTERHAU, SM_STANCE_REVERSE_GRIP};
use crate::combat::{
    free_captive, held_in_saddle,
    AttackProfile, apply_fly_swarm_action_fatigue, calc_hitchance, clear_cover_ally_link,
    execute_attack_report_hit, expected_damage_against, on_actor_used_active_skill, validate_cover_ally_links,
};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

#[inline]
pub fn has_usable_ammo(a: &FlatActor) -> bool {
    if !a.is_ranged() {
        return true;
    }
    if a.flags & FL_IS_XBOW != 0 || a.flags2 & FL2_HAS_FIREARM != 0 {
        (a.flags & FL_IS_LOADED) != 0
    } else {
        a.ammo > 0
    }
}

/// Returns true ONLY when a ranged actor has permanently exhausted ranged ammunition
/// (cannot fire now AND cannot reload a bolt/shot). An unloaded crossbow/handgonne with
/// `SK_RELOAD` and quiver `ammo > 0` is NOT depleted and must proceed to Step 3 (Reload).
#[inline]
pub fn is_ranged_ammo_depleted(a: &FlatActor) -> bool {
    if !a.is_ranged() {
        return false;
    }
    if (a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0 {
        if (a.flags & FL_IS_LOADED) != 0 {
            return false;
        }
        (a.skills & SK_RELOAD) == 0 || a.ammo <= 0
    } else {
        a.ammo <= 0
    }
}

/// Compute the optimal safe pre-rally tile within `<= (ap - ral_ap).min(4)` AP that brings more
/// distressed (`Fleeing/Breaking/Wavering`) living allies inside `ral_rng` (4 hexes) or strictly
/// reduces Battle Brothers' `-10 * dist` Resolve falloff before blowing `Rally the Troops`.
/// Returns `Some((tile, mv_ap, mv_fat, mv_steps))` when Rally utility improves by at least `+10.0`.
pub fn best_pre_rally_step_tile(
    b: &FlatBattleState,
    uid: usize,
    ral_ap: i16,
    ral_fat: i16,
    ral_rng: i32,
) -> Option<(i16, i16, i16, i8)> {
    let a = b.actors[uid];
    let side = a.side;
    if (a.skills & SK_RALLY) == 0
        || a.tile < 0
        || a.ap < ral_ap + 2
        || a.is_rooted()
        || zoc_count_at(b, a.tile, side) > 0
        || !a.can_afford_skill_fat(ral_fat + 4)
    {
        return None;
    }

    let mut distressed: Vec<(usize, f32)> = Vec::new();
    for i in 0..b.n_actors {
        if i == uid {
            continue;
        }
        let al = &b.actors[i];
        if al.alive()
            && al.side == side
            && !al.is_undead()
            && al.tile >= 0
            && al.morale != MORALE_IGNORE
            && al.morale <= MORALE_WAVERING
        {
            let w = if al.morale <= MORALE_FLEEING {
                3.2f32
            } else if al.morale == MORALE_BREAKING {
                2.4f32
            } else {
                1.0f32
            };
            distressed.push((i, w));
        }
    }
    if distressed.is_empty() {
        return None;
    }

    let rally_util_at = |tile: i16| -> (f32, i32, i32) {
        let mut util = 0.0f32;
        let mut n_brk = 0i32;
        let mut n_wav = 0i32;
        for &(ai, w) in &distressed {
            let d = b.map.tile_dist(tile, b.actors[ai].tile);
            if d <= ral_rng {
                util += w * (55.0 - 10.0 * (d as f32));
                if b.actors[ai].morale <= MORALE_BREAKING {
                    n_brk += 1;
                } else {
                    n_wav += 1;
                }
            }
        }
        (util, n_brk, n_wav)
    };

    let (cur_util, _, _) = rally_util_at(a.tile);
    let max_mv_ap = (a.ap - ral_ap).min(4);
    if max_mv_ap < 2 {
        return None;
    }
    let rg = compute_reachable(b, uid, max_mv_ap);
    let cur_lvl = b.map.levels[a.tile as usize];
    let mut best: Option<(f32, i16, i16, i16, i8)> = None;
    for ri in 0..rg.n_reach {
        let t = rg.reachable[ri];
        if t == a.tile {
            continue;
        }
        let tu = t as usize;
        if zoc_count_at(b, t, side) > 0 || b.map.bad_terrain[tu] != 0 {
            continue;
        }
        let mv_ap = rg.best_ap[tu];
        let mv_fat = rg.best_fat[tu];
        if mv_ap <= 0 || mv_ap > max_mv_ap {
            continue;
        }
        if !a.can_afford_skill_fat(mv_fat + ral_fat) {
            continue;
        }
        let (new_util, n_brk, n_wav) = rally_util_at(t);
        if n_brk == 0 && n_wav < 2 {
            continue;
        }
        if new_util < cur_util + 10.0 {
            continue;
        }
        let mut min_unpinned_foe = 99i32;
        for j in 0..b.n_actors {
            let fe = &b.actors[j];
            if fe.alive()
                && !fe.non_combatant()
                && fe.side != side
                && !fe.is_ranged()
                && fe.has_zoc()
                && fe.tile >= 0
                && zoc_count_at(b, fe.tile, fe.side) == 0
            {
                min_unpinned_foe = min_unpinned_foe.min(b.map.tile_dist(t, fe.tile));
            }
        }
        let danger_pen = if min_unpinned_foe <= 2 { 8.0 } else { 0.0 };
        let sc = new_util - danger_pen + ((b.map.levels[tu] - cur_lvl) as f32) * 3.0 - (mv_ap as f32) * 0.8;
        if best.map_or(true, |(bs, _, _, _, _)| sc > bs) {
            best = Some((sc, t, mv_ap, mv_fat, rg.best_steps[tu]));
        }
    }
    best.map(|(_, t, ma, mf, ms)| (t, ma, mf, ms))
}

/// Return true iff `tile` has at least one adjacent living combatant enemy with `|ΔLevel| <= 1`
/// (exact Reforged `rf_passing_step_skill.nut::tileHasAdjacentEnemy`).
#[inline]
pub fn has_adjacent_hostile_within_lvl1(b: &FlatBattleState, tile: i16, my_side: u8) -> bool {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return false;
    }
    let tl = b.map.levels[tile as usize];
    for dir in 0..6 {
        let nb = b.map.neighbors[tile as usize][dir];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - tl).abs() <= 1 {
            let eu = b.occ_actor[nb as usize] as usize;
            let e = &b.actors[eu];
            if e.alive() && !e.non_combatant() && e.side != my_side {
                return true;
            }
        }
    }
    false
}

/// Return true iff there exists at least one legal empty pushback destination tile behind `tgt_tile`
/// relative to `atk_tile` (`|ΔLevel| <= 1`, matching BB `knock_back`/`repel` `findTileToKnockBackTo`).
#[inline]
pub fn has_valid_knockback_dest(b: &FlatBattleState, atk_tile: i16, tgt_tile: i16) -> bool {
    if atk_tile < 0 || tgt_tile < 0 {
        return false;
    }
    let cur_d = b.map.tile_dist(atk_tile, tgt_tile);
    let tl = b.map.levels[tgt_tile as usize];
    for dir in 0..6 {
        let nb = b.map.neighbors[tgt_tile as usize][dir];
        if nb >= 0
            && (nb as usize) < b.map.n_tiles
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && (b.map.levels[nb as usize] - tl).abs() <= 1
            && b.map.tile_dist(atk_tile, nb) > cur_d
        {
            return true;
        }
    }
    false
}

#[inline]
pub(super) fn clear_angler_net_6ap(actor: &mut FlatActor) {
    actor.effects2 &= !EFF2_ANGLER_NET_6AP;
    for si in 0..(actor.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
        if actor.skill_slots[si].ssid == SSID_BREAK_FREE && actor.skill_slots[si].ap_cost > 4 {
            actor.skill_slots[si].ap_cost = 4;
        }
    }
}

#[inline]
pub(super) fn apply_angler_net_6ap_if_eligible(b: &mut FlatBattleState, atk_uid: usize, tgt_uid: usize, d: i32) {
    if (b.actors[atk_uid].perks2 & PERK2_ANGLER) != 0 && d <= 2 {
        b.actors[tgt_uid].effects2 |= EFF2_ANGLER_NET_6AP;
        for si in 0..(b.actors[tgt_uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
            if b.actors[tgt_uid].skill_slots[si].ssid == SSID_BREAK_FREE {
                let cur_ap = b.actors[tgt_uid].skill_slots[si].ap_cost;
                b.actors[tgt_uid].skill_slots[si].ap_cost = ((cur_ap as f32) * 1.5).floor().clamp(4.0, 9.0) as i8;
            }
        }
    }
}

/// Shared execution of `actives.break_free` (`SSID_BREAK_FREE`, 4 AP / 6 AP under Angler net, 15 Fat default).
pub fn execute_break_free_rs(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || !b.actors[uid].is_rooted() {
        return false;
    }
    let a = b.actors[uid];
    let def_bf_ap = if (a.effects2 & EFF2_ANGLER_NET_6AP) != 0 { 6 } else { 4 };
    let (bf_ap, bf_fat) = a.slot_ap_fat(SSID_BREAK_FREE, def_bf_ap, 15);
    if a.ap < bf_ap || !a.can_afford_skill_fat(bf_fat) {
        return false;
    }
    #[cfg(feature="decision-trace")]
    crate::policy::observation::mark(b,uid,None,"actives.break_free",uid as i16,b.actors[uid].tile);
    b.actors[uid].ap -= bf_ap;
    b.actors[uid].spend_skill_fat(bf_fat);
    b.actors[uid].used_skill = 1;
    b.actors[uid].passing_step_ready = 0;
    let bf_msk = apply_pos_mult_f32(
        a.effective_msk_float(),
        b.actor_swamp_stat_mult(uid) * b.actor_lone_wolf_stat_mult(uid),
    )
    .max(5.0) as i32;
    // `break_free_skill`: each failure makes the next attempt easier.
    let chance = bf_msk - 10 + 10 * i32::from(a.break_free_tries);
    b.actors[uid].break_free_tries = a.break_free_tries.saturating_add(1);
    if b.rng.randint(1, 100) <= chance {
        b.actors[uid].break_free_tries = 0;
        b.actors[uid].effects &= !(EFF_NET | EFF_ROOTED | EFF_WEB);
        clear_angler_net_6ap(&mut b.actors[uid]);
        crate::combat::validate_kingfisher_links(b);
        if b.actors[uid].ensnared {
            free_captive(b, uid, true);
        }
    }
    crate::combat::on_non_free_skill_executed(b, uid, bf_ap, false, false, false, false, false);
    true
}

/// Shared execution of Reforged `actives.rf_hold_steady` (`SSID_HOLD_STEADY`, 7 AP / 30 Fat, 4-hex aura, 1/battle per faction).
pub fn execute_hold_steady_rs(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    let side = a.side;
    let fac = a.faction;
    if (a.skills & SK_HOLD_STEADY) == 0 || a.is_live_slot_root_unusable(SSID_HOLD_STEADY) {
        return false;
    }
    let (hs_ap, hs_fat) = a.slot_ap_fat(SSID_HOLD_STEADY, 7, 30);
    if a.ap < hs_ap || !a.can_afford_skill_fat(hs_fat) {
        return false;
    }
    b.actors[uid].ap -= hs_ap;
    b.actors[uid].spend_skill_fat(hs_fat);
    on_actor_used_active_skill(b, uid, false);
    crate::combat::on_non_free_skill_executed(b, uid, hs_ap, false, false, false, false, false);
    // Gen 88 (#26): Exact `rf_hold_steady_skill.nut:507-528` spent sync (self + player roster if PC + same-faction non-noncombatants)
    b.mark_hold_steady_spent_for(uid);
    let my_tile = a.tile;
    for i in 0..b.n_actors {
        let al = &mut b.actors[i];
        if al.alive()
            && !al.non_combatant()
            && al.side == side
            && al.faction == fac
            && al.morale != MORALE_FLEEING
            && !al.is_stunned()
            && !al.is_sleeping()
            && al.tile >= 0
            && b.map.tile_dist(my_tile, al.tile) <= 4
        {
            al.hold_steady_turns = al.hold_steady_turns.max(2);
            al.effects |= EFF_HOLD_STEADY;
        }
    }
    true
}

/// Gen 88 (#40): Returns true when `ti` is in Shieldwall AND adjacent to at least one same-side living ally also in Shieldwall.
#[inline]
pub fn has_linked_shieldwall(b: &FlatBattleState, ti: usize) -> bool {
    if ti >= b.n_actors {
        return false;
    }
    let t = &b.actors[ti];
    if !t.alive() || (t.effects & EFF_SHIELDWALL) == 0 || t.tile < 0 {
        return false;
    }
    for dir in 0..6 {
        let nb = b.map.neighbors[t.tile as usize][dir];
        if nb >= 0 && (nb as usize) < b.map.n_tiles {
            let occ = b.occ_actor[nb as usize];
            if occ >= 0 && (occ as usize) != ti {
                let al = &b.actors[occ as usize];
                if al.alive() && al.side == t.side && al.same_layer(t) && (al.effects & EFF_SHIELDWALL) != 0 {
                    return true;
                }
            }
        }
    }
    false
}

/// Return the furthest legal knockback destination behind `tgt_tile` relative to `atk_tile`.
#[inline]
pub fn find_knockback_dest(b: &FlatBattleState, atk_tile: i16, tgt_tile: i16) -> i16 {
    if atk_tile < 0 || tgt_tile < 0 {
        return -1;
    }
    let mut push_t: i16 = -1;
    let mut best_d = b.map.tile_dist(atk_tile, tgt_tile);
    let tl = b.map.levels[tgt_tile as usize];
    for dir in 0..6 {
        let nb = b.map.neighbors[tgt_tile as usize][dir];
        if nb >= 0
            && (nb as usize) < b.map.n_tiles
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && (b.map.levels[nb as usize] - tl).abs() <= 1
        {
            let nd = b.map.tile_dist(atk_tile, nb);
            if nd > best_d {
                best_d = nd;
                push_t = nb;
            }
        }
    }
    push_t
}

/// Reforged `actives.rf_hook_shield` (Gen 88 #40):
/// - Range `1..=2` (polearm/longaxe `max_r > 1` applies `-15` hit at `d == 1` without Axe Mastery); no `+10` bonus;
/// - Rejects already-hooked (`EFF_HOOKED_SHIELD`) targets and linked Shieldwall formations;
/// - Solo Shieldwall strips Shieldwall only; otherwise applies `EFF_HOOKED_SHIELD` (-75% shield def, strips Riposte, suppresses Rebuke);
/// - Consecutive 2nd hit on the same target in one turn refunds `ap_c` once (capped at `dynamic_ap_max`).
pub fn execute_hook_shield_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.tac_abil_mask & TAC_HOOK_SHIELD) == 0
        || !a.same_layer(&t)
        || a.disarm_turns != 0
        || t.side == a.side
        || !t.has_shield()
        || (t.effects & EFF_HOOKED_SHIELD) != 0
        || has_linked_shieldwall(b, ti)
        || a.is_live_slot_root_unusable(SSID_HOOK_SHIELD)
    {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_HOOK_SHIELD, 3, 25);
    let def_rmax = (a.pri_max_r as i32).clamp(1, 2);
    let (rmin, rmax) = a.slot_range(SSID_HOOK_SHIELD, 1, def_rmax);
    let d = b.map.tile_dist(a.tile, t.tile);
    if d < rmin || d > rmax || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 1 {
        return false;
    }
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    on_actor_used_active_skill(b, uid, false);
    b.actors[uid].deep_cuts_target_uid = -1;
    crate::combat::on_non_free_skill_executed(b, uid, ap_c, true, false, false, false, false);
    let mut p = AttackProfile::primary_of(&a);
    p.is_ranged = false;
    p.use_shield = false;
    p.min_r = rmin;
    p.max_r = rmax;
    p.hit_bonus = if rmax > 1 && d == 1 && (a.perks2 & PERK2_MAST_AXE) == 0 {
        -15
    } else {
        0
    };
    #[cfg(feature="decision-trace")]
    crate::policy::observation::mark(b,uid,None,"actives.rf_hook_shield",ti as i16,b.actors[ti].tile);
    let saved_sw = b.actors[ti].effects & EFF_SHIELDWALL;
    b.actors[ti].effects &= !EFF_SHIELDWALL;
    let hc = calc_hitchance(b, uid, ti, &p);
    b.actors[ti].effects |= saved_sw;
    if b.rng.randint(1, 100) <= hc {
        if saved_sw != 0 {
            b.actors[ti].effects &= !EFF_SHIELDWALL;
        } else {
            b.actors[ti].effects |= EFF_HOOKED_SHIELD;
            b.actors[ti].effects &= !EFF_RIPOSTE;
        }
        if b.actors[uid].hook_last_target_uid == ti as i16 && b.actors[uid].hook_ap_refund_used == 0 {
            let ap_cap = b.actors[uid].dynamic_ap_max();
            b.actors[uid].ap = (b.actors[uid].ap + ap_c).min(ap_cap);
            b.actors[uid].hook_ap_refund_used = 1;
        }
        b.actors[uid].hook_last_target_uid = ti as i16;
    }
    true
}

/// Player/Reforged `line_breaker` / `rf_line_breaker` / `rf_line_breaker_onslaught`: pushes enemy back 1 tile & steps into vacated tile ignoring ZoC.
pub fn execute_line_breaker_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive() || !b.actors[ti].alive() {
        return false;
    }
    let a = b.actors[uid];
    let has_native_lb = (a.flags2 & FL2_HAS_LINE_BREAKER) != 0;
    let has_temp_lb = (a.perks2 & PERK2_ONSLAUGHT_TEMP_LB) != 0;
    if !has_native_lb && !has_temp_lb {
        return false;
    }
    if a.is_airborne() || b.actors[ti].is_airborne() || a.is_rooted() || a.is_live_slot_root_unusable(SSID_LINE_BREAKER) {
        return false;
    }
    let (ap_c, fat_c) = line_breaker_price(&a);
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    let at = a.tile;
    let tt = b.actors[ti].tile;
    if b.map.tile_dist(at, tt) != 1 || (b.map.levels[at as usize] - b.map.levels[tt as usize]).abs() > 1 {
        return false;
    }
    if !can_be_moved(&b.actors[ti]) || find_knockback_dest(b, at, tt) < 0 {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    // Gen 88 (#26): Onslaught's temporary Line Breaker is single-use and never removes native `FL2_HAS_LINE_BREAKER`
    if has_temp_lb {
        b.actors[uid].perks2 &= !PERK2_ONSLAUGHT_TEMP_LB;
    }
    shove_and_follow(b, uid, ti, true);
    crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    true
}

/// An onslaught lends a cheaper line breaker than anybody has of his own.
pub(crate) fn line_breaker_price(a: &FlatActor) -> (i16, i16) {
    if a.perks2 & PERK2_ONSLAUGHT_TEMP_LB != 0 {
        a.adjust_dynamic_skill_ap_fat(None, SSID_LINE_BREAKER, 3, 15)
    } else {
        a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30)
    }
}

pub(crate) fn can_be_moved(o: &FlatActor) -> bool {
    o.flags & FL_IMM_KB == 0 && !o.is_rooted() && o.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY) == 0
}

/// `line_breaker.onUse`: tires a man and pushes him off his tile, which the pusher takes if he follows.
pub(crate) fn shove_and_follow(b: &mut FlatBattleState, uid: usize, ti: usize, follows: bool) {
    let (at, tt) = (b.actors[uid].tile, b.actors[ti].tile);
    let push_t = find_knockback_dest(b, at, tt);
    if push_t < 0 || !can_be_moved(&b.actors[ti]) {
        return;
    }
    b.actors[ti].tire_by_shove();
    if held_in_saddle(b, ti) {
        return;
    }
    b.occ_actor[tt as usize] = -1;
    b.occ_actor[push_t as usize] = ti as i16;
    b.actors[ti].tile = push_t;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, ti);
    if follows {
        step_into(b, uid, tt);
    }
    b.refresh_dynamic_auras();
    crate::combat::settle_push(b, ti);
}

/// Takes a free tile next to him as part of a skill, past every zone of control.
pub(crate) fn step_into(b: &mut FlatBattleState, uid: usize, tile: i16) {
    if b.occ_actor[tile as usize] >= 0 || !b.actors[uid].alive_on_map() {
        return;
    }
    let from = b.actors[uid].tile;
    b.occ_actor[from as usize] = -1;
    b.occ_actor[tile as usize] = uid as i16;
    let a = &mut b.actors[uid];
    a.tile = tile;
    a.tiles_moved += 1;
    a.deep_cuts_target_uid = -1;
    a.effects2 |= EFF2_STEADY_BRACE_BROKEN;
    a.effects &= !EFF_COVERED_BY_ALLY;
    clear_cover_ally_link(b, uid);
    b.refresh_dynamic_auras();
}

/// Reforged `actives.rf_swordmaster_tackle`: a free strike; if it lands the man is stunned and they change places.
pub fn execute_sm_tackle_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_SM_TACKLE) == 0 || a.is_airborne() || b.actors[ti].is_airborne() || a.is_rooted() || b.actors[ti].is_rooted() {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_SM_TACKLE, 6, 15);
    let at = a.tile;
    let tt = b.actors[ti].tile;
    if b.map.tile_dist(at, tt) != 1 || (b.map.levels[at as usize] - b.map.levels[tt as usize]).abs() > 1 {
        return false;
    }
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    crate::combat::on_non_free_skill_executed(b, uid, ap_c, true, false, false, false, false);
    let mut p = AttackProfile::reaction_of(&b.actors[uid]);
    (p.ap_cost, p.fat_cost, p.fat_is_final) = (0, 0, true);
    let hit = b.actors[uid].disarm_turns == 0 && execute_attack_report_hit(b, uid, ti, &p).1;
    if !hit || !b.actors[ti].alive_on_map() || !b.actors[uid].alive_on_map() {
        return true;
    }
    if (b.actors[ti].flags & FL_IMM_STUN) == 0 && (b.actors[ti].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0 {
        b.stun(ti, 1);
    }
    b.actors[uid].tile = tt;
    b.actors[uid].deep_cuts_target_uid = -1;
    b.actors[ti].tile = at;
    b.occ_actor[tt as usize] = uid as i16;
    b.occ_actor[at as usize] = ti as i16;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    b.refresh_dynamic_auras();
    crate::combat::settle_push(b, ti);
    true
}

/// Evaluate Tier 5 Shield Knock-Back Dislodge & High-Ground Seizure from `atk_tile`
/// against uphill melee enemy `foe_uid`, enforcing strict mutual-exclusion boundaries
/// against Tiers 1-4 (`Kill First > Push`, ranged/caster pin, soft outclassed target,
/// endgame mop-up, and surround preservation).
/// Returns `(can_dislodge, self_can_climb_after, ally_seizes_before_enemy)`.
pub fn eval_shield_uphill_dislodge_and_seize_rs(
    b: &FlatBattleState,
    uid: usize,
    atk_tile: i16,
    ap_at_tile: i16,
    fat_used_to_tile: i16,
    foe_uid: usize,
    n_active_foes: usize,
    overwhelming_mopup: bool,
) -> (bool, bool, bool) {
    if uid >= b.n_actors
        || foe_uid >= b.n_actors
        || atk_tile < 0
        || (atk_tile as usize) >= b.map.n_tiles
    {
        return (false, false, false);
    }
    let a = &b.actors[uid];
    let ea = &b.actors[foe_uid];
    if !a.alive() || !ea.alive() || ea.side == a.side || ea.tile < 0 || (ea.tile as usize) >= b.map.n_tiles {
        return (false, false, false);
    }
    let side = a.side;
    let hill_t = ea.tile;
    let hill_lvl = b.map.levels[hill_t as usize];
    let atk_lvl = b.map.levels[atk_tile as usize];

    // 1. Tier 4 Endgame Mop-up: kill directly, never push.
    if overwhelming_mopup || n_active_foes <= 2 {
        return (false, false, false);
    }
    // 2. Tier 1 Ranged / Caster / Non-ZoC: keep pinned in ZoC, never push.
    if ea.is_ranged() || (ea.flags & FL_HVT_CASTER) != 0 || ea.is_chief() || !ea.has_zoc() {
        return (false, false, false);
    }
    // 3. Fleeing / Stunned / Multi-Ally Surround: never free fleeing foes or break >=2-ally surround.
    let mut ally_surr_ea = 0i32;
    for d0 in 0..6 {
        let nb = b.map.neighbors[hill_t as usize][d0];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - hill_lvl).abs() <= 1 {
            let au = b.occ_actor[nb as usize] as usize;
            if au != uid {
                let al = &b.actors[au];
                if al.alive() && !al.non_combatant() && al.side == side && al.has_zoc() {
                    ally_surr_ea += 1;
                }
            }
        }
    }
    if ea.morale == MORALE_FLEEING || ea.is_stunned() || ally_surr_ea >= 2 {
        return (false, false, false);
    }
    // 4. Tier 2 Kill-First Priority: direct kill beats dislodging.
    if ea.hp <= 28 || ea.hp_pct() <= 0.35 {
        return (false, false, false);
    }
    let pri = AttackProfile::primary_of(a);
    let pri_eff_fat = if pri.fat_is_final {
        pri.fat_cost
    } else {
        a.active_skill_fat_cost(pri.fat_cost)
    };
    let n_swings: i32 = if a.disarm_turns == 0
        && !pri.is_ranged
        && 1 >= pri.min_r
        && 1 <= pri.max_r
        && pri.ap_cost > 0
    {
        let by_ap = (ap_at_tile / pri.ap_cost).clamp(0, 2) as i32;
        let mut sw = 0i32;
        for k in 1..=by_ap {
            if a.can_afford_skill_fat(fat_used_to_tile + pri_eff_fat * (k as i16)) {
                sw = k;
            }
        }
        sw
    } else {
        0
    };
    let exp_hp_1 = if n_swings >= 1 {
        expected_damage_against(b, uid, foe_uid, &pri).0 * 0.88
    } else {
        0.0
    };
    if n_swings >= 1 && exp_hp_1 * (n_swings as f32) >= (ea.hp as f32) * 0.85 {
        return (false, false, false);
    }
    // 5. Tier 3 Outclassed Soft Target: attack soft outclassed foes instead of pushing.
    let hc_us_up = (a.effective_msk() + pri.hit_bonus + ally_surr_ea * 5 - 10 - ea.effective_mdef(0)).clamp(5, 95);
    let hc_foe_down = (ea.effective_msk() + AttackProfile::primary_of(ea).hit_bonus + 10 - a.effective_mdef(0)).clamp(5, 95);
    let outclassed = (hc_us_up >= 68 && hc_foe_down <= 28) || (hc_us_up - hc_foe_down >= 35);
    if outclassed
        && n_swings >= 1
        && (ea.hp <= 45 || ea.body_arm <= 50 || exp_hp_1 * (n_swings as f32) >= (ea.hp as f32) * 0.50)
    {
        return (false, false, false);
    }

    // Dislodge Legality & Hit-Chance Gate
    if !a.has_shield() || a.is_ranged() || a.is_chief() {
        return (false, false, false);
    }
    let kb_slot_opt = a.find_skill_slot_idx(SSID_KNOCK_BACK);
    let has_kb = ((a.skills & SK_KNOCK_BACK) != 0 || kb_slot_opt.is_some())
        && ((a.flags2 & FL2_LIVE_SKILLS) == 0 || kb_slot_opt.is_some())
        && !a.is_live_slot_root_unusable(SSID_KNOCK_BACK);
    if !has_kb {
        return (false, false, false);
    }
    if atk_tile == a.tile && !b.is_root_skill_target_ok(uid, kb_slot_opt, SSID_KNOCK_BACK, foe_uid) {
        return (false, false, false);
    }
    if b.map.tile_dist(atk_tile, hill_t) != 1 || hill_lvl != atk_lvl + 1 {
        return (false, false, false);
    }
    if (ea.flags & FL_IMM_KB) != 0
        || ea.mount.is_solid()
        || ea.is_rooted()
        || (ea.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
        || ((ea.effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0 && ea.uc_mummy_wraps_intact())
    {
        return (false, false, false);
    }
    let (kb_ap, kb_fat) = a.slot_ap_fat(SSID_KNOCK_BACK, 4, 20);
    if ap_at_tile < kb_ap || !a.can_afford_skill_fat(fat_used_to_tile + kb_fat) {
        return (false, false, false);
    }
    let push_t = find_knockback_dest(b, atk_tile, hill_t);
    if push_t < 0 || b.map.levels[push_t as usize] >= hill_lvl {
        return (false, false, false);
    }
    let pt_lvl = b.map.levels[push_t as usize];
    for d0 in 0..6 {
        let nb = b.map.neighbors[push_t as usize][d0];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - pt_lvl).abs() <= 1 {
            let au = b.occ_actor[nb as usize] as usize;
            if au != uid {
                let al = &b.actors[au];
                if al.alive()
                    && !al.non_combatant()
                    && al.side == side
                    && (al.is_ranged() || al.is_chief() || al.hp_pct() <= 0.40)
                {
                    return (false, false, false);
                }
            }
        }
    }
    let kb_hit_bonus = kb_slot_opt
        .and_then(|si| {
            let sl = a.skill_slots[si];
            if sl.hit_bonus != 0 { Some(sl.hit_bonus as i32) } else { None }
        })
        .unwrap_or(25);
    let hc_kb = (a.effective_msk() + kb_hit_bonus + ally_surr_ea * 5 - 10 - ea.effective_mdef(0)).clamp(5, 95);
    if hc_kb < 60 {
        return (false, false, false);
    }

    // High-Ground Seizure Gate (1): Can `uid` climb vacated `hill_t` immediately after Knock Back?
    let mut other_hostile_zoc_at_atk = false;
    for d0 in 0..6 {
        let nb = b.map.neighbors[atk_tile as usize][d0];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - atk_lvl).abs() <= 1 {
            let ou = b.occ_actor[nb as usize] as usize;
            if ou != foe_uid {
                let oa = &b.actors[ou];
                if oa.alive() && oa.side != side && oa.has_zoc() {
                    other_hostile_zoc_at_atk = true;
                    break;
                }
            }
        }
    }
    let (climb_ap, climb_fat) = b.step_price(a,a.tile,hill_t,hill_lvl-atk_lvl);
    let self_can_climb_after = !other_hostile_zoc_at_atk
        && !a.is_rooted()
        && (a.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) == 0
        && (ap_at_tile - kb_ap) >= climb_ap
        && a.can_afford_skill_fat(fat_used_to_tile + kb_fat + climb_fat);

    // High-Ground Seizure Gate (2): Does an unacted melee ally seize vacated `hill_t` before any enemy?
    let mut order = [0usize; MAX_ACTORS];
    let mut n_ord = 0usize;
    let mut seen = [false; MAX_ACTORS];
    if b.tq_head < b.tq_tail {
        for qi in b.tq_head..b.tq_tail {
            let u = b.turn_queue[qi] as usize;
            if u < b.n_actors && u != uid && !seen[u] && b.actors[u].alive() && !b.actors[u].non_combatant() {
                seen[u] = true;
                if n_ord < MAX_ACTORS {
                    order[n_ord] = u;
                    n_ord += 1;
                }
            }
        }
    } else {
        for u in 0..b.n_actors {
            if u != uid && b.actors[u].alive() && !b.actors[u].non_combatant() && b.actors[u].is_turn_done == 0 {
                if n_ord < MAX_ACTORS {
                    order[n_ord] = u;
                    n_ord += 1;
                }
            }
        }
        order[..n_ord].sort_by(|&i, &j| {
            b.actors[j]
                .effective_initiative()
                .total_cmp(&b.actors[i].effective_initiative())
                .then_with(|| i.cmp(&j))
        });
    }

    // Check hostile ZoC on `tile` for an actor of `unit_side` after `uid -> atk_tile` and `foe_uid: hill_t -> push_t`.
    let post_push_has_hostile_zoc = |tile: i16, unit_side: u8| -> bool {
        let t_lvl = b.map.levels[tile as usize];
        for d0 in 0..6 {
            let nb = b.map.neighbors[tile as usize][d0];
            if nb < 0 || (b.map.levels[nb as usize] - t_lvl).abs() > 1 {
                continue;
            }
            if unit_side == side {
                if nb == push_t {
                    return true; // `ea` (`has_zoc() == true`) is now at `push_t`.
                }
                if nb == hill_t {
                    continue; // `hill_t` is now vacated.
                }
                let oid = b.occ_actor[nb as usize];
                if oid >= 0 {
                    let ou = oid as usize;
                    if ou != foe_uid && b.actors[ou].side != side && b.actors[ou].has_zoc() {
                        return true;
                    }
                }
            } else {
                if nb == atk_tile && a.has_zoc() {
                    return true;
                }
                let oid = b.occ_actor[nb as usize];
                if oid >= 0 {
                    let ou = oid as usize;
                    if ou != uid && b.actors[ou].side == side && b.actors[ou].has_zoc() {
                        return true;
                    }
                }
            }
        }
        false
    };

    let mut best_ally_rank: Option<usize> = None;
    let mut best_foe_rank: Option<usize> = None;
    for (rank, &u) in order[..n_ord].iter().enumerate() {
        let ac = &b.actors[u];
        if ac.is_turn_done != 0 || ac.is_stunned() || ac.is_rooted() || ac.morale == MORALE_FLEEING || ac.tile < 0 {
            continue;
        }
        if ac.side == side {
            if best_ally_rank.is_none()
                && rank < 4
                && !ac.is_ranged()
                && !ac.is_chief()
                && (ac.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) == 0
                && !post_push_has_hostile_zoc(ac.tile, side)
            {
                let dist = b.map.tile_dist(ac.tile, hill_t);
                if dist <= 3 && ac.ap >= (dist as i16) * 2 + 1 {
                    best_ally_rank = Some(rank);
                }
            }
        } else if best_foe_rank.is_none() {
            if u == foe_uid {
                if !post_push_has_hostile_zoc(push_t, ac.side)
                    && (hill_lvl - pt_lvl).abs() <= 1
                    && ac.ap >= 3
                {
                    best_foe_rank = Some(rank);
                }
            } else if !post_push_has_hostile_zoc(ac.tile, ac.side) {
                let dist = b.map.tile_dist(ac.tile, hill_t);
                if dist <= 3 && ac.ap >= (dist as i16) * 2 + 1 {
                    best_foe_rank = Some(rank);
                }
            }
        }
    }
    let ally_seizes_before_enemy =
        best_ally_rank.is_some_and(|ar| best_foe_rank.map_or(true, |fr| ar < fr));

    (true, self_can_climb_after, ally_seizes_before_enemy)
}

/// Reforged Swordmaster stance toggle (`1=Half-Swording`, `2=Reverse-Grip`, `3=Meisterhau`; 3 AP / 1 Fat).
pub fn execute_sm_stance_rs(b: &mut FlatBattleState, uid: usize, stance_id: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || !(1..=3).contains(&stance_id) {
        return false;
    }
    let a = b.actors[uid];
    let (want_bit, sub_ssid) = match stance_id {
        SM_STANCE_HALF_SWORD => (TAC_SM_STANCE_HS, SSID_SM_STANCE_HS),
        SM_STANCE_REVERSE_GRIP => (TAC_SM_STANCE_RG, SSID_SM_STANCE_RG),
        _ => (TAC_SM_STANCE_MH, SSID_SM_STANCE_MH),
    };
    if (a.tac_abil_mask & want_bit) == 0
        || a.sm_stance == stance_id as u8
        || a.is_live_slot_root_unusable(sub_ssid)
    {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(sub_ssid, 3, 1);
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    let prev_stance = a.sm_stance;
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    b.actors[uid].sm_stance = stance_id as u8;
    match stance_id {
        SM_STANCE_HALF_SWORD => {
            b.actors[uid].skills |= SK_PUNCTURE;
            b.actors[uid].puncture_ap = 4;
            b.actors[uid].puncture_fat = 20;
            b.actors[uid].skills &= !SK_STUN;
            if prev_stance == SM_STANCE_MEISTERHAU as u8 {
                b.actors[uid].tac_abil_mask &= !(TAC_SM_TACKLE | TAC_SM_KICK);
                b.actors[uid].flags2 &= !FL2_HAS_LINE_BREAKER;
            }
        }
        SM_STANCE_REVERSE_GRIP => {
            b.actors[uid].skills |= SK_STUN;
            b.actors[uid].perks |= PERK_CONCUSSIVE_STRIKES;
            b.actors[uid].skills &= !SK_PUNCTURE;
            if prev_stance == SM_STANCE_MEISTERHAU as u8 {
                b.actors[uid].tac_abil_mask &= !(TAC_SM_TACKLE | TAC_SM_KICK);
                b.actors[uid].flags2 &= !FL2_HAS_LINE_BREAKER;
            }
        }
        _ => {
            // Exact `meisterhau_skill.nut`: grants rf_swordmaster_tackle, rf_swordmaster_kick, and rf_swordmaster_push_through!
            b.actors[uid].skills &= !(SK_PUNCTURE | SK_STUN);
            b.actors[uid].tac_abil_mask |= TAC_SM_TACKLE | TAC_SM_KICK;
            b.actors[uid].skills |= SK_KNOCK_BACK;
            b.actors[uid].flags2 |= FL2_HAS_LINE_BREAKER;
        }
    }
    crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    true
}
