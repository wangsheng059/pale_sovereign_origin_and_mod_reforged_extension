//! Threat, exposure, armor and formation heuristics.

use super::geometry::{aoe_reap_or_thresh_tiles, aoe_split_tiles, aoe_swing_tiles};
use super::control::is_ranged_ammo_depleted;
use crate::combat::AttackProfile;
use crate::hex::zoc_count_at;
use crate::state::*;

#[inline]
pub fn enemy_threat_score(e: &FlatActor) -> f32 {
    let mut sc = 10.0f32;
    if (e.effects & EFF_CHAMPION) != 0 { sc += 45.0; }
    if (e.flags & FL_HVT_CASTER) != 0 { sc += 55.0; }
    else if e.is_ranged() { sc += 30.0; }
    else if (e.flags & FL_HVT_ELITE) != 0 { sc += 42.0; }
    else if e.is_2h() { sc += 24.0; }
    if (e.flags2 & FL2_IS_ORC_BERSERKER) != 0 {
        sc += 24.0 + (e.berserk_rage_stacks as f32) * 2.0;
    }
    if (e.flags2 & FL2_HAS_WARCRY) != 0 { sc += 18.0; }
    if e.is_airborne() { sc += 18.0; }
    if e.flight.is_eagle_marked() { sc += 15.0; }
    if (e.effects & EFF_SHIELDWALL) != 0 && (e.flags & (FL_HVT_CASTER | FL_HVT_ELITE)) == 0 && (e.effects & EFF_CHAMPION) == 0 {
        sc -= 12.0;
    }
    if e.morale == MORALE_FLEEING { sc *= 0.25; }
    if e.is_stunned() || e.disarm_turns > 0 { sc *= 0.45; }
    sc
}

/// Compute allied non-Lone-Wolf melee formation centroid anchor tile, count of other non-LW melee allies,
/// and minimum distance from any allied ranged/caster backliner to any non-fleeing enemy (`99` if none).
pub fn melee_formation_anchor_tile(b: &FlatBattleState, uid: usize, side: u8) -> (i16, usize, i32) {
    let mut tiles = [0i16; MAX_ACTORS];
    let mut cnt = 0usize;
    let mut sx = 0.0f32;
    let mut sy = 0.0f32;
    let mut min_backline_foe_d = 99i32;
    for j in 0..b.n_actors {
        if j == uid {
            continue;
        }
        let al = &b.actors[j];
        if !al.alive() || al.non_combatant() || al.side != side || al.is_summon() || al.tile < 0 {
            continue;
        }
        if al.is_ranged() || al.is_chief() {
            for k in 0..b.n_actors {
                let fe = &b.actors[k];
                if fe.alive()
                    && !fe.non_combatant()
                    && !fe.is_immobile_mortar()
                    && fe.side != side
                    && fe.tile >= 0
                    && fe.morale != MORALE_FLEEING
                {
                    let d = b.map.tile_dist(al.tile, fe.tile);
                    if d < min_backline_foe_d {
                        min_backline_foe_d = d;
                    }
                }
            }
            continue;
        }
        if (al.perks & PERK_LONE_WOLF) != 0 {
            continue;
        }
        tiles[cnt] = al.tile;
        cnt += 1;
        sx += b.map.pos_x[al.tile as usize] as f32;
        sy += b.map.pos_y[al.tile as usize] as f32;
    }
    if cnt < 2 {
        return (-1, cnt, min_backline_foe_d);
    }
    let cx = sx / (cnt as f32);
    let cy = sy / (cnt as f32);
    let mut anchor: i16 = -1;
    let mut best_sq = 1e9f32;
    for &t in &tiles[..cnt] {
        let dx = b.map.pos_x[t as usize] as f32 - cx;
        let dy = b.map.pos_y[t as usize] as f32 - cy;
        let d2 = dx * dx + dy * dy;
        if d2 < best_sq {
            best_sq = d2;
            anchor = t;
        }
    }
    (anchor, cnt, min_backline_foe_d)
}

#[inline]
pub fn ranged_snipe_adjust(a: &FlatActor, e: &FlatActor, is_lethal: bool, any_unsh_or_hvt: bool) -> (bool, bool, f32) {
    let is_rng_or_caster = e.morale != MORALE_FLEEING && (e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0);
    let is_unsh_2h = e.morale != MORALE_FLEEING
        && !e.has_shield()
        && (e.is_2h() || e.pri_max_r >= 2 || (e.flags2 & FL2_IS_ORC_BERSERKER) != 0);
    if !super::soft_guardrails_enabled() {
        return (is_rng_or_caster, is_unsh_2h, 0.0);
    }
    let has_ta = (a.effects & EFF_TAKE_AIM) != 0;
    let bonus = if e.morale == MORALE_FLEEING && any_unsh_or_hvt {
        -40.0
    } else if is_rng_or_caster {
        40.0 + if has_ta { 12.0 } else { 0.0 }
    } else if is_unsh_2h {
        38.0 + if (a.flags & FL_IS_XBOW) != 0 { 10.0 } else { 0.0 } + if has_ta { 8.0 } else { 0.0 }
    } else if !e.has_shield() && e.morale != MORALE_FLEEING {
        14.0
    } else if e.has_shield() && !is_lethal && any_unsh_or_hvt {
        let tot_arm = (e.body_arm as i32) + (e.head_arm as i32);
        let heavy_sh_pen = if tot_arm >= 300 { 32.0 } else if tot_arm >= 200 { 16.0 } else { 0.0 };
        -30.0
            - heavy_sh_pen
            - if (e.effects & EFF_SHIELDWALL) != 0 { 22.0 } else { 0.0 }
            - if (e.flags & FL_SKELETON) != 0 && (a.flags & (FL_IS_BOW | FL_IS_XBOW)) != 0 { 18.0 } else { 0.0 }
    } else {
        0.0
    };
    (is_rng_or_caster, is_unsh_2h, bonus)
}

#[inline]
pub fn throw_spear_shield_worth(atk: &FlatActor, tgt: &FlatActor) -> f32 {
    let sh_dmg = crate::combat::throw_spear_shield_damage(atk, tgt);
    let cond = tgt.sh_cond.max(1);
    let dealt = sh_dmg.min(cond) as f32;
    let breaks = tgt.sh_cond > 0 && sh_dmg >= tgt.sh_cond;
    (tgt.sh_mdef as f32) * 1.2
        + (tgt.sh_rdef as f32) * 0.6
        + dealt * 0.65
        + if breaks { 30.0 } else { 0.0 }
        + if (tgt.effects & EFF_SHIELDWALL) != 0 { 22.0 } else { 0.0 }
        + if tgt.uses_fatigue() { 8.0 } else { 0.0 }
        + if tgt.mount.is_cavalry() { 10.0 } else { 0.0 }
}

#[inline]
pub fn is_armor_breaker_melee(a: &FlatActor) -> bool {
    !a.is_ranged()
        && !a.is_chief()
        && (a.arm_mult >= 1.45
            || a.secondary_attack_slot()
                .map_or(false, |sl| (sl.sec_flags16() & SEC_FL_MIN10_ARMOR_ONLY) != 0))
}

/// Evaluate exposure of a candidate Reach-2 tile to active enemy melee AoE attacks:
/// (1) Collinear 2-tile `Split` ray behind an engaged frontliner (`+48.0`) or empty hex (`+20.0`);
/// (2) 2-tile `Reap` multi-ally arc (`+34.0`);
/// (3) Unengaged enemy 1-step 2H `Swing`/`Shatter`/`Thresh`/`Round Swing` hitting `tile` + >=1 ally (`+22.0`).
pub fn enemy_aoe_reach2_exposure_penalty(b: &FlatBattleState, uid: usize, tile: i16, foes: &[usize]) -> f32 {
    if tile < 0 || (tile as usize) >= b.map.n_tiles {
        return 0.0;
    }
    let a = &b.actors[uid];
    let side = a.side;
    let tl = b.map.levels[tile as usize];
    let mut pen = 0.0f32;
    for &fi in foes {
        let fe = &b.actors[fi];
        if !fe.alive() || fe.tile < 0 || !a.same_layer(fe) || fe.morale == MORALE_FLEEING || fe.is_stunned() || fe.disarm_turns > 0 {
            continue;
        }
        let d = b.map.tile_dist(fe.tile, tile);
        if d > 2 {
            continue;
        }
        let fe_lvl = b.map.levels[fe.tile as usize];
        // (1) Collinear 2-tile `Split` ray (`fe.tile --d0--> mid --d0--> tile`)
        if d == 2 && (fe.skills & SK_AOE_SPLIT) != 0 {
            for d0 in 0..6 {
                let mid = b.map.neighbors[fe.tile as usize][d0];
                if mid < 0 {
                    continue;
                }
                let (line, nl) = aoe_split_tiles(&b.map, fe.tile, mid);
                if nl == 2 && line[1] == tile {
                    let occ = b.occ_actor[mid as usize];
                    if occ >= 0 && occ as usize != uid && b.actors[occ as usize].alive() && b.actors[occ as usize].side == side {
                        pen += 48.0;
                    } else if occ < 0 && b.map.static_blocked[mid as usize] == 0 {
                        pen += 20.0;
                    }
                    break;
                }
            }
        }
        // (2) 2-tile `Reap` multi-ally arc
        if d == 2
            && (fe.skills & SK_AOE_THRESH_REAP) != 0
            && (fe.flags2 & FL2_AOE_IS_REAP) != 0
            && (tl - fe_lvl).abs() <= 1
        {
            let mut reap_multi = false;
            let check_reap_aim = |aim: i16| -> bool {
                let (tiles_r, nr) = aoe_reap_or_thresh_tiles(&b.map, fe.tile, aim, true);
                let mut hits_me = false;
                let mut hits_other_ally = false;
                for &rt in &tiles_r[..nr] {
                    if rt == tile {
                        hits_me = true;
                    } else if rt >= 0 {
                        let occ = b.occ_actor[rt as usize];
                        if occ >= 0 && occ as usize != uid && b.actors[occ as usize].alive() && b.actors[occ as usize].side == side {
                            hits_other_ally = true;
                        }
                    }
                }
                hits_me && hits_other_ally
            };
            if check_reap_aim(tile) {
                reap_multi = true;
            } else {
                for j in 0..b.n_actors {
                    if j == uid {
                        continue;
                    }
                    let al = &b.actors[j];
                    if al.alive() && al.side == side && al.tile >= 0 && b.map.tile_dist(fe.tile, al.tile) == 2 {
                        if check_reap_aim(al.tile) {
                            reap_multi = true;
                            break;
                        }
                    }
                }
            }
            if reap_multi {
                pen += 34.0;
            }
        }
        // (3) Unengaged 1-step 2H `Swing`/`Shatter`/`Thresh`/`Round Swing` hitting `tile` + >=1 ally
        if d == 2
            && fe.ap_max >= 8
            && !fe.is_rooted()
            && zoc_count_at(b, fe.tile, fe.side) == 0
            && ((fe.skills & SK_AOE_SWEEP) != 0 || ((fe.skills & SK_AOE_THRESH_REAP) != 0 && (fe.flags2 & FL2_AOE_IS_REAP) == 0))
        {
            let has_360 = (fe.skills & SK_AOE_THRESH_REAP) != 0 && (fe.flags2 & FL2_AOE_IS_REAP) == 0;
            let has_arc = (fe.skills & SK_AOE_SWEEP) != 0;
            let mut step_aoe_hit = false;
            for d0 in 0..6 {
                let st = b.map.neighbors[fe.tile as usize][d0];
                if st < 0 || b.occ_actor[st as usize] >= 0 || b.map.static_blocked[st as usize] != 0 {
                    continue;
                }
                let st_lvl = b.map.levels[st as usize];
                if (st_lvl - fe_lvl).abs() > 1 || b.map.tile_dist(st, tile) != 1 || (tl - st_lvl).abs() > 1 {
                    continue;
                }
                for d1 in 0..6 {
                    let nb = b.map.neighbors[st as usize][d1];
                    if nb < 0 || nb == tile || (b.map.levels[nb as usize] - st_lvl).abs() > 1 {
                        continue;
                    }
                    let occ = b.occ_actor[nb as usize];
                    if occ < 0 || occ as usize == uid {
                        continue;
                    }
                    let al = &b.actors[occ as usize];
                    if !al.alive() || al.side != side {
                        continue;
                    }
                    if has_360 {
                        step_aoe_hit = true;
                        break;
                    }
                    if has_arc {
                        for &aim in &[tile, nb] {
                            let (arc, na) = aoe_swing_tiles(&b.map, st, aim);
                            if arc[..na].contains(&tile) && arc[..na].contains(&nb) {
                                step_aoe_hit = true;
                                break;
                            }
                        }
                        if step_aoe_hit {
                            break;
                        }
                    }
                }
                if step_aoe_hit {
                    break;
                }
            }
            if step_aoe_hit {
                pen += 22.0;
            }
        }
    }
    pen.min(85.0)
}

/// Gate `Footwork` (`kind = 19`) ZoC disengage for healthy 1-tile melee frontliners so 2H Greatswords /
/// 1H Hammers / Shieldbearers stay in the melee line instead of retreating onto rear hills mid-battle.
#[inline]
pub fn melee_1tile_needs_footwork_escape(a: &FlatActor, my_zoc: i32) -> bool {
    if a.is_ranged() || a.is_chief() {
        return true;
    }
    let pri = AttackProfile::primary_of(a);
    if !a.has_shield() && pri.max_r >= 2 {
        return true;
    }
    a.hp_pct() < 0.55
        || (a.body_arm < 45 && a.hp_pct() < 0.72)
        || (my_zoc >= 3 && a.hp_pct() < 0.80)
        || (!a.has_shield() && my_zoc >= 2 && a.hp_pct() < 0.68)
        || (!a.is_undead() && a.morale <= MORALE_BREAKING)
}

/// Kinematic intercept check for fleeing enemies: returns true when `foe_uid` is free of ZoC/CC,
/// moving toward the nearest passable map edge, no ally is positioned to cut it off, and `uid`
/// cannot close the gap before `foe_uid` escapes off the map.
pub fn is_unreachable_fleeing_foe(b: &FlatBattleState, uid: usize, foe_uid: usize) -> bool {
    let a = &b.actors[uid];
    let fe = &b.actors[foe_uid];
    if !a.alive() || a.tile < 0 || !fe.alive() || fe.tile < 0 {
        return false;
    }
    if fe.morale != MORALE_FLEEING || fe.is_stunned() || fe.is_rooted() {
        return false;
    }
    if zoc_count_at(b, fe.tile, fe.side) > 0 {
        return false;
    }
    let d = b.map.tile_dist(a.tile, fe.tile);
    let my_step_ap = if (a.perks & PERK_PATHFINDER) != 0 {
        2
    } else if b.map.bad_terrain[a.tile as usize] != 0 {
        3
    } else {
        2
    };
    let fat_steps = if a.uses_fatigue() {
        ((a.fat_max - a.fat).max(0) / 4).max(0) as i32
    } else {
        99
    };
    let cur_steps = ((a.ap.max(0) as i32) / my_step_ap).min(fat_steps);
    let pri = AttackProfile::primary_of(a);
    let eff_reach = if a.is_ranged() && !is_ranged_ammo_depleted(a) {
        pri.max_r.max(6)
    } else {
        pri.max_r.max(1)
    };
    if d <= cur_steps + eff_reach || d <= 4 {
        return false;
    }
    let max_x = (b.map.width as i16) - 1;
    let max_y = (b.map.height as i16) - 1;
    let mut best_border: i16 = -1;
    let mut d_foe_edge = 999i32;
    for ti in 0..b.map.n_tiles {
        let px = b.map.pos_x[ti];
        let py = b.map.pos_y[ti];
        if px != 0 && px != max_x && py != 0 && py != max_y {
            continue;
        }
        if b.map.static_blocked[ti] != 0 {
            continue;
        }
        let occ = b.occ_actor[ti];
        if occ >= 0 && occ != foe_uid as i16 {
            continue;
        }
        let de = b.map.tile_dist(fe.tile, ti as i16);
        if de < d_foe_edge {
            d_foe_edge = de;
            best_border = ti as i16;
        }
    }
    if best_border < 0 {
        return false;
    }
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == a.side && al.tile >= 0
            && !al.is_stunned() && al.morale != MORALE_FLEEING
        {
            if b.map.tile_dist(al.tile, best_border) <= d_foe_edge + 1 || b.map.tile_dist(al.tile, fe.tile) <= 2 {
                return false;
            }
        }
    }
    let d_me_edge = b.map.tile_dist(a.tile, best_border);
    if d_foe_edge + 1 >= d_me_edge {
        return false;
    }
    let v_me = ((a.ap_max.max(2) as i32) / 2).max(1);
    let v_foe = ((fe.ap_max.max(4) as i32) / 2).max(2);
    let free_pre = if fe.is_turn_done != 0 && a.effective_initiative() > fe.effective_initiative() {
        1
    } else {
        0
    };
    if v_me <= v_foe && d > cur_steps + free_pre * v_me + eff_reach {
        return true;
    }
    let foe_escape_turns = if d_foe_edge <= 0 { 1 } else { (d_foe_edge + v_foe - 1) / v_foe };
    let me_int_dist = (d_me_edge - eff_reach).max(0);
    let me_int_turns = if me_int_dist <= 0 { 0 } else { (me_int_dist + v_me - 1) / v_me };
    me_int_turns > foe_escape_turns
}
