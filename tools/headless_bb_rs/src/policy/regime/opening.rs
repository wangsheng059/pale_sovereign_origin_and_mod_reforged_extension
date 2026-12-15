//! Early turn utility, morale and creature actions.

use super::*;

pub(super) fn try_equipment_and_rally(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
) -> Option<u8> {
    let StepContext { uid, regime, a, side, my_zoc, n_active_foes, min_ed, .. } = *ctx;

    // 2b. Out-of-ammo ranged units switch to 1H melee sidearm (never hijack unloaded reloadable crossbows/handgonnes!)
    if a.is_ranged() && is_ranged_ammo_depleted(&a) {
        let qh_free = (a.perks & PERK_QUICK_HANDS) != 0 && a.quick_hands_spent == 0;
        let swap_ap: i16 = if qh_free { 0 } else { 4 };
        if a.ap >= swap_ap {
            let act = &mut b.actors[uid];
            act.ap -= swap_ap;
            if qh_free { act.quick_hands_spent = 1; }
            act.effects2 |= EFF2_STEADY_BRACE_BROKEN;
            act.effects2 &= !EFF2_BEARDED_BLADE;
            act.whirling_death_stacks = 0;
            act.flags &= !(FL_IS_RANGED | FL_IS_BOW | FL_IS_XBOW | FL_IS_THROW | FL_IS_LOADED);
            act.skills &= !SK_PRIMARY_RANGED;
            act.skills |= SK_PRIMARY_MELEE;
            act.pri_ap = 4;
            act.pri_fat = 8;
            act.pri_min_r = 1;
            act.pri_max_r = 1;
            act.pri_hit_b = 0;
            act.pri_dist_pen = 0;
            act.ideal_range = 1;
            act.dmg_min = 25;
            act.dmg_max = 40;
            act.arm_mult = 0.70;
            act.dir_mult = 0.25;
            return Some(1);
        }
    }

    // 3. Reload crossbow / handgonne / mortar when unloaded & safe (uses SkillSlot live AP/Fat)
    if (((a.flags & FL_IS_XBOW) != 0 || (a.flags2 & FL2_HAS_FIREARM) != 0)
        && (a.flags & FL_IS_LOADED) == 0
        && (a.skills & SK_RELOAD) != 0
        && a.ammo > 0)
        && my_zoc == 0
    {
        let is_fa = (a.flags2 & FL2_HAS_FIREARM) != 0;
        let (rl_ap, rl_fat) = a.slot_ap_fat(
            if is_fa { SSID_RELOAD_HANDGONNE } else { SSID_RELOAD },
            if is_fa { 6 } else { 4 },
            if is_fa { 15 } else if a.side == 1 { 15 } else { 20 },
        );
        if a.ap >= rl_ap && (!a.uses_fatigue() || a.fat + rl_fat <= a.fat_max) {
            b.actors[uid].ap -= rl_ap;
            if b.actors[uid].uses_fatigue() {
                b.actors[uid].fat = (b.actors[uid].fat + rl_fat).min(b.actors[uid].fat_max);
            }
            if b.actors[uid].ammo > 0 {
                b.actors[uid].ammo -= 1;
            }
            b.actors[uid].flags |= FL_IS_LOADED;
            b.actors[uid].used_skill = 1;
            return Some(1);
        }
    }
    // Exact vanilla `load_mortar_skill.nut`: Engineer reloads an ADJACENT allied unloaded Mortar (`SK_FIRE_MORTAR`), NOT self!
    if (a.skills & SK_LOAD_MORTAR) != 0 && my_zoc == 0 && a.ap >= 4 {
        let mut mortar_uid: Option<usize> = None;
        for i in 0..b.n_actors {
            if i == uid { continue; }
            let al = &b.actors[i];
            if al.alive()
                && al.side == side
                && (al.skills & SK_FIRE_MORTAR) != 0
                && al.mortar_loaded == 0
                && b.map.tile_dist(a.tile, al.tile) == 1
            {
                mortar_uid = Some(i);
                break;
            }
        }
        if let Some(mu) = mortar_uid {
            b.actors[uid].ap -= 4;
            b.actors[uid].used_skill = 1;
            b.actors[mu].mortar_loaded = 1;
            return Some(1);
        }
    }

    // 4. Legal Reforged Recover at high fatigue (`>= 80%` default vs `>= 62%` non-default regimes, aligned with Python Gen75 vs R1/R3!)
    // Suppress far-endgame Recover in strict overwhelming mop-up when the actor still has >=18 fatigue to chase.
    let mut n_living_allies_rec = 0usize;
    for j in 0..b.n_actors {
        let al = &b.actors[j];
        if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && al.morale != MORALE_FLEEING && al.tile >= 0 {
            n_living_allies_rec += 1;
        }
    }
    let mopup_rec = n_active_foes == 0
        || (b.round >= 4 && n_active_foes <= 3 && n_living_allies_rec >= (n_active_foes * 2).max(4));
    let skip_mopup_far_rec = mopup_rec && my_zoc == 0 && min_ed >= 3 && (a.fat_max - a.fat) >= 18;
    let rec_thr = if regime == REGIME_DEFAULT { 0.80 } else { 0.62 };
    if !skip_mopup_far_rec && can_use_recover(&a) && (a.fat as f32) >= (a.fat_max as f32) * rec_thr && !a.is_chief() {
        if execute_recover(&mut b.actors[uid]) {
            return Some(0);
        }
    }

    // 4b. Bannerman / Enemy Officer `actives.rally_the_troops` (slot AP/Fat, default 5 AP / 25 Fat, range 4):
    // First step 1-2 hexes closer (within `ap - ral_ap`) to fleeing/breaking/wavering allies when that brings
    // out-of-range allies into 4-hex radius or reduces BB's `-10 * dist` Resolve falloff; then blow Rally!
    let (ral_ap, ral_fat) = a.slot_ap_fat(SSID_RALLY, 5, 25);
    let (_, ral_rng) = a.slot_range(SSID_RALLY, 0, 4);
    if (a.skills & SK_RALLY) != 0 && a.ap >= ral_ap && (!a.uses_fatigue() || a.fat + ral_fat <= a.fat_max) {
        if (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0 {
            if let Some((rt, mv_ap, mv_fat, mv_steps)) = best_pre_rally_step_tile(b, uid, ral_ap, ral_fat, ral_rng) {
                if move_actor(b, uid, rt, mv_ap, mv_fat, mv_steps) {
                    return Some(1);
                }
            }
        }
        let mut n_break = 0i32;
        let mut n_waver = 0i32;
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            if al.alive() && al.side == side && !al.is_undead() && al.morale != MORALE_IGNORE && b.map.tile_dist(a.tile, al.tile) <= ral_rng {
                if al.morale <= MORALE_BREAKING { n_break += 1; }
                else if al.morale == MORALE_WAVERING { n_waver += 1; }
            }
        }
        if n_break >= 1 || n_waver >= 2 {
            b.actors[uid].ap -= ral_ap;
            if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + ral_fat).min(b.actors[uid].fat_max); }
            b.actors[uid].used_skill = 1;
            let rally_bonus = (b.actor_effective_bravery(uid) * 0.40).round() as i32;
            for i in 0..b.n_actors {
                if i == uid { continue; }
                if b.actors[i].alive() && b.actors[i].side == side && !b.actors[i].is_undead()
                    && b.actors[i].morale != MORALE_IGNORE && b.actors[i].morale < MORALE_STEADY
                    && b.map.tile_dist(a.tile, b.actors[i].tile) <= ral_rng
                {
                    let d = b.map.tile_dist(a.tile, b.actors[i].tile);
                    let ban_b = banner_resolve_aura_bonus(b, i);
                    let chance = (b.actor_effective_bravery(i).round() as i32 + ban_b + rally_bonus - d * 10).clamp(5, 95);
                    if b.rng.randint(1, 100) <= chance {
                        b.actors[i].morale = (b.actors[i].morale + 1).min(MORALE_STEADY);
                    }
                }
            }
            return Some(1);
        }
    }
    None
}

pub(super) fn try_creature_skills(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
) -> Option<u8> {
    let StepContext { uid, a, side, my_zoc, foes, .. } = *ctx;

    // 4c. Gen 85: Enemy Ghost `actives.horrific_scream` (6 AP, 0 Fat, range 1..4) & Ancient Priest `horror`/`miasma`
    if ((a.flags2 & FL2_HAS_HORRIFIC_SCREAM) != 0 || a.has_skill_slot(SSID_HORRIFIC_SCREAM))
        && (a.flags2 & FL2_PALE_GHOST) == 0
    {
        let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_HORRIFIC_SCREAM, 6, 0);
        let (sc_rmin, sc_rmax) = a.slot_range(SSID_HORRIFIC_SCREAM, 1, 4);
        if a.ap >= sc_ap && (!a.uses_fatigue() || a.fat + sc_fat <= a.fat_max) {
            let mut best_ti: Option<usize> = None;
            let mut best_sc = -1e9f32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.is_undead() || fe.morale == MORALE_IGNORE || fe.morale == MORALE_FLEEING { continue; }
                let d = b.map.tile_dist(a.tile, fe.tile);
                if d < sc_rmin || d > sc_rmax { continue; }
                let sc = (60.0 - b.actor_effective_bravery(fi)) + (4 - fe.morale as i32) as f32 * 12.0 - d as f32 * 2.0;
                if sc > best_sc { best_sc = sc; best_ti = Some(fi); }
            }
            if let Some(ti) = best_ti {
                b.actors[uid].ap -= sc_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + sc_fat).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                check_morale_dir(b, ti, -1, -10);
                if b.actors[ti].alive() && (b.map.tile_dist(a.tile, b.actors[ti].tile) <= 1 || (a.effects & EFF_CHAMPION) != 0) {
                    check_morale_dir(b, ti, -1, -10);
                }
                return Some(1);
            }
        }
    }
    if a.has_skill_slot(SSID_HORROR) {
        let (hr_ap, hr_fat) = a.slot_ap_fat(SSID_HORROR, 6, 0);
        let (_, hr_rmax) = a.slot_range(SSID_HORROR, 1, 8);
        if a.ap >= hr_ap && (!a.uses_fatigue() || a.fat + hr_fat <= a.fat_max) {
            let mut best_center: i16 = -1;
            let mut best_cnt = 0i32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.is_undead() || fe.morale == MORALE_IGNORE || fe.morale == MORALE_FLEEING { continue; }
                if b.map.tile_dist(a.tile, fe.tile) > hr_rmax { continue; }
                let mut cnt = 0i32;
                for &fj in foes {
                    let f2 = &b.actors[fj];
                    if !f2.is_undead() && f2.morale != MORALE_IGNORE && f2.morale != MORALE_FLEEING
                        && b.map.tile_dist(fe.tile, f2.tile) <= 1
                    {
                        cnt += 1;
                    }
                }
                if cnt > best_cnt { best_cnt = cnt; best_center = fe.tile; }
            }
            if best_center >= 0 && best_cnt >= 1 {
                b.actors[uid].ap -= hr_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + hr_fat).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                for &fi in foes {
                    if b.actors[fi].alive() && b.map.tile_dist(best_center, b.actors[fi].tile) <= 1 {
                        check_morale_dir(b, fi, -1, -10);
                    }
                }
                return Some(1);
            }
        }
    }
    if a.has_skill_slot(SSID_MIASMA) {
        let (mi_ap, mi_fat) = a.slot_ap_fat(SSID_MIASMA, 6, 0);
        let (_, mi_rmax) = a.slot_range(SSID_MIASMA, 1, 8);
        if a.ap >= mi_ap && (!a.uses_fatigue() || a.fat + mi_fat <= a.fat_max) {
            let mut best_center: i16 = -1;
            let mut best_cnt = 0i32;
            for &fi in foes {
                let fe = &b.actors[fi];
                if fe.is_undead() || b.map.tile_dist(a.tile, fe.tile) > mi_rmax { continue; }
                let mut cnt = 0i32;
                for &fj in foes {
                    if !b.actors[fj].is_undead() && b.map.tile_dist(fe.tile, b.actors[fj].tile) <= 1 {
                        cnt += 1;
                    }
                }
                if cnt > best_cnt { best_cnt = cnt; best_center = fe.tile; }
            }
            if best_center >= 0 && best_cnt >= 2 {
                b.actors[uid].ap -= mi_ap;
                if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + mi_fat).min(b.actors[uid].fat_max); }
                b.actors[uid].used_skill = 1;
                for &fi in foes {
                    if b.actors[fi].alive() && !b.actors[fi].is_undead() && b.map.tile_dist(best_center, b.actors[fi].tile) <= 1 {
                        let dmg = b.rng.randint(8, 14) as i16;
                        apply_direct_hp_damage(b, uid, fi, dmg);
                    }
                }
                return Some(1);
            }
        }
    }

    // 5. Special beast / Pale Mentor / Reforged tactical skills (symmetric for both sides!)
    if (a.skills & SK_WEB) != 0 && my_zoc >= 1 && a.ap >= 4 {
        for &fi in foes {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_rooted() && (e.flags & FL_IMM_ROOT) == 0 {
                b.actors[uid].ap -= 4;
                b.actors[uid].used_skill = 1;
                b.actors[fi].effects |= EFF_WEB;
                return Some(1);
            }
        }
    }

    // 5-unhold. Authentic Unhold `actives.fling_back`: bypasses Shieldwall, flings frontline blocker into backline
    // & steps straight into the vacated tile ignoring ZoC!
    if (a.skills & SK_FLING_BACK) != 0 && my_zoc >= 1 && !a.is_rooted() && a.ap >= 4
        && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(20) <= a.fat_max)
    {
        let mut best_ft: Option<usize> = None;
        let mut best_fsc = 35.0f32;
        for &fi in foes {
            let e = &b.actors[fi];
            if b.map.tile_dist(a.tile, e.tile) != 1 {
                continue;
            }
            if (e.flags & FL_IMM_KB) != 0 || e.is_rooted() || (e.effects & EFF_INDOMITABLE) != 0 {
                continue;
            }
            let dest = find_fling_dest(b, a.tile, e.tile);
            if dest < 0 {
                continue;
            }
            let has_stance = (e.effects & (EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE)) != 0;
            let drop_lvl = (b.map.levels[e.tile as usize] - b.map.levels[dest as usize]).max(0);
            // Check whether stepping into `e.tile` puts the Unhold adjacent to a backline ranged/caster/wounded unit
            let mut opens_backline = false;
            for dir in 0..6 {
                let nb = b.map.neighbors[e.tile as usize][dir];
                if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                    let ou = b.occ_actor[nb as usize] as usize;
                    let oa = &b.actors[ou];
                    if oa.alive() && oa.side != side && (oa.is_ranged() || oa.is_chief() || (oa.flags & FL_HVT_CASTER) != 0 || oa.hp_pct() < 0.55) {
                        opens_backline = true;
                        break;
                    }
                }
            }
            let sc = if has_stance { 85.0 } else { 0.0 }
                + if e.has_shield() { 38.0 } else { 0.0 }
                + if my_zoc >= 2 { 32.0 } else { 0.0 }
                + if opens_backline { 48.0 } else { 0.0 }
                + (drop_lvl as f32) * 28.0;
            if sc > best_fsc {
                best_fsc = sc;
                best_ft = Some(fi);
            }
        }
        if let Some(ti) = best_ft {
            if execute_fling_back(b, uid, ti) {
                return Some(1);
            }
        }
    }
    None
}
