//! Equipment, ranged control and coordinated tactics.

use super::*;

pub(super) fn try_special_actions(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
) -> Option<u8> {
    let StepContext { uid, a, side, my_zoc, foes, min_ed, .. } = *ctx;

    let (hs_ap_b, hs_fat_b) = a.slot_ap_fat(SSID_HOLD_STEADY, 7, 30);
    if (a.skills & SK_HOLD_STEADY) != 0
        && !a.is_live_slot_root_unusable(SSID_HOLD_STEADY)
        && a.ap >= hs_ap_b
        && a.can_afford_skill_fat(hs_fat_b)
    {
        let mut n_pressured = 0i32;
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            if al.alive() && !al.non_combatant() && al.side == side && al.morale != MORALE_FLEEING && !al.is_stunned()
                && b.map.tile_dist(a.tile, al.tile) <= 4
            {
                if (!al.is_undead() && al.morale <= MORALE_WAVERING) || zoc_count_at(b, al.tile, side) >= 2 {
                    n_pressured += 1;
                }
            }
        }
        if n_pressured >= 2 && execute_hold_steady_rs(b, uid) {
            return Some(1);
        }
    }

    // 5l-Monsters: Category 4 Special Monster Abilities (Hexe Hex/Charm, Nachzehrer Feast/Swallow, Serpent Hook, Schrat Grow Shield, Lindwurm Tail Slam, Assassin Bombs)
    if (a.tac_abil_mask & TAC_MON_GROW_SHIELD) != 0 && !a.has_shield() && execute_mon_grow_shield_rs(b, uid) {
        return Some(1);
    }
    if (a.tac_abil_mask & TAC_MON_HEX) != 0 && (a.effects & EFF_HEX_MASTER) == 0 && a.ap >= 4 {
        let mut best_hx: Option<(f32, usize)> = None;
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if (1..=8).contains(&d) {
                let sc = enemy_threat_score(e) + (e.dmg_max as f32) * 0.5;
                if best_hx.map_or(true, |(bs, _)| sc > bs) {
                    best_hx = Some((sc, fi));
                }
            }
        }
        if let Some((_, ti)) = best_hx {
            if execute_mon_hex_rs(b, uid, ti) {
                return Some(1);
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_CHARM) != 0 && a.ap >= 5 {
        let mut best_ch: Option<(f32, usize)> = None;
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if !e.is_undead() && (e.effects & EFF_CHARMED) == 0 && (1..=7).contains(&d) {
                let sc = enemy_threat_score(e) - b.actor_effective_bravery(fi) * 0.7;
                if best_ch.map_or(true, |(bs, _)| sc > bs) {
                    best_ch = Some((sc, fi));
                }
            }
        }
        if let Some((_, ti)) = best_ch {
            if execute_mon_charm_rs(b, uid, ti) {
                return Some(1);
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_FEAST) != 0 && a.ap >= 4 && (a.nach_tier < 3 || a.hp_pct() < 0.70) {
        if (b.corpse_tile[a.tile as usize] & CORPSE_PRESENT) != 0 && execute_mon_feast_rs(b, uid, a.tile) {
            return Some(1);
        }
        if my_zoc == 0 && !a.is_rooted() && a.ap >= 6 {
            let rg_f = compute_reachable(b, uid, a.ap - 4);
            for ri in 0..rg_f.n_reach {
                let ct = rg_f.reachable[ri];
                if (b.corpse_tile[ct as usize] & CORPSE_PRESENT) != 0 && execute_mon_feast_rs(b, uid, ct) {
                    return Some(1);
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_SWALLOW) != 0 && a.nach_tier >= 3 && a.swallowed_uid < 0 {
        let (sw_ap, _) = a.slot_ap_fat(SSID_SWALLOW_WHOLE, 9, 25);
        if a.ap >= sw_ap {
            for &fi in foes {
                if b.map.tile_dist(a.tile, b.actors[fi].tile) == 1 && execute_mon_swallow_rs(b, uid, fi) {
                    return Some(1);
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_SERPENT_HOOK) != 0 && !a.is_rooted() {
        let (sh_ap, _) = a.slot_ap_fat(SSID_SERPENT_HOOK, 6, 20);
        let (sh_rmin, sh_rmax) = a.slot_range(SSID_SERPENT_HOOK, 1, 3);
        if a.ap >= sh_ap {
            for &fi in foes {
                let d = b.map.tile_dist(a.tile, b.actors[fi].tile);
                if d >= sh_rmin && d <= sh_rmax && execute_mon_serpent_hook_rs(b, uid, fi) {
                    return Some(1);
                }
            }
        }
    }
    if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_ANY) != 0 && a.ap >= 4 {
        let mut best_ts: Option<(i32, i16, i16)> = None;
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_BIG) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_BIG) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_BIG, 4, 25);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                let mut nf_r = 0i32;
                let mut na_r = 0i32;
                for dir in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let u = b.occ_actor[nb as usize] as usize;
                        if b.actors[u].alive() && !b.actors[u].non_combatant() && (b.actors[u].effects2 & EFF2_LINDWURM_FLAG) == 0 {
                            if b.actors[u].side != side { nf_r += 1; } else { na_r += 1; }
                        }
                    }
                }
                if nf_r >= 2 {
                    let sc = nf_r * 100 - na_r * 120 - (fat_c as i32);
                    if best_ts.map_or(true, |(bs, _, _)| sc > bs) {
                        best_ts = Some((sc, a.tile, TAIL_SUB_BIG));
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM_SPLIT) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM_SPLIT) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM_SPLIT, 4, 25);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for dir in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][dir];
                    if aim < 0 { continue; }
                    let (ln, nl) = aoe_split_tiles(&b.map, a.tile, aim);
                    let nf_hit = eval_aoe_tiles(b, side, &ln[..nl]).0;
                    if nf_hit >= 2 {
                        let sc = (nf_hit as i32) * 100 - (fat_c as i32);
                        if best_ts.map_or(true, |(bs, _, _)| sc > bs) {
                            best_ts = Some((sc, aim, TAIL_SUB_SPLIT));
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_MON_TAIL_SLAM) != 0 && !a.is_live_slot_root_unusable(SSID_TAIL_SLAM) {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_TAIL_SLAM, 4, 20);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for dir in 0..6 {
                    let aim = b.map.neighbors[a.tile as usize][dir];
                    if aim < 0 { continue; }
                    let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim);
                    let nf_hit = eval_aoe_tiles(b, side, &arc[..na]).0;
                    if nf_hit >= 2 {
                        let sc = (nf_hit as i32) * 100 - (fat_c as i32);
                        if best_ts.map_or(true, |(bs, _, _)| sc > bs) {
                            best_ts = Some((sc, aim, TAIL_SUB_STD));
                        }
                    }
                }
            }
        }
        if let Some((_, best_aim, best_sub)) = best_ts {
            if execute_mon_tail_slam_sub_rs(b, uid, best_aim, best_sub) {
                return Some(1);
            }
        }
    }
    if (a.tac_abil_mask & TAC_CRUS_ANY) != 0 {
        if (a.tac_abil_mask & TAC_CRUS_CLEANSE) != 0 && a.crus_cleanse_cd == 0 {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_CLEANSE, 4, 14);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_CLEANSE, 1, 1);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                let self_dirty = crate::policy::crusader::has_crusader_cleanse_ally_debuff(&a);
                for i in 0..b.n_actors {
                    if i == uid { continue; }
                    let al = &b.actors[i];
                    if al.alive() && !al.non_combatant() && al.side == side
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                        && (self_dirty || crate::policy::crusader::has_crusader_cleanse_ally_debuff(al))
                    {
                        if execute_crusader_skill_rs(b, uid, i as i16, CRUS_SUB_CLEANSE) {
                            return Some(1);
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INDICTMENT) != 0
            && a.crus_indict_uses > 0
            && a.crus_indict_last_round != b.round as i16
            && (!a.is_crusader_indict_xbow() || a.hp > 4)
        {
            let def_fat = if a.is_crusader_indict_xbow() { 20 } else { 8 };
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INDICTMENT, 0, def_fat);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INDICTMENT, 1, 8);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for &fi in foes {
                    let e = &b.actors[fi];
                    if (rmin..=rmax).contains(&b.map.tile_dist(a.tile, e.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                        && e.crus_indicted_turns == 0
                        && (e.effects & EFF_CRUS_INDICTED) == 0
                    {
                        if execute_crusader_skill_rs(b, uid, fi as i16, CRUS_SUB_INDICTMENT) {
                            return Some(1);
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_SANCTIFY) != 0 && a.crus_sanctify_cd == 0 {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_SANCTIFY, 5, 22);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_SANCTIFY, 2, 6);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for &fi in foes {
                    if (rmin..=rmax).contains(&b.map.tile_dist(a.tile, b.actors[fi].tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[b.actors[fi].tile as usize]).abs() <= 4
                    {
                        if execute_crusader_skill_rs(b, uid, fi as i16, CRUS_SUB_SANCTIFY) {
                            return Some(1);
                        }
                    }
                }
                for t in 0..b.map.n_tiles {
                    if b.occ_actor[t] >= 0 || !b.can_sanctify_corpse_tile(t) { continue; }
                    let ct = t as i16;
                    if (rmin..=rmax).contains(&b.map.tile_dist(a.tile, ct))
                        && (b.map.levels[a.tile as usize] - b.map.levels[t]).abs() <= 4
                    {
                        if crate::policy::crusader::execute_crusader_sanctify_tile_rs(b, uid, ct) {
                            return Some(1);
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_MERCY) != 0 && a.crus_mercy_cd == 0 {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_MERCY, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_MERCY, 1, 2);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for &fi in foes {
                    let e = &b.actors[fi];
                    if e.is_crusader_undead_target()
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, e.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
                    {
                        if execute_crusader_skill_rs(b, uid, fi as i16, CRUS_SUB_MERCY) {
                            return Some(1);
                        }
                    }
                }
                for i in 0..b.n_actors {
                    if i == uid { continue; }
                    let al = &b.actors[i];
                    if al.alive() && !al.non_combatant() && al.side == side
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                        && (crate::policy::crusader::has_crusader_mercy_debuff(al)
                            || (al.crus_light_shield_turns == 0 && zoc_count_at(b, al.tile, side) >= 1))
                    {
                        if execute_crusader_skill_rs(b, uid, i as i16, CRUS_SUB_MERCY) {
                            return Some(1);
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_HOLY_SMITE) != 0
            && a.disarm_turns == 0
            && a.can_use_holy_smite_wrath()
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_HOLY_SMITE, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_HOLY_SMITE, 1, 1);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                let mut best_hs: Option<(f32, usize)> = None;
                for &fi in foes {
                    let e = &b.actors[fi];
                    let d = b.map.tile_dist(a.tile, e.tile);
                    if (rmin..=rmax).contains(&d)
                        && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    {
                        let sc = enemy_threat_score(e)
                            + if e.is_crusader_undead_target() { 28.0 } else { 0.0 }
                            + (1.0 - e.hp_pct()) * 30.0
                            - (d as f32) * 4.0;
                        if best_hs.map_or(true, |(bs, _)| sc > bs) {
                            best_hs = Some((sc, fi));
                        }
                    }
                }
                if let Some((_, ti)) = best_hs {
                    if execute_crusader_skill_rs(b, uid, ti as i16, CRUS_SUB_HOLY_SMITE) {
                        return Some(1);
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_REDEMPTION) != 0
            && a.crus_redemption_cd == 0
            && a.crus_redemption_uses > 0
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_REDEMPTION, 5, 25);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_REDEMPTION, 1, 5);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                for i in 0..b.n_actors {
                    if i != uid && b.actors[i].alive() && b.actors[i].side == side && b.actors[i].hp_max > 0
                        && (b.actors[i].hp as i32) * 100 < (b.actors[i].hp_max as i32) * 65
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, b.actors[i].tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[b.actors[i].tile as usize]).abs() <= 4
                    {
                        if execute_crusader_skill_rs(b, uid, i as i16, CRUS_SUB_REDEMPTION) {
                            return Some(1);
                        }
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_BLESSING) != 0 && a.crus_blessing_cd == 0 {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_BLESSING, 4, 18);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_BLESSING, 1, 5);
            let my_msk = if a.is_crusader_high_priest() { 20i16 } else { 15i16 };
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                let mut best_bl: Option<(f32, usize)> = None;
                for i in 0..b.n_actors {
                    if i == uid { continue; }
                    let al = &b.actors[i];
                    if al.alive() && !al.non_combatant() && al.side == side
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                    {
                        let needs_cln = crate::policy::crusader::has_crusader_blessing_debuff(al);
                        let unblessed_or_upg = al.crus_blessed_turns == 0 || al.effective_blessed_msk() < my_msk;
                        if needs_cln || unblessed_or_upg {
                            let az = zoc_count_at(b, al.tile, side);
                            if needs_cln || az >= 1 || min_ed <= 4 {
                                let sc = (if needs_cln { 35.0 } else { 0.0 })
                                    + (az as f32) * 20.0
                                    + (1.0 - al.hp_pct()) * 25.0;
                                if best_bl.map_or(true, |(bs, _)| sc > bs) {
                                    best_bl = Some((sc, i));
                                }
                            }
                        }
                    }
                }
                if let Some((_, ai)) = best_bl {
                    if execute_crusader_skill_rs(b, uid, ai as i16, CRUS_SUB_BLESSING) {
                        return Some(1);
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_INSPIRATION) != 0 && a.crus_inspiration_uses > 0 {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_INSPIRATION, 4, 20);
            let (rmin, rmax) = a.slot_range(SSID_CRUS_INSPIRATION, 1, 2);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                let mut best_in: Option<(f32, usize)> = None;
                for i in 0..b.n_actors {
                    if i == uid { continue; }
                    let al = &b.actors[i];
                    if al.alive() && !al.non_combatant() && al.side == side && !al.is_stunned()
                        && (rmin.max(1)..=rmax).contains(&b.map.tile_dist(a.tile, al.tile))
                        && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 4
                        && ((al.uses_fatigue() && al.fat >= 22) || al.crus_prayer_turns == 0)
                    {
                        let az = zoc_count_at(b, al.tile, side);
                        if az >= 1 || min_ed <= 4 {
                            let sc = (al.fat as f32) * 0.4 + (az as f32) * 12.0;
                            if best_in.map_or(true, |(bs, _)| sc > bs) {
                                best_in = Some((sc, i));
                            }
                        }
                    }
                }
                if let Some((_, ai)) = best_in {
                    if execute_crusader_skill_rs(b, uid, ai as i16, CRUS_SUB_INSPIRATION) {
                        return Some(1);
                    }
                }
            }
        }
        if (a.tac_abil_mask & TAC_CRUS_FLAGELLATE) != 0
            && a.crus_flagellate_cd == 0
            && a.hp > 15
            && (a.fat >= 20 || a.bleed_stacks > 0)
        {
            let (ap_c, fat_c) = a.slot_ap_fat(SSID_CRUS_FLAGELLATE, 2, 0);
            if a.ap >= ap_c && a.can_afford_skill_fat(fat_c) {
                if execute_crusader_skill_rs(b, uid, -1, CRUS_SUB_FLAGELLATE) {
                    return Some(1);
                }
            }
        }
        if (a.tac_abil_mask & TAC_ANCESTRAL_SUMMONS) != 0 && a.ap >= 5 && min_ed <= 7 {
            if execute_crusader_skill_rs(b, uid, -1, CRUS_SUB_ANCESTRAL_SUMMONS) {
                return Some(1);
            }
        }
    }

    // Gen 88 Round 4-5 enemy active skills dual-channel closure (#52/#54/#55/#65-#70/A5 Taunt/Hook Shield)
    if (a.tac_abil_mask & TAC_RF_BESTIAL_VIGOR) != 0
        && a.bestial_vigor_spent == 0
        && (my_zoc >= 1 || min_ed <= 3)
        && ((a.uses_fatigue() && a.fat >= 25) || a.ap <= 5)
    {
        if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_BESTIAL_VIGOR, -1) {
            return Some(1);
        }
    }
    if (a.tac_abil_mask & TAC_RF_SANGUINE_CURSE) != 0 && a.ap >= 3 {
        let mut best_sc_t: Option<(f32, usize)> = None;
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if (1..=7).contains(&d)
                && (e.effects2 & EFF2_SANGUINE_CURSE) == 0
                && e.sanguine_turns == 0
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
            {
                let sc = enemy_threat_score(e) + if e.uses_fatigue() { 20.0 } else { 0.0 } - (d as f32) * 2.0;
                if best_sc_t.map_or(true, |(bs, _)| sc > bs) {
                    best_sc_t = Some((sc, fi));
                }
            }
        }
        if let Some((_, ti)) = best_sc_t {
            if execute_rf_sanguine_curse_rs(b, uid, ti) {
                return Some(1);
            }
        }
    }
    if (a.tac_abil_mask & TAC_RF_WAIL) != 0 && a.ap >= 6 {
        let mut n_wail_targets = 0i32;
        let mut best_wt: Option<(i32, usize)> = None;
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if (1..=6).contains(&d)
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 4
            {
                if !e.is_undead() && e.morale != MORALE_IGNORE && e.morale != MORALE_FLEEING {
                    n_wail_targets += 1;
                }
                if best_wt.map_or(true, |(bd, _)| d < bd) {
                    best_wt = Some((d, fi));
                }
            }
        }
        if let Some((best_d, ti)) = best_wt {
            if (n_wail_targets >= 2 || (n_wail_targets >= 1 && best_d <= 3)) && execute_rf_wail_rs(b, uid, ti) {
                return Some(1);
            }
        }
    }
    if (a.tac_abil_mask & TAC_SCHRAT_SMALL_ROOT) != 0 && a.ap >= 6 {
        let mut best_sr: Option<(f32, usize)> = None;
        for &fi in foes {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1
                && !e.is_rooted()
                && (e.flags & FL_IMM_ROOT) == 0
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
            {
                let sc = enemy_threat_score(e) + if e.is_2h() || e.is_chief() { 25.0 } else { 0.0 };
                if best_sr.map_or(true, |(bs, _)| sc > bs) {
                    best_sr = Some((sc, fi));
                }
            }
        }
        if let Some((_, ti)) = best_sr {
            if execute_schrat_small_root_rs(b, uid, ti) {
                return Some(1);
            }
        }
    }
    if (a.tac_abil_mask & TAC_VAMPIRE_BITE) != 0 && (a.pri_is_wep == 0 || a.disarm_turns > 0) && a.ap >= 4 {
        let mut best_vb: Option<(f32, usize)> = None;
        for &fi in foes {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
            {
                let sc = 100.0 - (e.hp as f32) * 0.5 + if !e.has_shield() { 15.0 } else { 0.0 };
                if best_vb.map_or(true, |(bs, _)| sc > bs) {
                    best_vb = Some((sc, fi));
                }
            }
        }
        if let Some((_, ti)) = best_vb {
            if execute_vampire_bite_rs(b, uid, ti) {
                return Some(1);
            }
        }
    }
    if (a.tac_abil_mask & TAC_RF_NET_PULL) != 0 && a.ap >= 6 {
        let mut best_np: Option<(f32, usize)> = None;
        for &fi in foes {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 2
                && !e.is_rooted()
                && (e.flags & FL_IMM_ROOT) == 0 && !e.resists_pull()
                && (e.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) == 0
                && e.base_reach < 9
                && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
            {
                let sc = enemy_threat_score(e) + if e.is_ranged() || e.is_2h() || e.is_chief() { 30.0 } else { 0.0 };
                if best_np.map_or(true, |(bs, _)| sc > bs) {
                    best_np = Some((sc, fi));
                }
            }
        }
        if let Some((_, ti)) = best_np {
            if execute_rf_net_pull_rs(b, uid, ti) {
                return Some(1);
            }
        }
    }
    if side == 1 && (a.tac_abil_mask & TAC_RF_BEARDED_BLADE) != 0
        && (a.effects2 & EFF2_BEARDED_BLADE) == 0
        && a.disarm_turns == 0
        && my_zoc >= 1
        && a.ap >= 3
        && (a.ap >= 7 || a.ap < a.pri_ap as i16)
    {
        if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_BEARDED_BLADE, -1) {
            return Some(1);
        }
    }
    if side == 1 && (a.tac_abil_mask & TAC_RF_FOLLOW_UP) != 0
        && (a.effects2 & EFF2_FOLLOW_UP) == 0
        && a.disarm_turns == 0
        && a.is_2h()
        && !a.is_ranged()
        && my_zoc == 0
        && min_ed <= 2
        && a.ap >= 4
        && a.ap < a.pri_ap as i16
    {
        if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_FOLLOW_UP, -1) {
            return Some(1);
        }
    }
    if side == 1 && (a.tac_abil_mask & TAC_TAUNT) != 0 && a.has_shield() && a.hp_pct() >= 0.45 && a.ap >= 4 {
        let mut best_tt: Option<(f32, usize)> = None;
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if (1..=3).contains(&d)
                && !e.is_ranged()
                && !e.is_stunned()
                && (e.effects2 & EFF2_TAUNTED) == 0
                && (e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 || d == 1)
            {
                let sc = enemy_threat_score(e) + if d == 1 { 25.0 } else { 0.0 };
                if best_tt.map_or(true, |(bs, _)| sc > bs) {
                    best_tt = Some((sc, fi));
                }
            }
        }
        if let Some((_, ti)) = best_tt {
            if execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_TAUNT, ti as i16) {
                return Some(1);
            }
        }
    }
    if side == 1 && (a.tac_abil_mask & TAC_HOOK_SHIELD) != 0 && a.disarm_turns == 0 && a.ap >= 3 {
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if d >= 1 && d <= (a.pri_max_r as i32).clamp(1, 2)
                && e.has_shield()
                && (e.effects & EFF_HOOKED_SHIELD) == 0
                && ((e.effects & EFF_SHIELDWALL) != 0 || e.sh_mdef >= 15)
                && execute_hook_shield_rs(b, uid, fi)
            {
                return Some(1);
            }
        }
    }
    if side == 1 && (a.bomb_mask & (BOMB_GRAVE_CHILL | BOMB_DAZE | BOMB_FIRE | BOMB_ACID | BOMB_HOLY)) != 0 && a.ap >= 5 {
        for &(bit, sub_b) in &[
            (BOMB_GRAVE_CHILL, BOMB_SUB_GRAVE_CHILL),
            (BOMB_DAZE, BOMB_SUB_DAZE),
            (BOMB_FIRE, BOMB_SUB_FIRE),
            (BOMB_ACID, BOMB_SUB_ACID),
            (BOMB_HOLY, BOMB_SUB_HOLY),
        ] {
            if (a.bomb_mask & bit) == 0 { continue; }
            for &fi in foes {
                let ft = b.actors[fi].tile;
                let d = b.map.tile_dist(a.tile, ft);
                let max_r = if (a.bomb_mask & BOMB_SLING_RANGE) != 0 && sub_b != BOMB_SUB_GRAVE_CHILL { 6 } else { 3 };
                if (1..=max_r).contains(&d) && has_los(&b.map, a.tile, ft) {
                    let mut n_hit = 0;
                    let mut n_ally = 0;
                    for i in 0..b.n_actors {
                        if b.actors[i].alive() && b.actors[i].tile >= 0 && b.map.tile_dist(ft, b.actors[i].tile) <= 1 {
                            if b.actors[i].side == side { n_ally += 1; } else { n_hit += 1; }
                        }
                    }
                    let min_req = if sub_b == BOMB_SUB_GRAVE_CHILL && (b.actors[fi].is_2h() || (b.actors[fi].flags & FL_HVT_ELITE) != 0) { 1 } else { 2 };
                    if n_hit >= min_req && n_ally == 0 && execute_throw_bomb_rs(b, uid, ft, sub_b) {
                        return Some(1);
                    }
                }
            }
        }
    }

    // 5m-Orc. Calibrated Orc Warlord Warcry (fix #06: only unengaged R<=3 when allies need boost),
    // Orc Young/Berserker Charge (4 AP / 25 Fat / range 1..2 from live telemetry), & Line Breaker (4 AP / 30 Fat)
    let (wc_ap, wc_fat) = a.slot_ap_fat(SSID_WARCRY, 6, 30);
    if (a.flags2 & FL2_HAS_WARCRY) != 0 && my_zoc == 0 && b.round <= 3 && (a.effects & EFF_WARCRY_USED) == 0
        && a.ap >= wc_ap && a.can_afford_skill_fat(wc_fat)
    {
        let mut need_boost = false;
        for i in 0..b.n_actors {
            if i == uid || !b.actors[i].alive() || b.actors[i].is_undead() || b.actors[i].morale == MORALE_FLEEING {
                continue;
            }
            if b.actors[i].side == side {
                if b.actors[i].morale < MORALE_CONFIDENT {
                    need_boost = true;
                    break;
                }
            } else if b.map.tile_dist(a.tile, b.actors[i].tile) <= 8 {
                // Warcry also forces negative morale checks on living foes within range
                need_boost = true;
                break;
            }
        }
        if need_boost && min_ed <= 8 && min_ed >= 2 {
            b.actors[uid].effects |= EFF_WARCRY_USED;
            b.actors[uid].ap -= wc_ap;
            b.actors[uid].spend_skill_fat(wc_fat);
            b.actors[uid].used_skill = 1;
            for i in 0..b.n_actors {
                if !b.actors[i].alive() || b.actors[i].is_undead() || b.actors[i].morale == MORALE_FLEEING { continue; }
                if b.actors[i].side == side {
                    if b.actors[i].morale < MORALE_CONFIDENT {
                        check_morale_dir(b, i, 1, 15);
                    }
                } else {
                    check_morale_dir(b, i, -1, -5);
                }
            }
            return Some(1);
        }
    }
    if !a.is_rooted() {
        let (chg_ap, chg_fat) = a.slot_ap_fat(SSID_CHARGE, 4, 25);
        let (_, chg_rmax) = a.slot_range(SSID_CHARGE, 1, 2);
        let chg_tile_max = chg_rmax.clamp(2, 3);
        if (a.flags2 & FL2_HAS_CHARGE) != 0 && my_zoc == 0 && a.ap >= chg_ap
            && a.can_afford_skill_fat(chg_fat)
        {
            let mut chg_plan: Option<(i16, usize, i32)> = None;
            for &fi in foes {
                let ft = b.actors[fi].tile;
                let dist_f = b.map.tile_dist(a.tile, ft);
                if (2..=(chg_tile_max + 1)).contains(&dist_f) {
                    for d in 0..6 {
                        let nb = b.map.neighbors[ft as usize][d];
                        if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
                            let d_nb = b.map.tile_dist(a.tile, nb);
                            if (2..=chg_tile_max).contains(&d_nb)
                                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                                && (b.map.levels[nb as usize] - b.map.levels[ft as usize]).abs() <= 1
                            {
                                chg_plan = Some((nb, fi, d_nb));
                                break;
                            }
                        }
                    }
                    if chg_plan.is_some() { break; }
                }
            }
            if let Some((nb, fi, d_nb)) = chg_plan {
                b.actors[uid].used_skill = 1;
                if move_actor_opts(b, uid, nb, chg_ap, chg_fat, d_nb as i8, true) {
                    if b.actors[uid].alive() && b.actors[fi].alive()
                        && (b.actors[fi].flags & FL_IMM_STUN) == 0
                        && (b.actors[fi].effects & EFF_INDOMITABLE) == 0
                        && b.rng.randint(1, 100) <= 65
                    {
                        b.actors[fi].stun_turns = b.actors[fi].stun_turns.max(1);
                        b.actors[fi].effects |= EFF_STUNNED;
                        b.actors[fi].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL);
                    }
                    return Some(1);
                } else {
                    return Some(if b.actors[uid].alive() { 1 } else { 0 });
                }
            }
        }
        let (lb_ap, lb_fat) = a.slot_ap_fat(SSID_LINE_BREAKER, 4, 30);
        if ((a.flags2 & FL2_HAS_LINE_BREAKER) != 0 || (a.perks2 & PERK2_ONSLAUGHT_TEMP_LB) != 0) && my_zoc >= 1 && a.ap >= lb_ap
            && a.can_afford_skill_fat(lb_fat)
        {
            let mut back_tiles = [0i16; MAX_ACTORS];
            let mut n_bl = 0usize;
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.is_chief() || fe.is_ranged() {
                    back_tiles[n_bl] = fe.tile;
                    n_bl += 1;
                }
            }
            if n_bl > 0 {
                let mut cur_bd = 99i32;
                for bi in 0..n_bl { cur_bd = cur_bd.min(b.map.tile_dist(a.tile, back_tiles[bi])); }
                let mut lb_plan: Option<(usize, i16, i16)> = None;
                for d in 0..6 {
                    let nb = b.map.neighbors[a.tile as usize][d];
                    if nb < 0 || b.occ_actor[nb as usize] < 0 { continue; }
                    if (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() > 1 { continue; }
                    let bu = b.occ_actor[nb as usize] as usize;
                    let blk = &b.actors[bu];
                    if !blk.alive() || blk.side == side || (blk.flags & FL_IMM_KB) != 0 || blk.is_rooted() || (blk.effects & EFF_INDOMITABLE) != 0 {
                        continue;
                    }
                    let mut nb_bd = 99i32;
                    for bi in 0..n_bl { nb_bd = nb_bd.min(b.map.tile_dist(nb, back_tiles[bi])); }
                    if nb_bd >= cur_bd { continue; }
                    let mut push_t: i16 = -1;
                    let mut best_pd = b.map.tile_dist(a.tile, nb);
                    for pdir in 0..6 {
                        let pnb = b.map.neighbors[nb as usize][pdir];
                        if pnb >= 0 && b.occ_actor[pnb as usize] < 0 && b.map.static_blocked[pnb as usize] == 0
                            && (b.map.levels[pnb as usize] - b.map.levels[nb as usize]).abs() <= 1
                        {
                            let pd = b.map.tile_dist(a.tile, pnb);
                            if pd > best_pd {
                                best_pd = pd;
                                push_t = pnb;
                            }
                        }
                    }
                    if push_t >= 0 {
                        lb_plan = Some((bu, nb, push_t));
                        break;
                    }
                }
                if let Some((bu, vacated, push_t)) = lb_plan {
                    b.actors[uid].ap -= lb_ap;
                    b.actors[uid].spend_skill_fat(lb_fat);
                    b.actors[uid].used_skill = 1;
                    b.occ_actor[vacated as usize] = -1;
                    b.occ_actor[push_t as usize] = bu as i16;
                    b.actors[bu].tile = push_t;
                    b.actors[bu].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    let old_t = b.actors[uid].tile;
                    b.occ_actor[old_t as usize] = -1;
                    b.occ_actor[vacated as usize] = uid as i16;
                    b.actors[uid].tile = vacated;
                    b.actors[uid].tiles_moved = b.actors[uid].tiles_moved.saturating_add(1);
                    b.refresh_dynamic_auras();
                    return Some(1);
                }
            }
        }
    }
    None
}

pub(super) fn try_ranged_control(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
) -> Option<u8> {
    let StepContext { uid, a, side, my_zoc, foes, .. } = *ctx;

    // 5m. Enemy & Tactical Specialties: Goblin Shaman Root/Insects, Overseer Whip, Handgonne Cone, Mortar, Nomad Throw Dirt, Billhook Hook
    if (a.skills & SK_SHAMAN_ROOT) != 0 && my_zoc == 0 && a.ap >= 5 && a.can_afford_skill_fat(a.active_skill_fat_cost(20)) {
        let mut best_rt: Option<usize> = None;
        let mut best_rc = 0i32;
        for &fi in foes {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) <= 6 && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 {
                let mut cnt = 1;
                for dir in 0..6 {
                    let nb = b.map.neighbors[e.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                        let ou = b.occ_actor[nb as usize] as usize;
                        if b.actors[ou].alive() && b.actors[ou].side != side && !b.actors[ou].is_rooted() && (b.actors[ou].flags & FL_IMM_ROOT) == 0 {
                            cnt += 1;
                        }
                    }
                }
                if cnt > best_rc { best_rc = cnt; best_rt = Some(fi); }
            }
        }
        if let Some(ti) = best_rt {
            let fc = a.active_skill_fat_cost(20);
            b.actors[uid].ap -= 5;
            b.actors[uid].spend_skill_fat(fc);
            b.actors[uid].used_skill = 1;
            let ct = b.actors[ti].tile;
            b.actors[ti].effects |= EFF_ROOTED;
            for dir in 0..6 {
                let nb = b.map.neighbors[ct as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    if b.actors[ou].alive() && b.actors[ou].side != side && (b.actors[ou].flags & FL_IMM_ROOT) == 0 {
                        b.actors[ou].effects |= EFF_ROOTED;
                    }
                }
            }
            return Some(1);
        }
    }
    if (a.skills & SK_INSECTS) != 0 && my_zoc == 0 && a.ap >= 4 && a.can_afford_skill_fat(a.active_skill_fat_cost(15)) {
        let mut best_it: Option<usize> = None;
        let mut best_iv = 0.0f32;
        for &fi in foes {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) <= 6 && e.insects_turns == 0 && (e.effects & EFF_INSECTS) == 0 {
                let s = enemy_threat_score(e);
                if s > best_iv { best_iv = s; best_it = Some(fi); }
            }
        }
        if let Some(ti) = best_it {
            let fc = a.active_skill_fat_cost(15);
            b.actors[uid].ap -= 4;
            b.actors[uid].spend_skill_fat(fc);
            b.actors[uid].used_skill = 1;
            b.actors[ti].insects_turns = 3;
            b.actors[ti].effects |= EFF_INSECTS;
            return Some(1);
        }
    }
    if (a.skills & SK_GOBLIN_WHIP) != 0 && a.ap >= 3 {
        for dir in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][dir];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                if b.actors[au].alive() && b.actors[au].side == side && b.actors[au].morale < MORALE_CONFIDENT {
                    b.actors[uid].ap -= 3;
                    b.actors[uid].used_skill = 1;
                    b.actors[au].morale = (b.actors[au].morale + 1).min(MORALE_CONFIDENT);
                    if b.actors[au].is_turn_done == 0 { b.actors[au].ap = (b.actors[au].ap + 2).min(b.actors[au].dynamic_ap_max() + 2); }
                    return Some(1);
                }
            }
        }
    }
    let (hg_ap, hg_fat) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, if a.side == 1 { 4 } else { 5 });
    if (a.skills & SK_FIRE_HANDGONNE) != 0 && (a.flags & FL_IS_LOADED) != 0 && my_zoc == 0 && a.ap >= hg_ap && a.can_afford_skill_fat(hg_fat) {
        let has_ta = (a.effects & EFF_TAKE_AIM) != 0;
        let mut best_aim: i16 = -1;
        let mut best_sc = 0.0f32;
        for d in 0..6 {
            let mid = b.map.neighbors[a.tile as usize][d];
            if mid < 0 { continue; }
            for &aim in &[b.map.neighbors[mid as usize][d], b.map.neighbors[mid as usize][(d + 1) % 6]] {
                if aim < 0 || b.map.tile_dist(a.tile, aim) != 2 { continue; }
                let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, aim, has_ta);
                let (nf_hit, na_hit, _, tsc) = eval_aoe_tiles(b, side, &cone[..nc]);
                if na_hit == 0 && (nf_hit >= 2 || (nf_hit == 1 && foes.len() <= 2)) && tsc > best_sc {
                    best_sc = tsc;
                    best_aim = aim;
                }
            }
        }
        if best_aim >= 0 {
            let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, best_aim, has_ta);
            let mut cone_tgts = [0usize; 9];
            let mut n_hit = 0usize;
            for &ct in &cone[..nc] {
                let occ = b.occ_actor[ct as usize];
                if occ >= 0 {
                    let u = occ as usize;
                    if b.actors[u].alive() && !b.actors[u].non_combatant() && b.actors[u].side != side {
                        cone_tgts[n_hit] = u;
                        n_hit += 1;
                    }
                }
            }
            if n_hit >= 1 {
                let mut p = AttackProfile::primary_of(&a);
                p.is_ranged = true;
                p.is_aoe = true;
                p.is_handgonne = true;
                p.ap_cost = hg_ap;
                p.fat_cost = hg_fat;
                p.min_r = 2;
                p.max_r = 3;
                p.hit_bonus += 10;
                p.dist_pen = a.quoted_dist(SSID_FIRE_HANDGONNE, -10);
                if let Some((_, dm)) = a.find_skill_slot_with_meta(SSID_FIRE_HANDGONNE) {
                    p.dmg_meta = dm;
                    p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
                }
                b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
                execute_attack(b, uid, cone_tgts[0], &p);
                b.actors[uid].flags &= !FL_IS_LOADED;
                for &extra_fi in &cone_tgts[1..n_hit] {
                    if b.actors[uid].alive() && b.actors[extra_fi].alive() {
                        let mut p_free = p;
                        p_free.ap_cost = 0;
                        p_free.fat_cost = 0;
                        p_free.later_hit = true;
                        execute_attack(b, uid, extra_fi, &p_free);
                    }
                }
                b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
                if b.death_burst_defer_depth == 0 {
                    flush_pending_death_bursts(b);
                }
                return Some(1);
            }
        }
    }
    // Exact Reforged `fire_mortar_skill.nut:17`: mark target tile now; shell impacts on mortar's NEXT turn!
    if (a.skills & SK_FIRE_MORTAR) != 0 && a.mortar_loaded != 0 && a.mortar_target_tile < 0 && my_zoc == 0 && a.ap >= 5 {
        let mut best_mt: i16 = -1;
        let mut best_mc = 0i32;
        for &fi in foes {
            let ft = b.actors[fi].tile;
            let d = b.map.tile_dist(a.tile, ft);
            if d >= 4 && d <= 16 {
                let mut c = 0;
                for &fj in foes {
                    if b.map.tile_dist(ft, b.actors[fj].tile) <= 1 { c += 1; }
                }
                if c > best_mc { best_mc = c; best_mt = ft; }
            }
        }
        if best_mt >= 0 {
            b.actors[uid].ap -= 5;
            b.actors[uid].used_skill = 1;
            b.actors[uid].mortar_loaded = 0;
            b.actors[uid].mortar_target_tile = best_mt;
            return Some(1);
        }
    }
    let use_ps_r = (a.skills & SK_POCKET_SAND) != 0 && a.pocket_sand_uses > 0 && !a.is_live_slot_root_unusable(SSID_POCKET_SAND);
    let use_td_r = !use_ps_r && (a.skills & SK_THROW_DIRT) != 0 && !a.is_live_slot_root_unusable(SSID_THROW_DIRT);
    let td_ssid_r = if use_ps_r { SSID_POCKET_SAND } else { SSID_THROW_DIRT };
    let (td_ap, td_fat) = a.slot_ap_fat(td_ssid_r, 3, 5);
    if (use_ps_r || use_td_r) && my_zoc >= 1 && a.ap >= td_ap
        && (a.side == 1 || a.ap < a.dynamic_ap_max())
        && a.can_afford_skill_fat(td_fat)
    {
        for &fi in foes {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned() && (e.effects & EFF_DISTRACTED) == 0 && !e.is_ranged()
                && (a.side == 1 || e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 || (e.dmg_min + e.dmg_max) >= 85)
            {
                b.actors[uid].ap -= td_ap;
                b.actors[uid].spend_skill_fat(td_fat);
                b.actors[uid].used_skill = 1;
                if use_ps_r {
                    b.actors[uid].pocket_sand_uses = b.actors[uid].pocket_sand_uses.saturating_sub(1);
                    if b.actors[uid].pocket_sand_uses == 0 {
                        b.actors[uid].skills &= !SK_POCKET_SAND;
                    }
                }
                b.actors[fi].effects |= EFF_DISTRACTED;
                b.actors[fi].distracted_turns = b.actors[fi].distracted_turns.max(1);
                return Some(1);
            }
        }
    }
    let hk_ap_s = (a.hook_ap as i16).clamp(1, 9);
    let hk_fat_s = (a.hook_fat as i16).max(0);
    if (a.skills & SK_HOOK) != 0 && my_zoc == 0 && a.ap >= hk_ap_s && a.can_afford_skill_fat(a.active_skill_fat_cost(hk_fat_s)) {
        for &fi in foes {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 2 && !e.resists_pull() && !e.is_rooted() && (e.effects & EFF_INDOMITABLE) == 0
                && (e.is_ranged() || (e.flags & FL_HVT_CASTER) != 0 || b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize])
            {
                let mut has_pull_t = false;
                for dir in 0..6 {
                    let nb = b.map.neighbors[e.tile as usize][dir];
                    if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                        && b.map.tile_dist(a.tile, nb) == 1 && (b.map.levels[nb as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    {
                        has_pull_t = true; break;
                    }
                }
                if has_pull_t {
                    let mut p = AttackProfile::primary_of(&a);
                    p.is_ranged = false;
                    p.is_hook = true;
                    p.ap_cost = hk_ap_s;
                    p.fat_cost = hk_fat_s;
                    p.min_r = 2;
                    p.max_r = 2;
                    if execute_attack(b, uid, fi, &p) { return Some(1); }
                }
            }
        }
    }
    None
}
