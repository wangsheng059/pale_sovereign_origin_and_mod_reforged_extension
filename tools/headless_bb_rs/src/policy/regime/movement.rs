//! Select a move after higher-priority actions have been ruled out.

use super::*;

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
        has_engaged_heavy_armor_foe,
        min_ed,
        ..
    } = *ctx;

    // 11. Tactical Movement (Chief safe-kite + melee/ranged movement with Rule #14 dz_melee/dz_ranged split + REGIME_ENEMY_AGGRO flanking/polearm snipe)
    // Never walk while an active Spearwall/Shieldwall/Riposte stance is up (moving immediately cancels the stance!).
    if my_zoc == 0
        && !a.is_rooted()
        && (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0
        && a.ap >= 2
    {
        if a.is_chief() {
            // Keep Pale Mentor safely back at dist 5..7 behind front line, AND follow 2-3 hexes behind an advancing melee squad!
            if min_ed <= 4 {
                let rg = compute_reachable(b, uid, a.ap.min(6));
                let mut best_t: i16 = -1;
                let mut best_d = min_ed;
                for ri in 0..rg.n_reach {
                    let t = rg.reachable[ri];
                    if zoc_count_at(b, t, side) > 0 { continue; }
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
                                - (rg.best_ap[tu] as f32) * 0.5;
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
            if all_flee_unreach_s {
                return Some(0);
            }
            let rg = compute_reachable(b, uid, a.ap);
            let mut best_t: i16 = -1;
            let mut best_sc = -1e9f32;
            let ideal = a.ideal_range.max(1) as i32;
            let cur_lvl = b.map.levels[a.tile as usize] as i32;
            let mut engaged_allies_m = 0usize;
            for j in 0..b.n_actors {
                let al = &b.actors[j];
                if al.alive() && !al.non_combatant() && al.side == side && !al.is_ranged() && !al.is_chief() && al.tile >= 0
                    && zoc_count_at(b, al.tile, side) > 0
                {
                    engaged_allies_m += 1;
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
            let rear_hill_out_of_reach = !a.is_ranged() && !a.is_chief() && (engaged_allies_m > 0 || b.round >= 3) && min_ed > ideal;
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
            let rng_threat_m = if is_live_ranged_m {
                Some(crate::policy::RangedPinThreatMap::compute(b, uid, foes))
            } else {
                None
            };
            let rng_comfort_m: i32 = if (a.flags & FL_IS_THROW) != 0 {
                3.min(pri.max_r)
            } else if (a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0 {
                4.min(pri.max_r)
            } else {
                5.min(pri.max_r)
            };
            let tile_ranged_shot_d = |tile: i16| -> Option<i32> {
                if !is_live_ranged_m {
                    return None;
                }
                let tl = b.map.levels[tile as usize] as i32;
                let mut best_d = 99i32;
                for &fi in foes {
                    let fe = &b.actors[fi];
                    if n_active_foes > 0 && fe.morale == MORALE_FLEEING {
                        continue;
                    }
                    let df = b.map.tile_dist(tile, fe.tile);
                    let dl = tl - (b.map.levels[fe.tile as usize] as i32);
                    if df >= pri.min_r && df <= pri.max_r + dl.max(0) && has_los(&b.map, tile, fe.tile) {
                        best_d = best_d.min(df);
                    }
                }
                if best_d < 99 { Some(best_d) } else { None }
            };
            let cur_rng_shot_d = tile_ranged_shot_d(a.tile);
            let cur_rng_pin_pen = rng_threat_m.as_ref().map_or(0.0, |tm| tm.weighted_penalty(a.tile));
            let cur_lvl_term = if rear_hill_out_of_reach { 0.0 } else { (cur_lvl as f32) * if is_live_ranged_m { 10.0 } else { 8.0 } };
            let cur_score = if is_live_ranged_m {
                let range_term = if let Some(ds) = cur_rng_shot_d {
                    40.0 - ((ds - rng_comfort_m).max(0) as f32) * 5.0
                } else {
                    -((min_ed - pri.max_r).max(0) as f32) * 14.0
                };
                range_term + cur_lvl_term + cur_lw_b - cur_rng_pin_pen
            } else {
                -((min_ed - ideal).abs() as f32) * 10.0 + cur_lvl_term + cur_lw_b - cur_aoe_r
            };
            let is_aggro = regime == REGIME_ENEMY_AGGRO;
            let (anc_tile_m, anc_cnt_m, _) = melee_formation_anchor_tile(b, uid, side);
            let cur_anc_d_m = if anc_tile_m >= 0 { b.map.tile_dist(a.tile, anc_tile_m) } else { 0 };
            let arm_breaker_m = is_armor_breaker_melee(&a);
            let has_hostile_spw_m = !crate::policy::is_spearwall_rusher_rs(&a)
                && foes.iter().any(|&fi| (b.actors[fi].effects & EFF_SPEARWALL) != 0);

            for ri in 0..rg.n_reach {
                let t = rg.reachable[ri];
                let tu = t as usize;
                let ap_left = a.ap - rg.best_ap[tu];
                // Split adjacent hostiles into melee ZoC (`dz_melee`) vs ranged targets (`dz_ranged`) per Rule #14!
                let mut dz_melee = 0i32;
                let mut dz_ranged = 0i32;
                let mut adj_soft_or_wounded = 0i32;
                for d in 0..6 {
                    let nb = b.map.neighbors[tu][d];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let eu = b.occ_actor[nb as usize] as usize;
                        let ea = &b.actors[eu];
                        if ea.alive() && ea.side != side {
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
                            }
                        }
                    }
                }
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
                    if ap_left >= pri.ap_cost && d >= pri.min_r && d <= pri.max_r {
                        can_hit_after = true;
                        if !fe.has_shield() || fe.hp_pct() < 0.70 || fe.is_ranged() || fe.is_chief() || fe.body_arm < 45 {
                            can_snipe_soft_after = true;
                        }
                        if !fe.is_ranged() && (fe.body_arm + fe.head_arm) >= 200 {
                            hits_heavy_arm_melee = true;
                        }
                    }
                }
                let mut reach2_exp_pen = 0.0f32;
                if is_unsh_reach2_r {
                    if dz_melee > 0 && !(can_hit_after && adj_soft_or_wounded > 0 && foes.len() <= 3) {
                        continue;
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
                let lvl_b = (b.map.levels[tu] as f32) * if rear_hill_out_of_reach && !can_hit_after && nm > ideal { 2.0 } else { 8.0 };
                let open_flank_b = if rear_hill_out_of_reach && cur_open_ed < 99 && dst_open_ed < 99 {
                    ((cur_open_ed - dst_open_ed) as f32) * 14.0
                } else {
                    0.0
                };
                let hit_b = if can_hit_after { if is_aggro { 38.0 } else { 32.0 } } else { 0.0 };
                let zoc_pen = if a.has_shield() {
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
                let sc = if is_live_ranged_m {
                    let dst_pin_pen = rng_threat_m.as_ref().map_or(0.0, |tm| tm.weighted_penalty(t));
                    // When already safe from next-move melee pinning and in firing range with <=3 AP left (post-shot/reload),
                    // never waste AP drifting backward unless climbing higher ground!
                    if cur_rng_pin_pen <= 0.0
                        && cur_rng_shot_d.is_some()
                        && a.ap <= 3
                        && (b.map.levels[tu] as i32) <= cur_lvl
                    {
                        continue;
                    }
                    let dst_shot_d = tile_ranged_shot_d(t);
                    let range_term = if let Some(ds) = dst_shot_d {
                        40.0 - ((ds - rng_comfort_m).max(0) as f32) * 5.0
                    } else {
                        -((nm - pri.max_r).max(0) as f32) * 14.0
                    };
                    let hit_rb = if can_hit_after && dst_shot_d.is_some() { 18.0 } else { 0.0 };
                    range_term + (b.map.levels[tu] as f32) * 10.0 + hit_rb + lw_tile_b - dst_pin_pen - (rg.best_ap[tu] as f32) * 0.5
                } else {
                    -((nm - ideal).abs() as f32) * 10.0 + lvl_b + open_flank_b + hit_b + flank_b + arm_breaker_pos_b + aggro_pos_b + lw_tile_b
                        - zoc_pen - coh_pen_m - reach2_exp_pen - open_step_penalty - spw_pen_m - (rg.best_ap[tu] as f32) * 0.5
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
