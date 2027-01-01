//! Tactical utility, ally support and consumables.

use super::*;

pub(super) fn add_rescues(
    ctx: &CandidateContext<'_>,
    alts: &mut Vec<CandidateAction>,
) {
    let CandidateContext { b, uid, a, side, my_zoc, foes, min_foe_d_pre, .. } = *ctx;

    // 6. Rotation / Barbarian Fury (per-slot concrete binding!), BGP Feint (kind=84), Cover Ally, Footwork
    let (rot_slots, n_rot_slots) = a.matching_skill_slot_indices(&[SSID_ROTATION]);
    if !a.is_airborne() && !a.is_rooted() && (n_rot_slots > 0 || ((a.skills & SK_ROTATION) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0)) {
        let iter_n = if n_rot_slots > 0 { n_rot_slots } else { 1 };
        for k in 0..iter_n {
            let slot_opt = if n_rot_slots > 0 { Some(rot_slots[k]) } else { None };
            if let Some(si) = slot_opt {
                if a.is_live_slot_idx_root_unusable(si) { continue; }
            }
            let (rot_ap_c, rot_fat_c) = match slot_opt {
                Some(si) => a.slot_ap_fat_by_idx(si),
                None => a.slot_ap_fat(SSID_ROTATION, 4, 25),
            };
            if a.ap >= rot_ap_c && a.can_afford_skill_fat(rot_fat_c) {
                let mut items: Vec<(f32, i16, i16, bool)> = Vec::new();
                let can_two_hop_rot = a.has_shield()
                    && !a.is_ranged()
                    && !a.is_chief()
                    && my_zoc == 0
                    && a.hp_pct() >= 0.65
                    && a.ap >= rot_ap_c * 2
                    && a.can_afford_skill_fat(rot_fat_c * 2);
                for au in 0..b.n_actors {
                    if au == uid || !b.is_root_skill_target_ok(uid, slot_opt, SSID_ROTATION, au) { continue; }
                    let al = &b.actors[au];
                    if al.is_airborne() || !crate::policy::execution::rotation_pair_ok(b, uid, au) { continue; }
                    let az = zoc_count_at(b, al.tile, side);
                    if (ctx.is_unpruned_audit || b.has_own_ai(uid) && !b.is_mirror && (my_zoc>0 || az>0))
                        && a.last_rot_partner_uid!=au as i16 && al.last_rot_partner_uid!=uid as i16 {
                        // Native agents may rotate to relieve a frontliner or
                        // bring a fresh fighter forward without a rescue emergency.
                        let score=if my_zoc==0 && az>0 && a.ap-rot_ap_c>=i16::from(a.pri_ap) && !a.is_ranged(){72}else{42};
                        push_cand_dedup(alts,CandidateAction::with_slot(14,slot_opt.map_or(-1,|i|i as i8),al.tile,au as i16,score));
                    }
                    let proactive_ranged_extract = !a.is_ranged()
                        && !a.is_chief()
                        && my_zoc == 0
                        && a.hp_pct() >= 0.70
                        && (a.body_arm as i32 + a.head_arm as i32) >= 150
                        && az >= 1
                        && (al.is_ranged() || al.is_chief());
                    let cracked_armor_rescue = az >= 1
                        && (al.body_arm <= 35
                            || (al.body_arm_max > 0 && (al.body_arm as f32) < 0.25 * (al.body_arm_max as f32)))
                        && al.hp_pct() < 0.65
                        && my_zoc == 0
                        && a.hp_pct() >= 0.72
                        && (a.body_arm as i32) >= 110
                        && (az >= 2 || !al.has_shield());
                    let true_emergency = proactive_ranged_extract
                        || cracked_armor_rescue
                        || (az >= 1 && (
                            al.is_chief()
                            || al.is_ranged()
                            || al.hp_pct() < 0.42
                            || (!al.has_shield() && al.hp_pct() < 0.52
                                && (az >= 2 || (al.body_arm_max > 0 && (al.body_arm as f32) < 0.35 * (al.body_arm_max as f32))))
                        ));
                    let rescue_need = true_emergency || (az >= 1 && (al.hp_pct() < 0.48 || (az >= 2 && al.hp_pct() < 0.55)));
                    let pri_self_r = AttackProfile::primary_of(&a);
                    let self_wants_0zoc = a.is_ranged()
                        || a.is_chief()
                        || (!a.has_shield() && pri_self_r.max_r >= 2 && (a.hp_pct() < 0.65 || my_zoc >= 2));
                    let al_can_take_zoc = al.has_shield()
                        || al.ideal_range <= 1
                        || ((a.is_ranged() || a.is_chief())
                            && al.hp_pct() >= 0.75
                            && al.body_arm >= 210
                            && (al.body_arm as i32 + al.head_arm as i32) >= 380);
                    let self_escape_rot = self_wants_0zoc
                        && my_zoc >= 1
                        && az == 0
                        && !al.is_ranged()
                        && !al.is_chief()
                        && al_can_take_zoc
                        && al.hp_pct() >= 0.55
                        && (al.effects & (EFF_SHIELDWALL | EFF_SPEARWALL)) == 0;
                    // Multi-hop 2-Rotation relay: a healthy 0-ZoC shieldman with AP+Fat for 2 Rotations
                    // may swap with a 0-ZoC intermediate ally to reach and immediately pull a critically endangered HVT!
                    let mut two_hop_relay_score = 0.0f32;
                    if can_two_hop_rot
                        && !rescue_need
                        && !self_escape_rot
                        && az == 0
                        && a.last_rot_partner_uid != au as i16
                        && !b.is_root_turn_prev_tile(uid, al.tile)
                        && (al.effects & (EFF_SHIELDWALL | EFF_SPEARWALL)) == 0
                    {
                        let mid_tile = al.tile;
                        let mid_lvl = b.map.levels[mid_tile as usize];
                        for hu in 0..b.n_actors {
                            if hu == uid || hu == au {
                                continue;
                            }
                            let h = &b.actors[hu];
                            if !h.alive() || h.side != side || h.tile < 0 || h.is_rooted() || h.is_stunned()
                                || h.is_immobile_mortar() || (h.effects & EFF_UNHOLD_RACIAL) != 0
                            {
                                continue;
                            }
                            if b.map.tile_dist(mid_tile, h.tile) != 1
                                || (mid_lvl - b.map.levels[h.tile as usize]).abs() > 1
                            {
                                continue;
                            }
                            let hz = zoc_count_at(b, h.tile, side);
                            let h_crit_hvt = hz >= 1
                                && (h.is_chief()
                                    || h.is_ranged()
                                    || h.hp_pct() < 0.38
                                    || (h.body_arm <= 35 && h.hp_pct() < 0.52));
                            if !h_crit_hvt {
                                continue;
                            }
                            // Only relay if `h` survives on `mid_tile` (Hop 2 drops threat meaningfully and isn't lethal)
                            // and `h` does not already have an adjacent unacted 0-ZoC shield rescuer.
                            let (h_dmg_before, _) = crate::policy::estimate_post_swap_incoming_threat_rs(b, hu, h.tile, uid, mid_tile, foes);
                            let (h_dmg_after, h_zoc_after) = crate::policy::estimate_post_swap_incoming_threat_rs(b, hu, mid_tile, uid, h.tile, foes);
                            let (s_dmg_front, _) = crate::policy::estimate_post_swap_incoming_threat_rs(b, uid, h.tile, hu, mid_tile, foes);
                            if h_zoc_after == 0
                                && h_dmg_after < (h.hp as f32) * 0.80
                                && h_dmg_after + 2.0 < h_dmg_before * 0.78
                                && (h.is_chief() || s_dmg_front < (a.hp as f32) * 0.85)
                            {
                                let relay_s = 78.0
                                    + (1.0 - h.hp_pct()) * 65.0
                                    + if h.is_chief() { 45.0 } else if h.is_ranged() { 30.0 } else { 0.0 };
                                if relay_s > two_hop_relay_score {
                                    two_hop_relay_score = relay_s;
                                }
                            }
                        }
                    }
                    if two_hop_relay_score > 0.0 {
                        items.push((two_hop_relay_score, al.tile, au as i16, true));
                        continue;
                    }
                    let cheap_swap = rot_ap_c <= 2 && (az >= 1 || my_zoc >= 1);
                    if rescue_need || self_escape_rot || cheap_swap {
                        if crate::policy::is_futile_or_sacrificial_rotation_rs(
                            b,
                            uid,
                            au,
                            rot_ap_c,
                            rot_fat_c,
                            self_escape_rot,
                            foes,
                        ) {
                            continue;
                        }
                        if !true_emergency && !self_escape_rot && my_zoc == 0 {
                            let pri_rot = AttackProfile::primary_of(&a);
                            if can_walk_and_match_rotation_swings(b, uid, au, &pri_rot, rot_ap_c) {
                                continue;
                            }
                        }
                        let s = (1.0 - al.hp_pct()) * 90.0 + (az as f32) * 18.0
                            + if al.is_chief() { 50.0 } else if al.is_ranged() { 35.0 } else { 0.0 }
                            + if proactive_ranged_extract { 20.0 } else { 0.0 }
                            + if cracked_armor_rescue { 28.0 } else { 0.0 }
                            + if self_escape_rot { 72.0 + (my_zoc as f32) * 15.0 } else { 0.0 }
                            + if cheap_swap { 20.0 } else { 0.0 };
                        items.push((s, al.tile, au as i16, true_emergency || self_escape_rot));
                    }
                }
                items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.2.cmp(&y.2)));
                let rot_slot = slot_opt.map_or(-1, |i| i as i8);
                for (idx, &(_, dt, au, is_hi)) in items.iter().take(2).enumerate() {
                    let prio_q: i16 = if idx == 0 && is_hi { 96 } else { 95 - (idx as i16) * 9 };
                    push_cand_dedup(alts, CandidateAction::with_slot(14, rot_slot, dt, au, prio_q));
                }
            }
        }
    }
    // 6b. Gen 88 (#42): Standalone BGP Feint (`kind=84`, 3/15, r=1..2, strictly friendly beast at BOTH d=1 & d=2!)
    if !a.is_airborne() && (a.tac_abil_mask & TAC_BGP_FEINT) != 0 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_BGP_FEINT) {
        let f_slot_opt = a.find_skill_slot_idx(SSID_BGP_FEINT);
        let (f_ap_c, f_fat_c) = a.slot_ap_fat(SSID_BGP_FEINT, 3, 15);
        let (f_rmin_c, f_rmax_c) = a.slot_range(SSID_BGP_FEINT, 1, 2);
        if a.ap >= f_ap_c && a.can_afford_skill_fat(f_fat_c) {
            let mut f_items: Vec<(f32, i16, i16)> = Vec::new();
            for au in 0..b.n_actors {
                if au == uid || !b.is_root_skill_target_ok(uid, f_slot_opt, SSID_BGP_FEINT, au) { continue; }
                let al = &b.actors[au];
                let is_beast = al.side == side && (al.perks2 & PERK2_FRIENDLY_BEAST) != 0;
                if !al.alive() || !is_beast || al.tile < 0 || al.is_airborne() || al.is_rooted() || al.is_stunned()
                    || al.is_immobile_mortar() || (al.effects & EFF_UNHOLD_RACIAL) != 0
                {
                    continue;
                }
                let d = b.map.tile_dist(a.tile, al.tile);
                if d < f_rmin_c || d > f_rmax_c || (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() > 1 {
                    continue;
                }
                let az = zoc_count_at(b, al.tile, side);
                if az >= 1 || my_zoc >= 1 || min_foe_d_pre <= 3 {
                    let s = 45.0 + (az as f32) * 18.0 + (my_zoc as f32) * 16.0 + (1.0 - al.hp_pct()) * 40.0;
                    f_items.push((s, al.tile, au as i16));
                }
            }
            f_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.2.cmp(&y.2)));
            let f_slot = f_slot_opt.map_or(-1, |i| i as i8);
            for (idx, &(_, dt, au)) in f_items.iter().take(2).enumerate() {
                push_cand_dedup(alts, CandidateAction::with_slot(BGP_FEINT_KIND, f_slot, dt, au, 94 - (idx as i16) * 8));
            }
        }
    }
    // 6c. Gen 88 (#72): Reforged Dynamic Duo Shuffle (`DYNAMIC_DUO_SHUFFLE_KIND = 90`, 1/turn, partner only) & Select Partner (`91`, 0 AP)
    if (a.tac_abil_mask & TAC_DYNAMIC_DUO_SHUFFLE) != 0
        && a.duo_shuffle_spent == 0
        && a.duo_partner_uid >= 0
        && (a.duo_partner_uid as usize) < b.n_actors
        && !a.is_rooted()
        && !a.is_live_slot_root_unusable(SSID_DYNAMIC_DUO_SHUFFLE)
    {
        let sh_slot = a.find_skill_slot_idx(SSID_DYNAMIC_DUO_SHUFFLE).map_or(-1, |i| i as i8);
        let au = a.duo_partner_uid as usize;
        let al = &b.actors[au];
        if al.alive()
            && al.side == side
            && al.tile >= 0
            && !al.is_rooted()
            && !al.is_stunned()
            && !al.is_immobile_mortar()
            && (al.effects & EFF_UNHOLD_RACIAL) == 0
            && b.map.tile_dist(a.tile, al.tile) == 1
            && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 1
        {
            let (step_ap, step_fat) = a.step_ap_fat(b.map.movement_key(a.tile as usize), 0);
            let (sh_ap, sh_fat) = if a.tiles_moved == 0 {
                a.slot_ap_fat(SSID_DYNAMIC_DUO_SHUFFLE, step_ap + 1, if a.uses_fatigue() { step_fat + 2 } else { 0 })
            } else {
                a.adjust_dynamic_skill_ap_fat(None, SSID_DYNAMIC_DUO_SHUFFLE, step_ap + 1, if a.uses_fatigue() { step_fat + 2 } else { 0 })
            };
            if a.ap >= sh_ap && a.can_afford_skill_fat(sh_fat) {
                push_cand_dedup(
                    alts,
                    CandidateAction::with_slot(DYNAMIC_DUO_SHUFFLE_KIND, sh_slot, al.tile, au as i16, 88),
                );
            }
        }
    }
    if (a.tac_abil_mask & TAC_DYNAMIC_DUO_SELECT) != 0
        && a.duo_partner_uid < 0
        && !a.is_live_slot_root_unusable(SSID_DYNAMIC_DUO_SELECT)
    {
        let ds_slot_opt = a.find_skill_slot_idx(SSID_DYNAMIC_DUO_SELECT);
        let mut duo_items: Vec<(f32, i16, i16)> = Vec::new();
        for au in 0..b.n_actors {
            if au == uid || !b.is_root_skill_target_ok(uid, ds_slot_opt, SSID_DYNAMIC_DUO_SELECT, au) {
                continue;
            }
            let al = &b.actors[au];
            if al.alive()
                && al.side == side
                && al.faction == a.faction
                && !al.non_combatant()
                && !al.is_summon()
                && al.tile >= 0
                && al.duo_partner_uid < 0
                && (al.perks2 & PERK2_DYNAMIC_DUO) == 0
            {
                let d = b.map.tile_dist(a.tile, al.tile);
                let sc = 60.0 - (d as f32) * 6.0 + if !al.is_ranged() { 18.0 } else { 0.0 } + al.hp_pct() * 12.0;
                duo_items.push((sc, al.tile, au as i16));
            }
        }
        duo_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.2.cmp(&y.2)));
        let ds_slot = ds_slot_opt.map_or(-1, |i| i as i8);
        for (idx, &(_, dt, au)) in duo_items.iter().take(2).enumerate() {
            push_cand_dedup(
                alts,
                CandidateAction::with_slot(DYNAMIC_DUO_SELECT_KIND, ds_slot, dt, au, 89 - (idx as i16) * 6),
            );
        }
    }
    let cov_slot_opt = a.find_skill_slot_idx(SSID_COVER_ALLY);
    let (cov_ap_c, cov_fat_c) = a.slot_ap_fat(SSID_COVER_ALLY, 4, 20);
    if !a.is_airborne() && (a.skills & SK_COVER_ALLY) != 0 && a.has_shield() && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_COVER_ALLY)
        && a.effects2 & EFF2_COVERING_ALLY == 0 && !a.is_stunned()
        && (ctx.is_unpruned_audit || a.hp_pct() >= 0.55) && a.ap >= cov_ap_c
        && a.can_afford_skill_fat(cov_fat_c)
    {
        let mut items: Vec<(f32, i16, i16)> = Vec::new();
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if !b.is_root_skill_target_ok(uid, cov_slot_opt, SSID_COVER_ALLY, au) { continue; }
                let al = &b.actors[au];
                if al.alive_on_map() && !al.is_airborne() && al.side == side && !al.is_rooted() && !al.is_stunned()
                    && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 1
                    && (al.effects & EFF_COVERED_BY_ALLY) == 0 && al.effects2 & EFF2_COVERING_ALLY == 0
                {
                    let az = zoc_count_at(b, al.tile, side);
                    let arm_cracked = al.body_arm_max > 0 && (al.body_arm as f32) < 0.35 * (al.body_arm_max as f32);
                    let qual = al.is_chief() || al.is_ranged()
                        || (!al.has_shield() && (al.hp_pct() <= 0.40 || (arm_cracked && al.hp_pct() <= 0.55)))
                        || (al.has_shield() && al.hp_pct() <= 0.28 && az >= 2);
                    let native = !b.is_mirror && (a.side == 1) != a.enemy_reply && my_zoc > 0
                        && al.morale != MORALE_FLEEING && al.skills & SK_FOOTWORK == 0;
                    if ctx.is_unpruned_audit || az >= 1 && (native || qual && can_ally_escape_under_cover(b, au)) {
                        let s = (1.0 - al.hp_pct()) * 85.0
                            + (az as f32) * 16.0
                            + if al.is_chief() || al.is_ranged() { 55.0 } else { 0.0 }
                            + if !al.has_shield() && (arm_cracked || al.hp_pct() <= 0.55) { 45.0 } else { 0.0 }
                            + if al.has_shield() && al.hp_pct() <= 0.28 { 40.0 } else { 0.0 };
                        items.push((s, al.tile, au as i16));
                    }
                }
            }
        }
        items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.2.cmp(&y.2)));
        let cov_slot = cov_slot_opt.map_or(-1, |i| i as i8);
        for (idx, &(_, dt, au)) in items.iter().take(if ctx.is_unpruned_audit {usize::MAX} else {2}).enumerate() {
            push_cand_dedup(alts, CandidateAction::with_slot(18, cov_slot, dt, au, 88 - (idx as i16) * 8));
        }
    }
    let fw_slot = a.find_skill_slot_idx(SSID_FOOTWORK).map_or(-1, |i| i as i8);
    let (fw_ap_c, fw_fat_c) = a.slot_ap_fat(SSID_FOOTWORK, 3, 20);
    if !a.is_airborne() && (a.skills & SK_FOOTWORK) != 0 && my_zoc >= 1 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_FOOTWORK)
        && melee_1tile_needs_footwork_escape(&a, my_zoc)
        && a.ap >= fw_ap_c && a.can_afford_skill_fat(fw_fat_c)
    {
        let mut items: Vec<(f32, i16)> = Vec::new();
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                && zoc_count_at(b, nb, side) == 0
            {
                let mut min_ed = 99i32;
                for &fi in foes { min_ed = min_ed.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                let s = (min_ed as f32) * 12.0 + (b.map.levels[nb as usize] as f32) * 8.0;
                items.push((s, nb));
            }
        }
        let bp = if a.is_ranged() || a.hp_pct() < 0.55 { 93 } else { 74 };
        push_top_tiles_slot(alts, &mut items, 2, 19, fw_slot, bp, 8);
    }
}

pub(super) fn add_wait_and_stances(
    ctx: &CandidateContext<'_>,
    alts: &mut Vec<CandidateAction>,
    min_foe_d: i32,
) {
    let CandidateContext { b, uid, a, side, my_zoc, foes, has_unacted_melee_2_4, engaged_allies_pre, is_wide_enum, .. } = *ctx;

    if a.can_second_wind_wait() && b.may_defer(uid) {
        push_cand_dedup(alts, CandidateAction::new(1, a.tile, -1, 94));
    } else if is_wide_enum && a.ap == 1 && crate::policy::necromancy::pending_ap_support(b, uid) {
        push_cand_dedup(alts, CandidateAction::new(1, a.tile, -1, 76));
    } else if a.ap >= 2 && b.may_defer(uid)
        && (is_wide_enum || a.decisive_stacks == 0)
    {
        let mut allow_wait = false;
        let mut suppress_wide_wait_crest = false;
        let mut wait_prio: i16 = 76;
        if my_zoc == 0 {
            let pri_w = AttackProfile::primary_of(&a);
            let is_unsh_reach2_w = !a.has_shield() && !a.is_ranged() && !a.is_chief() && pri_w.max_r >= 2;
            let is_unsh_melee1_w = !a.has_shield()
                && !a.is_ranged()
                && !a.is_chief()
                && pri_w.max_r == 1
                && (a.perks & PERK_LONE_WOLF) == 0;
            if a.is_ranged() || (a.flags2 & FL2_HAS_FIREARM) != 0 {
                // Ranged / Thrower / Handgonne waiting for enemies to enter sweet-spot range or cluster
                // Never Wait with an unloaded Crossbow when Reload is immediately affordable!
                let unloaded_xbow_can_rl = (a.flags & FL_IS_XBOW) != 0
                    && (a.flags & FL_IS_LOADED) == 0
                    && (a.skills & SK_RELOAD) != 0
                    && a.ammo > 0
                    && a.ap >= a.bolt_reload_cost().0;
                if !unloaded_xbow_can_rl && min_foe_d >= 2 && (b.round <= 3 || (a.flags & FL_IS_THROW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0) {
                    allow_wait = true;
                    let r1_screened_out_of_rng = b.round == 1
                        && min_foe_d > pri_w.max_r
                        && (0..b.n_actors).any(|j| {
                            if j == uid { return false; }
                            let al = &b.actors[j];
                            al.alive()
                                && !al.non_combatant()
                                && al.side == side
                                && !al.is_summon()
                                && !al.is_ranged()
                                && !al.is_chief()
                                && al.tile >= 0
                                && foes.iter().any(|&fi| b.map.tile_dist(al.tile, b.actors[fi].tile) < min_foe_d)
                        });
                    wait_prio = if (a.flags2 & FL2_HAS_FIREARM) != 0 || (a.flags & FL_IS_THROW) != 0 || r1_screened_out_of_rng {
                        83
                    } else {
                        75
                    };
                }
            } else if is_unsh_reach2_w && min_foe_d >= 3 {
                let mut sync_wait = has_unacted_melee_2_4;
                let mut has_unacted_front1_near_w = false;
                for j in 0..b.n_actors {
                    if j == uid { continue; }
                    let al = &b.actors[j];
                    if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon()
                        && !al.is_ranged() && !al.is_chief()
                        && al.is_turn_done == 0 && al.ap >= 4 && !al.is_stunned()
                        && al.tile >= 0 && b.map.tile_dist(a.tile, al.tile) <= 4
                    {
                        if al.has_shield() {
                            sync_wait = true;
                            has_unacted_front1_near_w = true;
                            break;
                        } else if AttackProfile::primary_of(al).max_r <= 1 {
                            has_unacted_front1_near_w = true;
                        }
                    }
                }
                let max_steps_r2 = ((a.ap - pri_w.ap_cost).max(0) / 2) as i32;
                let can_melee_strike_now_r2 = min_foe_d <= pri_w.max_r + max_steps_r2;
                if sync_wait || (b.round == 1 && !can_melee_strike_now_r2 && has_unacted_front1_near_w) || b.round >= 2 || min_foe_d <= 7 {
                    allow_wait = true;
                    wait_prio = if sync_wait {
                        89
                    } else if b.round == 1 && !can_melee_strike_now_r2 && has_unacted_front1_near_w {
                        88
                    } else {
                        78
                    };
                }
            } else if is_unsh_melee1_w && b.round == 1 && min_foe_d >= 2 {
                // Unshielded 1-tile melee striker (e.g. 2H Greatsword or Nimble 1H Warhammer) in Round 1 Phase 1:
                // (1) If zero allies are engaged yet and an unacted Phase-1 allied shieldbearer sits within 4 hexes,
                //     elevate Wait (`94`) EVEN when `can_reach_strike_r1` is true (unless an immediate guaranteed 1-shot kill exists),
                //     so shield tanks advance first and occupy direct contact hexes before fragile 1H/2H strikers step in!
                // (2) Otherwise, elevate Wait (`86`) when no same-turn step_and_attack is yet in range.
                let max_va_steps: i8 = ((a.ap / 2) as i8).clamp(0, 4);
                let min_atk_ap_r1 = pri_w.cost_after_move(&a, max_va_steps).0;
                let max_strike_steps_r1 = ((a.ap - min_atk_ap_r1).max(0) / 2) as i32;
                let can_reach_strike_r1 = min_foe_d <= 1 + max_strike_steps_r1;
                let has_unacted_p1_shield_near = engaged_allies_pre == 0
                    && (a.perks & PERK_LONE_WOLF) == 0
                    && (0..b.n_actors).any(|j| {
                        if j == uid { return false; }
                        let al = &b.actors[j];
                        al.alive()
                            && !al.non_combatant()
                            && al.side == side
                            && al.has_shield()
                            && !al.is_ranged()
                            && !al.is_chief()
                            && al.is_turn_done == 0
                            && al.wait_spent == 0
                            && al.ap >= 6
                            && !al.is_stunned()
                            && !al.is_rooted()
                            && al.tile >= 0
                            && b.map.tile_dist(a.tile, al.tile) <= 4
                    });
                let has_imm_r1_kill = has_unacted_p1_shield_near && can_reach_strike_r1 && foes.iter().any(|&fi| {
                    let fe = &b.actors[fi];
                    fe.alive()
                        && fe.tile >= 0
                        && fe.morale != MORALE_FLEEING
                        && b.map.tile_dist(a.tile, fe.tile) <= 1 + max_strike_steps_r1
                        && (fe.hp <= 25 || (fe.body_arm <= 30 && fe.hp_pct() <= 0.40))
                });
                let mut sync_wait_m1 = !can_reach_strike_r1 && has_unacted_melee_2_4;
                if !can_reach_strike_r1 && !sync_wait_m1 && min_foe_d <= 6 {
                    for j in 0..b.n_actors {
                        if j == uid { continue; }
                        let al = &b.actors[j];
                        if al.alive()
                            && !al.non_combatant()
                            && al.side == side
                            && !al.is_ranged()
                            && !al.is_chief()
                            && al.is_turn_done == 0
                            && al.ap >= 4
                            && !al.is_stunned()
                            && al.tile >= 0
                            && b.map.tile_dist(a.tile, al.tile) <= 4
                        {
                            sync_wait_m1 = true;
                            break;
                        }
                    }
                }
                allow_wait = true;
                wait_prio = if has_unacted_p1_shield_near && !has_imm_r1_kill {
                    94
                } else if sync_wait_m1 {
                    86
                } else {
                    78
                };
            } else if min_foe_d >= 2 && (b.round >= 2 || min_foe_d <= 7) {
                allow_wait = true;
                wait_prio = 78;
            }
            if !a.is_ranged() && !a.is_chief() && min_foe_d <= pri_w.max_r + 2
                && crate::policy::can_zero_risk_surround_wait_rs(b, uid, a.tile, a.ap, foes)
            {
                allow_wait = true;
                wait_prio = wait_prio.max(91);
            }
            let has_pre_spw_yield_u = crate::policy::has_pre_spearwall_yield_ally(b, uid, foes);
            if has_pre_spw_yield_u {
                allow_wait = true;
                wait_prio = wait_prio.max(90);
            }
            let n_active_foes_w = foes
                .iter()
                .filter(|&&fi| b.actors[fi].morale != MORALE_FLEEING)
                .count();
            let standing_in_fire_u = a.exposed_to_tile_fire()
                && a.tile >= 0
                && b.fire_tile_turns[a.tile as usize] > 0;
            let seize_imminent_crest_no_wait = !has_pre_spw_yield_u
                && !standing_in_fire_u
                && b.round <= 2
                && a.wait_spent == 0
                && crate::policy::can_seize_imminent_contested_crest_ev_rs(
                    b,
                    uid,
                    foes,
                    n_active_foes_w,
                    true,
                );
            let is_main_shield_tank_u = a.has_shield()
                && !a.is_ranged()
                && !a.is_chief()
                && (a.effective_mdef(0) >= 24
                    || (a.effective_mdef(0) >= 22 && (a.body_arm as i32 + a.head_arm as i32) >= 220))
                && a.hp_pct() >= 0.72;
            if seize_imminent_crest_no_wait {
                allow_wait = false;
                suppress_wide_wait_crest = true;
            } else {
                let can_seize_crest_any_u = !has_pre_spw_yield_u
                    && !standing_in_fire_u
                    && b.round <= 2
                    && a.wait_spent == 0
                    && crate::policy::can_seize_imminent_contested_crest_ev_rs(
                        b,
                        uid,
                        foes,
                        n_active_foes_w,
                        false,
                    );
                let suppress_tank_lag_wait_u = can_seize_crest_any_u
                    || (b.round == 1
                        && a.wait_spent == 0
                        && is_main_shield_tank_u
                        && (min_foe_d <= 5 || engaged_allies_pre >= 1)
                        && !has_pre_spw_yield_u
                        && (0..b.n_actors).any(|j| {
                            if j == uid {
                                return false;
                            }
                            let al = &b.actors[j];
                            al.alive()
                                && !al.non_combatant()
                                && al.side == side
                                && !al.has_shield()
                                && !al.is_ranged()
                                && !al.is_chief()
                                && al.tile >= 0
                                && b.map.tile_dist(a.tile, al.tile) <= 3
                                && (al.wait_spent != 0 || al.init > a.init + 10)
                        }));
                if suppress_tank_lag_wait_u {
                    wait_prio = wait_prio.min(68);
                }
            }
        } else if !a.is_ranged() {
            // Check whether adjacent melee targets are blocked by active enemy Riposte at low hit chance
            let pri_rip_chk = AttackProfile::primary_of(&a);
            let mut any_rip_veto_w = false;
            let mut any_safe_melee_w = false;
            if a.disarm_turns == 0 {
                for &fi in foes {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs();
                    if d >= pri_rip_chk.min_r && d <= pri_rip_chk.max_r && dl <= 1 {
                        if riposte_counter_risk_rs(b, uid, fi, a.tile, &pri_rip_chk).0 {
                            any_rip_veto_w = true;
                        } else {
                            any_safe_melee_w = true;
                        }
                    }
                }
            }
            if any_rip_veto_w && !any_safe_melee_w {
                allow_wait = true;
                wait_prio = 93;
            } else if crate::policy::can_zero_risk_surround_wait_rs(b, uid, a.tile, a.ap, foes) {
                allow_wait = true;
                wait_prio = 95;
            } else if my_zoc == 1 || a.hp_pct() >= 0.70 {
                // Engaged melee waiting for an unacted teammate within 3 hexes to shred armor, finish, CC, or build surround!
                for j in 0..b.n_actors {
                    if j == uid { continue; }
                    let al = &b.actors[j];
                    if al.alive() && !al.non_combatant() && al.side == side && al.is_turn_done == 0 && al.ap >= 4 && !al.is_stunned() {
                        if b.map.tile_dist(al.tile, a.tile) <= 3 {
                            allow_wait = true;
                            wait_prio = 77;
                            break;
                        }
                    }
                }
            }
        }
        if allow_wait {
            push_cand_dedup(alts, CandidateAction::new(1, a.tile, -1, wait_prio));
        } else if is_wide_enum && !suppress_wide_wait_crest {
            push_cand_dedup(alts, CandidateAction::new(1, a.tile, -1, 24));
        }
        if my_zoc == 0 && a.rot_rescued_round != 0 && a.rot_rescued_round == b.round && min_foe_d >= 2 {
            push_cand_dedup(alts, CandidateAction::new(HOLD_PASS_KIND, a.tile, -1, 86));
        }
    } else if a.wait_spent != 0 && my_zoc == 0 {
        // Gen 86 P0 #2: Explicit Phase-2 Hold/Pass candidate (`kind=57`) so Plan B can hold position cleanly
        // without abusing Spearwall/Shieldwall as an expensive brake!
        let rescued_hold_p = if a.rot_rescued_round != 0 && a.rot_rescued_round == b.round && min_foe_d >= 2 {
            Some(88)
        } else {
            None
        };
        let mut hold_prio: Option<i16> = rescued_hold_p.or(if min_foe_d >= 2 { Some(76) } else { None });
        let on_hg_r1_p2 = b.round == 1
            && !a.is_ranged()
            && !a.is_chief()
            && b.map.levels[a.tile as usize] > 0
            && (!a.exposed_to_tile_fire() || b.fire_tile_turns[a.tile as usize] == 0);
        if on_hg_r1_p2 {
            let pri_hp = AttackProfile::primary_of(&a);
            let mut all_reach_heavy_lower_sh = true;
            if !pri_hp.is_ranged && a.disarm_turns == 0 && a.ap >= pri_hp.ap_cost {
                let a_lvl_hp = b.map.levels[a.tile as usize];
                let rg_hp = if !a.is_rooted() {
                    Some(compute_reachable(b, uid, a.ap))
                } else {
                    None
                };
                for &fi in foes {
                    let fe = &b.actors[fi];
                    if fe.morale == MORALE_FLEEING || fe.tile < 0 {
                        continue;
                    }
                    let mut reachable_1turn = false;
                    let (ap0, fat0) = pri_hp.cost_after_move(&a, 0);
                    if a.ap >= ap0 && a.can_afford_skill_fat(fat0) {
                        let d0 = b.map.tile_dist(a.tile, fe.tile);
                        if d0 >= pri_hp.min_r
                            && d0 <= pri_hp.max_r
                            && (a_lvl_hp - b.map.levels[fe.tile as usize]).abs() <= 1
                        {
                            reachable_1turn = true;
                        }
                    }
                    if !reachable_1turn {
                        if let Some(ref rg) = rg_hp {
                            for ri in 0..rg.n_reach {
                                let t = rg.reachable[ri];
                                let tu = t as usize;
                                let (ap_need, fat_need) = pri_hp.cost_after_move(&a, rg.best_steps[tu]);
                                if a.ap - a.net_move_ap(rg.best_ap[tu], rg.best_steps[tu]) < ap_need
                                    || !a.can_afford_skill_fat(a.actor_move_fatigue(rg.best_fat[tu]) + fat_need)
                                {
                                    continue;
                                }
                                if !a.has_shield() && zoc_count_at(b, t, side) > 2 {
                                    continue;
                                }
                                let dt = b.map.tile_dist(t, fe.tile);
                                if dt >= pri_hp.min_r
                                    && dt <= pri_hp.max_r
                                    && (b.map.levels[tu] - b.map.levels[fe.tile as usize]).abs() <= 1
                                {
                                    reachable_1turn = true;
                                    break;
                                }
                            }
                        }
                    }
                    if reachable_1turn {
                        let heavy_lower_sh = !fe.is_ranged()
                            && zoc_count_at(b, fe.tile, fe.side) == 0
                            && b.map.levels[fe.tile as usize] < a_lvl_hp
                            && (fe.body_arm as i32 + fe.head_arm as i32) >= 220
                            && fe.has_shield();
                        if !heavy_lower_sh {
                            all_reach_heavy_lower_sh = false;
                            break;
                        }
                    }
                }
            }
            if all_reach_heavy_lower_sh {
                hold_prio = Some(hold_prio.map_or(78, |p| p.max(78)));
            }
        }
        if let Some(hp) = hold_prio {
            push_cand_dedup(alts, CandidateAction::new(HOLD_PASS_KIND, a.tile, -1, hp));
        }
    }
    // Unlock in-ZoC Hold/Pass (`kind=57`) when every reachable melee target is an unsafe Riposte trap!
    if my_zoc >= 1 && !a.is_ranged() && a.disarm_turns == 0 {
        let pri_hp_chk = AttackProfile::primary_of(&a);
        let mut any_rip_veto_hp = false;
        let mut any_safe_melee_hp = false;
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let dl = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs();
            if d >= pri_hp_chk.min_r && d <= pri_hp_chk.max_r && dl <= 1 {
                if riposte_counter_risk_rs(b, uid, fi, a.tile, &pri_hp_chk).0 {
                    any_rip_veto_hp = true;
                } else {
                    any_safe_melee_hp = true;
                }
            }
        }
        if any_rip_veto_hp && !any_safe_melee_hp {
            let hp_prio = if a.wait_spent != 0 { 93 } else { 85 };
            push_cand_dedup(alts, CandidateAction::new(HOLD_PASS_KIND, a.tile, -1, hp_prio));
        }
    }
    // 7b. Gen 82 Expanded Tactical Action Pool (`38..45`: per-slot concrete binding!)
    if a.disarm_turns == 0 {
        // 38. 3-tile dist-1 melee arc (`swing` / `rf_cleaving_swing` / `shatter` / `sweep`, zero friendly fire)
        let (sw_slots, n_sw_slots) = a.matching_skill_slot_indices(&[SSID_AOE_SWEEP]);
        let sw_legacy = n_sw_slots == 0 && (a.skills & SK_AOE_SWEEP) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0;
        if !a.is_ranged() && (n_sw_slots > 0 || sw_legacy) {
            let iter_n = if n_sw_slots > 0 { n_sw_slots } else { 1 };
            let min_hits: usize = if is_wide_enum { 1 } else { 2 };
            let cap_aoe = if is_wide_enum { 6 } else { 2 };
            for k in 0..iter_n {
                let slot_opt = if n_sw_slots > 0 { Some(sw_slots[k]) } else { None };
                if let Some(si) = slot_opt {
                    if a.is_live_slot_idx_root_unusable(si) { continue; }
                }
                let (aoe_sw_ap, aoe_sw_fat) = match slot_opt {
                    Some(si) => a.slot_ap_fat_by_idx(si),
                    None => a.slot_ap_fat(SSID_AOE_SWEEP, 6, 28),
                };
                if a.ap >= aoe_sw_ap && a.can_afford_skill_fat(aoe_sw_fat) {
                    let monster = slot_opt.is_some_and(|si| crate::policy::beast_skills::is_sweep(&a, si));
                    let mut sw_items: Vec<(f32, i16, i16, usize)> = Vec::new();
                    for d0 in 0..6 {
                        let aim = b.map.neighbors[a.tile as usize][d0];
                        if aim < 0
                            || b.occ_actor[aim as usize] < 0
                            || (b.map.levels[a.tile as usize] - b.map.levels[aim as usize]).abs() > 1
                        {
                            continue;
                        }
                        let aim_occ = b.occ_actor[aim as usize] as usize;
                        if (monster && (b.actors[aim_occ].side == side || b.actors[aim_occ].non_combatant()))
                            || !a.same_layer(&b.actors[aim_occ]) || !b.is_root_skill_target_ok(uid, slot_opt, SSID_AOE_SWEEP, aim_occ) {
                            continue;
                        }
                        let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                        let (nf_hit, nal_hit, p_foe, tsc) = eval_aoe_tiles_layer(b, side, &arc[..na], Some(a.is_airborne()));
                        if (monster || nal_hit == 0) && nf_hit >= (if monster { 1 } else { min_hits })
                            && !aoe_has_unsafe_riposte_rs(b, uid, &arc[..na], aoe_sw_ap, aoe_sw_fat) {
                            let p_foe = if monster { aim_occ as i16 } else { p_foe };
                            sw_items.push((tsc + (nf_hit as f32) * 35.0, aim, p_foe, nf_hit));
                        }
                    }
                    sw_items.sort_by(|x, y| y.3.cmp(&x.3).then(y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal)).then(x.1.cmp(&y.1)));
                    let s_idx = slot_opt.map_or(-1, |i| i as i8);
                    for (idx, &(_, aim, pf, nfh)) in sw_items.iter().take(cap_aoe).enumerate() {
                        let pq = if nfh >= 2 || monster { 94 - (idx as i16) * 7 } else { 38 - (idx as i16).min(6) };
                        push_cand_dedup(alts, CandidateAction::with_slot(AOE_SWING_KIND, s_idx, aim, pf, pq));
                    }
                }
            }
        }
        // 83. Gen 88 (#34): BGP Devastating Sweep (`actives.bgp_devastating_sweep`: 6/35, shared 3R CD, enemy-only 3-arc + shockwave)
        if b.round > a.devastating_cd_until
            && (a.find_skill_slot(SSID_DEVASTATING_SWEEP).is_some() || (a.perks2 & PERK2_BGP_DEVASTATING_BLOW) != 0)
            && !a.is_live_slot_root_unusable(SSID_DEVASTATING_SWEEP)
            && !a.is_ranged()
        {
            let ds_slot_opt = a.find_skill_slot_idx(SSID_DEVASTATING_SWEEP);
            let ds_slot = ds_slot_opt.map_or(-1, |i| i as i8);
            let (ds_ap, ds_fat) = a.slot_ap_fat(SSID_DEVASTATING_SWEEP, 6, 35);
            if a.ap >= ds_ap && a.can_afford_skill_fat(ds_fat) {
                let mut ds_items: Vec<(f32, i16, i16)> = Vec::new();
                for d0 in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][d0];
                    if aim < 0
                        || b.occ_actor[aim as usize] < 0
                        || (b.map.levels[a.tile as usize] - b.map.levels[aim as usize]).abs() > 1
                    {
                        continue;
                    }
                    let aim_occ = b.occ_actor[aim as usize] as usize;
                    if !a.same_layer(&b.actors[aim_occ]) || !b.is_root_skill_target_ok(uid, ds_slot_opt, SSID_DEVASTATING_SWEEP, aim_occ) {
                        continue;
                    }
                    let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                    let (nf_hit, _nal_hit, p_foe, tsc) = eval_aoe_tiles_layer(b, side, &arc[..na], Some(a.is_airborne()));
                    if nf_hit >= 1 && p_foe >= 0 {
                        ds_items.push((tsc + (nf_hit as f32) * 42.0 + 30.0, aim, p_foe));
                    }
                }
                ds_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
                for (idx, &(_, aim, pf)) in ds_items.iter().take(if is_wide_enum { 6 } else { 2 }).enumerate() {
                    push_cand_dedup(alts, CandidateAction::with_slot(DEVASTATING_SWEEP_KIND, ds_slot, aim, pf, 96 - (idx as i16) * 7));
                }
            }
        }
        // 39. 2-tile melee line (`split` / `rf_cleaving_split` / `split_axe`, zero friendly fire)
        let (sp_slots, n_sp_slots) = a.matching_skill_slot_indices(&[SSID_AOE_SPLIT]);
        if !a.is_ranged() && (n_sp_slots > 0 || ((a.skills & SK_AOE_SPLIT) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0)) {
            let iter_n = if n_sp_slots > 0 { n_sp_slots } else { 1 };
            let min_hits: usize = if is_wide_enum { 1 } else { 2 };
            for k in 0..iter_n {
                let slot_opt = if n_sp_slots > 0 { Some(sp_slots[k]) } else { None };
                if let Some(si) = slot_opt {
                    if a.is_live_slot_idx_root_unusable(si) { continue; }
                }
                let (aoe_sp_ap, aoe_sp_fat) = match slot_opt {
                    Some(si) => a.slot_ap_fat_by_idx(si),
                    None => a.slot_ap_fat(SSID_AOE_SPLIT, 6, 28),
                };
                if a.ap >= aoe_sp_ap && a.can_afford_skill_fat(aoe_sp_fat) {
                    let mut sp_items: Vec<(f32, i16, i16, usize)> = Vec::new();
                    for d0 in 0..6 {
                        let aim = b.map.neighbors[a.tile as usize][d0];
                        if aim < 0 || b.occ_actor[aim as usize] < 0 || (b.map.levels[a.tile as usize] - b.map.levels[aim as usize]).abs() > 1 { continue; }
                        let aim_occ = b.occ_actor[aim as usize] as usize;
                        if !a.same_layer(&b.actors[aim_occ]) || !b.is_root_skill_target_ok(uid, slot_opt, SSID_AOE_SPLIT, aim_occ) { continue; }
                        let (line, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                        let (nf_hit, nal_hit, p_foe, tsc) = eval_aoe_tiles_layer(b, side, &line[..nl], Some(a.is_airborne()));
                        if nal_hit == 0 && nf_hit >= min_hits && !aoe_has_unsafe_riposte_rs(b, uid, &line[..nl], aoe_sp_ap, aoe_sp_fat) {
                            sp_items.push((tsc + 55.0, aim, p_foe, nf_hit));
                        }
                    }
                    sp_items.sort_by(|x, y| y.3.cmp(&x.3).then(y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal)).then(x.1.cmp(&y.1)));
                    let s_idx = slot_opt.map_or(-1, |i| i as i8);
                    for (idx, &(_, aim, pf, nfh)) in sp_items.iter().take(if is_wide_enum { 6 } else { 2 }).enumerate() {
                        let pq = if nfh >= 2 { 93 - (idx as i16) * 7 } else { 38 - (idx as i16).min(6) };
                        push_cand_dedup(alts, CandidateAction::with_slot(AOE_SPLIT_KIND, s_idx, aim, pf, pq));
                    }
                }
            }
        }
        // 40. Dist-2 `reap` 3-hex arc (`SSID_AOE_REAP`, separated from `swing` and `thresh`!)
        let (rp_slots, n_rp_slots) = a.matching_skill_slot_indices(&[SSID_AOE_REAP]);
        let rp_legacy = n_rp_slots == 0 && (a.skills & SK_AOE_THRESH_REAP) != 0 && (a.flags2 & FL2_AOE_IS_REAP) != 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0;
        if !a.is_ranged() && (n_rp_slots > 0 || rp_legacy) {
            let iter_n = if n_rp_slots > 0 { n_rp_slots } else { 1 };
            let min_hits: usize = if is_wide_enum { 1 } else { 2 };
            for k in 0..iter_n {
                let slot_opt = if n_rp_slots > 0 { Some(rp_slots[k]) } else { None };
                if let Some(si) = slot_opt {
                    if a.is_live_slot_idx_root_unusable(si) { continue; }
                }
                let (aoe_rp_ap, aoe_rp_fat) = match slot_opt {
                    Some(si) => a.slot_ap_fat_by_idx(si),
                    None => a.slot_ap_fat(SSID_AOE_REAP, 6, 28),
                };
                if a.ap >= aoe_rp_ap && a.can_afford_skill_fat(aoe_rp_fat) {
                    let mut rp_items: Vec<(f32, i16, i16, usize)> = Vec::new();
                    for &fi in foes {
                        if !a.same_layer(&b.actors[fi]) { continue; }
                        let aim = b.actors[fi].tile;
                        let d = b.map.tile_dist(a.tile, aim);
                        if (1..=2).contains(&d) && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[aim as usize]).abs() <= 1) {
                            let (arc, na) = aoe_reap_or_thresh_tiles(&b.map, a.tile, aim, true);
                            let (nf_hit, nal_hit, p_foe, tsc) = eval_aoe_tiles_layer(b, side, &arc[..na], Some(a.is_airborne()));
                            if nal_hit == 0 && nf_hit >= min_hits {
                                rp_items.push((tsc + (nf_hit as f32) * 36.0, aim, p_foe, nf_hit));
                            }
                        }
                    }
                    rp_items.sort_by(|x, y| y.3.cmp(&x.3).then(y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal)).then(x.1.cmp(&y.1)));
                    let s_idx = slot_opt.map_or(-1, |i| i as i8);
                    for (idx, &(_, aim, pf, nfh)) in rp_items.iter().take(if is_wide_enum { 12 } else { 2 }).enumerate() {
                        let pq = if nfh >= 2 { 95 - (idx as i16) * 7 } else { 38 - (idx as i16).min(6) };
                        push_cand_dedup(alts, CandidateAction::with_slot(AOE_REAP_THRESH_KIND, s_idx, aim, pf, pq));
                    }
                }
            }
        }
        // 94. Dist-1 360-degree `thresh` / `round_swing` ring (`SSID_AOE_THRESH`, separated from `reap` & `swing`!)
        let (th_slots, n_th_slots) = a.matching_skill_slot_indices(&[SSID_AOE_THRESH]);
        let th_legacy = n_th_slots == 0 && (a.skills & SK_AOE_THRESH_REAP) != 0 && (a.flags2 & FL2_AOE_IS_REAP) == 0 && (a.flags2 & FL2_LIVE_SKILLS) == 0;
        if !a.is_ranged() && (n_th_slots > 0 || th_legacy) {
            let iter_n = if n_th_slots > 0 { n_th_slots } else { 1 };
            let min_hits = if is_wide_enum { 1 } else { 2 };
            for k in 0..iter_n {
                let slot_opt = if n_th_slots > 0 { Some(th_slots[k]) } else { None };
                if let Some(si) = slot_opt {
                    if a.is_live_slot_idx_root_unusable(si) { continue; }
                }
                let (aoe_th_ap, aoe_th_fat) = match slot_opt {
                    Some(si) => a.slot_ap_fat_by_idx(si),
                    None => a.slot_ap_fat(SSID_AOE_THRESH, 6, 28),
                };
                if a.ap >= aoe_th_ap && a.can_afford_skill_fat(aoe_th_fat) {
                    let (ring, nr) = aoe_reap_or_thresh_tiles(&b.map, a.tile, a.tile, false);
                    if let Some(i) = crate::policy::geometry::native_ring_target(b,uid,slot_opt,&ring[..nr]) {
                    let slot = slot_opt.map_or(-1, |i| i as i8);
                    push_cand_dedup(alts,CandidateAction::with_slot(AOE_THRESH_KIND,slot,b.actors[i].tile,i as i16,93));
                    continue;
                }
                let (nf_hit, nal_hit, p_foe, _) = eval_aoe_tiles_layer(b, side, &ring[..nr], Some(a.is_airborne()));
                    if nal_hit == 0
                        && nf_hit >= min_hits
                        && p_foe >= 0
                        && !aoe_has_unsafe_riposte_rs(b, uid, &ring[..nr], aoe_th_ap, aoe_th_fat)
                    {
                        let aim = b.actors[p_foe as usize].tile;
                        let s_idx = slot_opt.map_or(-1, |i| i as i8);
                        push_cand_dedup(alts, CandidateAction::with_slot(AOE_THRESH_KIND, s_idx, aim, p_foe, if nf_hit >= 2 { 93 } else { 38 }));
                    }
                }
            }
        }
        // 92. Ranged 7-hex cluster `actives.pale_arrow_rain` (`SSID_PALE_ARROW_RAIN`, 5 AP / 25 Fat, r=2..7, 0.65x)
        if a.has_skill_slot(SSID_PALE_ARROW_RAIN)
            && !a.is_live_slot_root_unusable(SSID_PALE_ARROW_RAIN)
            && my_zoc == 0
            && (a.ammo > 0 || (a.flags & FL_IS_RANGED) == 0)
        {
            let ar_slot = a.find_skill_slot_idx(SSID_PALE_ARROW_RAIN).map_or(-1, |i| i as i8);
            let (ar_ap, ar_fat) = a.slot_ap_fat(SSID_PALE_ARROW_RAIN, 5, 25);
            let (ar_rmin, ar_rmax) = a.slot_range(SSID_PALE_ARROW_RAIN, 2, 7);
            if a.ap >= ar_ap && a.can_afford_skill_fat(ar_fat) {
                let mut ar_items: Vec<(f32, i16, i16, usize)> = Vec::new();
                let min_hits: usize = if is_wide_enum { 1 } else { 2 };
                for &fi in foes {
                    let center = b.actors[fi].tile;
                    let d = b.map.tile_dist(a.tile, center);
                    let dl = ((b.map.levels[a.tile as usize] - b.map.levels[center as usize]) as i32).max(0);
                    if d < ar_rmin || d > ar_rmax + dl || !has_los_actors(b, uid, a.tile, fi, center) {
                        continue;
                    }
                    let mut cluster = [-1i16; 7];
                    cluster[0] = center;
                    let mut nc = 1usize;
                    for dir in 0..6 {
                        let nb = b.map.neighbors[center as usize][dir];
                        if nb >= 0 {
                            cluster[nc] = nb;
                            nc += 1;
                        }
                    }
                    let (nf_hit, nal_hit, p_foe, tsc) = eval_aoe_tiles(b, side, &cluster[..nc]);
                    if nal_hit == 0 && nf_hit >= min_hits {
                        ar_items.push((tsc + (nf_hit as f32) * 38.0, center, p_foe, nf_hit));
                    }
                }
                ar_items.sort_by(|x, y| y.3.cmp(&x.3).then(y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal)).then(x.1.cmp(&y.1)));
                for (idx, &(_, center, pf, nfh)) in ar_items.iter().take(if is_wide_enum { 8 } else { 2 }).enumerate() {
                    let pq = if nfh >= 2 { 94 - (idx as i16) * 7 } else { 38 - (idx as i16).min(6) };
                    push_cand_dedup(alts, CandidateAction::with_slot(PALE_ARROW_RAIN_KIND, ar_slot, center, pf, pq));
                }
            }
        }
        // 41. `fire_handgonne` 6/9-tile cone pre-aim (zero friendly fire; allow 1-target shot in wide root enum!)
        let hg_slot = a.find_skill_slot_idx(SSID_FIRE_HANDGONNE).map_or(-1, |i| i as i8);
        let (hg_ap_c, hg_fat_c) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 4);
        if (a.skills & SK_FIRE_HANDGONNE) != 0 && (a.flags & FL_IS_LOADED) != 0 && my_zoc == 0
            && !a.is_live_slot_root_unusable(SSID_FIRE_HANDGONNE)
            && a.ap >= hg_ap_c
            && a.can_afford_skill_fat(hg_fat_c)
        {
            let has_ta = (a.effects & EFF_TAKE_AIM) != 0;
            let mut hg_items: Vec<(f32, i16, i16, usize)> = Vec::new();
            let min_hits: usize = if is_wide_enum { 1 } else { 2 };
            for d in 0..6 {
                let mid = b.map.neighbors[a.tile as usize][d];
                if mid < 0 { continue; }
                for &aim in &[b.map.neighbors[mid as usize][d], b.map.neighbors[mid as usize][(d + 1) % 6]] {
                    if aim < 0 || b.map.tile_dist(a.tile, aim) != 2 { continue; }
                    let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, aim, has_ta);
                    let aim_air = b.occ_actor[aim as usize] >= 0 && b.actors[b.occ_actor[aim as usize] as usize].is_airborne();
                    let (nf_hit, nal_hit, p_foe, tsc) = eval_aoe_tiles_layer(b, side, &cone[..nc], Some(aim_air));
                    if nal_hit == 0 && nf_hit >= min_hits {
                        hg_items.push((tsc + (nf_hit as f32) * 42.0, aim, p_foe, nf_hit));
                    }
                }
            }
            hg_items.sort_by(|x, y| y.3.cmp(&x.3).then(y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal)).then(x.1.cmp(&y.1)));
            for (idx, &(_, aim, pf, nfh)) in hg_items.iter().take(if is_wide_enum { 6 } else { 2 }).enumerate() {
                let pq = if nfh >= 2 { 97 - (idx as i16) * 7 } else { 42 - (idx as i16).min(6) };
                push_cand_dedup(alts, CandidateAction::with_slot(FIRE_HANDGONNE_KIND, hg_slot, aim, pf, pq));
            }
        }
        // 42. `puncture` armor-bypass strike against heavily armored / Shieldwall living enemies (zero double-discount!)
        let punc_slot_opt = a.find_skill_slot_idx(SSID_PUNCTURE);
        let (punc_ap_c, punc_fat_c) = a.slot_ap_fat(SSID_PUNCTURE, i16::from(a.puncture_ap), i16::from(a.puncture_fat));
        if (a.skills & SK_PUNCTURE) != 0 && !a.is_live_slot_root_unusable(SSID_PUNCTURE) && a.ap >= punc_ap_c
            && a.can_afford_skill_fat(punc_fat_c)
        {
            let p_prof = puncture_profile(&a);
            let mut pu_items: Vec<(f32, i16)> = Vec::new();
            let mut pu_wide: Vec<(f32, i16)> = Vec::new();
            for &fi in foes {
                if !b.is_root_skill_target_ok(uid, punc_slot_opt, SSID_PUNCTURE, fi) {
                    continue;
                }
                let e = &b.actors[fi];
                if !a.same_layer(e) {
                    continue;
                }
                if b.map.tile_dist(a.tile, e.tile) == 1
                    && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1)
                {
                    let (rv_pu, rp_pu) = riposte_counter_risk_rs(b, uid, fi, a.tile, &p_prof);
                    if rv_pu {
                        continue;
                    }
                    let hc = calc_hitchance(b, uid, fi, &p_prof) as f32 * 0.01;
                    let (ehp, _) = expected_damage_against(b, uid, fi, &p_prof);
                    let s = hc * ehp * 1.4 + (e.body_arm as f32) * 0.18 + enemy_threat_score(e) * 0.45
                        + if is_side_focus_target(b, side, fi) { 22.0 } else { 0.0 }
                        - rp_pu;
                    if (e.body_arm >= 95 || (e.effects & EFF_SHIELDWALL) != 0 || (e.effects & EFF_CHAMPION) != 0)
                        && (e.flags & FL_SKELETON) == 0
                    {
                        pu_items.push((s, fi as i16));
                    } else if is_wide_enum {
                        pu_wide.push((s, fi as i16));
                    }
                }
            }
            let punc_slot = punc_slot_opt.map_or(-1, |i| i as i8);
            push_top_targets_slot(alts, &mut pu_items, if is_wide_enum { usize::MAX } else { 2 }, PUNCTURE_KIND, punc_slot, a.tile, 90, 8);
            if is_wide_enum && !pu_wide.is_empty() {
                push_top_targets_slot(alts, &mut pu_wide, usize::MAX, PUNCTURE_KIND, punc_slot, a.tile, 40, 2);
            }
        }
        // 43. `riposte` sword counter-stance strictly when enemies will actually swing at `uid` before next turn
        let rip_slot = a.find_skill_slot_idx(SSID_RIPOSTE).map_or(-1, |i| i as i8);
        let (rip_ap_c, rip_fat_c) = a.slot_ap_fat(SSID_RIPOSTE, 4, 25);
        if (a.skills & SK_RIPOSTE) != 0
            && (a.effects & EFF_RIPOSTE) == 0
            && !a.is_live_slot_root_unusable(SSID_RIPOSTE)
            && a.ap >= rip_ap_c
            && a.can_afford_skill_fat(rip_fat_c)
        {
            let (rip_ok, _, rip_exp_misses) = evaluate_riposte_window_rs(b, uid, foes);
            if rip_ok {
                let rip_prio = (78.0 + (rip_exp_misses * 9.0).min(12.0)).round() as i16;
                push_cand_dedup(alts, CandidateAction::with_slot(RIPOSTE_KIND, rip_slot, a.tile, -1, rip_prio));
            }
        }
        // 44. `juggernaut_charge` (`actives.rf_swordmaster_charge`)
        let jc_slot = a.find_skill_slot_idx(SSID_SWORDMASTER_CHARGE).map_or(-1, |i| i as i8);
        let (jc_ap_c, jc_fat_c) = a.slot_ap_fat(SSID_SWORDMASTER_CHARGE, 5, 25);
        if !a.is_airborne() && (a.skills & SK_JUGGERNAUT_CHARGE) != 0 && my_zoc == 0 && !a.is_rooted()
            && a.ap >= jc_ap_c && a.can_afford_skill_fat(jc_fat_c)
        {
            let mut jc_items: Vec<(f32, i16, i16)> = Vec::new();
            for d1 in 0..6 {
                let t1 = b.map.neighbors[a.tile as usize][d1];
                if t1 < 0 { continue; }
                if let Some((fu, nadj)) = juggernaut_charge_info(b, uid, t1) {
                    let sc = enemy_threat_score(&b.actors[fu]) + (nadj as f32) * 28.0
                        + if is_side_focus_target(b, side, fu) { 26.0 } else { 0.0 };
                    jc_items.push((sc, t1, fu as i16));
                }
                for d2 in [d1, (d1 + 1) % 6] {
                    let t2 = b.map.neighbors[t1 as usize][d2];
                    if t2 >= 0 && b.map.tile_dist(a.tile, t2) == 2 {
                        if let Some((fu, nadj)) = juggernaut_charge_info(b, uid, t2) {
                            let sc = enemy_threat_score(&b.actors[fu]) + (nadj as f32) * 28.0 + 12.0
                                + if is_side_focus_target(b, side, fu) { 26.0 } else { 0.0 };
                            jc_items.push((sc, t2, fu as i16));
                        }
                    }
                }
            }
            jc_items.sort_by(|x, y| y.0.partial_cmp(&x.0).unwrap_or(std::cmp::Ordering::Equal).then(x.1.cmp(&y.1)));
            let mut seen_jc: Vec<i16> = Vec::with_capacity(2);
            for &( _, dt, fu) in &jc_items {
                if seen_jc.len() >= 2 { break; }
                if !seen_jc.contains(&dt) {
                    push_cand_dedup(alts, CandidateAction::with_slot(JUGGERNAUT_CHARGE_KIND, jc_slot, dt, fu, 95 - (seen_jc.len() as i16) * 7));
                    seen_jc.push(dt);
                }
            }
        }
    }
    // 45. 0-AP Quick Hands tactical swaps (`stow_net` for Double Grip, `bag_polearm`, `bag_dagger`, `bag_throw`, `bag_handgonne`)
    if (a.perks & (PERK_QUICK_HANDS | PERK_HYBRIDIZATION)) != 0 && a.quick_hands_spent == 0 && !a.has_shield() && a.ap >= 3 {
        if (a.skills & SK_THROW_NET) != 0 && (a.flags2 & FL2_HAS_OFFHAND_NET) != 0 && !a.is_2h() && my_zoc >= 1 && a.ap >= 4 {
            push_cand_dedup(alts, CandidateAction::new(QH_SWAP_KIND, QH_SUB_STOW_NET, -1, 84));
        }
        if (a.flags & FL_BAG_POLEARM) != 0 && (!a.is_2h() || a.is_ranged()) && a.ap >= 5 && min_foe_d <= 3 {
            push_cand_dedup(alts, CandidateAction::new(QH_SWAP_KIND, QH_SUB_BAG_POLEARM, -1, 85));
        }
        if (a.flags2 & FL2_BAG_DAGGER) != 0 && my_zoc >= 1 && a.ap >= 4 {
            let has_armored_adj = foes.iter().any(|&fi| b.map.tile_dist(a.tile, b.actors[fi].tile) == 1 && b.actors[fi].body_arm >= 95 && (b.actors[fi].flags & FL_SKELETON) == 0);
            if has_armored_adj {
                push_cand_dedup(alts, CandidateAction::new(QH_SWAP_KIND, QH_SUB_BAG_DAGGER, -1, 86));
            }
        }
        if ((a.flags2 & FL2_BAG_THROW_AXE) != 0 || (a.flags & FL_BAG_JAVELIN) != 0) && !a.is_ranged() && my_zoc == 0 && a.ap >= 4 && (2..=4).contains(&min_foe_d) {
            let has_bag_anticav = (0..(a.n_bag_weapons as usize).min(MAX_BAG_WEAPON_SLOTS))
                .find(|&k| a.bag_weapons[k].kind == BAG_WEP_THROWING)
                .map_or((a.flags2 & FL2_BAG_THROW_AXE) == 0, |k| a.bag_weapons[k].is_anti_cav_throwing());
            let prio_th = if (a.flags2 & FL2_BAG_THROW_AXE) != 0 && foes.iter().any(|&fi| (b.actors[fi].flags & FL_SKELETON) != 0 && b.map.tile_dist(a.tile, b.actors[fi].tile) <= 4) {
                89
            } else if has_bag_anticav && foes.iter().any(|&fi| b.actors[fi].mount.is_cavalry() && (2..=4).contains(&b.map.tile_dist(a.tile, b.actors[fi].tile))) {
                88
            } else {
                82
            };
            push_cand_dedup(alts, CandidateAction::new(QH_SWAP_KIND, QH_SUB_BAG_THROW, -1, prio_th));
        }
        if (a.flags2 & FL2_BAG_HANDGONNE) != 0 && (!a.is_2h() || (a.is_ranged() && (a.flags & FL_IS_LOADED) == 0)) && my_zoc == 0 && a.ap >= 3 && min_foe_d <= 4 {
            push_cand_dedup(alts, CandidateAction::new(QH_SWAP_KIND, QH_SUB_BAG_HANDGONNE, -1, 94));
        }
    }
}
