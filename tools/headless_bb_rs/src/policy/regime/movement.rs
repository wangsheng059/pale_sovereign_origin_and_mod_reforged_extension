//! Select a move after higher-priority actions have been ruled out.

use super::*;

/// Local parity helper matching `policy::candidates::is_overwhelming_endgame_mopup`.
pub(super) fn is_overwhelming_endgame_mopup_r(
    b: &FlatBattleState,
    side: u8,
    foes: &[usize],
    n_active_foes: usize,
) -> bool {
    if foes.is_empty() {
        return false;
    }
    if n_active_foes == 0 {
        return true;
    }
    if b.round < 4 {
        return false;
    }
    let mut n_living_allies = 0usize;
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive()
            && !al.non_combatant()
            && al.side == side
            && !al.is_summon()
            && al.morale != MORALE_FLEEING
            && al.tile >= 0
        {
            n_living_allies += 1;
        }
    }
    if n_active_foes <= 3 && n_living_allies >= (n_active_foes * 2).max(4) {
        return true;
    }
    let all_active_ranged = foes.iter().all(|&fi| {
        let fe = &b.actors[fi];
        fe.morale == MORALE_FLEEING || (fe.is_ranged() && (fe.flags & FL_HVT_CASTER) == 0)
    });
    all_active_ranged && n_active_foes <= 4 && n_living_allies >= n_active_foes + 2
}

#[inline]
fn count_adj_same_side_allies_r(
    b: &FlatBattleState,
    uid: usize,
    side: u8,
    center_tile: i16,
) -> i32 {
    if center_tile < 0 {
        return 0;
    }
    let c_lvl = b.map.levels[center_tile as usize];
    let mut cnt = 0i32;
    for d in 0..6 {
        let nb = b.map.neighbors[center_tile as usize][d];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 && (b.map.levels[nb as usize] - c_lvl).abs() <= 1 {
            let au = b.occ_actor[nb as usize] as usize;
            if au != uid && b.actors[au].alive() && !b.actors[au].non_combatant() && b.actors[au].side == side {
                cnt += 1;
            }
        }
    }
    cnt
}

#[inline]
fn is_uphill_enemy_outclassed_r(
    a: &FlatActor,
    pri: &AttackProfile,
    ea: &FlatActor,
    ally_surr_ea: i32,
) -> (bool, i32) {
    let hc_us_up = (a.effective_msk() + pri.hit_bonus + ally_surr_ea * 5 - 10 - ea.effective_mdef(0)).clamp(5, 95);
    let ea_pri = AttackProfile::primary_of(ea);
    let hc_foe_down = (ea.effective_msk() + ea_pri.hit_bonus + 10 - a.effective_mdef(0)).clamp(5, 95);
    let outclassed = (hc_us_up >= 68 && hc_foe_down <= 28) || (hc_us_up - hc_foe_down >= 35);
    (outclassed, hc_foe_down)
}

#[inline]
fn is_easy_uphill_or_descent_kill_r(
    b: &FlatBattleState,
    uid: usize,
    pri: &AttackProfile,
    fi: usize,
    can_strike_fi: bool,
) -> bool {
    let fe = &b.actors[fi];
    fe.hp <= 28
        || fe.hp_pct() <= 0.45
        || fe.is_stunned()
        || fe.disarm_turns > 0
        || (!fe.is_undead()
            && (fe.morale == MORALE_WAVERING
                || fe.morale == MORALE_BREAKING
                || fe.morale == MORALE_FLEEING))
        || (can_strike_fi && expected_damage_against(b, uid, fi, pri).0 * 0.88 >= (fe.hp as f32) * 0.85)
}

pub(super) fn try_movement(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
    pri: AttackProfile,
    living_tactics: bool,
    is_unsh_reach2_r: bool,
) -> Option<u8> {
    let StepContext {
        uid,
        regime,
        a,
        side,
        my_zoc,
        foes,
        n_active_foes,
        n_ranged_foes,
        has_engaged_heavy_armor_foe,
        min_ed,
        ..
    } = *ctx;

    let standing_in_fire = a.tile >= 0
        && (a.tile as usize) < b.map.n_tiles
        && (a.effects2 & EFF2_IMM_FIRE) == 0
        && b.fire_tile_turns[a.tile as usize] > 0;
    let enemy_has_corpse_user = foes.iter().any(|&fi| {
        let e = &b.actors[fi];
        (e.skills & (SK_RAISE_UNDEAD | SK_BGP_RAISE)) != 0
            || (e.tac_abil_mask & TAC_MON_FEAST) != 0
            || e.has_skill_slot(SSID_RAISE_UNDEAD)
            || e.has_skill_slot(SSID_GRUESOME_FEAST)
    });
    let enemy_corpse_threat = |cf: u8| -> bool {
        (cf & CORPSE_PRESENT) != 0
            && (cf & CORPSE_GUARD) == 0
            && ((cf & CORPSE_SELF_RES) != 0 || enemy_has_corpse_user)
    };
    let ally_has_necro = (0..b.n_actors).any(|j| {
        let al = &b.actors[j];
        al.alive()
            && !al.non_combatant()
            && al.side == side
            && al.tile >= 0
            && (al.is_pale_mentor()
                || (al.skills & (SK_RAISE_UNDEAD | SK_BGP_RAISE | SK_CORPSE_EXP | SK_FLESH_REFORGE)) != 0)
    });
    // Pure tie-breaker only (-1.5 on destination tiles, never subtracted from cur_score).
    let ally_corpse_tiebreak = |cf: u8| -> f32 {
        if ally_has_necro
            && !enemy_corpse_threat(cf)
            && (cf & CORPSE_PRESENT) != 0
            && (cf & (CORPSE_GUARD | CORPSE_SELF_RES)) == 0
        {
            1.5
        } else {
            0.0
        }
    };

    // 11. Tactical Movement (Chief safe-kite + melee/ranged movement with Rule #14 dz_melee/dz_ranged split + REGIME_ENEMY_AGGRO flanking/polearm snipe)
    // Never walk while an active Spearwall/Shieldwall/Riposte stance is up unless stepping out of fire.
    if my_zoc == 0
        && !a.is_rooted()
        && ((a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0 || standing_in_fire)
        && (a.ap >= 2 || (standing_in_fire && a.ap >= 1))
    {
        if a.is_chief() {
            // Immediate fire-tile escape for chief regardless of AP (1-3 AP) or `min_ed == 5`.
            if standing_in_fire {
                let rg = compute_reachable(b, uid, a.ap.min(6));
                let mut best_t: i16 = -1;
                let mut best_sc = f32::NEG_INFINITY;
                for ri in 0..rg.n_reach {
                    let t = rg.reachable[ri];
                    let tu = t as usize;
                    if t == a.tile || b.fire_tile_turns[tu] > 0 || zoc_count_at(b, t, side) > 0 {
                        continue;
                    }
                    let mut nm = 99i32;
                    for &fi in foes {
                        nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile));
                    }
                    let sc = (nm.min(8) as f32) * 10.0
                        + if nm >= 5 { 18.0 } else { 0.0 }
                        + (b.map.levels[tu] as f32) * 2.0
                        - (rg.best_ap[tu] as f32) * 0.5
                        - ally_corpse_tiebreak(b.corpse_tile[tu]);
                    if sc > best_sc {
                        best_sc = sc;
                        best_t = t;
                    }
                }
                if best_t >= 0 {
                    let bu = best_t as usize;
                    if move_actor(b, uid, best_t, rg.best_ap[bu], rg.best_fat[bu], rg.best_steps[bu]) {
                        return Some(1);
                    }
                }
            }
            // Keep Pale Mentor safely back at dist 5..7 behind front line, AND follow 2-3 hexes behind an advancing melee squad!
            if min_ed <= 4 {
                let rg = compute_reachable(b, uid, a.ap.min(6));
                let mut best_t: i16 = -1;
                let mut best_d = min_ed;
                for ri in 0..rg.n_reach {
                    let t = rg.reachable[ri];
                    if zoc_count_at(b, t, side) > 0 { continue; }
                    if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[t as usize] > 0 { continue; }
                    let mut nm = 99;
                    for &fi in foes { nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                    if nm > best_d && nm <= 8 {
                        best_d = nm;
                        best_t = t;
                    }
                }
                if best_t >= 0 {
                    let bu = best_t as usize;
                    if move_actor(b, uid, best_t, rg.best_ap[bu], rg.best_fat[bu], rg.best_steps[bu]) {
                        return Some(1);
                    }
                }
            } else if min_ed > 5 && a.ap >= 3 {
                // Gen 86.3: Follow advancing melee pack (strictly staying behind `front_melee_d + 1` and >= 5 from enemies).
                let mut all_melee: Vec<(i16, i32)> = Vec::new();
                let mut adv_melee: Vec<(i16, i32)> = Vec::new();
                let mut front_melee_d = 99i32;
                for j in 0..b.n_actors {
                    if j == uid { continue; }
                    let al = &b.actors[j];
                    if al.alive() && !al.non_combatant() && al.side == side
                        && !al.is_summon() && !al.is_chief() && !al.is_ranged() && al.tile >= 0
                    {
                        let mut ad = 99i32;
                        for &fi in foes { ad = ad.min(b.map.tile_dist(al.tile, b.actors[fi].tile)); }
                        front_melee_d = front_melee_d.min(ad);
                        all_melee.push((al.tile, ad));
                        if b.map.tile_dist(a.tile, al.tile) >= 3 && ad <= min_ed - 2 {
                            adv_melee.push((al.tile, ad));
                        }
                    }
                }
                let pack = if adv_melee.len() >= 2 { &adv_melee } else { &all_melee };
                if !pack.is_empty() && front_melee_d < 99 && min_ed >= front_melee_d + 2 {
                    let mut sx = 0.0f32;
                    let mut sy = 0.0f32;
                    for &(pt, _) in pack {
                        sx += b.map.pos_x[pt as usize] as f32;
                        sy += b.map.pos_y[pt as usize] as f32;
                    }
                    let cx = sx / (pack.len() as f32);
                    let cy = sy / (pack.len() as f32);
                    let mut pack_tile: i16 = -1;
                    let mut best_sq = 1e9f32;
                    for &(pt, _) in pack {
                        let dx = b.map.pos_x[pt as usize] as f32 - cx;
                        let dy = b.map.pos_y[pt as usize] as f32 - cy;
                        let d2 = dx * dx + dy * dy;
                        if d2 < best_sq {
                            best_sq = d2;
                            pack_tile = pt;
                        }
                    }
                    let trig_d = if adv_melee.len() >= 2 { 3 } else { 4 };
                    let cur_pack_d = if pack_tile >= 0 { b.map.tile_dist(a.tile, pack_tile) } else { 0 };
                    if pack_tile >= 0 && cur_pack_d >= trig_d {
                        let rg = compute_reachable(b, uid, a.ap.min(8));
                        let mut best_t: i16 = -1;
                        let mut best_sc = 0.0f32;
                        let min_safe_ed = 5.max(front_melee_d + 1);
                        for ri in 0..rg.n_reach {
                            let t = rg.reachable[ri];
                            if t == a.tile || zoc_count_at(b, t, side) > 0 { continue; }
                            let tu = t as usize;
                            let nd_pack = b.map.tile_dist(t, pack_tile);
                            if nd_pack >= cur_pack_d { continue; }
                            let mut nm = 99i32;
                            for &fi in foes { nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                            if nm < min_safe_ed { continue; }
                            let sc = ((cur_pack_d - nd_pack) as f32) * 14.0
                                + if nd_pack >= 2 { 4.0 } else { 0.0 }
                                + (b.map.levels[tu] as f32) * 2.0
                                - (rg.best_ap[tu] as f32) * 0.5
                                - if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[tu] > 0 { 28.0 } else { 0.0 }
                                - ally_corpse_tiebreak(b.corpse_tile[tu]);
                            if sc > best_sc {
                                best_sc = sc;
                                best_t = t;
                            }
                        }
                        if best_t >= 0 {
                            let bu = best_t as usize;
                            if move_actor(b, uid, best_t, rg.best_ap[bu], rg.best_fat[bu], rg.best_steps[bu]) {
                                return Some(1);
                            }
                        }
                    }
                }
            }
        } else {
            let all_flee_unreach_s = n_active_foes == 0
                && foes.iter().all(|&fi| is_unreachable_fleeing_foe(b, uid, fi));
            if all_flee_unreach_s && !standing_in_fire {
                return Some(0);
            }
            let rg = compute_reachable(b, uid, a.ap);
            let mut best_t: i16 = -1;
            let mut best_sc = -1e9f32;
            let ideal = a.ideal_range.max(1) as i32;
            let cur_lvl = b.map.levels[a.tile as usize] as i32;
            let overwhelming_m = is_overwhelming_endgame_mopup_r(b, side, foes, n_active_foes);
            let mut engaged_allies_m = 0usize;
            let mut n_unengaged_shields_m = 0usize;
            let mut n_ranged_allies_m = 0i32;
            for j in 0..b.n_actors {
                let al = &b.actors[j];
                if al.alive() && !al.non_combatant() && al.side == side && al.tile >= 0 {
                    if !al.is_summon() && al.is_ranged() {
                        n_ranged_allies_m += 1;
                    }
                    if !al.is_ranged() && !al.is_chief() {
                        let az = zoc_count_at(b, al.tile, side);
                        if az > 0 {
                            engaged_allies_m += 1;
                        } else if !al.is_summon() && al.has_shield() {
                            n_unengaged_shields_m += 1;
                        }
                    }
                }
            }
            let mut cur_open_ed = 99i32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if (n_active_foes > 0 && fe.morale == MORALE_FLEEING)
                    || (n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi))
                {
                    continue;
                }
                let has_open_nb = (0..6).any(|d0| {
                    let nb = b.map.neighbors[fe.tile as usize][d0];
                    nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                        && (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                });
                if has_open_nb {
                    cur_open_ed = cur_open_ed.min(b.map.tile_dist(a.tile, fe.tile));
                }
            }
            let rear_hill_out_of_reach = !a.is_ranged()
                && !a.is_chief()
                && min_ed > ideal
                && (b.round >= 3
                    || (engaged_allies_m >= 1 && (b.round >= 2 || a.wait_spent != 0)));
            let cur_lw_b = if (a.perks & PERK_LONE_WOLF) != 0 {
                if b.actor_lone_wolf_valid_pos(uid) { 18.0 } else { -18.0 }
            } else if b.tile_breaks_allied_lone_wolf(uid, a.tile) {
                -18.0
            } else {
                0.0
            };
            let cur_aoe_r = if is_unsh_reach2_r {
                enemy_aoe_reach2_exposure_penalty(b, uid, a.tile, foes)
            } else {
                0.0
            };
            let is_live_ranged_m = a.is_ranged() && !is_ranged_ammo_depleted(&a);
            let need_polearm_precontact_m = is_unsh_reach2_r && b.round <= 2 && engaged_allies_m == 0;
            let rng_threat_m = if is_live_ranged_m || need_polearm_precontact_m {
                Some(crate::policy::RangedPinThreatMap::compute(b, uid, foes))
            } else {
                None
            };
            let mut n_front1_allies_m = 0usize;
            let mut front1_melee_d_m = 99i32;
            let mut has_unacted_front1_near_m = false;
            if need_polearm_precontact_m {
                for j in 0..b.n_actors {
                    if j == uid { continue; }
                    let al = &b.actors[j];
                    if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon()
                        && !al.is_ranged() && !al.is_chief() && al.tile >= 0
                        && (al.has_shield() || AttackProfile::primary_of(al).max_r <= 1)
                    {
                        n_front1_allies_m += 1;
                        if al.is_turn_done == 0 && al.ap >= 4 && !al.is_stunned()
                            && b.map.tile_dist(a.tile, al.tile) <= 4
                        {
                            has_unacted_front1_near_m = true;
                        }
                        for &fi in foes {
                            let fe = &b.actors[fi];
                            if fe.tile >= 0 && !fe.is_ranged() && !(n_active_foes > 0 && fe.morale == MORALE_FLEEING) {
                                front1_melee_d_m = front1_melee_d_m.min(b.map.tile_dist(al.tile, fe.tile));
                            }
                        }
                    }
                }
            }
            let mut front_melee_d_m = 99i32;
            let mut engaged_front_tiles_m: Vec<i16> = Vec::new();
            if is_live_ranged_m {
                for j in 0..b.n_actors {
                    if j == uid { continue; }
                    let al = &b.actors[j];
                    if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && !al.is_ranged() && !al.is_chief() && al.tile >= 0 {
                        for &fi in foes {
                            front_melee_d_m = front_melee_d_m.min(b.map.tile_dist(al.tile, b.actors[fi].tile));
                        }
                        if al.morale != MORALE_FLEEING && zoc_count_at(b, al.tile, side) > 0 {
                            engaged_front_tiles_m.push(al.tile);
                        }
                    }
                }
            }
            let min_eng_ally_dist_m = |tile: i16| -> i32 {
                let mut d_min = 99i32;
                for &et in &engaged_front_tiles_m {
                    d_min = d_min.min(b.map.tile_dist(tile, et));
                }
                d_min
            };
            let is_safe_row2_m = |tile: i16| -> bool {
                if tile < 0 || engaged_front_tiles_m.is_empty() || zoc_count_at(b, tile, side) > 0 {
                    return false;
                }
                if !engaged_front_tiles_m.iter().any(|&et| b.map.tile_dist(tile, et) == 1) {
                    return false;
                }
                if rng_threat_m.as_ref().map_or(false, |tm| tm.any_threat(tile)) {
                    return false;
                }
                for &fi in foes {
                    let fe = &b.actors[fi];
                    if !fe.is_ranged() && !fe.is_stunned() && fe.morale != MORALE_FLEEING {
                        let dm = b.map.tile_dist(tile, fe.tile);
                        if dm <= 1 {
                            return false;
                        }
                        if dm == 2 && ((fe.flags2 & FL2_HAS_LINE_BREAKER) != 0 || (fe.pri_max_r >= 2 && fe.disarm_turns == 0)) {
                            return false;
                        }
                    }
                }
                true
            };
            let rng_comfort_m: i32 = if (a.flags & FL_IS_THROW) != 0 {
                if engaged_allies_m > 0 { 2.min(pri.max_r) } else { 3.min(pri.max_r) }
            } else if (a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0 {
                if engaged_allies_m > 0 { 2.min(pri.max_r) } else { 4.min(pri.max_r) }
            } else {
                if engaged_allies_m > 0 { 4.min(pri.max_r) } else { 5.min(pri.max_r) }
            };
            let tile_ranged_shot_eval = |tile: i16| -> (Option<i32>, Option<i32>) {
                if !is_live_ranged_m {
                    return (None, None);
                }
                let tl = b.map.levels[tile as usize] as i32;
                let mut best_clear_d = 99i32;
                let mut best_any_d = 99i32;
                for &fi in foes {
                    let fe = &b.actors[fi];
                    if n_active_foes > 0 && fe.morale == MORALE_FLEEING {
                        continue;
                    }
                    let df = b.map.tile_dist(tile, fe.tile);
                    let dl = tl - (b.map.levels[fe.tile as usize] as i32);
                    if df >= pri.min_r && df <= pri.max_r + dl.max(0) && has_los(&b.map, tile, fe.tile) {
                        best_any_d = best_any_d.min(df);
                        if find_ranged_cover_blocker_from(b, uid, tile, fi).is_none() {
                            best_clear_d = best_clear_d.min(df);
                        }
                    }
                }
                (
                    if best_clear_d < 99 { Some(best_clear_d) } else { None },
                    if best_any_d < 99 { Some(best_any_d) } else { None },
                )
            };
            let (cur_rng_clear_d, cur_rng_shot_d) = tile_ranged_shot_eval(a.tile);
            let cur_is_row2_m = if is_live_ranged_m { is_safe_row2_m(a.tile) } else { false };
            let cur_eng_ally_d_m = if is_live_ranged_m { min_eng_ally_dist_m(a.tile) } else { 99 };
            let cur_rng_pin_pen = rng_threat_m.as_ref().map_or(0.0, |tm| tm.weighted_penalty(a.tile));
            let rear_hill_ranged_stranded = is_live_ranged_m
                && engaged_allies_m > 0
                && !cur_is_row2_m
                && (cur_rng_clear_d.is_none() || min_ed > pri.max_r || cur_eng_ally_d_m >= 3);
            let rng_lvl_w = if rear_hill_ranged_stranded { 3.0f32 } else { 10.0f32 };
            let cur_lvl_term = if rear_hill_out_of_reach {
                0.0
            } else {
                (cur_lvl as f32) * if is_live_ranged_m { rng_lvl_w } else { 13.0 }
            };
            let is_aggro = regime == REGIME_ENEMY_AGGRO;
            let (anc_tile_m, anc_cnt_m, _) = melee_formation_anchor_tile(b, uid, side);
            let cur_anc_d_m = if anc_tile_m >= 0 { b.map.tile_dist(a.tile, anc_tile_m) } else { 0 };
            let is_banner_or_insp_m = !is_live_ranged_m
                && !a.is_chief()
                && (a.has_inspiring_presence_active()
                    || (a.flags2 & FL2_HAS_BANNER) != 0
                    || (a.skills & SK_RALLY) != 0);
            let cur_ban_m = if is_banner_or_insp_m {
                crate::policy::eval_banner_aura_tile_rs(b, uid, a.tile, foes, n_active_foes, anc_tile_m, anc_cnt_m)
            } else {
                crate::policy::BannerAuraEval::default()
            };
            let mut cur_score = if is_live_ranged_m {
                let range_term = if let Some(dc) = cur_rng_clear_d {
                    46.0 - ((dc - rng_comfort_m).max(0) as f32) * 5.5 + if cur_is_row2_m { 16.0 } else { 0.0 }
                } else if let Some(ds) = cur_rng_shot_d {
                    22.0 - ((ds - rng_comfort_m).max(0) as f32) * 6.0
                } else {
                    -((min_ed - pri.max_r).max(0) as f32) * 14.0
                };
                let row2_pull_pen = if engaged_allies_m > 0 && !cur_is_row2_m && cur_eng_ally_d_m < 99 {
                    ((cur_eng_ally_d_m - 1).max(0) as f32) * 4.5
                } else {
                    0.0
                };
                range_term + cur_lvl_term + cur_lw_b - cur_rng_pin_pen - row2_pull_pen
            } else {
                -((min_ed - ideal).abs() as f32) * 10.0
                    + cur_lvl_term
                    + cur_lw_b
                    - cur_aoe_r
                    + if is_banner_or_insp_m { cur_ban_m.score * 1.8 } else { 0.0 }
            };
            if standing_in_fire {
                cur_score -= 26.0;
            }
            let arm_breaker_m = is_armor_breaker_melee(&a);
            let has_hostile_spw_m = !crate::policy::is_spearwall_rusher_rs(&a)
                && foes.iter().any(|&fi| (b.actors[fi].effects & EFF_SPEARWALL) != 0);
            let is_main_shield_tank_m = a.has_shield()
                && !a.is_ranged()
                && !a.is_chief()
                && (a.effective_mdef(0) >= 24
                    || (a.effective_mdef(0) >= 22 && (a.body_arm as i32 + a.head_arm as i32) >= 220))
                && a.hp_pct() >= 0.72;
            let uphill_guard_active_m = !a.is_ranged()
                && !a.is_chief()
                && !overwhelming_m
                && n_active_foes >= 3
                && (n_ranged_foes as i32) <= n_ranged_allies_m + 1;

            for ri in 0..rg.n_reach {
                let t = rg.reachable[ri];
                if t == a.tile {
                    continue;
                }
                let tu = t as usize;
                let ap_left = a.ap - rg.best_ap[tu];
                let (pri_ap_m, pri_fat_m) = pri.cost_after_move(&a, rg.best_steps[tu]);
                let can_afford_pri_m = a.disarm_turns == 0
                    && (!pri.is_ranged || has_usable_ammo(&a))
                    && ap_left >= pri_ap_m
                    && a.can_afford_skill_fat(rg.best_fat[tu] + pri_fat_m);
                let can_strike_adj_pri_m = can_afford_pri_m && !pri.is_ranged && 1 >= pri.min_r && 1 <= pri.max_r;
                // Split adjacent hostiles into melee ZoC (`dz_melee`) vs ranged targets (`dz_ranged`) per Rule #14!
                let mut dz_melee = 0i32;
                let mut dz_ranged = 0i32;
                let mut dz_uphill_melee = 0i32;
                let mut max_ally_surr_uphill = 0i32;
                let mut kb_dislodge_self_m = false;
                let mut kb_dislodge_ally_m = false;
                let mut adj_soft_or_wounded = 0i32;
                let mut adj_lower_melee_foe = false;
                let mut adj_eq_or_higher_melee_foe = false;
                for d in 0..6 {
                    let nb = b.map.neighbors[tu][d];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let eu = b.occ_actor[nb as usize] as usize;
                        let ea = &b.actors[eu];
                        if ea.alive() && ea.side != side {
                            if !ea.is_ranged()
                                && ea.morale != MORALE_FLEEING
                                && (b.map.levels[tu] - b.map.levels[nb as usize]).abs() <= 1
                            {
                                if b.map.levels[tu] > b.map.levels[nb as usize] {
                                    adj_lower_melee_foe = true;
                                } else if ea.has_zoc() {
                                    adj_eq_or_higher_melee_foe = true;
                                }
                            }
                            if n_active_foes > 0 && ea.morale == MORALE_FLEEING {
                                continue;
                            }
                            if ea.is_ranged() || (ea.flags & FL_HVT_CASTER) != 0 || ea.is_chief() {
                                dz_ranged += 1;
                                adj_soft_or_wounded += 1;
                            } else if ea.has_zoc() {
                                dz_melee += 1;
                                if !ea.has_shield() || ea.hp_pct() < 0.65 || ea.body_arm < 45 {
                                    adj_soft_or_wounded += 1;
                                }
                                if ea.morale != MORALE_FLEEING
                                    && !ea.is_stunned()
                                    && !ea.is_ranged()
                                    && (b.map.levels[nb as usize] as i32 - b.map.levels[tu] as i32) == 1
                                {
                                    let (kb_ok, kb_self, kb_ally) = eval_shield_uphill_dislodge_and_seize_rs(
                                        b,
                                        uid,
                                        t,
                                        ap_left,
                                        rg.best_fat[tu],
                                        eu,
                                        n_active_foes,
                                        overwhelming_m,
                                    );
                                    if kb_ok && (kb_self || kb_ally) {
                                        if kb_self {
                                            kb_dislodge_self_m = true;
                                        } else {
                                            kb_dislodge_ally_m = true;
                                        }
                                    } else if !is_easy_uphill_or_descent_kill_r(b, uid, &pri, eu, can_strike_adj_pri_m) {
                                        let ally_surr_ea = count_adj_same_side_allies_r(b, uid, side, nb);
                                        let (outclassed, hc_foe_down) = is_uphill_enemy_outclassed_r(&a, &pri, ea, ally_surr_ea);
                                        if !(outclassed && (can_strike_adj_pri_m || a.has_shield() || hc_foe_down <= 20)) {
                                            dz_uphill_melee += 1;
                                            max_ally_surr_uphill = max_ally_surr_uphill.max(ally_surr_ea);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                let kb_seize_any_m = kb_dislodge_self_m || kb_dislodge_ally_m;
                let dz_tot = dz_melee + dz_ranged;
                if a.is_ranged() && dz_tot > 0 {
                    continue;
                }
                if !a.has_shield() && dz_melee >= if is_aggro { 4 } else { 3 } {
                    continue;
                }
                let mut nm = 99i32;
                let mut dst_open_ed = 99i32;
                let mut can_hit_after = false;
                let mut can_lethal_adj_after = false;
                let mut can_hit_equal_or_lower_focus_m = false;
                let mut can_snipe_soft_after = false;
                let mut hits_heavy_arm_melee = false;
                for &fi in foes {
                    let fe = &b.actors[fi];
                    if (n_active_foes > 0 && fe.morale == MORALE_FLEEING)
                        || (n_active_foes == 0 && is_unreachable_fleeing_foe(b, uid, fi))
                    {
                        continue;
                    }
                    let d = b.map.tile_dist(t, fe.tile);
                    if d < nm { nm = d; }
                    if rear_hill_out_of_reach && cur_open_ed < 99 {
                        let has_open_nb = (0..6).any(|d0| {
                            let nb = b.map.neighbors[fe.tile as usize][d0];
                            nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                                && (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                        });
                        if has_open_nb && d < dst_open_ed {
                            dst_open_ed = d;
                        }
                    }
                    let lvl_hit_ok = pri.is_ranged || (b.map.levels[tu] - b.map.levels[fe.tile as usize]).abs() <= 1;
                    if can_afford_pri_m && d >= pri.min_r && d <= pri.max_r && lvl_hit_ok {
                        can_hit_after = true;
                        if !pri.is_ranged
                            && d == 1
                            && (fe.hp <= 22 || expected_damage_against(b, uid, fi, &pri).0 >= fe.hp as f32)
                        {
                            can_lethal_adj_after = true;
                        }
                        let ally_surr_fe = count_adj_same_side_allies_r(b, uid, side, fe.tile);
                        let (outclassed_fe, _) = if !fe.is_ranged()
                            && (fe.flags & FL_HVT_CASTER) == 0
                            && !fe.is_chief()
                            && (b.map.levels[fe.tile as usize] as i32) == (b.map.levels[tu] as i32) + 1
                        {
                            is_uphill_enemy_outclassed_r(&a, &pri, fe, ally_surr_fe)
                        } else {
                            (false, 50)
                        };
                        if (b.map.levels[fe.tile as usize] <= b.map.levels[tu]
                            && (ally_surr_fe >= 1 || fe.hp_pct() < 0.65 || fe.body_arm < 45))
                            || fe.is_ranged()
                            || (fe.flags & FL_HVT_CASTER) != 0
                            || fe.is_chief()
                            || is_easy_uphill_or_descent_kill_r(b, uid, &pri, fi, true)
                            || outclassed_fe
                        {
                            can_hit_equal_or_lower_focus_m = true;
                        }
                        if !fe.has_shield() || fe.hp_pct() < 0.70 || fe.is_ranged() || fe.is_chief() || fe.body_arm < 45 {
                            can_snipe_soft_after = true;
                        }
                        if !fe.is_ranged() && (fe.body_arm + fe.head_arm) >= 200 {
                            hits_heavy_arm_melee = true;
                        }
                    }
                }
                // Post-attack / low-AP anti-rear-bump oscillation guard: never let an already-in-range
                // melee/Reach-2 unit with leftover AP (< attack cost) back out of weapon range onto a rear L1 bump.
                if !is_live_ranged_m
                    && !a.is_chief()
                    && my_zoc == 0
                    && !standing_in_fire
                    && min_ed <= ideal
                    && !can_afford_pri_m
                    && a.hp_pct() > 0.45
                    && nm > ideal
                {
                    continue;
                }
                // Bannerman / active-inspirer aura scoring & leftover-AP maximum-ally-contact lock:
                // after attacking (leftover 2..=4 AP < attack cost), only tuck into a safe dz==0 pocket
                // that strictly improves +3 AP ally contact or major Resolve coverage; otherwise stay put.
                let dst_ban_m = if is_banner_or_insp_m {
                    crate::policy::eval_banner_aura_tile_rs(b, uid, t, foes, n_active_foes, anc_tile_m, anc_cnt_m)
                } else {
                    crate::policy::BannerAuraEval::default()
                };
                if is_banner_or_insp_m && !standing_in_fire && !can_afford_pri_m {
                    if dz_tot > 0 || nm > min_ed.max(ideal) {
                        continue;
                    }
                    let (unact2_b, pend2_b) = reach2_tile_turn_exposure(b, uid, t, foes);
                    if unact2_b + pend2_b > 0 || enemy_aoe_reach2_exposure_penalty(b, uid, t, foes) > 0.0 {
                        continue;
                    }
                    let strict_aura_gain = (a.has_inspiring_presence_active()
                        && dst_ban_m.inspired_allies > cur_ban_m.inspired_allies)
                        || (dst_ban_m.score >= cur_ban_m.score + 4.5
                            && dst_ban_m.inspired_allies >= cur_ban_m.inspired_allies);
                    if !strict_aura_gain {
                        continue;
                    }
                }
                // HG-1: All-unit anti-uphill-feed
                let mut uphill_melee_pen = 0.0f32;
                if my_zoc == 0 && uphill_guard_active_m && !standing_in_fire && dz_uphill_melee >= 1 {
                    if !can_hit_after && !kb_seize_any_m && !(is_main_shield_tank_m && ap_left >= 4 && max_ally_surr_uphill >= 1) {
                        continue;
                    }
                    uphill_melee_pen = (dz_uphill_melee as f32)
                        * if max_ally_surr_uphill == 0 {
                            if a.has_shield() { 22.0 } else { 28.0 }
                        } else if a.has_shield() {
                            10.0
                        } else {
                            14.0
                        };
                }
                // Pure-EV ZoC-entry self-preservation (remains active even during `overwhelming_m`, excludes aggressive enemy regime!)
                if !is_aggro
                    && !standing_in_fire
                    && my_zoc == 0
                    && dz_melee >= 1
                    && !a.is_ranged()
                    && !a.is_chief()
                    && !a.is_summon()
                    && !a.is_uc_deathless()
                {
                    let best_strike_foe_m = if can_hit_after {
                        foes.iter().copied().filter(|&fi_e| {
                            let fe_e = &b.actors[fi_e];
                            fe_e.alive()
                                && !(n_active_foes > 0 && fe_e.morale == MORALE_FLEEING)
                                && {
                                    let d_e = b.map.tile_dist(t, fe_e.tile);
                                    d_e >= pri.min_r
                                        && d_e <= pri.max_r
                                        && (b.map.levels[tu] - b.map.levels[fe_e.tile as usize]).abs() <= 1
                                }
                        }).min_by_key(|&fi_e| b.actors[fi_e].hp)
                    } else {
                        None
                    };
                    if crate::policy::eval_zoc_entry_trade_ev_rs(
                        b, uid, t, dz_melee, ap_left, rg.best_fat[tu], best_strike_foe_m, can_hit_after, foes, n_active_foes,
                    ).veto {
                        continue;
                    }
                }
                // Unshielded 1-tile / 2H Greatsword 0-attack ZoC ban & R1-R2 drift cap
                if !overwhelming_m
                    && !standing_in_fire
                    && !a.has_shield()
                    && !a.is_ranged()
                    && !a.is_chief()
                    && pri.max_r == 1
                    && (a.perks & PERK_LONE_WOLF) == 0
                    && my_zoc == 0
                    && !can_hit_after
                {
                    if dz_melee >= 1
                        && (dz_melee >= 2
                            || (b.map.levels[tu] as i32) < cur_lvl
                            || dz_uphill_melee >= 1
                            || (b.round <= 2 && (pri_ap_m >= 6 || n_unengaged_shields_m >= 1)))
                    {
                        continue;
                    }
                    let allow_engaged_rear_stage_m = engaged_allies_m >= 1
                        && (b.round >= 2 || a.wait_spent != 0)
                        && min_ed > ideal
                        && rg.best_ap[tu] <= 6
                        && (nm < min_ed || (cur_open_ed < 99 && dst_open_ed < cur_open_ed));
                    if b.round <= 2
                        && pri_ap_m >= 6
                        && dz_tot == 0
                        && !allow_engaged_rear_stage_m
                        && (rg.best_ap[tu] > 4 || (b.map.levels[tu] as i32) < cur_lvl)
                    {
                        continue;
                    }
                }
                // Mid/late-battle anti-dead-rear-hill guard: once allies are engaged and `rear_hill_out_of_reach` is active,
                // a melee unit out of ZoC that cannot strike from `t` (`!can_hit_after`) must not waste AP climbing an
                // uncontested lateral/rear `dz_tot == 0` bump (`nm >= min_ed`, no open-flank progress).
                if rear_hill_out_of_reach
                    && engaged_allies_m >= 1
                    && !is_live_ranged_m
                    && !a.is_chief()
                    && !is_banner_or_insp_m
                    && !standing_in_fire
                    && my_zoc == 0
                    && !can_hit_after
                    && dz_tot == 0
                    && (b.map.levels[tu] as i32) > cur_lvl
                    && nm >= min_ed
                    && (cur_open_ed >= 99 || dst_open_ed >= cur_open_ed)
                {
                    let has_unpinned_melee_near2 = foes.iter().any(|&fi_h| {
                        let fe_h = &b.actors[fi_h];
                        fe_h.alive()
                            && fe_h.tile >= 0
                            && fe_h.morale != MORALE_FLEEING
                            && !fe_h.is_ranged()
                            && !fe_h.is_stunned()
                            && !fe_h.is_rooted()
                            && zoc_count_at(b, fe_h.tile, fe_h.side) == 0
                            && b.map.tile_dist(t, fe_h.tile) <= 2
                    });
                    if !has_unpinned_melee_near2 {
                        continue;
                    }
                }
                // HG-2: Empty-hill uphill trap & d=2 uphill-bait bonus
                let mut empty_hill_uphill_trap = false;
                let mut empty_hill_trap_pen = 0.0f32;
                let mut uphill_bait_b = 0.0f32;
                if my_zoc == 0 && uphill_guard_active_m && !standing_in_fire && dz_tot == 0 {
                    if !can_hit_after {
                        'chk_trap_m: for d in 0..6 {
                            let nb = b.map.neighbors[tu][d];
                            if nb >= 0
                                && b.occ_actor[nb as usize] < 0
                                && b.map.static_blocked[nb as usize] == 0
                                && (b.map.levels[nb as usize] as i32) == (b.map.levels[tu] as i32) + 1
                            {
                                for &fi in foes {
                                    let fe = &b.actors[fi];
                                    if fe.alive()
                                        && fe.tile >= 0
                                        && fe.morale != MORALE_FLEEING
                                        && !fe.is_stunned()
                                        && fe.disarm_turns == 0
                                        && !fe.is_ranged()
                                        && (fe.flags & FL_HVT_CASTER) == 0
                                        && !fe.is_chief()
                                        && zoc_count_at(b, fe.tile, fe.side) == 0
                                        && {
                                            let reach_nb = if fe.is_turn_done == 0 && fe.ap >= 7 { 3 } else { 2 };
                                            b.map.tile_dist(nb, fe.tile) <= reach_nb
                                        }
                                        && (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                                    {
                                        empty_hill_uphill_trap = true;
                                        break 'chk_trap_m;
                                    }
                                }
                            }
                        }
                    }
                    if empty_hill_uphill_trap {
                        empty_hill_trap_pen = 26.0;
                    } else if nm == 2 {
                        let has_uphill_bait_foe = foes.iter().any(|&fi| {
                            let fe = &b.actors[fi];
                            !(n_active_foes > 0 && fe.morale == MORALE_FLEEING)
                                && !fe.is_ranged()
                                && b.map.tile_dist(t, fe.tile) == 2
                                && b.map.levels[fe.tile as usize] > b.map.levels[tu]
                                && fe.pri_max_r <= 1
                        });
                        if has_uphill_bait_foe {
                            uphill_bait_b = 8.0;
                        }
                    }
                }
                // HG-2b: Penalize ceding a reachable adjacent empty hill to an unengaged melee enemy
                // even when stepping into ZoC or striking (except an immediate expected-damage adjacent lethal).
                let mut ceding_reachable_hill = false;
                if my_zoc == 0
                    && !a.is_ranged()
                    && !a.is_chief()
                    && !standing_in_fire
                    && !overwhelming_m
                    && !can_lethal_adj_after
                {
                    let imm_fire_m = (a.effects2 & EFF2_IMM_FIRE) != 0;
                    'chk_cede_m: for d in 0..6 {
                        let nb = b.map.neighbors[tu][d];
                        if nb >= 0
                            && b.occ_actor[nb as usize] < 0
                            && b.map.static_blocked[nb as usize] == 0
                            && (b.map.levels[nb as usize] as i32) == (b.map.levels[tu] as i32) + 1
                            && rg.best_ap[nb as usize] <= a.ap
                            && (imm_fire_m || b.fire_tile_turns[nb as usize] == 0)
                            && !crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, nb, foes)
                        {
                            for &fi in foes {
                                let fe = &b.actors[fi];
                                if fe.alive()
                                    && fe.tile >= 0
                                    && fe.morale != MORALE_FLEEING
                                    && !fe.is_stunned()
                                    && fe.disarm_turns == 0
                                    && !fe.is_ranged()
                                    && (fe.flags & FL_HVT_CASTER) == 0
                                    && !fe.is_chief()
                                    && zoc_count_at(b, fe.tile, fe.side) == 0
                                {
                                    let reach_nb = if fe.is_turn_done == 0 && fe.ap >= 7 { 3 } else { 2 };
                                    if b.map.tile_dist(nb, fe.tile) <= reach_nb
                                        && (b.map.levels[nb as usize] - b.map.levels[fe.tile as usize]).abs() <= 1
                                    {
                                        ceding_reachable_hill = true;
                                        break 'chk_cede_m;
                                    }
                                }
                            }
                        }
                    }
                }
                if ceding_reachable_hill {
                    empty_hill_trap_pen = empty_hill_trap_pen.max(38.0);
                }
                // HG-3: Own frontline high-ground preservation
                let hg_descent_pen = if my_zoc == 0
                    && !a.is_ranged()
                    && !a.is_chief()
                    && !overwhelming_m
                    && !standing_in_fire
                    && !rear_hill_out_of_reach
                    && (b.map.levels[tu] as i32) < cur_lvl
                    && min_ed <= 4
                {
                    if (can_hit_equal_or_lower_focus_m || kb_seize_any_m) && dz_uphill_melee == 0 {
                        0.0
                    } else {
                        16.0
                    }
                } else {
                    0.0
                };
                let mut reach2_exp_pen = 0.0f32;
                if is_unsh_reach2_r {
                    if dz_melee > 0 && !(can_hit_after && adj_soft_or_wounded > 0 && foes.len() <= 3) {
                        continue;
                    }
                    if need_polearm_precontact_m && n_front1_allies_m >= 2 && !can_hit_after {
                        let screened_by_front1_m = (0..b.n_actors).any(|j| {
                            if j == uid { return false; }
                            let al = &b.actors[j];
                            if !al.alive() || al.non_combatant() || al.side != side || al.is_summon()
                                || al.is_ranged() || al.is_chief() || al.tile < 0
                                || !(al.has_shield() || AttackProfile::primary_of(al).max_r <= 1)
                            {
                                return false;
                            }
                            if b.map.tile_dist(t, al.tile) != 1 {
                                return false;
                            }
                            let mut al_m_d = 99i32;
                            for &fi in foes {
                                let fe = &b.actors[fi];
                                if fe.tile >= 0 && !fe.is_ranged() && !(n_active_foes > 0 && fe.morale == MORALE_FLEEING) {
                                    al_m_d = al_m_d.min(b.map.tile_dist(al.tile, fe.tile));
                                }
                            }
                            al_m_d < nm
                        });
                        let pin_threat_m = rng_threat_m.as_ref().is_some_and(|pm| pm.any_threat(t));
                        if !screened_by_front1_m
                            && (nm < front1_melee_d_m
                                || (has_unacted_front1_near_m && nm == front1_melee_d_m && nm < min_ed)
                                || pin_threat_m)
                        {
                            continue;
                        }
                    }
                    let (unact2, pend2) = reach2_tile_turn_exposure(b, uid, t, foes);
                    if !can_hit_after && pend2 > 0 {
                        continue;
                    }
                    if unact2 > 0 {
                        reach2_exp_pen = (unact2 as f32) * 36.0;
                    } else if pend2 > 0 {
                        reach2_exp_pen = (pend2 as f32) * 14.0;
                    }
                    reach2_exp_pen += enemy_aoe_reach2_exposure_penalty(b, uid, t, foes);
                }
                let lvl_b = (b.map.levels[tu] as f32)
                    * if rear_hill_out_of_reach && !can_hit_after && nm >= min_ed {
                        0.0
                    } else if rear_hill_out_of_reach && !can_hit_after && nm > ideal {
                        2.0
                    } else if rear_hill_out_of_reach {
                        8.0
                    } else {
                        13.0
                    };
                let t_lvl_m = b.map.levels[tu] as i32;
                let all_adj_melee_lower_m = dz_melee >= 1 && adj_lower_melee_foe && !adj_eq_or_higher_melee_foe;
                let is_precontact_contested_crest_m = a.has_shield()
                    && !a.is_ranged()
                    && !a.is_chief()
                    && !a.is_summon()
                    && b.round <= 2
                    && my_zoc == 0
                    && dz_tot == 0
                    && t_lvl_m > cur_lvl
                    && crate::policy::eval_precontact_contested_crest_tile_ev_rs(
                        b,
                        uid,
                        t,
                        rg.best_ap[tu],
                        rg.best_fat[tu],
                        foes,
                    ).0;
                let contested_tank_hg_b = if a.has_shield()
                    && !a.is_ranged()
                    && !a.is_chief()
                    && t_lvl_m > cur_lvl
                    && dz_melee >= 1
                    && adj_lower_melee_foe
                    && (all_adj_melee_lower_m || (is_main_shield_tank_m && dz_melee <= 2))
                {
                    40.0 + if (a.perks & PERK_UNDERDOG) != 0 && dz_melee >= 3 { 8.0 } else { 0.0 }
                } else if is_precontact_contested_crest_m {
                    34.0
                } else {
                    0.0
                };
                let open_flank_b = if rear_hill_out_of_reach && cur_open_ed < 99 && dst_open_ed < 99 {
                    ((cur_open_ed - dst_open_ed) as f32) * 14.0
                } else {
                    0.0
                };
                let hit_b = if can_hit_after { if is_aggro { 38.0 } else { 32.0 } } else { 0.0 };
                let zoc_pen = if a.has_shield() && (a.perks & PERK_UNDERDOG) != 0 && all_adj_melee_lower_m {
                    (dz_melee as f32) * 1.0
                } else if a.has_shield() {
                    (dz_melee as f32) * 3.0
                } else if is_aggro {
                    (dz_melee as f32) * 7.5
                } else {
                    (dz_melee as f32) * 11.0
                };
                let flank_b = if !a.is_ranged() && dz_ranged > 0 && dz_melee <= if is_aggro { 2 } else { 1 }
                    && !(arm_breaker_m && has_engaged_heavy_armor_foe)
                {
                    (dz_ranged as f32) * if is_aggro { 32.0 } else { 18.0 }
                } else {
                    0.0
                };
                let arm_breaker_pos_b = if arm_breaker_m && hits_heavy_arm_melee { 28.0 } else { 0.0 };
                let coh_pen_m = if !a.is_ranged() && !a.is_chief() && (a.perks & PERK_LONE_WOLF) == 0 && anc_cnt_m >= 2 {
                    let dst_anc_d = b.map.tile_dist(t, anc_tile_m);
                    let cap_d = cur_anc_d_m.max(4);
                    if dst_anc_d > cap_d { ((dst_anc_d - cap_d) as f32) * 14.0 } else { 0.0 }
                } else {
                    0.0
                };
                // Aggressive Reforged flankers press wounded/unshielded targets; 2-tile polearms hunt safe 2nd-row snipe tiles!
                let aggro_pos_b = if is_aggro && !a.is_ranged() {
                    let mut bonus = 0.0f32;
                    if pri.max_r >= 2 && dz_melee == 0 && can_snipe_soft_after {
                        bonus += 38.0;
                    } else if can_hit_after && adj_soft_or_wounded > 0 && dz_melee <= 2 {
                        bonus += (adj_soft_or_wounded as f32) * 16.0;
                    }
                    bonus
                } else {
                    0.0
                };
                let open_step_penalty = if living_tactics && a.perks & PERK_DODGE != 0 && !a.has_shield() {
                    if dz_melee >= 2 {
                        let free = b.map.neighbors[tu].iter().filter(|&&n| {
                            n >= 0 && b.map.static_blocked[n as usize] == 0
                                && (b.occ_actor[n as usize] < 0 || n == a.tile)
                        }).take(3).count();
                        12.0 * (3 - free).min(2) as f32
                    } else {
                        let free_or_ally = b.map.neighbors[tu].iter().filter(|&&n| {
                            n >= 0 && b.map.static_blocked[n as usize] == 0 && (
                                b.occ_actor[n as usize] < 0 || n == a.tile || b.actors[b.occ_actor[n as usize] as usize].side == side
                            )
                        }).take(3).count();
                        10.0 * (3 - free_or_ally) as f32
                    }
                } else { 0.0 };
                let lw_tile_b = if (a.perks & PERK_LONE_WOLF) != 0 {
                    if b.tile_satisfies_own_lone_wolf(uid, t) { 18.0 } else { -18.0 }
                } else if b.tile_breaks_allied_lone_wolf(uid, t) {
                    -20.0
                } else {
                    0.0
                };
                let spw_pen_m = if has_hostile_spw_m {
                    (crate::policy::adj_hostile_spearwall_count(b, t, side) as f32) * 52.0
                } else {
                    0.0
                };
                let spw_killzone_pen = if crate::policy::is_allied_active_spearwall_killzone_hex(b, uid, t, foes) {
                    120.0
                } else {
                    0.0
                };
                let pre_spw_screen_pen = if crate::policy::is_pre_spearwall_forward_screen_hex(b, uid, t, foes) {
                    65.0
                } else {
                    0.0
                };
                let mut spw_funnel_pin_pen = 0.0f32;
                if dz_melee >= 1 && !a.is_ranged() {
                    for d in 0..6 {
                        let nb = b.map.neighbors[tu][d];
                        if nb >= 0
                            && b.occ_actor[nb as usize] >= 0
                            && (b.map.levels[nb as usize] - b.map.levels[tu]).abs() <= 1
                        {
                            let eu = b.occ_actor[nb as usize] as usize;
                            let ea = &b.actors[eu];
                            if ea.alive()
                                && ea.side != side
                                && !(n_active_foes > 0 && ea.morale == MORALE_FLEEING)
                                && crate::policy::is_spearwall_funnel_prey(b, uid, eu, foes)
                            {
                                let can_leth_eu = can_hit_after
                                    && a.disarm_turns == 0
                                    && 1 >= pri.min_r
                                    && 1 <= pri.max_r
                                    && (ea.hp <= 22 || expected_damage_against(b, uid, eu, &pri).0 >= ea.hp as f32);
                                if !can_leth_eu {
                                    spw_funnel_pin_pen = 65.0;
                                    break;
                                }
                            }
                        }
                    }
                }
                let fire_pen_m = if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[tu] > 0 {
                    28.0
                } else {
                    0.0
                };
                let corpse_tb_m = ally_corpse_tiebreak(b.corpse_tile[tu]);
                let kb_seize_b_m = if kb_dislodge_self_m {
                    20.0
                } else if kb_dislodge_ally_m {
                    14.0
                } else {
                    0.0
                };
                let sc = if is_live_ranged_m {
                    let dst_pin_pen = rng_threat_m.as_ref().map_or(0.0, |tm| tm.weighted_penalty(t));
                    let dst_is_row2 = is_safe_row2_m(t);
                    let dst_eng_d = min_eng_ally_dist_m(t);
                    // Prevent R1/midgame rear-hill over-retreat when under zero melee pin threat!
                    if !standing_in_fire && cur_rng_pin_pen <= 0.0 && nm > min_ed {
                        if engaged_allies_m > 0 {
                            continue;
                        }
                        let dst_anc_rng = if anc_cnt_m >= 2 && anc_tile_m >= 0 {
                            b.map.tile_dist(t, anc_tile_m)
                        } else {
                            0
                        };
                        if pri.max_r <= 6
                            && (nm > pri.max_r + 1
                                || (front_melee_d_m < min_ed && nm > min_ed + 1)
                                || (dst_anc_rng > 3 && dst_anc_rng > cur_anc_d_m))
                        {
                            continue;
                        }
                    }
                    // Never walk an unthreatened ranged unit onto an unscreened `nm == 2` tile!
                    if cur_rng_pin_pen <= 0.0 && nm == 2 && !dst_is_row2 {
                        continue;
                    }
                    // Allow leftover 2-3 AP (e.g. after Crossbow Shoot 3 + Reload 4 = 7 AP) to step safely forward
                    // toward engaged frontline Row-2 pockets; only block flat/backward drift when already in Row-2 or pre-contact.
                    let free_post_shot_row2_step = engaged_allies_m > 0
                        && !cur_is_row2_m
                        && dst_pin_pen <= 0.0
                        && (dst_is_row2 || (dst_eng_d < cur_eng_ally_d_m && nm >= 3))
                        && (front_melee_d_m >= 99 || nm > front_melee_d_m);
                    if !standing_in_fire
                        && cur_rng_pin_pen <= 0.0
                        && cur_rng_shot_d.is_some()
                        && a.ap <= 3
                        && (b.map.levels[tu] as i32) <= cur_lvl
                        && !free_post_shot_row2_step
                    {
                        continue;
                    }
                    let (dst_clear_d, dst_shot_d) = tile_ranged_shot_eval(t);
                    let range_term = if let Some(dc) = dst_clear_d {
                        46.0 - ((dc - rng_comfort_m).max(0) as f32) * 5.5 + if dst_is_row2 { 16.0 } else { 0.0 }
                    } else if let Some(ds) = dst_shot_d {
                        22.0 - ((ds - rng_comfort_m).max(0) as f32) * 6.0
                    } else {
                        -((nm - pri.max_r).max(0) as f32) * 14.0
                    };
                    let row2_pull_pen = if engaged_allies_m > 0 && !dst_is_row2 && dst_eng_d < 99 {
                        ((dst_eng_d - 1).max(0) as f32) * 4.5
                    } else {
                        0.0
                    };
                    let hit_rb = if can_hit_after && dst_clear_d.is_some() {
                        20.0
                    } else if can_hit_after && dst_shot_d.is_some() {
                        10.0
                    } else {
                        0.0
                    };
                    range_term + (b.map.levels[tu] as f32) * rng_lvl_w + hit_rb + lw_tile_b
                        - dst_pin_pen - row2_pull_pen - spw_killzone_pen - pre_spw_screen_pen - spw_funnel_pin_pen - fire_pen_m - corpse_tb_m - (rg.best_ap[tu] as f32) * 0.5
                } else {
                    -((nm - ideal).abs() as f32) * 10.0 + lvl_b + contested_tank_hg_b + kb_seize_b_m + open_flank_b + hit_b + flank_b + arm_breaker_pos_b + aggro_pos_b + uphill_bait_b + lw_tile_b
                        + if is_banner_or_insp_m { dst_ban_m.score * 1.8 } else { 0.0 }
                        - zoc_pen - uphill_melee_pen - empty_hill_trap_pen - hg_descent_pen - coh_pen_m - reach2_exp_pen - open_step_penalty - spw_pen_m - spw_killzone_pen - pre_spw_screen_pen - spw_funnel_pin_pen - fire_pen_m - corpse_tb_m - (rg.best_ap[tu] as f32) * 0.5
                };
                if sc > cur_score + 1.0 && sc > best_sc {
                    best_sc = sc;
                    best_t = t;
                }
            }
            if best_t >= 0 {
                let bu = best_t as usize;
                if move_actor(b, uid, best_t, rg.best_ap[bu], rg.best_fat[bu], rg.best_steps[bu]) {
                    return Some(1);
                }
            }
        }
    }
    None
}
