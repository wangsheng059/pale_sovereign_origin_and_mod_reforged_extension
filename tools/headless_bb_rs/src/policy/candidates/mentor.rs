//! Mentor-only spell, support and survival options.

use super::*;

pub(super) fn add_mentor_actions(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    my_zoc: i32,
    alts: &mut Vec<CandidateAction>,
) {
    let a = b.actors[uid];
    let side = a.side;
    // 71. Mentor / Necromancer equipped undead or living pet coffin unleash (concrete slot binding!)
    let mut min_foe_d_un = 99i32;
    for &fi in foes {
        min_foe_d_un = min_foe_d_un.min(b.map.tile_dist(a.tile, b.actors[fi].tile));
    }
    support::add_unleash_pet_candidates(b, uid, foes, my_zoc, min_foe_d_un, false, alts);
    // 24. Summon Skeleton (`SUMMON_SUB_SKELETON = -1`) / Summon Zombie (`SUMMON_SUB_ZOMBIE = -2`) bound to exact skill slot & per-actor free charges!
    if b.n_actors < MAX_ACTORS {
        for &(is_zombie, sk_bit, ssid, free_cnt) in &[
            (false, SK_SUMMON_SKEL, SSID_PALE_SUMMON, b.actor_skel_free(uid)),
            (true, SK_SUMMON_ZOMBIE, SSID_PALE_SUMMON_ZOMBIE, b.actor_zombie_free(uid)),
        ] {
            if (a.skills & sk_bit) == 0 || free_cnt == 0 {
                continue;
            }
            let slot_opt = a.find_skill_slot_idx(ssid);
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) {
                    continue;
                }
            } else if (a.flags2 & FL2_LIVE_SKILLS) != 0 {
                continue;
            }
            let (ps_ap_c, ps_fat_c) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(ssid, 4, 20),
            };
            if a.ap < ps_ap_c || (a.uses_fatigue() && a.fat + ps_fat_c > a.fat_max) {
                continue;
            }
            let mut st_items: Vec<(f32, i16)> = Vec::with_capacity(6);
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0
                    && b.occ_actor[nb as usize] < 0
                    && b.map.static_blocked[nb as usize] == 0
                    && b.is_root_skill_tile_ok(uid, ssid, nb)
                {
                    let mut nd = 99i32;
                    for &fi in foes { nd = nd.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                    let sc = -(nd as f32) * 10.0 + (b.map.levels[nb as usize] as f32) * 3.0;
                    st_items.push((sc, nb));
                }
            }
            st_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
            let s_idx = slot_opt.map_or(-1, |i| i as i8);
            let sub_uid: i16 = if is_zombie { SUMMON_SUB_ZOMBIE } else { SUMMON_SUB_SKELETON };
            for (idx, &(_, tile)) in st_items.iter().take(2).enumerate() {
                push_cand_dedup(
                    alts,
                    CandidateAction::with_slot(24, s_idx, tile, sub_uid, 98 - (idx as i16) * 9),
                );
            }
        }
    }
    // 25. Raise Undead on Top-2 highest-value unoccupied raisable corpses (supports BOTH local `SK_BGP_RAISE` & vanilla `SK_RAISE_UNDEAD`)
    if ((a.skills & SK_BGP_RAISE) != 0 || (a.skills & SK_RAISE_UNDEAD) != 0)
        && b.n_actors < MAX_ACTORS
        && !a.is_live_slot_root_unusable(SSID_RAISE_UNDEAD)
    {
        let is_bgp = (a.skills & SK_BGP_RAISE) != 0;
        let (r_ap, r_fat, r_rng) = if is_bgp {
            (a.raise_ap as i16, a.active_skill_fat_cost(a.raise_fat as i16), a.raise_range as i32)
        } else {
            (5i16, a.active_skill_fat_cost(20), 9i32)
        };
        if a.ap >= r_ap && (!a.uses_fatigue() || a.fat + r_fat <= a.fat_max) {
            let mut rt_items: Vec<(f32, i16)> = Vec::new();
            for t in 0..b.map.n_tiles {
                if (b.corpse_tile[t] & CORPSE_PRESENT) != 0
                    && (b.corpse_tile[t] & CORPSE_GUARD) == 0
                    && (b.corpse_raise_info(t).0 & CORPSE_RFLAG_UNRAISABLE) == 0
                    && b.occ_actor[t] < 0
                    && b.map.tile_dist(a.tile, t as i16) <= r_rng
                    && b.is_root_skill_tile_ok(uid, SSID_RAISE_UNDEAD, t as i16)
                {
                    let shot_b = if (b.corpse_tile[t] & CORPSE_PALE_SHOT) != 0 { 120.0 } else { 0.0 };
                    let deny_b = if (b.corpse_tile[t] & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) != 0 { 90.0 } else { 0.0 };
                    let q = (b.corpse_max_hp[t] as f32) + (b.corpse_armor[t] as f32) * 0.5 + shot_b + deny_b;
                    rt_items.push((q, t as i16));
                }
            }
            push_top_tiles(alts, &mut rt_items, 2, 25, 94, 8);
        }
    }
    // 26. Corpse Explosion on Top-3 enemy-adjacent corpses (exact `bgp_corpse_explosion_skill.nut`: occupied corpse allowed, zero friendly fire!)
    let (ce_ap_c, ce_fat_c) = a.slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12);
    let (ce_rmin_c, ce_rmax_c) = a.slot_range(SSID_CORPSE_EXPLOSION, 1, 6);
    if (a.skills & SK_CORPSE_EXP) != 0
        && !a.is_live_slot_root_unusable(SSID_CORPSE_EXPLOSION)
        && (a.has_skill_slot(SSID_CORPSE_EXPLOSION) || (a.flags2 & FL2_LIVE_SKILLS) == 0)
        && a.ap >= ce_ap_c
        && (!a.uses_fatigue() || a.fat + ce_fat_c <= a.fat_max)
    {
        let w_c = a.effective_necro_will() as f32;
        let mut ce_items: Vec<(f32, i16)> = Vec::new();
        for t in 0..b.map.n_tiles {
            let td = b.map.tile_dist(a.tile, t as i16);
            if (b.corpse_tile[t] & CORPSE_PRESENT) != 0
                && td >= ce_rmin_c
                && td <= ce_rmax_c
                && b.is_root_skill_tile_ok(uid, SSID_CORPSE_EXPLOSION, t as i16)
            {
                let mut eh = 0;
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && !b.actors[i].non_combatant() && b.actors[i].side != side
                        && b.map.tile_dist(t as i16, b.actors[i].tile) <= 1
                    {
                        eh += 1;
                    }
                }
                if eh >= 1 {
                    let deny_b = if (b.corpse_tile[t] & (CORPSE_SELF_RES | CORPSE_HIGH_WEP)) != 0 { 45.0 } else { 0.0 };
                    let est_b = (b.corpse_max_hp[t].max(1) as f32) * (0.20 + w_c * 0.0025)
                        + (b.corpse_armor[t].max(0) as f32) * 0.25;
                    let v = (eh as f32) * est_b + deny_b;
                    ce_items.push((v, t as i16));
                }
            }
        }
        push_top_tiles(alts, &mut ce_items, 3, 26, 97, 7);
    }
    // 27. Curse of Ages (Gen 88 #18: 6/24 [5/18], r=1..7 [8], 7-hex AoE cluster value, refreshable)
    // Evaluates ALL legal tiles within 1 hex of any visible foe (enemy, empty, and ally-occupied centers)
    // and keeps the top 3 distinct centers under the same action kind (27).
    let (cu_ap_c, cu_fat_c) = a.slot_ap_fat(SSID_CURSE_AGES, 6, 24);
    let (cu_rmin_c, cu_rmax_c) = a.slot_range(SSID_CURSE_AGES, 1, 7);
    if (a.skills & SK_CURSE_AGES) != 0 && !a.is_live_slot_root_unusable(SSID_CURSE_AGES) && a.ap >= cu_ap_c && (!a.uses_fatigue() || a.fat + cu_fat_c <= a.fat_max) {
        let cu_slot_opt = a.find_skill_slot_idx(SSID_CURSE_AGES);
        let cu_slot = cu_slot_opt.map_or(-1, |i| i as i8);
        let centers = crate::policy::necromancy::score_curse_of_ages_centers(b, uid, foes, cu_slot_opt, cu_rmin_c, cu_rmax_c, 0.50, 0.15);
        for (idx, &(_, ct, occ_enemy)) in centers.iter().take(3).enumerate() {
            push_cand_dedup(alts, CandidateAction::with_slot(27, cu_slot, ct, occ_enemy, 91 - (idx as i16) * 7));
        }
    }
    // 28. Pale Weaken: the same costs and range as the standard policy.
    if can_cast_weaken(&a, b.round) {
        let mut targets: Vec<_> = foes.iter().copied()
            .map(|fi| (weaken_target_score(b, uid, fi), fi))
            .filter(|&(score, _)| score > 0.0)
            .collect();
        targets.sort_by(|x, y| y.0.total_cmp(&x.0).then(x.1.cmp(&y.1)));
        for (index, &(_, target)) in targets.iter().take(2).enumerate() {
            push_cand_dedup(alts, CandidateAction::new(28, a.tile, target as i16, 98 - index as i16 * 9));
        }
    }
    // 29. Necro Infusion (Gen 88 #19: 4/12 [3/9], r=1..8, heal+fat restore, refreshable)
    let (inf_ap_c, inf_fat_c) = a.slot_ap_fat(SSID_NECRO_INFUSION, 4, 12);
    let (inf_rmin_c, inf_rmax_c) = a.slot_range(SSID_NECRO_INFUSION, 1, 8);
    if (a.skills & SK_INFUSE) != 0 && !a.is_live_slot_root_unusable(SSID_NECRO_INFUSION) && a.ap >= inf_ap_c && (!a.uses_fatigue() || a.fat + inf_fat_c <= a.fat_max) {
        let mut iu_items: Vec<(f32, i16)> = Vec::new();
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            let d = b.map.tile_dist(a.tile, al.tile);
            let fresh = al.infusion_turns == 0 && (al.effects & EFF_INFUSED) == 0;
            let need_refresh = al.hp < al.hp_max || (al.uses_fatigue() && al.fat >= 20) || al.infusion_turns <= 1;
            if al.alive() && al.side == side && al.is_undead() && (!al.is_summon() || al.hp_max >= 110) && (fresh || need_refresh) && d >= inf_rmin_c && d <= inf_rmax_c {
                let heal_b = if al.hp < al.hp_max { (1.0 - al.hp_pct()) * 45.0 } else { 0.0 };
                let s = if fresh {
                    0.5 * ((al.dmg_min + al.dmg_max) as f32)
                        + if al.is_2h() { 30.0 } else { 0.0 }
                        + if al.is_lich() { 25.0 } else { 0.0 }
                        + if al.has_shield() && (al.skills & SK_SHIELD_BASH) != 0 { 18.0 } else { 0.0 }
                        + if al.is_turn_done == 0 { 25.0 } else { 0.0 }
                        + heal_b
                } else {
                    heal_b + if al.uses_fatigue() && al.fat >= 25 { 18.0 } else { 8.0 }
                };
                iu_items.push((s, i as i16));
            }
        }
        push_top_targets(alts, &mut iu_items, 2, 29, a.tile, 92, 9);
    }
    // 80/81/82. Pale Soul Strike, Soul Chain, and Soul Bind in Mentor pool (concrete slot binding + live slot presence guard!)
    let ss_slot_opt = a.find_skill_slot_idx(SSID_PALE_SOUL_STRIKE);
    if (a.skills & SK_PALE_SOUL_STRIKE) != 0
        && a.disarm_turns == 0
        && (ss_slot_opt.is_some() || (a.flags2 & FL2_LIVE_SKILLS) == 0)
        && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_STRIKE)
    {
        let (ss_ap_c, ss_fat_c) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
        let (ss_rmin_c, ss_rmax_c) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
        if a.ap >= ss_ap_c && (!a.uses_fatigue() || a.fat + ss_fat_c <= a.fat_max) {
            let mut ss_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, ss_slot_opt, SSID_PALE_SOUL_STRIKE, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if d >= ss_rmin_c && d <= ss_rmax_c && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1 {
                    ss_items.push((enemy_threat_score(e) + if e.prey_turns == 0 { 25.0 } else { 0.0 }, fi as i16));
                }
            }
            push_top_targets_slot(alts, &mut ss_items, 2, PALE_SOUL_STRIKE_KIND, ss_slot_opt.map_or(-1, |i| i as i8), a.tile, 92, 8);
        }
    }
    let sc_slot_opt = a.find_skill_slot_idx(SSID_PALE_SOUL_CHAIN);
    if (a.skills & SK_PALE_SOUL_CHAIN) != 0
        && b.soul_chain_avail != 0
        && b.soul_chain_marked_uid < 0
        && (sc_slot_opt.is_some() || (a.flags2 & FL2_LIVE_SKILLS) == 0)
        && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_CHAIN)
    {
        let (sc_ap_c, sc_fat_c) = a.slot_ap_fat(SSID_PALE_SOUL_CHAIN, 4, 16);
        let (sc_rmin_c, sc_rmax_c) = a.slot_range(SSID_PALE_SOUL_CHAIN, 1, 6);
        let thr = if b.soul_chain_thr > 0 { b.soul_chain_thr as i32 } else { 30 };
        if a.ap >= sc_ap_c && (!a.uses_fatigue() || a.fat + sc_fat_c <= a.fat_max) {
            let mut sc_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, sc_slot_opt, SSID_PALE_SOUL_CHAIN, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (e.flags2 & FL2_SOUL_COLLECTIBLE) != 0 && d >= sc_rmin_c && d <= sc_rmax_c && (e.hp as i32) * 100 <= (e.hp_max.max(1) as i32) * thr {
                    sc_items.push((enemy_threat_score(e) + 40.0, fi as i16));
                }
            }
            push_top_targets_slot(alts, &mut sc_items, 2, PALE_SOUL_CHAIN_KIND, sc_slot_opt.map_or(-1, |i| i as i8), a.tile, 95, 8);
        }
    }
    let sb_slot_opt = a.find_skill_slot_idx(SSID_PALE_SOUL_BIND);
    if (a.skills & SK_PALE_SOUL_BIND) != 0
        && b.soul_bind_avail != 0
        && b.soul_bind_used == 0
        && b.n_actors < MAX_ACTORS
        && (sb_slot_opt.is_some() || (a.flags2 & FL2_LIVE_SKILLS) == 0)
        && !a.is_live_slot_root_unusable(SSID_PALE_SOUL_BIND)
    {
        let (sb_ap_c, sb_fat_c) = a.slot_ap_fat(SSID_PALE_SOUL_BIND, 4, 20);
        let (sb_rmin_c, sb_rmax_c) = a.slot_range(SSID_PALE_SOUL_BIND, 1, 99);
        if a.ap >= sb_ap_c && (!a.uses_fatigue() || a.fat + sb_fat_c <= a.fat_max) {
            let mut sb_items: Vec<(f32, i16)> = Vec::new();
            for t in 0..b.map.n_tiles {
                let cf = b.corpse_tile[t];
                let d = b.map.tile_dist(a.tile, t as i16);
                if (cf & CORPSE_PRESENT) != 0
                    && (cf & CORPSE_GUARD) == 0
                    && (cf & CORPSE_SOULBIND) != 0
                    && b.occ_actor[t] < 0
                    && d >= sb_rmin_c
                    && d <= sb_rmax_c
                    && b.is_root_skill_tile_ok(uid, SSID_PALE_SOUL_BIND, t as i16)
                {
                    sb_items.push(((b.corpse_max_hp[t] as f32) + (b.corpse_armor[t] as f32), t as i16));
                }
            }
            push_top_tiles_slot(alts, &mut sb_items, 2, PALE_SOUL_BIND_KIND, sb_slot_opt.map_or(-1, |i| i as i8), 96, 8);
        }
    }
    // 30. Possess Undead on Top-2 eligible undead allies (exact per-actor possess_ap/fat/range!)
    let pos_ap_c = (a.possess_ap as i16).clamp(1, 9);
    let pos_fat_c = a.active_skill_fat_cost((a.possess_fat as i16).max(0));
    let pos_rng_c = (a.possess_range as i32).max(1);
    if (a.skills & SK_POSSESS) != 0 && a.ap >= pos_ap_c && (!a.uses_fatigue() || a.fat + pos_fat_c <= a.fat_max) {
        let mut pu_items: Vec<(f32, i16)> = Vec::new();
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            if i != uid && al.alive() && al.side == side && al.is_undead() && al.possessed_turns == 0 && b.map.tile_dist(a.tile, al.tile) <= pos_rng_c {
                let s = 0.5 * ((al.dmg_min + al.dmg_max) as f32) + if al.is_lich() { 30.0 } else { 0.0 } + if al.is_turn_done == 0 { 18.0 } else { 0.0 };
                pu_items.push((s, i as i16));
            }
        }
        push_top_targets(alts, &mut pu_items, 2, 30, a.tile, 89, 9);
    }
    // 31. Flesh Reforge Bone/Tendon grafting on Top-2 permanent undead allies with adjacent corpse (exact per-actor reforge_ap/fat/range!)
    let rf_ap_c = (a.reforge_ap as i16).clamp(1, 9);
    let rf_fat_c = a.active_skill_fat_cost((a.reforge_fat as i16).max(0));
    let rf_rng_c = (a.reforge_range as i32).max(1);
    if (a.skills & SK_FLESH_REFORGE) != 0 && a.ap >= rf_ap_c && (!a.uses_fatigue() || a.fat + rf_fat_c <= a.fat_max) {
        let mut hu_items: Vec<(f32, i16)> = Vec::new();
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            if al.alive() && al.side == side && al.is_undead() && !al.is_summon() && b.map.tile_dist(a.tile, al.tile) <= rf_rng_c {
                let has_bone = (al.effects & EFF_GRAFT_BONE) != 0;
                let has_tendon = (al.effects & EFF_GRAFT_TENDON) != 0;
                if has_bone && has_tendon {
                    continue;
                }
                if find_adj_or_self_corpse(b, al.tile) < 0 { continue; }
                let s = (1.0 - al.hp_pct()) * 40.0 + if al.is_lich() { 55.0 } else { 20.0 } + if !has_bone { 45.0 } else { 25.0 };
                hu_items.push((s, i as i16));
            }
        }
        push_top_targets(alts, &mut hu_items, 2, 31, a.tile, 95, 9);
    }
    // Close-Quarters Emergency Retreat Kite (`47`) for Mentor ONLY when enemy is <=2 hexes or no spell is castable
    // (otherwise cast 4-5 AP Summon/Raise/Weaken/Possess FIRST and let base policy kite with remaining AP!)
    if my_zoc == 0 && !a.is_rooted() && a.ap >= 2 {
        let mut min_md = 99i32;
        for &fi in foes {
            min_md = min_md.min(b.map.tile_dist(a.tile, b.actors[fi].tile));
        }
        if min_md <= 2 || (min_md <= 4 && alts.is_empty()) {
            let rg_m = compute_reachable(b, uid, a.ap.min(6));
            let mut m_ret: Vec<(f32, i16)> = Vec::new();
            for ri in 0..rg_m.n_reach {
                let t = rg_m.reachable[ri];
                if zoc_count_at(b, t, side) > 0 {
                    continue;
                }
                let mut nm = 99i32;
                for &fi in foes {
                    nm = nm.min(b.map.tile_dist(t, b.actors[fi].tile));
                }
                if nm > min_md && nm <= 8 {
                    let fire_pen_m = if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[t as usize] > 0 { 18.0 } else { 0.0 };
                    let sc = ((nm - min_md) as f32) * 18.0 + (b.map.levels[t as usize] as f32) * 5.0 - (rg_m.best_ap[t as usize] as f32) * 0.6 - fire_pen_m;
                    m_ret.push((sc, t));
                }
            }
            push_top_tiles(alts, &mut m_ret, 2, MOVE_RETREAT_KIND, 93, 7);
        }
    }
    if a.can_second_wind_wait() {
        push_cand_dedup(alts, CandidateAction::new(1, a.tile, -1, 94));
    }
    let n_active_foes_m = foes.iter().filter(|&&fi| b.actors[fi].morale != MORALE_FLEEING).count();
    let rec_min_m = if is_overwhelming_endgame_mopup(b, side, foes, n_active_foes_m)
        && my_zoc == 0
        && a.hp_pct() > 0.45
    {
        0.85f32
    } else {
        0.50f32
    };
    if can_use_recover(&a) && (a.fat as f32) >= (a.fat_max as f32) * rec_min_m {
        let rec_slot = a.find_skill_slot_idx(SSID_RECOVER).map_or(-1, |i| i as i8);
        push_cand_dedup(alts, CandidateAction::with_slot(2, rec_slot, a.tile, -1, 88));
    }
}
