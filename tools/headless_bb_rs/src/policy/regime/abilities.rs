//! Spell casting, rescues and special abilities.

use super::*;

pub(super) fn try_mentor_skills(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
) -> Option<u8> {
    let StepContext { uid, a, side, foes, min_ed, .. } = *ctx;

    // 5a. Pale Mentor: Unleash Lich Guard (4 AP, once per battle when enemies approaching)
    if a.is_chief() && (a.skills & SK_UNLEASH_LICH) != 0 && b.lich_deployed == 0 && b.n_actors < MAX_ACTORS && a.ap >= 4 && (b.round <= 2 || min_ed <= 11) {
        let mut best_lt: i16 = -1;
        let mut best_ed = 99i32;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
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
        if best_lt >= 0 {
            b.lich_deployed = 1;
            b.actors[uid].ap -= 4;
            b.actors[uid].used_skill = 1;
            b.actors[uid].skills &= !SK_UNLEASH_LICH;
            let nu = b.n_actors;
            let mut l = FlatActor::default();
            l.uid = nu as u16;
            l.side = side;
            l.orig_side = side;
            l.tile = best_lt;
            l.flags = FL_ALIVE | FL_UNDEAD | FL_LICH | FL_HAS_SHIELD;
            l.effects = EFF_UNYIELDING;
            l.perks = PERK_BATTLE_FORGED | PERK_SHIELD_MASTERY | PERK_UNDERDOG;
            l.morale = MORALE_IGNORE;
            l.hp_max = 175;
            l.hp = 175;
            l.body_arm_max = 260;
            l.body_arm = 260;
            l.head_arm_max = 240;
            l.head_arm = 240;
            l.msk = 80;
            l.r1_msk_unbaked = 80.0;
            l.mdef = 22;
            l.r1_mdef_unbaked = 37.0;
            l.rdef = 18;
            l.r1_rdef_unbaked = 33.0;
            l.sh_cond = 60;
            l.sh_mdef = 20;
            l.sh_rdef = 20;
            l.r1_sh_mdef = 20;
            l.r1_sh_rdef = 20;
            l.dmg_min = 45;
            l.dmg_max = 65;
            l.arm_mult = 1.15;
            l.dir_mult = 0.35;
            l.pri_ap = 4;
            l.pri_fat = 10;
            l.skills = SK_PRIMARY_MELEE | SK_SHIELDWALL;
            b.actors[nu] = l;
            b.occ_actor[best_lt as usize] = nu as i16;
            b.push_tq(nu as u16);
            b.n_actors += 1;
            return Some(1);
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

    // 5c. Pale Corpse Explosion (exact `bgp_corpse_explosion_skill.nut` via `slot_ap_fat` & `execute_corpse_explosion_skill`)
    let (ce_ap_s, ce_fat_s) = a.slot_ap_fat(SSID_CORPSE_EXPLOSION, 4, 12);
    let (ce_rmin_s, ce_rmax_s) = a.slot_range(SSID_CORPSE_EXPLOSION, 1, 6);
    if (a.skills & SK_CORPSE_EXP) != 0 && a.ap >= ce_ap_s && (!a.uses_fatigue() || a.fat + ce_fat_s <= a.fat_max) {
        let w_s = if a.will > 0 { a.will as f32 } else { (a.brav as f32 - 20.0).max(0.0) };
        let mut best_ct: i16 = -1;
        let mut best_val = 0.0f32;
        for t in 0..b.map.n_tiles {
            let td = b.map.tile_dist(a.tile, t as i16);
            if (b.corpse_tile[t] & CORPSE_PRESENT) != 0 && td >= ce_rmin_s && td <= ce_rmax_s {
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
    if ((a.skills & SK_BGP_RAISE) != 0 || (a.skills & SK_RAISE_UNDEAD) != 0) && b.n_actors < MAX_ACTORS {
        let is_bgp = (a.skills & SK_BGP_RAISE) != 0;
        let (r_ap, r_fat, r_rng) = if is_bgp {
            (a.raise_ap as i16, a.active_skill_fat_cost(a.raise_fat as i16), a.raise_range as i32)
        } else {
            (5i16, a.active_skill_fat_cost(20), 9i32)
        };
        if a.ap >= r_ap && (!a.uses_fatigue() || a.fat + r_fat <= a.fat_max) {
            let mut best_rt: i16 = -1;
            let mut best_rv = -1i32;
            for t in 0..b.map.n_tiles {
                if (b.corpse_tile[t] & CORPSE_PRESENT) != 0 && (b.corpse_tile[t] & CORPSE_GUARD) == 0 && b.occ_actor[t] < 0 && b.map.tile_dist(a.tile, t as i16) <= r_rng {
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

    // 5e. Pale Chief adjacent summon (strictly MaxRange == 1 per pale_summon_undead.nut!)
    if a.is_chief() && b.n_actors < MAX_ACTORS && a.ap >= 4 && ((a.skills & SK_SUMMON_SKEL) != 0 && b.skel_free > 0 || (a.skills & SK_SUMMON_ZOMBIE) != 0 && b.zombie_free > 0) {
        let mut best_st: i16 = -1;
        let mut best_ed = 99i32;
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0 {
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
        if best_st >= 0 {
            let is_skel = (a.skills & SK_SUMMON_SKEL) != 0 && b.skel_free > 0;
            if is_skel { b.skel_free -= 1; } else { b.zombie_free -= 1; }
            b.actors[uid].ap -= 4;
            b.actors[uid].used_skill = 1;
            let nu = b.n_actors;
            let mut m = FlatActor::default();
            m.uid = nu as u16;
            m.side = side;
            m.orig_side = side;
            m.tile = best_st;
            m.flags = FL_ALIVE | FL_UNDEAD | FL_SUMMON | if is_skel { FL_SKELETON | FL_HAS_SHIELD } else { FL_IS_ZOMBIE };
            m.morale = MORALE_IGNORE;
            m.hp_max = if is_skel { 75 } else { 115 };
            m.hp = m.hp_max;
            m.body_arm_max = if is_skel { 120 } else { 70 };
            m.body_arm = m.body_arm_max;
            m.head_arm_max = if is_skel { 105 } else { 60 };
            m.head_arm = m.head_arm_max;
            m.msk = 60;
            m.r1_msk_unbaked = 60.0;
            m.mdef = if is_skel { 14 } else { 6 };
            m.r1_mdef_unbaked = m.mdef as f32;
            m.rdef = 10;
            m.r1_rdef_unbaked = 10.0;
            if is_skel { m.sh_cond = 32; m.sh_mdef = 15; m.sh_rdef = 15; m.r1_sh_mdef = 15; m.r1_sh_rdef = 15; m.r1_mdef_unbaked += 15.0; }
            m.dmg_min = 34;
            m.dmg_max = 50;
            m.pri_ap = 4;
            m.pri_fat = 8;
            m.skills = SK_PRIMARY_MELEE | if is_skel { SK_SHIELDWALL } else { 0 };
            b.actors[nu] = m;
            b.occ_actor[best_st as usize] = nu as i16;
            b.push_tq(nu as u16);
            b.n_actors += 1;
            return Some(1);
        }
    }

    // 5f. Pale Mentor: Flesh Reforge (uses exact per-actor reforge_ap/reforge_fat/reforge_range: 4/15/5 base or 3/11/5 mastered!
    // REQUIRES corpse on/adjacent to target! 1st graft = Bone Armor & Thorns, 2nd graft = Tendon; NEVER heals HP or repairs regular armor!)
    let rf_ap = (a.reforge_ap as i16).clamp(1, 9);
    let rf_fat = a.active_skill_fat_cost((a.reforge_fat as i16).max(0));
    let rf_rng = (a.reforge_range as i32).max(1);
    if (a.skills & SK_FLESH_REFORGE) != 0 && a.ap >= rf_ap && (!a.uses_fatigue() || a.fat + rf_fat <= a.fat_max) {
        let mut best_ht: Option<usize> = None;
        let mut best_sc = -1.0f32;
        for i in 0..b.n_actors {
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

    // 5g. Pale Mentor: Curse of Ages (Gen 88 #18: 6/24 [5/18], r=1..7 [8], 7-hex AoE, refreshable, 3/4 turns)
    let (cu_ap_s, cu_fat_s) = a.slot_ap_fat(SSID_CURSE_AGES, 6, 24);
    let (cu_rmin_s, cu_rmax_s) = a.slot_range(SSID_CURSE_AGES, 1, 7);
    if (a.skills & SK_CURSE_AGES) != 0 && a.ap >= cu_ap_s && (!a.uses_fatigue() || a.fat + cu_fat_s <= a.fat_max) {
        let mut best_cu: Option<usize> = None;
        let mut best_cs = 24.0f32;
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if d >= cu_rmin_s && d <= cu_rmax_s {
                let mut cl_sc = 0.0f32;
                for &fj in foes {
                    let ej = &b.actors[fj];
                    if b.map.tile_dist(e.tile, ej.tile) <= 1 {
                        let fresh_m = if ej.curse_turns == 0 { 1.0 } else if ej.curse_turns <= 1 { 0.45 } else { 0.10 };
                        cl_sc += (enemy_threat_score(ej) + 12.0) * fresh_m;
                    }
                }
                if cl_sc > best_cs {
                    best_cs = cl_sc;
                    best_cu = Some(fi);
                }
            }
        }
        if let Some(ti) = best_cu {
            if execute_curse_of_ages_rs(b, uid, ti) {
                return Some(1);
            }
        }
    }

    // 5h. Pale Mentor: Necro Infusion (Gen 88 #19: 4/12 [3/9], r=1..8, heal+fat restore, refreshable) vs Possess Undead
    let (inf_ap_s, inf_fat_s) = a.slot_ap_fat(SSID_NECRO_INFUSION, 4, 12);
    let (inf_rmin_s, inf_rmax_s) = a.slot_range(SSID_NECRO_INFUSION, 1, 8);
    let can_inf_now = (a.skills & SK_INFUSE) != 0 && a.ap >= inf_ap_s && (!a.uses_fatigue() || a.fat + inf_fat_s <= a.fat_max);
    let pos_ap_s = (a.possess_ap as i16).clamp(1, 9);
    let pos_fat_s = a.active_skill_fat_cost((a.possess_fat as i16).max(0));
    let pos_rng_s = (a.possess_range as i32).max(1);
    let can_pos_now = (a.skills & SK_POSSESS) != 0 && a.ap >= pos_ap_s && (!a.uses_fatigue() || a.fat + pos_fat_s <= a.fat_max);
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
            if can_pos_now && d_al <= pos_rng_s && al.possessed_turns == 0 && (al.effects & EFF_POSSESSED) == 0 {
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
    let StepContext { uid, regime, a, side, my_zoc, foes, .. } = *ctx;

    // 5i. Reforged tactical rescues: Covered disengage / Footwork / Rotation / Cover Ally
    if (a.effects & EFF_COVERED_BY_ALLY) != 0 && my_zoc >= 1 && !a.is_rooted() && a.ap >= 2 {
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
        if best_esc >= 0 && move_actor_opts(b, uid, best_esc, 2, 4, 1, true) {
            return Some(1);
        }
    }
    if (a.skills & SK_FOOTWORK) != 0 && my_zoc >= 1 && !a.is_rooted() && a.ap >= 3 && (!a.uses_fatigue() || a.fat + 20 <= a.fat_max) && (a.is_ranged() || a.is_chief() || (!a.has_shield() && a.hp_pct() < 0.42)) {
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
    if (a.skills & SK_ROTATION) != 0 && !a.is_rooted() && a.ap >= 4 && (!a.uses_fatigue() || a.fat + 25 <= a.fat_max) && (a.has_shield() || a.hp_pct() >= 0.60) {
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive() && al.side == side && !al.is_rooted() && !al.is_stunned() {
                    let az = zoc_count_at(b, al.tile, side);
                    let need_rescue = az >= 1 && (al.is_chief() || al.is_ranged() || al.hp_pct() < 0.42);
                    if need_rescue && my_zoc == 0 && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 1 {
                        let t_me = a.tile;
                        let t_al = al.tile;
                        b.actors[uid].ap -= 4;
                        if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + 25).min(b.actors[uid].fat_max); }
                        b.actors[uid].used_skill = 1;
                        b.actors[uid].tile = t_al;
                        b.actors[au].tile = t_me;
                        b.occ_actor[t_al as usize] = uid as i16;
                        b.occ_actor[t_me as usize] = au as i16;
                        b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                        b.actors[au].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                        return Some(1);
                    }
                }
            }
        }
    }
    // Self-Escape Rotation for engaged Ranged/Caster swapping onto an adjacent 0-ZoC Shieldbearer / 1-tile frontliner
    let (rot_ap_s, rot_fat_s) = a.slot_ap_fat(SSID_ROTATION, 4, 25);
    if (a.skills & SK_ROTATION) != 0 && !a.is_rooted() && !a.is_live_slot_root_unusable(SSID_ROTATION)
        && my_zoc >= 1 && (a.is_ranged() || a.is_chief())
        && a.ap >= rot_ap_s && (!a.uses_fatigue() || a.fat + rot_fat_s <= a.fat_max)
    {
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive() && al.side == side && !al.is_rooted() && !al.is_stunned()
                    && !al.is_ranged() && !al.is_chief()
                    && (al.has_shield() || al.ideal_range <= 1)
                    && al.hp_pct() >= 0.55
                    && (al.effects & (EFF_SHIELDWALL | EFF_SPEARWALL)) == 0
                    && zoc_count_at(b, al.tile, side) == 0
                    && (b.map.levels[a.tile as usize] - b.map.levels[al.tile as usize]).abs() <= 1
                {
                    let t_me = a.tile;
                    let t_al = al.tile;
                    b.actors[uid].ap -= rot_ap_s;
                    if b.actors[uid].uses_fatigue() { b.actors[uid].fat = (b.actors[uid].fat + rot_fat_s).min(b.actors[uid].fat_max); }
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].tile = t_al;
                    b.actors[au].tile = t_me;
                    b.occ_actor[t_al as usize] = uid as i16;
                    b.occ_actor[t_me as usize] = au as i16;
                    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    b.actors[au].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
                    return Some(1);
                }
            }
        }
    }
    let cover_fat = a.active_skill_fat_cost(20);
    if (a.skills & SK_COVER_ALLY) != 0 && a.has_shield() && a.hp_pct() >= 0.55
        && a.ap >= 4 && (!a.uses_fatigue() || a.fat + cover_fat + 15 <= a.fat_max) {
        let pri_c = AttackProfile::primary_of(&a);
        for d in 0..6 {
            let nb = b.map.neighbors[a.tile as usize][d];
            if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
                let au = b.occ_actor[nb as usize] as usize;
                let al = &b.actors[au];
                if al.alive() && al.side == side && (al.effects & EFF_COVERED_BY_ALLY) == 0 && can_ally_escape_under_cover(b, au) {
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
    if (a.skills & SK_ARROW_KNEE) != 0 && my_zoc == 0 && has_usable_ammo(&a) && a.ap >= ak_ap_s && (!a.uses_fatigue() || a.fat + ak_fat_s <= a.fat_max) {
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
                p.dist_pen = -4;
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
        if a.ap >= sc_ap_s && (!a.uses_fatigue() || a.fat + sc_fat_s <= a.fat_max) {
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
        if a.ap >= sb_ap_s && (!a.uses_fatigue() || a.fat + sb_fat_s <= a.fat_max) {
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
    let cs_fat = (a.cshot_fat as i16).max(0);
    if (a.skills & SK_PALE_CORPSE_SHOT) != 0 && b.corpse_pool > 0 && b.cshot_rem > 0 && !a.is_chief() && !a.is_ranged() && my_zoc == 0 && a.ap >= 4 && (!a.uses_fatigue() || a.fat + a.active_skill_fat_cost(cs_fat) <= a.fat_max) {
        let mut best_cs: Option<usize> = None;
        let mut best_cv = 0.0f32;
        for &fi in foes {
            let e = &b.actors[fi];
            let d = b.map.tile_dist(a.tile, e.tile);
            if d >= 1 && d <= 3 && has_los(&b.map, a.tile, e.tile) && b.corpse_tile[e.tile as usize] == 0 {
                let s = enemy_threat_score(e);
                if s > best_cv { best_cv = s; best_cs = Some(fi); }
            }
        }
        if let Some(ti) = best_cs {
            let mut p = AttackProfile::primary_of(&a);
            p.is_ranged = true;
            p.is_corpse_shot = true;
            p.ap_cost = 4;
            p.fat_cost = cs_fat;
            p.min_r = 1;
            p.max_r = 3;
            p.arm_mult = 1.0;
            p.dir_mult = 0.15;
            p.dmg_mult = 1.0;
            if execute_attack(b, uid, ti, &p) {
                b.corpse_pool = b.corpse_pool.saturating_sub(1);
                b.cshot_rem = b.cshot_rem.saturating_sub(1);
                return Some(1);
            }
        }
    }
    if (a.skills & SK_PALE_SOUL_STRIKE) != 0 && a.disarm_turns == 0 {
        let (ss_ap_s, ss_fat_s) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
        let (ss_rmin_s, ss_rmax_s) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
        if a.ap >= ss_ap_s && (!a.uses_fatigue() || a.fat + ss_fat_s <= a.fat_max) {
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
    if (a.skills & SK_PASSING_STEP) != 0 && a.passing_step_ready != 0 && !a.is_rooted() && !a.has_shield() && my_zoc >= 2 {
        let (base_ap_ps, base_fat_ps) = a.step_ap_fat(b.map.bad_terrain[a.tile as usize], 0);
        let ps_ap = (base_ap_ps - 2).max(0);
        let ps_fat = if a.uses_fatigue() { base_fat_ps + 2 } else { 0 };
        if a.ap >= ps_ap && (!a.uses_fatigue() || a.fat + ps_fat <= a.fat_max) {
            for d in 0..6 {
                let nb = b.map.neighbors[a.tile as usize][d];
                if nb >= 0 && b.occ_actor[nb as usize] < 0 && b.map.static_blocked[nb as usize] == 0
                    && (b.map.levels[nb as usize] - b.map.levels[a.tile as usize]).abs() <= 1
                    && has_adjacent_hostile_within_lvl1(b, nb, side)
                    && zoc_count_at(b, nb, side) < my_zoc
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
    None
}
