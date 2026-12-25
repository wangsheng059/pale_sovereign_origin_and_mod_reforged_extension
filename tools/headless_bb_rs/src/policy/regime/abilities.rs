//! Spell casting, rescues and special abilities.

use super::*;

pub(super) fn try_mentor_skills(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
) -> Option<u8> {
    let StepContext { uid, a, side, foes, min_ed, .. } = *ctx;

    // 5a. Pale Mentor / Necromancer: Unleash equipped undead/living coffin pet (uses exact `pet_profile` or Pale Lich Guard in procgen)
    if a.is_chief() && (a.skills & SK_UNLEASH_LICH) != 0 && b.lich_deployed == 0 && b.n_actors < MAX_ACTORS && (b.round <= 2 || min_ed <= 11) {
        let (u_ap, u_fat) = if (a.flags2 & FL2_LIVE_SKILLS) != 0 {
            a.slot_ap_fat(SSID_UNLEASH_PET, 3, 15)
        } else {
            a.slot_ap_fat(SSID_UNLEASH_PET, 4, 0)
        };
        if a.ap >= u_ap && a.can_afford_skill_fat(u_fat) {
            let mut best_lt: i16 = -1;
            let mut best_ed = 99i32;
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0
                    && b.occ_actor[nb as usize] < 0
                    && b.map.static_blocked[nb as usize] == 0
                    && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                {
                    let mut nd = 99;
                    for &fi in foes {
                        nd = nd.min(b.map.tile_dist(nb, b.actors[fi].tile));
                    }
                    if nd < best_ed {
                        best_ed = nd;
                        best_lt = nb;
                    }
                }
            }
            if best_lt >= 0 && crate::policy::spawn_pet_from_profile(b, uid, best_lt) {
                b.lich_deployed = 1;
                b.actors[uid].ap -= u_ap;
                b.actors[uid].spend_skill_fat(u_fat);
                b.actors[uid].used_skill = 1;
                b.actors[uid].skills &= !SK_UNLEASH_LICH;
                b.actors[uid].flags2 &= !FL2_HAS_UNLEASH_PET;
                for si in 0..(b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                    if b.actors[uid].skill_slots[si].ssid == SSID_UNLEASH_PET {
                        b.actors[uid].skill_slots[si].flags &= !SSLOT_FL_USABLE;
                    }
                }
                return Some(1);
            }
        }
    }

    if a.is_pale_ghost() {
        if let Some(action) = ghost_policy_action(b, uid, foes) {
            if execute_ghost_skill(b, uid, action.kind, action.target_uid as usize) {
                return Some(1);
            }
        }
    }

    // 5b. Pale Mentor: use the equipped staff profile and prioritize finishing or splashing enemies.
    if can_cast_weaken(&a, b.round) {
        let target = foes.iter().copied()
            .map(|fi| (fi, weaken_target_score(b, uid, fi)))
            .filter(|&(_, score)| score > 0.0)
            .max_by(|x, y| x.1.total_cmp(&y.1).then(y.0.cmp(&x.0)));
        if target.is_some_and(|(ti, _)| execute_weaken(b, uid, ti)) {
            return Some(1);
        }
    }

    // 5c. Pale Corpse Explosion (exact `bgp_corpse_explosion_skill.nut` via `slot_ap_fat`, root `skTileOk`, & `execute_corpse_explosion_skill`)
    let (ce_ap_s, ce_fat_s) = a.slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12);
    let (ce_rmin_s, ce_rmax_s) = a.slot_range(SSID_CORPSE_EXPLOSION, 1, 6);
    if (a.skills & SK_CORPSE_EXP) != 0
        && !a.is_live_slot_root_unusable(SSID_CORPSE_EXPLOSION)
        && (a.has_skill_slot(SSID_CORPSE_EXPLOSION) || (a.flags2 & FL2_LIVE_SKILLS) == 0)
        && a.ap >= ce_ap_s
        && a.can_afford_skill_fat(ce_fat_s)
    {
        let w_s = a.effective_necro_will() as f32;
        let mut best_ct: i16 = -1;
        let mut best_val = 0.0f32;
        for t in 0..b.map.n_tiles {
            let td = b.map.tile_dist(a.tile, t as i16);
            if (b.corpse_tile[t] & CORPSE_PRESENT) != 0
                && td >= ce_rmin_s
                && td <= ce_rmax_s
                && b.is_root_skill_tile_ok(uid, SSID_CORPSE_EXPLOSION, t as i16)
            {
                let c_hp = b.corpse_max_hp[t].max(1) as f32;
                let c_arm = b.corpse_armor[t].max(0) as f32;
                let est_blunt = c_hp * (0.20 + w_s * 0.0025);
                let est_cut = c_arm * 0.25;
                let mut eh = 0i32;
                let mut val = 0.0f32;
                for i in 0..b.n_actors {
                    if b.actors[i].alive() && !b.actors[i].non_combatant() && b.actors[i].side != side
                        && b.map.tile_dist(t as i16, b.actors[i].tile) <= 1
                    {
                        eh += 1;
                        let est_d = est_blunt + est_cut;
                        val += est_d + if est_d >= (b.actors[i].hp as f32 + b.actors[i].body_arm as f32 * 0.5) { 45.0 } else { 0.0 };
                    }
                }
                if (eh >= 2 || (eh == 1 && val >= 70.0)) && val > best_val {
                    best_val = val;
                    best_ct = t as i16;
                }
            }
        }
        if best_ct >= 0 && execute_corpse_explosion_skill(b, uid, best_ct) {
            return Some(1);
        }
    }

    // 5d. Raise Undead: distinguish local `SK_BGP_RAISE` (2/11/99 or 3/14/99, 45% HP and remaining armor) vs vanilla `SK_RAISE_UNDEAD` (5/20/9)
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
            (ra, rf, a.slot_range(SSID_RAISE_UNDEAD, 1, 99).1)
        };
        if (is_bgp || can_raise_in_peace(b, uid)) && a.ap >= r_ap && a.can_afford_skill_fat(r_fat) {
            let mut best_rt: i16 = -1;
            let mut best_rv = -1i32;
            for t in 0..b.map.n_tiles {
                if (b.corpse_tile[t] & CORPSE_PRESENT) != 0
                    && (b.corpse_tile[t] & CORPSE_GUARD) == 0
                    && (b.corpse_raise_info(t).0 & CORPSE_RFLAG_UNRAISABLE) == 0
                    && b.occ_actor[t] < 0
                    && b.map.tile_dist(a.tile, t as i16) <= r_rng
                    && b.is_root_skill_tile_ok(uid, SSID_RAISE_UNDEAD, t as i16)
                {
                    let shot_b = if (b.corpse_tile[t] & 4) != 0 { 120 } else { 0 };
                    let q = (b.corpse_max_hp[t] as i32) + (b.corpse_armor[t] as i32) / 2 + shot_b;
                    if q > best_rv {
                        best_rv = q;
                        best_rt = t as i16;
                    }
                }
            }
            if best_rt >= 0 && execute_raise_undead_skill(b, uid, best_rt, is_bgp) {
                return Some(1);
            }
        }
    }

    // 5e. Pale Chief adjacent summon (strictly MaxRange == 1; shares exact mastery/cost/free-pool/skTileOk helper with explicit search!)
    if a.is_chief() && b.n_actors < MAX_ACTORS {
        for &(want_zombie, sk_bit, ssid, free_cnt) in &[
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
            let mut best_st: i16 = -1;
            let mut best_ed = 99i32;
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0
                    && b.occ_actor[nb as usize] < 0
                    && b.map.static_blocked[nb as usize] == 0
                    && b.is_root_skill_tile_ok(uid, ssid, nb)
                {
                    let mut nd = 99;
                    for &fi in foes {
                        nd = nd.min(b.map.tile_dist(nb, b.actors[fi].tile));
                    }
                    if nd < best_ed {
                        best_ed = nd;
                        best_st = nb;
                    }
                }
            }
            if best_st >= 0 && execute_pale_summon_rs(b, uid, best_st, Some(want_zombie), slot_opt) {
                return Some(1);
            }
        }
    }

    // 5f. Pale Mentor: Flesh Reforge (single-pass cost `#117` + live `skTgtOk` guard `#118`)
    let rf_slot_opt = a.find_skill_slot_idx(SSID_FLESH_REFORGE);
    let (rf_ap, rf_fat) = a.necro_spell_ap_fat(SSID_FLESH_REFORGE, 4, a.reforge_ap, a.reforge_fat);
    let rf_rng = (a.reforge_range as i32).max(1);
    if (a.skills & SK_FLESH_REFORGE) != 0
        && !a.is_live_slot_root_unusable(SSID_FLESH_REFORGE)
        && a.ap >= rf_ap
        && a.can_afford_skill_fat(rf_fat)
    {
        let mut best_ht: Option<usize> = None;
        let mut best_sc = -1.0f32;
        for i in 0..b.n_actors {
            if !b.is_root_skill_target_ok(uid, rf_slot_opt, SSID_FLESH_REFORGE, i) { continue; }
            let al = &b.actors[i];
            if !al.alive() || al.side != side || !al.is_undead() || al.is_summon() { continue; }
            if b.map.tile_dist(a.tile, al.tile) > rf_rng { continue; }
            let has_bone = (al.effects & EFF_GRAFT_BONE) != 0;
            let has_tendon = (al.effects & EFF_GRAFT_TENDON) != 0;
            if has_bone && has_tendon { continue; }
            if find_adj_or_self_corpse(b, al.tile) < 0 { continue; }
            let sc = (if al.is_lich() { 60.0 } else { 30.0 })
                + (if !has_bone { 40.0 } else { 20.0 })
                + (1.0 - al.hp_pct()) * 35.0;
            if sc > best_sc {
                best_sc = sc;
                best_ht = Some(i);
            }
        }
        if let Some(ti) = best_ht {
            if execute_flesh_reforge(b, uid, ti) {
                return Some(1);
            }
        }
    }

    // 5g. Pale Mentor: Curse of Ages (Gen 88 #18: 6/24 [5/18], r=1..7 [8], 7-hex AoE over any legal center tile, refreshable)
    let (cu_ap_s, cu_fat_s) = a.slot_ap_fat(SSID_CURSE_AGES, 6, 24);
    let (cu_rmin_s, cu_rmax_s) = a.slot_range(SSID_CURSE_AGES, 1, 7);
    if (a.skills & SK_CURSE_AGES) != 0 && a.ap >= cu_ap_s && a.can_afford_skill_fat(cu_fat_s) {
        let cu_slot_opt = a.find_skill_slot_idx(SSID_CURSE_AGES);
        let centers = score_curse_of_ages_centers(b, uid, foes, cu_slot_opt, cu_rmin_s, cu_rmax_s, 0.45, 0.10);
        if let Some(&(best_cs, best_ct, _)) = centers.first() {
            if best_cs > 24.0 && execute_curse_of_ages_tile_rs(b, uid, best_ct) {
                return Some(1);
            }
        }
    }

    // 5h. Pale Mentor: Necro Infusion (Gen 88 #19: 4/12 [3/9], r=1..8, heal+fat restore, refreshable) vs Possess Undead
    let (inf_ap_s, inf_fat_s) = a.slot_ap_fat(SSID_NECRO_INFUSION, 4, 12);
    let (inf_rmin_s, inf_rmax_s) = a.slot_range(SSID_NECRO_INFUSION, 1, 8);
    let can_inf_now = (a.skills & SK_INFUSE) != 0 && a.ap >= inf_ap_s && a.can_afford_skill_fat(inf_fat_s);
    let pos_slot_opt = a.find_skill_slot_idx(SSID_POSSESS_UNDEAD);
    let (pos_ap_s, pos_fat_s) = a.necro_spell_ap_fat(SSID_POSSESS_UNDEAD, 2, a.possess_ap, a.possess_fat);
    let pos_rng_s = (a.possess_range as i32).max(1);
    let can_pos_now = (a.skills & SK_POSSESS) != 0
        && !a.is_live_slot_root_unusable(SSID_POSSESS_UNDEAD)
        && a.ap >= pos_ap_s
        && can_raise_in_peace(b, uid)
        && a.can_afford_skill_fat(pos_fat_s);
    if can_inf_now || can_pos_now {
        let mut best_inf: Option<usize> = None;
        let mut best_inf_sc = 0.0f32;
        let mut best_pos: Option<usize> = None;
        let mut best_pos_sc = 0.0f32;
        for i in 0..b.n_actors {
            let al = &b.actors[i];
            if !al.alive() || al.side != side || !al.is_undead() || al.is_stunned() || i == uid { continue; }
            let d_al = b.map.tile_dist(a.tile, al.tile);
            let mut al_ed = 99;
            for &fi in foes {
                al_ed = al_ed.min(b.map.tile_dist(al.tile, b.actors[fi].tile));
            }
            if al_ed > 5 { continue; }
            let base_dps = 0.5 * ((al.dmg_min + al.dmg_max) as f32);
            let inf_fresh = al.infusion_turns == 0 && (al.effects & EFF_INFUSED) == 0;
            let inf_need_heal = al.hp < al.hp_max && (al.hp_pct() < 0.75 || al.infusion_turns <= 1);
            if can_inf_now && d_al >= inf_rmin_s && d_al <= inf_rmax_s && (inf_fresh || inf_need_heal) && !al.is_summon() {
                let swing_bonus = if inf_fresh && al.is_turn_done == 0 && ((al.ap_max + 4) / al.pri_ap.max(4) as i16 > al.ap_max / al.pri_ap.max(4) as i16 || al_ed >= 2) { 35.0 } else { 0.0 };
                let heal_bonus = if al.hp < al.hp_max { (1.0 - al.hp_pct()) * 40.0 } else { 0.0 };
                let sc = if inf_fresh { base_dps + swing_bonus + if al.is_2h() { 25.0 } else { 0.0 } + heal_bonus } else { heal_bonus + 12.0 };
                if sc > best_inf_sc {
                    best_inf_sc = sc;
                    best_inf = Some(i);
                }
            }
            if can_pos_now
                && (a.is_chief() || al.flags & FL_IS_ZOMBIE != 0)
                && b.is_root_skill_target_ok(uid, pos_slot_opt, SSID_POSSESS_UNDEAD, i)
                && d_al <= pos_rng_s
                && al.possessed_turns == 0
                && (al.effects & EFF_POSSESSED) == 0
            {
                let sc = base_dps * 1.15 + if al_ed <= 2 { 30.0 } else { 0.0 } + if al.is_lich() { 25.0 } else { 0.0 };
                if sc > best_pos_sc {
                    best_pos_sc = sc;
                    best_pos = Some(i);
                }
            }
        }
        if best_inf.is_some() && best_inf_sc >= best_pos_sc {
            let ti = best_inf.unwrap();
            if execute_necro_infusion_rs(b, uid, ti) {
                return Some(1);
            }
        } else if let Some(ti) = best_pos {
            if execute_possess_skill(b, uid, ti) {
                return Some(1);
            }
        }
    }
    None
}

pub(super) fn try_rescues_and_oath_skills(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
    living_tactics: bool,
) -> Option<u8> {
    let StepContext { uid, regime, a, side, my_zoc, foes, n_active_foes, .. } = *ctx;

    // 5i. Reforged tactical rescues: Covered disengage / Footwork / Rotation / Cover Ally
    let has_mc_ab = !a.is_rooted()
        && (a.move_under_cover_ready != 0
            || ((a.tac_abil_mask & TAC_RF_MOVE_UNDER_COVER) != 0 && (a.effects & EFF_COVERED_BY_ALLY) != 0)
            || ((a.flags2 & FL2_LIVE_SKILLS) == 0 && (a.effects & EFF_COVERED_BY_ALLY) != 0))
        && !a.is_live_slot_root_unusable(SSID_MOVE_UNDER_COVER);
    let cur_bad_mc = b.map.movement_key(a.tile as usize);
    let (mc_ap, mc_fat) = a.passing_step_mode_ap_fat(cur_bad_mc, 3);
    if has_mc_ab && my_zoc >= 1 && a.ap >= mc_ap && a.can_afford_skill_fat(mc_fat) {
        let mut best_esc: i16 = -1;
        let mut best_ed = -1i32;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                && zoc_count_at(b, nb, side) == 0
            {
                let mut nd = 99;
                for &fi in foes { nd = nd.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                if nd > best_ed { best_ed = nd; best_esc = nb; }
            }
        }
        if best_esc >= 0 && move_actor_opts(b, uid, best_esc, mc_ap, mc_fat, 1, true) {
            b.actors[uid].used_skill = 1;
            b.actors[uid].move_under_cover_ready = 0;
            return Some(1);
        }
    }
    if (a.skills & SK_FOOTWORK) != 0 && !crate::policy::is_scripted(b, &a, SSID_FOOTWORK) && my_zoc >= 1 && !a.is_rooted() && a.ap >= 3 && a.can_afford_skill_fat(20) && (a.is_ranged() || a.is_chief() || (!a.has_shield() && a.hp_pct() < 0.42)) {
        let mut best_fw: i16 = -1;
        let mut best_ed = -1i32;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                && zoc_count_at(b, nb, side) == 0
            {
                let mut nd = 99;
                for &fi in foes { nd = nd.min(b.map.tile_dist(nb, b.actors[fi].tile)); }
                if nd > best_ed { best_ed = nd; best_fw = nb; }
            }
        }
        if best_fw >= 0 && move_actor_opts(b, uid, best_fw, 3, 20, 1, true) {
            b.actors[uid].used_skill = 1;
            return Some(1);
        }
    }
    let (rot_ap_s, rot_fat_s) = a.slot_ap_fat(SSID_ROTATION, 4, 25);
    let places_scripted = crate::policy::is_scripted(b, &a, SSID_ROTATION);
    if (a.skills & SK_ROTATION) != 0
        && !places_scripted
        && !a.is_rooted()
        && !a.is_live_slot_root_unusable(SSID_ROTATION)
        && a.ap >= rot_ap_s
        && a.can_afford_skill_fat(rot_fat_s)
        && my_zoc == 0
        && !a.is_ranged()
        && !a.is_chief()
        && (a.has_shield() || a.hp_pct() >= 0.60)
    {
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive()
                    && al.side == side
                    && !al.is_rooted()
                    && !al.is_stunned()
                    && !al.is_immobile_mortar()
                    && (al.effects & EFF_UNHOLD_RACIAL) == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 1
                {
                    let az = zoc_count_at(b, al.tile, side);
                    let ranged_or_chief_extract = az >= 1
                        && (al.is_chief() || al.is_ranged())
                        && (a.has_shield()
                            || a.ideal_range <= 1
                            || (a.hp_pct() >= 0.75 && a.body_arm >= 210 && (a.body_arm as i32 + a.head_arm as i32) >= 380));
                    let cracked_armor_rescue = az >= 1
                        && (al.body_arm <= 35
                            || (al.body_arm_max > 0 && (al.body_arm as f32) < 0.25 * (al.body_arm_max as f32)))
                        && al.hp_pct() < 0.65
                        && a.hp_pct() >= 0.72
                        && (a.body_arm as i32) >= 110
                        && (az >= 2 || !al.has_shield());
                    let need_rescue = ranged_or_chief_extract
                        || cracked_armor_rescue
                        || (az >= 1 && al.hp_pct() < 0.42);
                    if need_rescue
                        && !crate::policy::is_futile_or_sacrificial_rotation_rs(
                            b,
                            uid,
                            au,
                            rot_ap_s,
                            rot_fat_s,
                            false,
                            foes,
                        )
                    {
                        let t_me = a.tile;
                        let t_al = al.tile;
                        let u_pre_zoc = zoc_count_at(b, t_me, side);
                        let al_pre_zoc = zoc_count_at(b, t_al, side);
                        b.actors[uid].ap -= rot_ap_s;
                        b.actors[uid].spend_skill_fat(rot_fat_s);
                        b.actors[uid].used_skill = 1;
                        b.actors[uid].last_rot_partner_uid = au as i16;
                        b.actors[uid].tile = t_al;
                        b.actors[au].tile = t_me;
                        if al_pre_zoc >= 1 && u_pre_zoc == 0 {
                            b.actors[au].rot_rescued_round = b.round;
                        } else if u_pre_zoc >= 1 && al_pre_zoc == 0 {
                            b.actors[uid].rot_rescued_round = b.round;
                        }
                        b.occ_actor[t_al as usize] = uid as i16;
                        b.occ_actor[t_me as usize] = au as i16;
                        b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                        b.refresh_dynamic_auras();
                        return Some(1);
                    }
                }
            }
        }
    }
    // Self-Escape Rotation for engaged Ranged/Caster swapping onto an adjacent 0-ZoC Shieldbearer,
    // 1-tile frontliner, or heavy armored Reach-2 ally.
    if (a.skills & SK_ROTATION) != 0 && !places_scripted && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_ROTATION)
        && my_zoc >= 1 && (a.is_ranged() || a.is_chief())
        && a.ap >= rot_ap_s && a.can_afford_skill_fat(rot_fat_s)
    {
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive() && al.side == side && !al.is_rooted() && !al.is_stunned()
                    && !al.is_immobile_mortar() && (al.effects & EFF_UNHOLD_RACIAL) == 0
                    && !al.is_ranged() && !al.is_chief()
                    && (al.has_shield()
                        || al.ideal_range <= 1
                        || (al.hp_pct() >= 0.75 && al.body_arm >= 210 && (al.body_arm as i32 + al.head_arm as i32) >= 380))
                    && al.hp_pct() >= 0.55
                    && (al.effects & (EFF_SHIELDWALL | EFF_SPEARWALL)) == 0
                    && zoc_count_at(b, al.tile, side) == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 1
                    && !crate::policy::is_futile_or_sacrificial_rotation_rs(
                        b,
                        uid,
                        au,
                        rot_ap_s,
                        rot_fat_s,
                        true,
                        foes,
                    )
                {
                    let t_me = a.tile;
                    let t_al = al.tile;
                    let u_pre_zoc = zoc_count_at(b, t_me, side);
                    let al_pre_zoc = zoc_count_at(b, t_al, side);
                    b.actors[uid].ap -= rot_ap_s;
                    b.actors[uid].spend_skill_fat(rot_fat_s);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].last_rot_partner_uid = au as i16;
                    b.actors[uid].tile = t_al;
                    b.actors[au].tile = t_me;
                    if al_pre_zoc >= 1 && u_pre_zoc == 0 {
                        b.actors[au].rot_rescued_round = b.round;
                    } else if u_pre_zoc >= 1 && al_pre_zoc == 0 {
                        b.actors[uid].rot_rescued_round = b.round;
                    }
                    b.occ_actor[t_al as usize] = uid as i16;
                    b.occ_actor[t_me as usize] = au as i16;
                    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                    b.refresh_dynamic_auras();
                    return Some(1);
                }
            }
        }
    }
    let cover_fat = a.active_skill_fat_cost(20);
    let scripted = |b: &FlatBattleState, ssid: u8| crate::policy::is_scripted(b, &a, ssid);
    if (a.skills & SK_COVER_ALLY) != 0 && !scripted(b, SSID_COVER_ALLY) && a.has_shield() && a.hp_pct() >= 0.55
        && a.ap >= 4 && a.can_afford_skill_fat(cover_fat + 15) {
        let pri_c = AttackProfile::primary_of(&a);
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive_on_map() && al.side == side && (al.effects & EFF_COVERED_BY_ALLY) == 0 && can_ally_escape_under_cover(b, au) {
                    let az = zoc_count_at(b, al.tile, side);
                    let hp = al.hp_pct();
                    let torn_armor = f32::from(al.body_arm) < f32::from(al.body_arm_max.max(1)) * 0.35;
                    let old_cover = al.is_chief() || al.is_ranged() || (!al.has_shield() && hp <= 0.40);
                    let wounded = if al.has_shield() { hp <= 0.28 && az >= 2 } else { hp <= 0.55 && torn_armor };
                    let g83_cov = (b.g83_tac_mask & 2) != 0 && regime != REGIME_ENEMY_AGGRO && a.faction == 1
                        && !al.has_shield() && (al.pri_max_r >= 2 || hp <= 0.55 || (az >= 2 && hp <= 0.72));
                    if az >= 1 && (old_cover || (living_tactics && wounded) || g83_cov) {
                        let can_kill_pin = a.ap >= pri_c.ap_cost && foes.iter().any(|&fi| {
                            let fe = &b.actors[fi];
                            b.map.tile_dist(al.tile, fe.tile) == 1 && b.map.tile_dist(a.tile, fe.tile) == 1
                                && calc_hitchance(b, uid, fi, &pri_c) >= 50
                                && expected_damage_against(b, uid, fi, &pri_c).0 * 1.10 >= (fe.hp as f32)
                        });
                        if !can_kill_pin && execute_cover_ally_rs(b, uid, au) {
                            return Some(1);
                        }
                    }
                }
            }
        }
    }
    // 5j. Bow `rf_arrow_to_the_knee` (Gen 88 #21: 4 AP / 20 Fat, hit -10, dist_pen -4, 1.0x dmg, no stagger, leg-immune gate)
    let (ak_ap_s, ak_fat_s) = a.slot_ap_fat(SSID_ARROW_KNEE, 4, 20);
    let (ak_rmin_s, ak_rmax_s) = a.slot_range(SSID_ARROW_KNEE, 2, 7);
    // No behavior of the live AI lists this shot.
    let knows_ak_s = (a.skills & SK_ARROW_KNEE) != 0 && (!b.has_own_ai(uid) || b.is_mirror);
    if knows_ak_s && my_zoc == 0 && has_usable_ammo(&a) && a.ap >= ak_ap_s && a.can_afford_skill_fat(ak_fat_s) {
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            let elev_b = (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).max(0) as i32;
            if e.uses_fatigue() && (e.perks2 & PERK2_IMM_LEG) == 0 && !e.is_ranged() && e.knee_arrow_turns == 0 && (e.effects & EFF_KNEE_ARROW) == 0
                && d >= ak_rmin_s && d <= ak_rmax_s + elev_b && ((e.flags & FL_HVT_ELITE) != 0 || e.is_2h()) && has_los(&b.map, a.tile, e.tile)
            {
                let mut p = AttackProfile::primary_of(&a);
                p.is_ranged = true;
                p.is_knee_arrow = true;
                p.ap_cost = ak_ap_s;
                p.fat_cost = ak_fat_s;
                p.fat_is_final = true;
                p.min_r = ak_rmin_s;
                p.max_r = ak_rmax_s;
                p.hit_bonus = -10;
                p.dist_pen = a.quoted_dist(SSID_ARROW_KNEE, -4);
                p.dmg_mult = 1.0;
                execute_attack(b, uid, fi, &p);
                return Some(1);
            }
        }
    }

    // 5k. Pale Oath Actives (Gen 88 #29, #30):
    if (a.skills & SK_PALE_SOUL_CHAIN) != 0 && b.soul_chain_avail != 0 && b.soul_chain_marked_uid < 0 {
        let (sc_ap_s, sc_fat_s) = a.slot_ap_fat(SSID_PALE_SOUL_CHAIN, 4, 16);
        let (sc_rmin_s, sc_rmax_s) = a.slot_range(SSID_PALE_SOUL_CHAIN, 1, 6);
        let thr = if b.soul_chain_thr > 0 { b.soul_chain_thr as i32 } else { 30 };
        if a.ap >= sc_ap_s && a.can_afford_skill_fat(sc_fat_s) {
            let mut best_sc_t: Option<usize> = None;
            let mut best_sc_v = 0.0f32;
            for &fi in foes {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (e.flags2 & FL2_SOUL_COLLECTIBLE) != 0 && d >= sc_rmin_s && d <= sc_rmax_s && (e.hp as i32) * 100 <= (e.hp_max.max(1) as i32) * thr {
                    let s = enemy_threat_score(e);
                    if s > best_sc_v { best_sc_v = s; best_sc_t = Some(fi); }
                }
            }
            if let Some(ti) = best_sc_t {
                if execute_pale_soul_chain_rs(b, uid, ti) {
                    return Some(1);
                }
            }
        }
    }
    if (a.skills & SK_PALE_SOUL_BIND) != 0 && b.soul_bind_avail != 0 && b.soul_bind_used == 0 && b.n_actors < MAX_ACTORS {
        let (sb_ap_s, sb_fat_s) = a.slot_ap_fat(SSID_PALE_SOUL_BIND, 4, 20);
        if a.ap >= sb_ap_s && a.can_afford_skill_fat(sb_fat_s) {
            let mut best_bt: i16 = -1;
            let mut best_bv = -1i32;
            for t in 0..b.map.n_tiles {
                let cf = b.corpse_tile[t];
                if (cf & CORPSE_PRESENT) != 0 && (cf & CORPSE_GUARD) == 0 && (cf & CORPSE_SOULBIND) != 0 && b.occ_actor[t] < 0 {
                    let q = (b.corpse_max_hp[t] as i32) + (b.corpse_armor[t] as i32);
                    if q > best_bv { best_bv = q; best_bt = t as i16; }
                }
            }
            if best_bt >= 0 && execute_pale_soul_bind_rs(b, uid, best_bt) {
                return Some(1);
            }
        }
    }
    if !a.is_chief() && !a.is_ranged() && my_zoc == 0 {
        if let Some(p) = crate::policy::field_skills::shot_ready(b, uid) {
            let best = foes.iter().copied().filter(|&fi| {
                crate::policy::field_skills::shot_target(b, uid, fi, &p)
                    && b.corpse_tile[b.actors[fi].tile as usize] == 0
            }).max_by(|&i, &j| enemy_threat_score(&b.actors[i]).total_cmp(&enemy_threat_score(&b.actors[j])));
            if let Some(ti) = best {
                if crate::policy::field_skills::fire_shot(b, uid, ti) {
                    record_regime_probe(CandidateAction::new(PALE_CORPSE_SHOT_KIND, a.tile, ti as i16, 92));
                    return Some(1);
                }
            }
        }
    }
    if (a.skills & SK_PALE_SOUL_STRIKE) != 0 && a.disarm_turns == 0 {
        let (ss_ap_s, ss_fat_s) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
        let (ss_rmin_s, ss_rmax_s) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
        if a.ap >= ss_ap_s && a.can_afford_skill_fat(ss_fat_s) {
            for &fi in foes {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if d >= ss_rmin_s && d <= ss_rmax_s
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    && (e.prey_turns == 0 || (e.flags & FL_HVT_ELITE) != 0)
                {
                    if execute_pale_soul_strike_rs(b, uid, fi) { return Some(1); }
                }
            }
        }
    }

    // 5l. Reforged `rf_passing_step` (Gen 88 #38: cost from standing tile `a.tile`, dl=0)
    //     & `rf_hold_steady` (1/battle company-wide 4-tile aura, exact 7 AP / 30 Fat)
    if (a.skills & SK_PASSING_STEP) != 0 && !scripted(b, SSID_PASSING_STEP) && a.passing_step_ready != 0 && !a.is_rooted() && !a.has_shield() && my_zoc >= 2
        && !a.is_live_slot_root_unusable(SSID_PASSING_STEP)
    {
        let (ps_ap, ps_fat) = a.passing_step_mode_ap_fat(b.map.movement_key(a.tile as usize), 2);
        let pri_ap_ps = (a.pri_ap as i16).max(4);
        if a.ap >= ps_ap && a.can_afford_skill_fat(ps_fat) {
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                    && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                    && has_adjacent_hostile_within_lvl1(b, nb, side)
                    && zoc_count_at(b, nb, side) < my_zoc
                    && !is_unshielded_encirclement_pocket_rs(
                        b,
                        uid,
                        nb,
                        a.ap - ps_ap,
                        if a.is_uc_deathless() { (a.fat_max - (a.fat + ps_fat) - 1).max(0) } else if a.uses_fatigue() { (a.fat_max - (a.fat + ps_fat)).max(0) } else { 999 },
                        pri_ap_ps,
                        foes,
                        false,
                    )
                {
                    b.actors[uid].passing_step_ready = 0;
                    if move_actor_opts(b, uid, nb, ps_ap, ps_fat, 1, true) {
                        on_actor_used_active_skill(b, uid, false);
                        return Some(1);
                    }
                    break;
                }
            }
        }
    }

    // 5m. Tier 5 Shield Knock-Back Dislodge & High-Ground Seizure (strict Kill First > Push boundary)
    if my_zoc >= 1 && a.has_shield() && !a.is_ranged() && !a.is_chief() {
        let overwhelming_a = movement::is_overwhelming_endgame_mopup_r(b, side, foes, n_active_foes);
        let pri_kb = AttackProfile::primary_of(&a);
        let pri_kb_fat = if pri_kb.fat_is_final {
            pri_kb.fat_cost
        } else {
            a.active_skill_fat_cost(pri_kb.fat_cost)
        };
        let has_adj_lethal = a.disarm_turns == 0
            && !pri_kb.is_ranged
            && 1 >= pri_kb.min_r
            && 1 <= pri_kb.max_r
            && a.ap >= pri_kb.ap_cost
            && a.can_afford_skill_fat(pri_kb_fat)
            && foes.iter().any(|&fi| {
                let e = &b.actors[fi];
                e.alive()
                    && e.tile >= 0
                    && b.map.tile_dist(a.tile, e.tile) == 1
                    && (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 1
                    && (e.hp <= 28
                        || e.hp_pct() <= 0.35
                        || expected_damage_against(b, uid, fi, &pri_kb).0
                            * if b.map.levels[e.tile as usize] > b.map.levels[a.tile as usize] { 0.88 } else { 1.0 }
                            >= (e.hp as f32) * 0.85)
            });
        if !has_adj_lethal {
            let mut best_kb: Option<(f32, usize)> = None;
            for &fi in foes {
                let e = &b.actors[fi];
                if !e.alive() || e.tile < 0 || b.map.tile_dist(a.tile, e.tile) != 1 {
                    continue;
                }
                let (kb_ok, kb_self, kb_ally) = eval_shield_uphill_dislodge_and_seize_rs(
                    b,
                    uid,
                    a.tile,
                    a.ap,
                    0,
                    fi,
                    n_active_foes,
                    overwhelming_a,
                );
                if kb_ok && (kb_self || kb_ally) {
                    let sc = enemy_threat_score(e) + if kb_self { 36.0 } else { 24.0 };
                    if best_kb.map_or(true, |(bs, _)| sc > bs) {
                        best_kb = Some((sc, fi));
                    }
                }
            }
            if let Some((_, best_fi)) = best_kb {
                let kb_slot_opt = a.find_skill_slot_idx(SSID_KNOCK_BACK);
                let (kb_ap, kb_fat) = a.slot_ap_fat(SSID_KNOCK_BACK, 4, 20);
                let kb_hit_bonus = kb_slot_opt
                    .and_then(|si| {
                        let sl = a.skill_slots[si];
                        if sl.hit_bonus != 0 { Some(sl.hit_bonus as i32) } else { None }
                    })
                    .unwrap_or(25);
                let mut p = AttackProfile::primary_of(&a);
                p.is_ranged = false;
                p.is_knockback = true;
                p.ap_cost = kb_ap;
                p.fat_cost = kb_fat;
                p.fat_is_final = true;
                p.min_r = 1;
                p.max_r = 1;
                p.hit_bonus = kb_hit_bonus;
                p.dmg_mult = 0.0;
                let sl_idx = kb_slot_opt.map_or(-1, |i| i as i8);
                record_regime_probe(CandidateAction::with_slot(9, sl_idx, a.tile, best_fi as i16, 94));
                if execute_attack(b, uid, best_fi, &p) {
                    return Some(1);
                }
            }
        }
    }
    None
}
