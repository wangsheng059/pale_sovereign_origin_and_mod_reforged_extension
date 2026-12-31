//! Mentor-only spell, support and survival options.

use super::*;

pub(super) fn add_mentor_actions(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    my_zoc: i32,
    alts: &mut Vec<CandidateAction>,
    wide: bool,
) {
    let a = b.actors[uid];
    let cap = if wide { usize::MAX } else { 2 };
    let side = a.side;
    // 71. Mentor / Necromancer equipped undead or living pet coffin unleash (concrete slot binding!)
    let mut min_foe_d_un = 99i32;
    for &fi in foes {
        min_foe_d_un = min_foe_d_un.min(b.map.tile_dist(a.tile, b.actors[fi].tile));
    }
    support::add_unleash_pet_candidates(b, uid, foes, my_zoc, min_foe_d_un, wide, alts);
    // 24. Summon Skeleton (`SUMMON_SUB_SKELETON = -1`) / Summon Zombie (`SUMMON_SUB_ZOMBIE = -2`) bound to exact skill slot & per-actor free charges!
    if b.n_actors < MAX_ACTORS && a.skills & (SK_SUMMON_SKEL | SK_SUMMON_ZOMBIE) != 0 {
        let mut screen = None;
        for &(is_zombie, sk_bit, ssid, free_cnt) in &[
            (false, SK_SUMMON_SKEL, SSID_PALE_SUMMON, b.actor_skel_free(uid)),
            (true, SK_SUMMON_ZOMBIE, SSID_PALE_SUMMON_ZOMBIE, b.actor_zombie_free(uid)),
        ] {
            if (a.skills & sk_bit) == 0 || (free_cnt == 0 && !b.can_extra_summon(uid)) {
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
            if a.ap < ps_ap_c || !a.can_afford_skill_fat(ps_fat_c) {
                continue;
            }
            let screen = b.auto_mentor(uid).then(|| screen.get_or_insert_with(|| crate::policy::mentor::Screen::new(b, uid, foes)));
            let mut st_items: Vec<(f32, i16)> = Vec::with_capacity(6);
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0
                    && b.occ_actor[nb as usize] < 0
                    && b.map.static_blocked[nb as usize] == 0
                    && b.is_root_skill_tile_ok(uid, ssid, nb)
                {
                    let sc = if let Some(view) = &screen {
                        view.value(b, uid, foes, nb, is_zombie)
                    } else {
                        let dist = foes.iter().map(|&fi| b.map.tile_dist(nb, b.actors[fi].tile)).min().unwrap_or(99);
                        -(dist as f32) * 10.0 + f32::from(b.map.levels[nb as usize]) * 3.0
                    };
                    st_items.push((sc, nb));
                }
            }
            st_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
            let s_idx = slot_opt.map_or(-1, |i| i as i8);
            let sub_uid: i16 = if is_zombie { SUMMON_SUB_ZOMBIE } else { SUMMON_SUB_SKELETON };
            for (idx, &(_, tile)) in st_items.iter().take(cap).enumerate() {
                push_cand_dedup(
                    alts,
                    CandidateAction::with_slot(24, s_idx, tile, sub_uid,
                        (if free_cnt > 0 { 98 } else { 60 }) - (idx as i16) * 9),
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
            let (ra, rf) = a.necro_spell_ap_fat(SSID_RAISE_UNDEAD, 1, a.raise_ap, a.raise_fat);
            (ra, rf, a.raise_range as i32)
        } else {
            let (ra, rf) = a.slot_ap_fat(SSID_RAISE_UNDEAD, 5, 20);
            (ra, rf, 9i32)
        };
        if a.ap >= r_ap && a.can_afford_skill_fat(r_fat) {
            let mut rt_items: Vec<(f32, i16)> = Vec::new();
            for t in 0..b.map.n_tiles {
                if (b.corpse_tile[t] & CORPSE_PRESENT) != 0
                    && (b.corpse_tile[t] & CORPSE_GUARD) == 0
                    && can_raise_corpse(b.corpse_raise_info(t).0,is_bgp)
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
            push_top_tiles(alts, &mut rt_items, cap, 25, 94, 8);
        }
    }
    // 26. Corpse Explosion on Top-3 enemy-adjacent corpses (exact `bgp_corpse_explosion_skill.nut`: occupied corpse allowed, zero friendly fire!)
    let (ce_ap_c, ce_fat_c) = a.slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12);
    let (ce_rmin_c, ce_rmax_c) = a.slot_range(SSID_CORPSE_EXPLOSION, 1, 6);
    if (a.skills & SK_CORPSE_EXP) != 0
        && !a.is_live_slot_root_unusable(SSID_CORPSE_EXPLOSION)
        && (a.has_skill_slot(SSID_CORPSE_EXPLOSION) || (a.flags2 & FL2_LIVE_SKILLS) == 0)
        && a.ap >= ce_ap_c
        && a.can_afford_skill_fat(ce_fat_c)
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
        push_top_tiles(alts, &mut ce_items, if wide { usize::MAX } else { 3 }, 26, 97, 7);
    }
    // 27. Curse of Ages (Gen 88 #18: 6/24 [5/18], r=1..7 [8], 7-hex AoE cluster value, refreshable)
    // Evaluates ALL legal tiles within 1 hex of any visible foe (enemy, empty, and ally-occupied centers)
    // and keeps the top 3 distinct centers under the same action kind (27).
    let (cu_ap_c, cu_fat_c) = a.slot_ap_fat(SSID_CURSE_AGES, 6, 24);
    let (cu_rmin_c, cu_rmax_c) = a.slot_range(SSID_CURSE_AGES, 1, 7);
    if (a.skills & SK_CURSE_AGES) != 0 && !a.is_live_slot_root_unusable(SSID_CURSE_AGES) && a.ap >= cu_ap_c && a.can_afford_skill_fat(cu_fat_c) {
        let cu_slot_opt = a.find_skill_slot_idx(SSID_CURSE_AGES);
        let cu_slot = cu_slot_opt.map_or(-1, |i| i as i8);
        let centers = crate::policy::necromancy::score_curse_of_ages_centers(b, uid, foes, cu_slot_opt, cu_rmin_c, cu_rmax_c, 0.50, 0.15);
        for (idx, &(_, ct, occ_enemy)) in centers.iter().take(if wide { usize::MAX } else { 3 }).enumerate() {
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
        for (index, &(_, target)) in targets.iter().take(cap).enumerate() {
            let slot=a.find_skill_slot_idx(SSID_PALE_WEAKEN).map_or(-1, |i| i as i8);
            push_cand_dedup(alts, CandidateAction::with_slot(28, slot, a.tile, target as i16, 98 - index as i16 * 9));
        }
    }
    // 29. Necro Infusion (Gen 88 #19: 4/16 [3/12], r=1..8, heal+fat restore, refreshable)
    let (inf_ap_c, inf_fat_c) = a.slot_ap_fat(SSID_NECRO_INFUSION, 4, 16);
    let (inf_rmin_c, inf_rmax_c) = a.slot_range(SSID_NECRO_INFUSION, 1, 8);
    if (a.skills & SK_INFUSE) != 0 && !a.is_live_slot_root_unusable(SSID_NECRO_INFUSION) && a.ap >= inf_ap_c && a.can_afford_skill_fat(inf_fat_c) {
        let mut iu_items: Vec<(f32, i16)> = Vec::new();
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            let d = b.map.tile_dist(a.tile, al.tile);
            let fresh = al.infusion_turns == 0 && (al.effects & EFF_INFUSED) == 0;
            let need_refresh = al.hp < al.hp_max || (al.uses_fatigue() && al.fat >= 20) || al.infusion_turns <= 1;
            if i != uid && al.alive_on_map() && al.side == side && al.is_undead()
                && (wide || fresh || need_refresh) && d >= inf_rmin_c && d <= inf_rmax_c
                && b.is_root_skill_target_ok(uid, a.find_skill_slot_idx(SSID_NECRO_INFUSION), SSID_NECRO_INFUSION, i) {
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
                iu_items.push((s + if al.is_pale_exclusive_champion() { 90.0 } else { 0.0 }, i as i16));
            }
        }
        push_top_targets(alts, &mut iu_items, cap, 29, a.tile, 92, 9);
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
        if a.ap >= ss_ap_c && a.can_afford_skill_fat(ss_fat_c) {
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
            push_top_targets_slot(alts, &mut ss_items, cap, PALE_SOUL_STRIKE_KIND, ss_slot_opt.map_or(-1, |i| i as i8), a.tile, 92, 8);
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
        if a.ap >= sc_ap_c && a.can_afford_skill_fat(sc_fat_c) {
            let mut sc_items: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, sc_slot_opt, SSID_PALE_SOUL_CHAIN, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if b.may_chain_soul(e) && d >= sc_rmin_c && d <= sc_rmax_c {
                    sc_items.push((enemy_threat_score(e) + 40.0, fi as i16));
                }
            }
            push_top_targets_slot(alts, &mut sc_items, cap, PALE_SOUL_CHAIN_KIND, sc_slot_opt.map_or(-1, |i| i as i8), a.tile, 95, 8);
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
        if a.ap >= sb_ap_c && a.can_afford_skill_fat(sb_fat_c) {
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
            push_top_tiles_slot(alts, &mut sb_items, cap, PALE_SOUL_BIND_KIND, sb_slot_opt.map_or(-1, |i| i as i8), 96, 8);
        }
    }
    // 30. Possess Undead on Top-2 eligible undead allies (exact single-pass cost `#117` + live `skTgtOk` guard `#118`!)
    let pos_slot_opt = a.find_skill_slot_idx(SSID_POSSESS_UNDEAD);
    let (pos_ap_c, pos_fat_c) = a.necro_spell_ap_fat(SSID_POSSESS_UNDEAD, 2, a.possess_ap, a.possess_fat);
    let pos_rng_c = (a.possess_range as i32).max(1);
    if (a.skills & SK_POSSESS) != 0 && !b.holds_possession(uid)
        && !a.is_live_slot_root_unusable(SSID_POSSESS_UNDEAD)
        && a.ap >= pos_ap_c
        && a.can_afford_skill_fat(pos_fat_c)
    {
        let mut pu_items: Vec<(f32, i16)> = Vec::new();
        for i in 0..b.n_actors {
            if !b.is_root_skill_target_ok(uid, pos_slot_opt, SSID_POSSESS_UNDEAD, i) {
                continue;
            }
            let al = &b.actors[i];
            if i != uid && al.alive() && al.side == side && al.is_undead() && al.alive_on_map() && al.possessed_turns == 0 && al.effects & EFF_POSSESSED == 0 && b.map.tile_dist(a.tile, al.tile) <= pos_rng_c {
                let s = 0.5 * ((al.dmg_min + al.dmg_max) as f32) + if al.is_lich() { 30.0 } else { 0.0 } + if al.is_turn_done == 0 { 18.0 } else { 0.0 };
                pu_items.push((s + if al.is_pale_exclusive_champion() { 100.0 } else { 0.0 }, i as i16));
            }
        }
        push_top_targets_slot(alts, &mut pu_items, cap, 30, pos_slot_opt.map_or(-1, |i| i as i8), a.tile, 89, 9);
    }
    // 31. Flesh Reforge Bone/Tendon grafting on Top-2 permanent undead allies with adjacent corpse (single-pass `#117` + `skTgtOk` `#118`!)
    let rf_slot_opt = a.find_skill_slot_idx(SSID_FLESH_REFORGE);
    let (rf_ap_c, rf_fat_c) = a.necro_spell_ap_fat(SSID_FLESH_REFORGE, 4, a.reforge_ap, a.reforge_fat);
    let rf_rng_c = (a.reforge_range as i32).max(1);
    if (a.skills & SK_FLESH_REFORGE) != 0
        && !a.is_live_slot_root_unusable(SSID_FLESH_REFORGE)
        && a.ap >= rf_ap_c
        && a.can_afford_skill_fat(rf_fat_c)
    {
        let mut hu_items: Vec<(f32, i16)> = Vec::new();
        for i in 0..b.n_actors {
            if !b.is_root_skill_target_ok(uid, rf_slot_opt, SSID_FLESH_REFORGE, i) {
                continue;
            }
            let al = &b.actors[i];
            if b.can_graft_to(uid, i) && b.map.tile_dist(a.tile, al.tile) <= rf_rng_c {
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
        push_top_targets_slot(alts, &mut hu_items, cap, 31, rf_slot_opt.map_or(-1, |i| i as i8), a.tile, 95, 9);
    }
    // Close-Quarters Emergency Retreat (`47`) & Safe Frontline Follow-Up (`15`) for Mentor using TRUE
    // enemy next-turn reachability (`RangedPinThreatMap`) + 2-tile polearm checks rather than raw `tile_dist <= 2/4`!
    let mentor_in_fire = (a.effects2 & EFF2_IMM_FIRE) == 0 && a.tile >= 0 && b.fire_tile_turns[a.tile as usize] > 0;
    if my_zoc == 0 && !a.is_rooted() && (a.ap >= 2 || (mentor_in_fire && a.ap >= 1)) {
        let mentor_tm = crate::policy::RangedPinThreatMap::compute(b, uid, foes);
        let tile_has_reach2_or_adj = |tile: i16| -> bool {
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.is_ranged() || fe.is_stunned() || fe.morale == MORALE_FLEEING {
                    continue;
                }
                let dm = b.map.tile_dist(tile, fe.tile);
                if dm <= 1 || (dm == 2 && (fe.pri_max_r >= 2 || (fe.flags2 & FL2_HAS_LINE_BREAKER) != 0)) {
                    return true;
                }
            }
            false
        };
        let front_melee_dist = |tile: i16| -> i32 {
            let mut best_d = 99i32;
            let mut best_sum_d = 99i32;
            for j in 0..b.n_actors {
                if j == uid {
                    continue;
                }
                let al = &b.actors[j];
                if !al.alive() || al.non_combatant() || al.side != side || al.tile < 0 || al.morale == MORALE_FLEEING {
                    continue;
                }
                if al.is_ranged() || al.is_chief() {
                    continue;
                }
                let d = b.map.tile_dist(tile, al.tile);
                if al.is_summon() {
                    best_sum_d = best_sum_d.min(d);
                } else {
                    best_d = best_d.min(d);
                }
            }
            if best_d < 99 { best_d } else { best_sum_d }
        };

        let cur_pin_w = mentor_tm.weighted_penalty(a.tile);
        let cur_reach2_or_adj = tile_has_reach2_or_adj(a.tile);
        let cur_true_danger = cur_pin_w > 0.0 || cur_reach2_or_adj;
        let cur_front_d = front_melee_dist(a.tile);

        if cur_true_danger || mentor_in_fire {
            let rg_m = compute_reachable(b, uid, a.ap.min(6));
            let mut m_ret: Vec<(f32, i16)> = Vec::new();
            for ri in 0..rg_m.n_reach {
                let t = rg_m.reachable[ri];
                if t == a.tile || zoc_count_at(b, t, side) > 0 {
                    continue;
                }
                if mentor_in_fire && b.fire_tile_turns[t as usize] > 0 {
                    continue;
                }
                let dst_pin_w = mentor_tm.weighted_penalty(t);
                let dst_r2 = tile_has_reach2_or_adj(t);
                if !mentor_in_fire {
                    if dst_r2 || dst_pin_w >= cur_pin_w.max(0.01) && cur_pin_w > 0.0 {
                        continue;
                    }
                    if cur_pin_w <= 0.0 && dst_pin_w > 0.0 {
                        continue;
                    }
                } else if dst_r2 {
                    continue;
                }
                let f_d = front_melee_dist(t);
                if !mentor_in_fire && cur_front_d < 99 && f_d > 5 && f_d > cur_front_d + 1 {
                    continue;
                }
                let fire_pen_m = if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[t as usize] > 0 { 18.0 } else { 0.0 };
                let coh_pen_m = if f_d < 99 { ((f_d - 3).max(0) as f32) * 12.0 } else { 0.0 };
                let sc = (if mentor_in_fire { 26.0 } else { 0.0 })
                    + (cur_pin_w - dst_pin_w).max(0.0) * 1.5
                    + if !dst_r2 && cur_reach2_or_adj { 24.0 } else { 0.0 }
                    + (b.map.levels[t as usize] as f32) * 5.0
                    - coh_pen_m
                    - (rg_m.best_ap[t as usize] as f32) * 0.6
                    - fire_pen_m;
                m_ret.push((sc, t));
            }
            push_top_tiles(alts, &mut m_ret, 2, MOVE_RETREAT_KIND, 93, 7);
        } else if a.ap >= 2 && cur_front_d < 99 && cur_front_d >= 4 {
            // Safe Mentor frontline follow-up: stay 2-3 hexes behind our melee line when no enemy can reach us!
            let rg_f = compute_reachable(b, uid, a.ap.min(6));
            let mut m_fol: Vec<(f32, i16)> = Vec::new();
            for ri in 0..rg_f.n_reach {
                let t = rg_f.reachable[ri];
                if t == a.tile || zoc_count_at(b, t, side) > 0 {
                    continue;
                }
                if mentor_tm.any_threat(t) || tile_has_reach2_or_adj(t) {
                    continue;
                }
                let f_d = front_melee_dist(t);
                if f_d >= cur_front_d || f_d < 2 {
                    continue;
                }
                let fire_pen_f = if (a.effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[t as usize] > 0 { 18.0 } else { 0.0 };
                let sc = ((cur_front_d - f_d) as f32) * 14.0
                    + (b.map.levels[t as usize] as f32) * 4.0
                    - (rg_f.best_ap[t as usize] as f32) * 0.5
                    - fire_pen_f;
                m_fol.push((sc, t));
            }
            push_top_tiles(alts, &mut m_fol, 2, 15, 82, 6);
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
    if !a.is_uc_deathless() && can_use_recover(&a) && (a.fat as f32) >= (a.fat_max as f32) * rec_min_m {
        let rec_slot = a.find_skill_slot_idx(SSID_RECOVER).map_or(-1, |i| i as i8);
        push_cand_dedup(alts, CandidateAction::with_slot(2, rec_slot, a.tile, -1, 88));
    }
}
