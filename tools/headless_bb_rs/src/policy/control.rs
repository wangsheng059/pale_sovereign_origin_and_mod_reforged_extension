//! Reachability for control effects, break free and forced movement.

use super::actions::{SM_STANCE_HALF_SWORD, SM_STANCE_MEISTERHAU, SM_STANCE_REVERSE_GRIP};
use crate::combat::{
    AttackProfile, apply_fly_swarm_action_fatigue, calc_hitchance, clear_cover_ally_link,
    execute_attack, on_actor_used_active_skill, validate_cover_ally_links,
};
use crate::hex::{compute_reachable, zoc_count_at};
use crate::state::*;

#[inline]
pub fn has_usable_ammo(a: &FlatActor) -> bool {
    if !a.is_ranged() {
        return true;
    }
    if (a.flags & FL_IS_XBOW) != 0 {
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
        || (a.uses_fatigue() && a.fat + ral_fat + 4 > a.fat_max)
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
        if a.uses_fatigue() && a.fat + mv_fat + ral_fat > a.fat_max {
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
    if a.ap < bf_ap || (a.uses_fatigue() && a.fat + bf_fat > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= bf_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + bf_fat).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].passing_step_ready = 0;
    let mut adj_h = 0i32;
    let side = a.side;
    for d in 0..6 {
        let nb = b.map.neighbors[a.tile as usize][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            let ou = b.occ_actor[nb as usize] as usize;
            if b.actors[ou].alive() && b.actors[ou].side == side && !b.actors[ou].is_rooted() && !b.actors[ou].is_stunned() {
                adj_h += 15;
            }
        }
    }
    let bf_msk = apply_pos_mult_f32(
        a.effective_msk_float(),
        b.actor_swamp_stat_mult(uid) * b.actor_lone_wolf_stat_mult(uid),
    )
    .max(5.0) as i32;
    let chance = (bf_msk - 10 + adj_h).clamp(15, 95);
    if b.rng.randint(1, 100) <= chance {
        b.actors[uid].effects &= !(EFF_NET | EFF_ROOTED | EFF_WEB);
        clear_angler_net_6ap(&mut b.actors[uid]);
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
    if a.ap < hs_ap || (a.uses_fatigue() && a.fat + hs_fat > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= hs_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + hs_fat).min(b.actors[uid].fat_max);
    }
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
                if al.alive() && al.side == t.side && (al.effects & EFF_SHIELDWALL) != 0 {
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
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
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
    if a.is_rooted() || a.is_live_slot_root_unusable(SSID_LINE_BREAKER) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30);
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    let at = a.tile;
    let tt = b.actors[ti].tile;
    if b.map.tile_dist(at, tt) != 1 || (b.map.levels[at as usize] - b.map.levels[tt as usize]).abs() > 1 {
        return false;
    }
    if (b.actors[ti].flags & FL_IMM_KB) != 0
        || b.actors[ti].is_rooted()
        || (b.actors[ti].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
    {
        return false;
    }
    let push_t = find_knockback_dest(b, at, tt);
    if push_t < 0 {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    // Gen 88 (#26): Onslaught's temporary Line Breaker is single-use and never removes native `FL2_HAS_LINE_BREAKER`
    if has_temp_lb {
        b.actors[uid].perks2 &= !PERK2_ONSLAUGHT_TEMP_LB;
    }
    b.occ_actor[at as usize] = -1;
    b.occ_actor[tt as usize] = uid as i16;
    b.occ_actor[push_t as usize] = ti as i16;
    b.actors[uid].tile = tt;
    b.actors[uid].tiles_moved += 1;
    b.actors[uid].deep_cuts_target_uid = -1;
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[ti].tile = push_t;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE | EFF_COVERED_BY_ALLY);
    clear_cover_ally_link(b, uid);
    validate_cover_ally_links(b, ti);
    crate::combat::on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    true
}

/// Reforged `actives.rf_swordmaster_tackle`: 6 AP / 15 Fat, r=1, swaps tiles with enemy + free AoO strike + Stun.
pub fn execute_sm_tackle_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if (a.tac_abil_mask & TAC_SM_TACKLE) == 0 || a.is_rooted() || b.actors[ti].is_rooted() {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat(SSID_SM_TACKLE, 6, 15);
    let at = a.tile;
    let tt = b.actors[ti].tile;
    if b.map.tile_dist(at, tt) != 1 || (b.map.levels[at as usize] - b.map.levels[tt as usize]).abs() > 1 {
        return false;
    }
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].tile = tt;
    b.actors[uid].deep_cuts_target_uid = -1;
    b.actors[ti].tile = at;
    b.occ_actor[tt as usize] = uid as i16;
    b.occ_actor[at as usize] = ti as i16;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    crate::combat::on_non_free_skill_executed(b, uid, ap_c, true, false, false, false, false);
    if (b.actors[ti].flags & FL_IMM_STUN) == 0 && (b.actors[ti].effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0 {
        b.actors[ti].stun_turns = b.actors[ti].stun_turns.max(1);
        b.actors[ti].effects |= EFF_STUNNED;
    }
    if b.actors[uid].disarm_turns == 0 {
        let mut p = AttackProfile::primary_of(&b.actors[uid]);
        p.ap_cost = 0;
        p.fat_cost = 0;
        p.fat_is_final = true;
        let _ = execute_attack(b, uid, ti, &p);
    }
    true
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
    if a.ap < ap_c || (a.uses_fatigue() && a.fat + fat_c > a.fat_max) {
        return false;
    }
    let prev_stance = a.sm_stance;
    b.actors[uid].ap -= ap_c;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + fat_c).min(b.actors[uid].fat_max);
    }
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
