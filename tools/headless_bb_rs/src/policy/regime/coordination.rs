//! Equipment, ranged control and coordinated tactics.

use super::*;

pub(super) fn try_coordination(
    b: &mut FlatBattleState,
    ctx: &StepContext<'_>,
) -> Option<u8> {
    let StepContext {
        uid,
        regime,
        a,
        side,
        my_zoc,
        foes,
        n_ranged_foes,
        has_necro,
        min_ed,
        ..
    } = *ctx;

    // 6. Regime-specific high-leverage coordination (100% public, faction-agnostic, side-symmetric!)
    if regime == REGIME_COVER_SCREEN && b.round <= 2 && n_ranged_foes >= 2 {
        // Unshielded melee/backliners pull back out of R1 bow kill box; Shieldbearers Shieldwall!
        // Exempt short/medium-range shooters (`max_r <= 6`, e.g. Crossbows/Throwers) already screened behind our melee line
        // or at `>= 8` hexes so they never retreat out of their own R1/R2 firing range.
        if b.round == 1 && !a.has_shield() && !a.is_lich() && my_zoc == 0 && !a.is_rooted() && (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0 && a.tiles_moved == 0 {
            let mut cur_min_r = 99;
            for &fi in foes {
                if b.actors[fi].is_ranged() {
                    cur_min_r = cur_min_r.min(b.map.tile_dist(a.tile, b.actors[fi].tile));
                }
            }
            let pri_c = AttackProfile::primary_of(&a);
            let is_short_med_rng = a.is_ranged() && !is_ranged_ammo_depleted(&a) && pri_c.max_r <= 6;
            let mut front_melee_r = 99;
            if is_short_med_rng {
                for j in 0..b.n_actors {
                    if j == uid { continue; }
                    let al = &b.actors[j];
                    if al.alive() && !al.non_combatant() && al.side == side && !al.is_summon() && !al.is_ranged() && !al.is_chief() && al.tile >= 0 {
                        for &fi in foes {
                            if b.actors[fi].is_ranged() {
                                front_melee_r = front_melee_r.min(b.map.tile_dist(al.tile, b.actors[fi].tile));
                            }
                        }
                    }
                }
            }
            let skip_short_rng_pull = is_short_med_rng && (cur_min_r >= 8 || cur_min_r > front_melee_r);
            if !skip_short_rng_pull && cur_min_r <= 9 {
                let ap_bud = if is_short_med_rng {
                    (a.ap - 6).clamp(0, 3)
                } else if a.is_ranged() {
                    (a.ap - 4).max(0)
                } else {
                    a.ap
                };
                let min_pull_gain = if is_short_med_rng { 1 } else { 2 };
                let rg = compute_reachable(b, uid, ap_bud);
                let mut best_t: i16 = -1;
                let mut best_sc = -1e9f32;
                for ri in 0..rg.n_reach {
                    let t = rg.reachable[ri];
                    if zoc_count_at(b, t, side) > 0 { continue; }
                    let mut nr = 99;
                    for &fi in foes {
                        if b.actors[fi].is_ranged() {
                            nr = nr.min(b.map.tile_dist(t, b.actors[fi].tile));
                        }
                    }
                    if is_short_med_rng && nr > 8 { continue; }
                    if nr >= cur_min_r + min_pull_gain {
                        let sc = ((nr - cur_min_r) as f32) * 20.0 + (b.map.levels[t as usize] as f32) * 6.0;
                        if sc > best_sc {
                            best_sc = sc;
                            best_t = t;
                        }
                    }
                }
                if best_t >= 0 {
                    if walk_along(b, uid, best_t, &rg) {
                        return Some(1);
                    }
                }
            }
        }
        // (1c) Shieldbearers pull 1-2 tiles back with the squad (staying in front of unshielded allies) & form Shieldwall!
        let (sw_ap_c, sw_fat_raw) = shieldwall_costs(b, uid);
        let sw_fat_c = a.active_skill_fat_cost(sw_fat_raw);
        if a.has_shield() && my_zoc == 0 && (a.skills & SK_SHIELDWALL) != 0 && (a.effects & EFF_SHIELDWALL) == 0
            && a.ap >= sw_ap_c && a.can_afford_skill_fat(sw_fat_c)
        {
            if b.round == 1 && a.tiles_moved == 0 && !a.is_rooted() && (a.effects & (EFF_SPEARWALL | EFF_SHIELDWALL | EFF_RIPOSTE)) == 0 && a.ap >= sw_ap_c + 2 {
                let mut cur_min_r = 99;
                for &fi in foes {
                    if b.actors[fi].is_ranged() { cur_min_r = cur_min_r.min(b.map.tile_dist(a.tile, b.actors[fi].tile)); }
                }
                if cur_min_r <= 8 {
                    let mv_ap = a.ap - sw_ap_c;
                    let rg = compute_reachable(b, uid, mv_ap);
                    let mut best_t: i16 = -1;
                    let mut best_sc = 10.0f32 + (b.map.levels[a.tile as usize] as f32) * 6.0;
                    for ri in 0..rg.n_reach {
                        let t = rg.reachable[ri];
                        if zoc_count_at(b, t, side) > 1 { continue; }
                        let mut nr = 99;
                        for &fi in foes {
                            if b.actors[fi].is_ranged() { nr = nr.min(b.map.tile_dist(t, b.actors[fi].tile)); }
                        }
                        let sc = ((nr - cur_min_r) as f32) * 14.0 + (b.map.levels[t as usize] as f32) * 8.0 - (rg.best_ap[t as usize] as f32);
                        if nr >= cur_min_r + 1 && sc > best_sc {
                            best_sc = sc;
                            best_t = t;
                        }
                    }
                    if best_t >= 0 {
                        if walk_along(b, uid, best_t, &rg) {
                            return Some(1);
                        }
                    }
                }
            }
            let (sw_imminent_r1, sw_shooters_r1) = shieldwall_precontact_threat(b, uid, foes);
            if sw_imminent_r1 || sw_shooters_r1 >= 2 {
                b.actors[uid].ap -= sw_ap_c;
                b.actors[uid].pay_action_fatigue(sw_fat_c);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SHIELDWALL;
                return Some(1);
            }
        }
    }

    if regime == REGIME_COUNTER_CONTROL {
        // (a) Proactive Throw Net on high-threat melee within range 1..2 (Reforged 5 AP, r<=2, target base_reach < 9!)
        let can_r3_bag_net = (a.flags & FL_BAG_NET) != 0 && !a.is_2h() && !a.has_shield();
        if (a.skills & SK_THROW_NET) != 0 || can_r3_bag_net {
            let eq_r3 = (a.skills & SK_THROW_NET) != 0;
            let (sw_ap, net_ap, net_fat) = if eq_r3 {
                let def_nf = if (a.perks & PERK_MAST_THROWING) != 0 { 19 } else { 25 };
                let (na, nf) = a.slot_ap_fat(SSID_THROW_NET, 5, def_nf);
                (0i16, na, nf)
            } else {
                a.bag_net_ap_fat()
            };
            if a.ap >= sw_ap + net_ap && a.can_afford_skill_fat(net_fat) {
                let mut best_nt: Option<usize> = None;
                let mut best_ns = 0.0f32;
                let def_net_rmax = if (a.perks2 & PERK2_ANGLER) != 0 { 3 } else { 2 };
                let (_, net_rmax_r) = a.slot_range(SSID_THROW_NET, 1, def_net_rmax);
                for &fi in foes {
                    let e = &b.actors[fi];
                    let eligible_foe = e.is_airborne() || ((e.flags & FL_HVT_ELITE) != 0 && !e.is_ranged());
                    if can_net_target(e) && eligible_foe {
                        let d = b.map.tile_dist(a.tile, e.tile);
                        let lvl_ok = !e.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 2;
                        let los_ok = !e.is_airborne() || crate::hex::has_los_actors(b, uid, a.tile, fi, e.tile);
                        if d >= 1 && d <= net_rmax_r && lvl_ok && los_ok {
                            let s = enemy_threat_score(e) + if e.is_airborne() { 55.0 } else { 0.0 };
                            if s > best_ns { best_ns = s; best_nt = Some(fi); }
                        }
                    }
                }
                if let Some(ti) = best_nt {
                    let d_net = b.map.tile_dist(a.tile, b.actors[ti].tile);
                    if !eq_r3 {
                        if sw_ap == 0 {
                            b.actors[uid].quick_hands_spent = 1;
                        }
                        b.actors[uid].sim_swapped_in_turn = 1;
                    }
                    b.actors[uid].ap -= sw_ap + net_ap;
                    b.actors[uid].pay_action_fatigue(net_fat);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                    b.actors[uid].skills &= !SK_THROW_NET;
                    b.actors[uid].flags &= !FL_BAG_NET;
                    if resolve_net_or_web_hit(b, uid, ti, false) {
                        apply_angler_net_6ap_if_eligible(b, uid, ti, d_net);
                    }
                    return Some(1);
                }
            }
        }
        // (b) Proactive Stun (`strike_down`/`knock_out` weapon stun vs weaponless 6-AP `pale_heavy_stomp`) or Whip `disarm`
        if (a.skills & SK_STUN) != 0 {
            let stomp_slot_opt = a.find_skill_slot_idx(SSID_PALE_HEAVY_STOMP)
                .filter(|&i| !a.is_live_slot_idx_root_unusable(i));
            let wep_stun_slot_opt = if a.disarm_turns == 0 {
                a.find_skill_slot_idx(SSID_STUN)
                    .filter(|&i| !a.is_live_slot_idx_root_unusable(i))
            } else {
                None
            };
            // Legacy synthetic actors may set `SK_STUN` without populating explicit skill slots.
            let legacy_wep_stun = a.disarm_turns == 0
                && !a.has_skill_slot(SSID_PALE_HEAVY_STOMP)
                && !a.has_skill_slot(SSID_STUN)
                && (a.flags2 & FL2_LIVE_SKILLS) == 0;
            let stomp_prof_opt = stomp_slot_opt.map(|i| AttackProfile::pale_heavy_stomp_of(&a, i as i8));
            let wep_prof_opt = if let Some(wi) = wep_stun_slot_opt {
                let (ap_w, fat_w) = a.slot_ap_fat_by_idx(wi);
                let mut p = AttackProfile::primary_of(&a);
                p.is_stun = true;
                p.ap_cost = ap_w;
                p.fat_cost = fat_w;
                p.fat_is_final = true;
                p.dmg_mult = 0.50;
                Some(p)
            } else if legacy_wep_stun {
                let ap_st = if a.is_2h() { 6 } else { 4 };
                let mut p = AttackProfile::primary_of(&a);
                p.is_stun = true;
                p.ap_cost = ap_st;
                p.fat_cost = 25;
                p.dmg_mult = 0.50;
                Some(p)
            } else {
                None
            };
            let chosen_stun = match (stomp_prof_opt, wep_prof_opt) {
                (Some(sp), _) if a.ap >= sp.ap_cost && a.can_afford_skill_fat(sp.fat_cost) => Some(sp),
                (_, Some(wp)) if a.ap >= wp.ap_cost && a.can_afford_skill_fat(wp.fat_cost) => Some(wp),
                _ => None,
            };
            if let Some(p) = chosen_stun {
                let a_lvl_st = b.map.levels[a.tile as usize];
                for &fi in foes {
                    let e = &b.actors[fi];
                    if (e.flags & FL_HVT_ELITE) != 0
                        && a.same_layer(e)
                        && (!p.is_heavy_stomp || !e.is_airborne())
                        && !e.is_stunned()
                        && (e.flags & FL_IMM_STUN) == 0
                        && (e.effects & EFF_INDOMITABLE) == 0
                        && b.map.tile_dist(a.tile, e.tile) == 1
                        && (a.is_airborne() || (b.map.levels[e.tile as usize] - a_lvl_st).abs() <= 1)
                    {
                        if execute_attack(b, uid, fi, &p) {
                            return Some(1);
                        }
                    }
                }
            }
        }
        let (da_ap, da_fat) = a.slot_ap_fat(SSID_DISARM, 5, 20);
        if (a.skills & SK_DISARM) != 0 && a.ap >= da_ap && a.can_afford_skill_fat(da_fat) {
            for &fi in foes {
                let e = &b.actors[fi];
                let d = b.map.tile_dist(a.tile, e.tile);
                if (e.flags & FL_HVT_ELITE) != 0 && a.same_layer(e) && !e.is_ranged() && e.disarm_turns == 0 && (e.flags & FL_IMM_DISARM) == 0 && d >= 1 && d <= 3 {
                    let mut p = AttackProfile::primary_of(&a);
                    p.is_disarm = true;
                    p.ap_cost = da_ap;
                    p.fat_cost = da_fat;
                    p.fat_is_final = true;
                    p.hit_bonus = if (a.perks & PERK_MAST_CLEAVER) != 0 { -10 } else { -20 };
                    execute_attack(b, uid, fi, &p);
                    return Some(1);
                }
            }
        }
        // (c) Disciplined R1-R2 counter-charge `Wait` for unengaged heavy melee (`is_2h` or heavy armor >= 140)
        if b.round <= 2 && a.wait_spent == 0 && my_zoc == 0 && !a.is_ranged() && !a.is_chief() && !a.has_shield()
            && (a.is_2h() || a.body_arm_max >= 140 || (a.perks & PERK_BATTLE_FORGED) != 0)
            && (a.perks & PERK_DECISIVE) == 0 && min_ed >= 3 && min_ed <= 5 && b.tq_head < b.tq_tail
        {
            return Some(2);
        }
    }

    if regime == REGIME_AGGRESSIVE_HVT {
        // Crossbow `rf_take_aim` before shooting an obstructed HVT (AP- & Fatigue-lossless w.r.t. same-turn Reload!)
        let (ta_ap_r, ta_fat_r) = a.slot_ap_fat(SSID_TAKE_AIM, 2, 25);
        let pri_r = AttackProfile::primary_of(&a);
        let (rl_ap_r, rl_fat_r) = a.slot_ap_fat(SSID_RELOAD, 4, if b.has_own_ai(uid) { 15 } else { 20 });
        let can_shoot_and_rl_r = (a.skills & SK_RELOAD) != 0
            && a.ammo > 0
            && a.ap >= pri_r.ap_cost + rl_ap_r
            && a.can_afford_skill_fat(pri_r.fat_cost + rl_fat_r);
        let ta_lossless_r = if can_shoot_and_rl_r {
            a.ap >= ta_ap_r + pri_r.ap_cost + rl_ap_r
                && a.can_afford_skill_fat(ta_fat_r + pri_r.fat_cost + rl_fat_r)
        } else {
            a.ap >= ta_ap_r + pri_r.ap_cost
                && a.can_afford_skill_fat(ta_fat_r + pri_r.fat_cost + 10)
        };
        if (a.skills & SK_TAKE_AIM) != 0
            && (a.effects & EFF_TAKE_AIM) == 0
            && (a.flags & FL_IS_XBOW) != 0
            && (a.flags & FL_IS_LOADED) != 0
            && my_zoc == 0
            && ta_lossless_r
        {
            if foes.iter().any(|&fi| {
                let d = b.map.tile_dist(a.tile, b.actors[fi].tile);
                (b.actors[fi].flags & (FL_HVT_CASTER | FL_HVT_ELITE)) != 0
                    && d >= pri_r.min_r
                    && d <= pri_r.max_r
                    && crate::hex::has_los_actors(b, uid, a.tile, fi, b.actors[fi].tile)
                    && find_ranged_cover_blocker(b, uid, fi).is_some()
            }) {
                b.actors[uid].ap -= ta_ap_r;
                b.actors[uid].pay_action_fatigue(ta_fat_r);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_TAKE_AIM;
                return Some(1);
            }
        }
        // Cleaver `decapitate` vs wounded undead when Necromancer present
        if has_necro && (a.skills & SK_DECAPITATE) != 0 && a.ap >= a.pri_ap as i16 && a.can_afford_skill_fat(18) {
            for &fi in foes {
                let e = &b.actors[fi];
                if a.same_layer(e) && e.is_undead() && (e.flags & FL_SKELETON) == 0 && e.hp_pct() <= 0.72 && b.map.tile_dist(a.tile, e.tile) == 1 {
                    let mut p = AttackProfile::primary_of(&a);
                    p.is_decap = true;
                    p.fat_cost = 18;
                    execute_attack(b, uid, fi, &p);
                    return Some(1);
                }
            }
        }
    }

    // 6d. Native Reforged Enemy AI (`REGIME_ENEMY_AGGRO`): proactive Net / Stun / Pocket Sand / Split Shield
    if regime == REGIME_ENEMY_AGGRO {
        let can_agg_net = (a.skills & SK_THROW_NET) != 0 || ((a.flags & FL_BAG_NET) != 0 && !a.is_2h() && !a.has_shield());
        if can_agg_net {
            let eq_agg = (a.skills & SK_THROW_NET) != 0;
            let (sw_ap, net_ap, net_fat) = if eq_agg {
                let def_nf = if (a.perks & PERK_MAST_THROWING) != 0 { 19 } else { 25 };
                let (na, nf) = a.slot_ap_fat(SSID_THROW_NET, 5, def_nf);
                (0i16, na, nf)
            } else {
                a.bag_net_ap_fat()
            };
            if a.ap >= sw_ap + net_ap && a.can_afford_skill_fat(net_fat) {
                let mut best_nt: Option<usize> = None;
                let mut best_ns = 0.0f32;
                let def_net_rmax2 = if (a.perks2 & PERK2_ANGLER) != 0 { 3 } else { 2 };
                let (_, net_rmax_r2) = a.slot_range(SSID_THROW_NET, 1, def_net_rmax2);
                for &fi in foes {
                    let e = &b.actors[fi];
                    if can_net_target(e) && e.morale != MORALE_FLEEING {
                        let d = b.map.tile_dist(a.tile, e.tile);
                        let lvl_ok = !e.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[e.tile as usize]).abs() <= 2;
                        let los_ok = !e.is_airborne() || crate::hex::has_los_actors(b, uid, a.tile, fi, e.tile);
                        if d >= 1 && d <= net_rmax_r2 && lvl_ok && los_ok {
                            let s = enemy_threat_score(e)
                                + (e.effective_mdef(0) as f32) * 1.2
                                + if !e.has_shield() { 18.0 } else { 0.0 }
                                + if e.is_airborne() { 55.0 } else { 0.0 };
                            if s > best_ns { best_ns = s; best_nt = Some(fi); }
                        }
                    }
                }
                if let Some(ti) = best_nt {
                    let d_net = b.map.tile_dist(a.tile, b.actors[ti].tile);
                    if !eq_agg {
                        if sw_ap == 0 { b.actors[uid].quick_hands_spent = 1; }
                        b.actors[uid].sim_swapped_in_turn = 1;
                    }
                    b.actors[uid].ap -= sw_ap + net_ap;
                    b.actors[uid].pay_action_fatigue(net_fat);
                    b.actors[uid].used_skill = 1;
                    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                    b.actors[uid].skills &= !SK_THROW_NET;
                    b.actors[uid].flags &= !FL_BAG_NET;
                    if resolve_net_or_web_hit(b, uid, ti, false) {
                        apply_angler_net_6ap_if_eligible(b, uid, ti, d_net);
                    }
                    return Some(1);
                }
            }
        }
        let use_sand_now = !a.is_airborne() && (a.skills & SK_POCKET_SAND) != 0 && a.pocket_sand_uses > 0 && !a.is_live_slot_root_unusable(SSID_POCKET_SAND);
        let use_dirt_now = !a.is_airborne() && !use_sand_now && (a.skills & SK_THROW_DIRT) != 0 && !a.is_live_slot_root_unusable(SSID_THROW_DIRT);
        if (use_sand_now || use_dirt_now) && my_zoc >= 1 && a.ap >= 3 && a.can_afford_skill_fat(5) {
            for &fi in foes {
                let e = &b.actors[fi];
                if !e.is_airborne() && b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned() && (e.effects & EFF_DISTRACTED) == 0 && !e.is_ranged()
                    && (e.is_2h() || (e.flags & FL_HVT_ELITE) != 0 || (e.dmg_min + e.dmg_max) >= 95)
                {
                    b.actors[uid].ap -= 3;
                    b.actors[uid].pay_action_fatigue(5);
                    b.actors[uid].used_skill = 1;
                    if use_sand_now {
                        b.actors[uid].pocket_sand_uses = b.actors[uid].pocket_sand_uses.saturating_sub(1);
                        if b.actors[uid].pocket_sand_uses == 0 {
                            b.actors[uid].skills &= !SK_POCKET_SAND;
                        }
                    }
                    b.distract(fi);
                    return Some(1);
                }
            }
        }
        let (ss_ap, ss_fat) = a.slot_ap_fat(SSID_SPLIT_SHIELD, 4, 18);
        if (a.skills & SK_SPLIT_SHIELD) != 0 && !crate::policy::is_scripted(b, &a, SSID_SPLIT_SHIELD) && my_zoc >= 1 && a.ap >= ss_ap && a.can_afford_skill_fat(ss_fat) {
            let pri_chk = AttackProfile::primary_of(&a);
            let sh_dmg: i16 = if a.sh_dmg > 0 { a.sh_dmg } else if a.is_2h() { 36 } else { 24 };
            for &fi in foes {
                let e = &b.actors[fi];
                let g83_eg_ss = (b.g83_tac_mask & 4) != 0 && regime != REGIME_ENEMY_AGGRO && a.faction == 1
                    && (foes.len() <= 3 || (b.round >= 15 && foes.len() <= 4)) && (e.effects & EFF_SHIELDWALL) != 0;
                let max_ss_hc = if g83_eg_ss { 48 } else { 34 };
                if a.same_layer(e) && b.map.tile_dist(a.tile, e.tile) == 1 && e.has_shield() && e.sh_cond > 0
                    && ((e.effects & EFF_SHIELDWALL) != 0 || e.sh_cond <= sh_dmg)
                    && calc_hitchance(b, uid, fi, &pri_chk) <= max_ss_hc
                {
                    b.actors[uid].ap -= ss_ap;
                    b.actors[uid].pay_action_fatigue(ss_fat);
                    b.actors[uid].used_skill = 1;
                    damage_shield(b, fi, sh_dmg);
                    // Exact Reforged `split_shield.nut`: deals `RF_getFatigueDamage() == sh_dmg` fatigue to living target!
                    if b.actors[fi].uses_fatigue() {
                        b.actors[fi].fat = (b.actors[fi].fat + sh_dmg).min(b.actors[fi].fat_max);
                    }
                    return Some(1);
                }
            }
        }
        if (a.skills & SK_STUN) != 0 && my_zoc >= 1 {
            let (ap_st, fat_st) = a.slot_ap_fat(SSID_STUN, if a.is_2h() { 6 } else { 4 }, 25);
            if a.ap >= ap_st && a.can_afford_skill_fat(fat_st) {
                for &fi in foes {
                    let e = &b.actors[fi];
                    if a.same_layer(e) && b.map.tile_dist(a.tile, e.tile) == 1 && !e.is_stunned() && (e.flags & FL_IMM_STUN) == 0
                        && (e.effects & EFF_INDOMITABLE) == 0 && (e.is_2h() || e.has_shield() && (e.effects & EFF_SHIELDWALL) != 0 || (e.flags & FL_HVT_ELITE) != 0)
                    {
                        let mut p = AttackProfile::primary_of(&a);
                        p.is_stun = true;
                        p.ap_cost = ap_st;
                        p.fat_cost = fat_st;
                        p.fat_is_final = true;
                        p.dmg_mult = 0.50;
                        execute_attack(b, uid, fi, &p);
                        return Some(1);
                    }
                }
            }
        }
    }
    None
}
