//! Dispatch an atomic action or apply its regime fallback.

use super::actions::*;
use super::has_usable_ammo;
use super::defense::{shield_bash_fat, shieldwall_costs};
use super::necromancy::{
    execute_corpse_explosion_skill, execute_curse_of_ages_tile_rs, execute_flesh_reforge,
    execute_necro_infusion_rs, execute_pale_summon_rs, execute_possess_skill,
    execute_raise_undead_skill, execute_weaken,
};
use super::geometry::{
    aoe_reap_or_thresh_tiles, aoe_split_tiles, aoe_swing_tiles, eval_aoe_tiles,
    eval_aoe_tiles_layer, handgonne_cone_tiles,
};
use super::equipment::{execute_juggernaut_charge, execute_qh_swap};
use super::ghost::execute_ghost_skill;
use super::tactics::puncture_profile;
use super::control::{
    apply_angler_net_6ap_if_eligible, execute_break_free_rs, execute_hold_steady_rs,
    execute_hook_shield_rs, execute_line_breaker_rs, execute_sm_stance_rs, execute_sm_tackle_rs,
    has_adjacent_hostile_within_lvl1, has_valid_knockback_dest, is_ranged_ammo_depleted,
};
use super::orders::{
    execute_company_order_rs, execute_officer_cmd_rs, execute_tactical_buff_targeted_rs,
};
use super::support::{
    execute_ally_rescue_rs, execute_cover_ally_rs, execute_throw_bomb_bag_rs,
    execute_throw_bomb_slot_rs,
    execute_unleash_pet_slot_rs,
};
use super::special::{
    execute_bgp_feint_rs, execute_devastating_sweep_rs, execute_dynamic_duo_select_rs,
    execute_dynamic_duo_shuffle_rs, execute_pale_soul_bind_rs, execute_pale_soul_chain_rs,
    execute_pale_soul_strike_rs, execute_rf_net_pull_rs, execute_rf_sanguine_curse_rs,
    execute_rf_wail_rs, execute_schrat_small_root_rs, execute_uc_blood_flight_rs,
    execute_uc_consume_life_rs, execute_uc_funeral_shrouds_rs, execute_uc_infect_corpse_rs,
    execute_uc_necrosavant_bite_rs, execute_uc_raise_dead_rs,
    execute_uc_wave_of_terror_rs, execute_vampire_bite_rs,
};
use super::monsters::{
    execute_mon_charm_rs, execute_mon_feast_rs, execute_mon_grow_shield_rs, execute_mon_hex_rs,
    execute_mon_serpent_hook_rs, execute_mon_swallow_rs, execute_mon_tail_slam_sub_rs,
};
use super::crusader::execute_crusader_skill_rs;
use super::regime::step_actor_regime;
use crate::combat::*;
use crate::hex::{compute_reachable, has_los, has_los_actors, zoc_count_at, zoc_count_at_layer};
use crate::state::*;

/// Helper: resolve `(ap, fat)` and `(min_r, max_r)` from an explicit `cand.slot_idx` when valid,
/// falling back to `ssid` lookup / defaults when `cand.slot_idx < 0`.
#[inline]
fn resolve_cand_slot_cost_range(
    a: &FlatActor,
    slot_idx: i8,
    ssid: u8,
    def_ap: i16,
    def_fat: i16,
    def_rmin: i32,
    def_rmax: i32,
) -> (i16, i16, i32, i32) {
    let n = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
    if slot_idx >= 0 && (slot_idx as usize) < n {
        let si = slot_idx as usize;
        let (ap, fat) = a.slot_ap_fat_by_idx(si);
        let (rmin, rmax) = a.slot_range_by_idx(si, def_rmin, def_rmax);
        (ap, fat, rmin, rmax)
    } else {
        let (ap, fat) = a.slot_ap_fat(ssid, def_ap, def_fat);
        let (rmin, rmax) = a.slot_range(ssid, def_rmin, def_rmax);
        (ap, fat, rmin, rmax)
    }
}

/// Shared AoE execution (`AOE_SWING_KIND`, `AOE_SPLIT_KIND`, `AOE_REAP_THRESH_KIND`, `AOE_THRESH_KIND`)
/// used by both explicit candidate execution and base regime (`#121/#122/#123`).
pub(crate) fn try_execute_aoe_kind(
    b: &mut FlatBattleState,
    uid: usize,
    kind: u8,
    slot_idx: i8,
    aim: i16,
) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let side = a.side;
    let aoe_ssid = match kind {
        AOE_SPLIT_KIND => SSID_AOE_SPLIT,
        AOE_REAP_THRESH_KIND => SSID_AOE_REAP,
        AOE_THRESH_KIND => SSID_AOE_THRESH,
        _ => SSID_AOE_SWEEP,
    };
    let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
    let aoe_slot_idx_opt = if slot_idx >= 0
        && (slot_idx as usize) < n_sl
        && a.skill_slots[slot_idx as usize].ssid == aoe_ssid
    {
        Some(slot_idx as usize)
    } else {
        a.find_skill_slot_idx(aoe_ssid)
    };
    if let Some(si) = aoe_slot_idx_opt {
        if a.is_live_slot_idx_root_unusable(si) {
            return false;
        }
    }
    let (aoe_ap, fc, _, _) = resolve_cand_slot_cost_range(&a, slot_idx, aoe_ssid, 6, 28, 1, 2);
    if a.disarm_turns != 0 || a.ap < aoe_ap || !a.can_afford_skill_fat(fc) {
        return false;
    }
    // A fist sweep spares allied bystanders and displaces its actual hits.
    // Weapon arcs still reject friendly fire below.
    if kind == AOE_SWING_KIND {
        if let Some(si) = aoe_slot_idx_opt.filter(|&si| super::beast_skills::is_sweep(&a, si)) {
            if aim < 0 || aim as usize >= b.map.n_tiles || b.occ_actor[aim as usize] < 0 { return false; }
            let t = b.occ_actor[aim as usize] as usize;
            let foe = &b.actors[t];
            if foe.side == side || !foe.alive_on_map() || foe.non_combatant() || !foe.same_layer(&a)
                || b.map.tile_dist(a.tile, aim) != 1 || (b.map.levels[a.tile as usize] - b.map.levels[aim as usize]).abs() > 1
                || !b.is_root_skill_target_ok(uid, Some(si), SSID_AOE_SWEEP, t) { return false; }
            super::beast_skills::sweep(b, uid, si, aim);
            return true;
        }
    }
    let mut hit_tiles = [-1i16; 6];
    let n_ht = match kind {
        AOE_SWING_KIND
            if a.has_skill_slot(SSID_AOE_SWEEP)
                || ((a.flags2 & FL2_LIVE_SKILLS) == 0 && (a.skills & SK_AOE_SWEEP) != 0) =>
        {
            let (arc, n) = aoe_swing_tiles(&b.map, a.tile, aim);
            hit_tiles[..n].copy_from_slice(&arc[..n]);
            n
        }
        AOE_SPLIT_KIND
            if a.has_skill_slot(SSID_AOE_SPLIT)
                || ((a.flags2 & FL2_LIVE_SKILLS) == 0 && (a.skills & SK_AOE_SPLIT) != 0) =>
        {
            let (ln, n) = aoe_split_tiles(&b.map, a.tile, aim);
            hit_tiles[..n].copy_from_slice(&ln[..n]);
            n
        }
        AOE_REAP_THRESH_KIND
            if a.has_skill_slot(SSID_AOE_REAP)
                || ((a.flags2 & FL2_LIVE_SKILLS) == 0
                    && (a.skills & SK_AOE_THRESH_REAP) != 0
                    && (a.flags2 & FL2_AOE_IS_REAP) != 0) =>
        {
            let (rt, n) = aoe_reap_or_thresh_tiles(&b.map, a.tile, aim, true);
            hit_tiles[..n].copy_from_slice(&rt[..n]);
            n
        }
        AOE_THRESH_KIND
            if a.has_skill_slot(SSID_AOE_THRESH)
                || ((a.flags2 & FL2_LIVE_SKILLS) == 0
                    && (a.skills & SK_AOE_THRESH_REAP) != 0
                    && (a.flags2 & FL2_AOE_IS_REAP) == 0) =>
        {
            let (rt, n) = aoe_reap_or_thresh_tiles(&b.map, a.tile, a.tile, false);
            hit_tiles[..n].copy_from_slice(&rt[..n]);
            n
        }
        _ => 0,
    };
    let is_flames = aoe_slot_idx_opt.is_some_and(|si| a.slot_wep_meta[si] & SWEP_FLAMES != 0);
    let target_air = if is_flames {
        aim >= 0
            && (aim as usize) < b.map.n_tiles
            && b.occ_actor[aim as usize] >= 0
            && b.actors[b.occ_actor[aim as usize] as usize].is_airborne()
    } else {
        a.is_airborne()
    };
    let (nf_hit, nal_hit, _, _) = eval_aoe_tiles_layer(b, side, &hit_tiles[..n_ht], Some(target_air));
    if nal_hit != 0 || nf_hit == 0 {
        return false;
    }
    let mut tgts = [0usize; 6];
    let mut nt = 0usize;
    for &t in &hit_tiles[..n_ht] {
        if t >= 0 && b.occ_actor[t as usize] >= 0 {
            let u = b.occ_actor[t as usize] as usize;
            if b.actors[u].alive()
                && b.actors[u].is_airborne() == target_air
                && !b.actors[u].non_combatant()
                && b.actors[u].side != side
            {
                tgts[nt] = u;
                nt += 1;
            }
        }
    }
    if nt == 0 {
        return false;
    }
    let mut p = AttackProfile::primary_of(&a);
    p.is_ranged = is_flames;
    p.is_aoe = true;
    // Clear single-target weapon flags so AoE never inherits Split Man / Cleave / Bite / Cascade.
    p.is_split_man = false;
    p.is_great_cleave = false;
    p.is_heavy_cleave = false;
    p.is_zombie_orc_bite = false;
    p.is_quick_shot = false;
    p.cascade = false;
    p.ap_cost = aoe_ap;
    p.fat_cost = fc;
    p.fat_is_final = true;
    p.min_r = 1;
    p.max_r = 2;
    p.near = a.dist_of(aoe_slot_idx_opt);
    let fallback_aoe_hit_bonus = match kind {
        AOE_SPLIT_KIND => 0,
        AOE_SWING_KIND | AOE_REAP_THRESH_KIND => -5,
        _ => -15,
    };
    if let Some(si) = aoe_slot_idx_opt {
        let sl = a.skill_slots[si];
        let dm = a.slot_dmg_meta[si];
        p.dmg_meta = dm;
        p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
        p.slot_wep_meta = a.slot_wep_meta[si];
        p.hit_bonus = if (sl.flags & SSLOT_FL_LIVE_CHECKED) != 0 || sl.hit_bonus != 0 {
            sl.hit_bonus as i32
        } else {
            fallback_aoe_hit_bonus
        };
        p.dmg_mult = if sl.dmg_mult_pct > 0 {
            (sl.dmg_mult_pct as f32) * 0.01
        } else {
            1.0
        };
        p.arm_mult = if sl.arm_mult_pct > 0 {
            a.arm_mult * (sl.arm_mult_pct as f32) * 0.01
        } else {
            a.arm_mult
        };
        p.dir_mult = if sl.dir_mult_pct > 0 {
            ((sl.dir_mult_pct as f32) * 0.01).clamp(0.0, 1.0)
        } else {
            a.dir_mult
        };
    } else {
        p.hit_bonus = fallback_aoe_hit_bonus;
    }
    p.defer_aoe_retrib_clear = true;
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    let fired = execute_attack(b, uid, tgts[0], &p);
    #[cfg(feature = "decision-trace")]
    if fired {super::observation::mark(b,uid,aoe_slot_idx_opt,"",tgts[0] as i16,aim);}
    if fired {
        for &extra_u in &tgts[1..nt] {
            if b.actors[uid].alive() && b.actors[extra_u].alive() {
                let mut p_free = p;
                p_free.ap_cost = 0;
                p_free.fat_cost = 0;
                p_free.later_hit = true;
                execute_attack(b, uid, extra_u, &p_free);
            }
        }
        b.actors[uid].retribution_stacks = 0;
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
    fired
}

/// Physical restrictions shared by the ordinary, scripted and learned rotation policies.
pub(crate) fn rotation_pair_ok(b: &FlatBattleState, uid: usize, other: usize) -> bool {
    if uid >= b.n_actors || other >= b.n_actors || uid == other {
        return false;
    }
    let (a, o) = (&b.actors[uid], &b.actors[other]);
    a.side == o.side && a.alive_on_map() && o.alive_on_map() && a.same_layer(o)
        && !a.mount.wheeled && !a.is_rooted() && !o.is_rooted() && !o.is_stunned()
        && !o.is_immobile_mortar() && o.effects & EFF_UNHOLD_RACIAL == 0
        && b.map.tile_dist(a.tile, o.tile) == 1
        && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]).abs() <= 1)
}

/// A scripted action must decline locally on failure. Re-entering the regime here
/// lets the same actor pick the same illegal swap again without spending AP.
pub(super) fn try_rotate(b: &mut FlatBattleState, uid: usize, au: usize, slot: i8) -> bool {
    if !rotation_pair_ok(b, uid, au) {
        return false;
    }
    let a = &b.actors[uid];
    let (rot_ap, rot_fat, _, _) = resolve_cand_slot_cost_range(a, slot, SSID_ROTATION, 4, 25, 1, 1);
    if a.skills & SK_ROTATION == 0 || a.ap < rot_ap || !a.can_afford_skill_fat(rot_fat) {
        return false;
    }
    let (side, t_me, t_al) = (a.side, a.tile, b.actors[au].tile);
    #[cfg(feature = "decision-trace")]
    crate::policy::observation::mark(b,uid,usize::try_from(slot).ok().or_else(||a.find_skill_slot_idx(SSID_ROTATION)),"",au as i16,t_al);
    let u_pre_zoc = zoc_count_at_layer(b, t_me, side, a.is_airborne());
    let al_pre_zoc = zoc_count_at_layer(b, t_al, side, a.is_airborne());
    b.actors[uid].ap -= rot_ap;
    b.actors[uid].spend_skill_fat(rot_fat);
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, rot_ap, false, false, false, false, false);
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].tile = t_al;
    b.actors[au].tile = t_me;
    b.actors[uid].mount.displaced(t_al, u_pre_zoc >= 1);
    b.actors[au].mount.displaced(t_me, false);
    if al_pre_zoc >= 1 && u_pre_zoc == 0 {
        b.actors[au].rot_rescued_round = b.round;
    } else if u_pre_zoc >= 1 && al_pre_zoc == 0 {
        b.actors[uid].rot_rescued_round = b.round;
    }
    b.actors[uid].deep_cuts_target_uid = -1;
    b.actors[uid].last_rot_partner_uid = au as i16;
    b.occ_actor[t_al as usize] = uid as i16;
    b.occ_actor[t_me as usize] = au as i16;
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    validate_cover_ally_links(b, uid);
    validate_cover_ally_links(b, au);
    b.refresh_dynamic_auras();
    true
}

/// Apply one atomic `CandidateAction` on `b` (`0=END`, `1=ACTED`, `2=WAIT`).
pub fn execute_candidate_rs(b: &mut FlatBattleState, uid: usize, cand: &CandidateAction, fallback_regime: u8) -> u8 {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() || b.actors[uid].is_rider_stunned_aloft() {
        return 0;
    }
    let side = b.actors[uid].side;
    match cand.kind {
        FRONTIER_KIND => u8::from(super::frontier_skills::execute(b,uid,cand)),
        FLYER_ATTACK_KIND => u8::from(super::innate::execute(b,uid,cand)),
        INCANTATION_KIND => u8::from(super::incantations::execute(b,uid,cand)),
        RIDER_FIRST..=RIDER_LAST => u8::from(super::rider_actions::execute(b,uid,cand)),
        FOOT_CHARGE_KIND | WARCRY_KIND => u8::from(super::assault::execute(b,uid,cand)),
        0 => step_actor_regime(b, uid, fallback_regime),
        1 => if b.actors[uid].wait_spent == 0 { 2 } else { 0 },
        2 => {
            if !b.actors[uid].is_uc_deathless() {
                let pre_ap = b.actors[uid].ap;
                if execute_recover(&mut b.actors[uid]) {
                    on_non_free_skill_executed(b, uid, pre_ap, false, false, false, false, false);
                }
            }
            0
        }
        3 => {
            let (ap_c, fc) = b.actors[uid].slot_ap_fat(SSID_INDOMITABLE, 5, 25);
            if b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fc) {
                b.actors[uid].ap -= ap_c;
                b.actors[uid].spend_skill_fat(fc);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_INDOMITABLE;
                on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        4 => {
            let a=&b.actors[uid];
            let (ap_c, fc) = a.slot_ap_fat(SSID_ADRENALINE, 1, 20);
            if a.effects & EFF_ADRENALINE == 0 && !a.is_live_slot_root_unusable(SSID_ADRENALINE)
                && (a.flags2 & FL2_LIVE_SKILLS == 0 || a.has_skill_slot(SSID_ADRENALINE))
                && b.actors[uid].ap >= ap_c && b.actors[uid].can_afford_skill_fat(fc) {
                b.actors[uid].ap -= ap_c;
                b.actors[uid].spend_skill_fat(fc);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_ADRENALINE;
                on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        5 => {
            let (sw_ap, fc) = shieldwall_costs(b, uid);
            if !b.actors[uid].is_airborne() && b.actors[uid].ap >= sw_ap && b.actors[uid].has_shield() && b.actors[uid].can_afford_skill_fat(fc) {
                #[cfg(feature="decision-trace")]
                crate::policy::observation::mark(b,uid,None,"actives.shieldwall",uid as i16,b.actors[uid].tile);
                b.actors[uid].ap -= sw_ap;
                b.actors[uid].spend_skill_fat(fc);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SHIELDWALL;
                consume_offhand_training_if_active(b, uid);
                on_non_free_skill_executed(b, uid, sw_ap, false, false, false, false, false);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        6 => {
            let ti = cand.target_uid as usize;
            let had_eq_net = (b.actors[uid].skills & SK_THROW_NET) != 0 || cand.slot_idx >= 0;
            let def_net_rmax = if (b.actors[uid].perks2 & PERK2_ANGLER) != 0 { 3 } else { 2 };
            let (sw_ap, net_ap, fc, net_rmin, net_rmax) = if had_eq_net {
                let def_nf = if (b.actors[uid].perks & PERK_MAST_THROWING) != 0 { 19 } else { 25 };
                let (na, nf, nr0, nr1) =
                    resolve_cand_slot_cost_range(&b.actors[uid], cand.slot_idx, SSID_THROW_NET, 5, def_nf, 1, def_net_rmax);
                (0i16, na, nf, nr0, nr1)
            } else {
                let (sw, na, nf) = b.actors[uid].bag_net_ap_fat();
                let (nr0, nr1) = b.actors[uid].slot_range(SSID_THROW_NET, 1, def_net_rmax);
                (sw, na, nf, nr0, nr1)
            };
            let max_net_lvl = if ti < b.n_actors && b.actors[ti].is_airborne() { 2 } else { 1 };
            if ti < b.n_actors
                && !b.actors[uid].is_airborne()
                && can_net_target(&b.actors[ti])
                && { let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile); d >= net_rmin && d <= net_rmax }
                && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= max_net_lvl
                && b.actors[uid].ap >= sw_ap + net_ap && b.actors[uid].can_afford_skill_fat(fc)
            {
                let d_net = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                if !had_eq_net {
                    if sw_ap == 0 {
                        consume_free_item_swap(&mut b.actors[uid], false, false);
                    } else {
                        b.actors[uid].sim_swapped_in_turn = 1;
                    }
                    b.actors[uid].deep_cuts_target_uid = -1;
                }
                b.actors[uid].ap -= sw_ap + net_ap;
                b.actors[uid].spend_skill_fat(fc);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
                b.actors[uid].skills &= !SK_THROW_NET;
                b.actors[uid].flags &= !FL_BAG_NET;
                #[cfg(feature="decision-trace")]
                crate::policy::observation::mark(b,uid,None,"actives.throw_net",ti as i16,b.actors[ti].tile);
                b.actors[uid].let_go_of_net();
                if had_eq_net {
                    b.actors[uid].lose_offhand();
                }
                if resolve_net_or_web_hit(b, uid, ti, false) && b.actors[ti].alive() {
                    apply_angler_net_6ap_if_eligible(b, uid, ti, d_net);
                }
                consume_offhand_training_if_active(b, uid);
                on_non_free_skill_executed(b, uid, net_ap, false, false, false, false, false);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        7 => {
            let ti = cand.target_uid as usize;
            let had_eq_dis = (b.actors[uid].skills & SK_DISARM) != 0 || cand.slot_idx >= 0;
            let (sw_ap, dis_ap, dis_fat, dis_rmin, dis_rmax) = if had_eq_dis {
                let def_df = if (b.actors[uid].perks & PERK_MAST_CLEAVER) != 0 { 23 } else { 30 };
                let (da, df, dr0, dr1) =
                    resolve_cand_slot_cost_range(&b.actors[uid], cand.slot_idx, SSID_DISARM, 5, def_df, 1, 3);
                (0i16, da, df, dr0, dr1)
            } else {
                let (sw, da, df) = b.actors[uid].bag_disarm_ap_fat();
                let (dr0, dr1) = b.actors[uid].slot_range(SSID_DISARM, 1, 3);
                (sw, da, df, dr0, dr1)
            };
            if ti < b.n_actors && b.actors[ti].alive_on_map() && b.actors[uid].same_layer(&b.actors[ti]) && b.actors[uid].disarm_turns == 0
                && { let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile); d >= dis_rmin && d <= dis_rmax }
                && (b.actors[uid].is_airborne() || ((b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1 && has_los(&b.map, b.actors[uid].tile, b.actors[ti].tile)))
                && (had_eq_dis || b.bag_disarm_target_ok(uid, ti))
                && b.actors[uid].ap >= sw_ap + dis_ap
                && b.actors[uid].can_afford_skill_fat(dis_fat)
            {
                if !had_eq_dis {
                    if sw_ap == 0 {
                        consume_free_item_swap(&mut b.actors[uid], false, false);
                    } else {
                        b.actors[uid].sim_swapped_in_turn = 1;
                    }
                    b.actors[uid].deep_cuts_target_uid = -1;
                }
                b.actors[uid].ap -= sw_ap;
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_disarm = true;
                p.ap_cost = dis_ap;
                p.fat_cost = dis_fat;
                p.fat_is_final = true;
                p.min_r = dis_rmin;
                p.max_r = dis_rmax;
                p.hit_bonus = if (b.actors[uid].perks & PERK_MAST_CLEAVER) != 0 { -10 } else { -20 };
                execute_attack(b, uid, ti, &p);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        8 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() && b.actors[uid].same_layer(&b.actors[ti]) {
                let n_sl = (b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS);
                let is_heavy_stomp = if cand.slot_idx >= 0 && (cand.slot_idx as usize) < n_sl {
                    b.actors[uid].skill_slots[cand.slot_idx as usize].ssid == SSID_PALE_HEAVY_STOMP
                } else {
                    !b.actors[uid].has_skill_slot(SSID_STUN) && b.actors[uid].has_skill_slot(SSID_PALE_HEAVY_STOMP)
                };
                if is_heavy_stomp {
                    let p = AttackProfile::pale_heavy_stomp_of(&b.actors[uid], cand.slot_idx);
                    let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                    if !b.actors[uid].is_airborne()
                        && d >= p.min_r
                        && d <= p.max_r
                        && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1
                        && execute_attack(b, uid, ti, &p)
                    {
                        return 1;
                    }
                } else if b.actors[uid].disarm_turns == 0 {
                    let (st_ap, st_fat, st_rmin, st_rmax) = resolve_cand_slot_cost_range(
                        &b.actors[uid],
                        cand.slot_idx,
                        SSID_STUN,
                        if b.actors[uid].is_2h() { 6 } else { 4 },
                        25,
                        1,
                        1,
                    );
                    let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                    if d >= st_rmin && d <= st_rmax && (b.actors[uid].is_airborne() || (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1) {
                        let mut p = AttackProfile::primary_of(&b.actors[uid]);
                        p.is_stun = true;
                        p.ap_cost = st_ap;
                        p.fat_cost = st_fat;
                        p.fat_is_final = true;
                        p.min_r = st_rmin;
                        p.max_r = st_rmax;
                        p.dmg_mult = 0.50;
                        if cand.slot_idx >= 0 && (cand.slot_idx as usize) < n_sl {
                            let dm = b.actors[uid].slot_dmg_meta[cand.slot_idx as usize];
                            if dm != 0 {
                                p.dmg_meta = dm;
                                p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
                            }
                        }
                        if execute_attack(b, uid, ti, &p) { return 1; }
                    }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        9 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() && b.actors[uid].same_layer(&b.actors[ti]) {
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                let n_sl = (b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS);
                let bound_sl = if cand.slot_idx >= 0 && (cand.slot_idx as usize) < n_sl {
                    Some((cand.slot_idx as usize, b.actors[uid].skill_slots[cand.slot_idx as usize]))
                } else {
                    None
                };
                let (kb_ssid, is_kick_slot) = if let Some((_, sl)) = bound_sl {
                    match sl.ssid {
                        SSID_PUMMEL => {
                            p.is_pummel = true;
                            (SSID_PUMMEL, false)
                        }
                        SSID_REPEL => {
                            p.is_repel = true;
                            (SSID_REPEL, false)
                        }
                        _ => {
                            p.is_knockback = true;
                            (SSID_KNOCK_BACK, (sl.sec_flags & 1) != 0)
                        }
                    }
                } else if (b.actors[uid].skills & SK_PUMMEL) != 0 {
                    p.is_pummel = true;
                    (SSID_PUMMEL, false)
                } else if (b.actors[uid].skills & SK_REPEL) != 0 {
                    p.is_repel = true;
                    (SSID_REPEL, false)
                } else {
                    p.is_knockback = true;
                    (SSID_KNOCK_BACK, (b.actors[uid].tac_abil_mask & TAC_SM_KICK) != 0)
                };
                let (def_kb_ap, def_kb_fat) = if kb_ssid == SSID_PUMMEL {
                    (6, 25)
                } else if kb_ssid == SSID_REPEL {
                    (5, 20)
                } else {
                    (4, 20)
                };
                let def_r = if kb_ssid == SSID_REPEL { 2 } else { 1 };
                let (kb_ap, kb_fat, kb_rmin, kb_rmax) =
                    resolve_cand_slot_cost_range(&b.actors[uid], cand.slot_idx, kb_ssid, def_kb_ap, def_kb_fat, def_r, def_r);
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                let kb_wep_ok = kb_ssid == SSID_KNOCK_BACK || b.actors[uid].disarm_turns == 0;
                let has_sm_kick = is_kick_slot || (bound_sl.is_none() && (b.actors[uid].tac_abil_mask & TAC_SM_KICK) != 0);
                let air = b.actors[uid].is_airborne();
                // Gen 88 (#41 & align): Pummel requires grounded & !is_rooted(); both Pummel and Repel still apply Staggered even if knockback is blocked.
                let kb_dest_ok = if kb_ssid == SSID_PUMMEL {
                    !air && !b.actors[uid].is_rooted()
                } else if kb_ssid == SSID_REPEL {
                    true
                } else if air {
                    true
                } else {
                    has_valid_knockback_dest(b, b.actors[uid].tile, b.actors[ti].tile)
                };
                if kb_wep_ok
                    && (kb_ssid != SSID_KNOCK_BACK || b.actors[uid].has_shield() || has_sm_kick)
                    && d >= kb_rmin && d <= kb_rmax
                    && (air || (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1)
                    && kb_dest_ok
                {
                    p.ap_cost = kb_ap;
                    p.fat_cost = kb_fat;
                    p.fat_is_final = true;
                    p.min_r = kb_rmin;
                    p.max_r = kb_rmax;
                    if execute_attack(b, uid, ti, &p) {
                        if has_sm_kick && b.actors[ti].alive() {
                            b.stagger(ti);
                        }
                        return 1;
                    }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        10 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() {
                let p = AttackProfile::secondary_slot_of(&b.actors[uid], cand.dest_tile)
                    .unwrap_or_else(|| AttackProfile::primary_of(&b.actors[uid]));
                let slay_ok = (p.slot_wep_meta & SWEP_SLAY_MOUNT) == 0 || b.actors[ti].mount.is_solid();
                if slay_ok && (b.actors[uid].disarm_turns == 0 || p.is_zombie_orc_bite || p.is_rending_pounce) {
                    let dev_cd_ok = (p.sec_flags & SEC_FL_DEVASTATING_BLOW) == 0
                        || b.round > b.actors[uid].devastating_cd_until;
                    let pounce_cd_ok = !p.is_rending_pounce || b.round != b.actors[uid].pounce_used_round;
                    let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                    let dl = (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs();
                    let air = b.actors[uid].is_airborne();
                    let geom_ok = if p.is_rending_pounce {
                        !air && !b.actors[ti].is_airborne() && !b.actors[uid].is_rooted() && d >= 1 && d <= 2 && find_pounce_dest(b, b.actors[uid].tile, b.actors[ti].tile) >= 0
                    } else if p.is_lunge {
                        !air && !b.actors[ti].is_airborne() && !b.actors[uid].is_rooted() && !b.actors[uid].mount.is_cavalry() && d >= p.min_r && d <= p.max_r && find_lunge_dest(b, b.actors[uid].tile, b.actors[ti].tile, p.max_r) >= 0
                    } else if p.is_ranged {
                        let elev = if air && b.actors[ti].is_airborne() {
                            0
                        } else {
                            (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).max(0) as i32
                        };
                        d >= p.min_r && d <= p.max_r + elev && has_los_actors(b, uid, b.actors[uid].tile, ti, b.actors[ti].tile)
                    } else {
                        b.actors[uid].same_layer(&b.actors[ti]) && d >= p.min_r && d <= p.max_r && (air || dl <= 1)
                    };
                    if dev_cd_ok && pounce_cd_ok && geom_ok && execute_attack(b, uid, ti, &p) { return 1; }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        ATTACK_PRIMARY_KIND => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() {
                let p = AttackProfile::primary_slot_of(&b.actors[uid], cand.slot_idx);
                if b.actors[uid].disarm_turns == 0 || p.is_zombie_orc_bite {
                    let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                    let air = b.actors[uid].is_airborne();
                    let both_air = air && b.actors[ti].is_airborne();
                    let dl = if both_air { 0 } else { (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]) as i32 };
                    let max_r_eff = p.max_r + if p.is_ranged { dl.max(0) } else { 0 };
                    let attacker=&b.actors[uid];
                    let can_fire = !p.is_ranged || (attacker.may_fire_primary(crate::hex::actor_zoc_count_at(b,uid,attacker.tile))
                        && has_usable_ammo(attacker) && crate::hex::can_aim(b,uid,attacker.tile,b.actors[ti].tile));
                    let geom_ok = d >= p.min_r && d <= max_r_eff && can_fire
                        && b.actors[ti].side!=attacker.side
                        && (p.is_ranged || (attacker.same_layer(&b.actors[ti]) && (air || dl.abs()<=1)));
                    if geom_ok && execute_attack(b, uid, ti, &p) { return 1; }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        11 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() && b.actors[uid].disarm_turns == 0 {
                let (dec_ap, dec_fat, dec_rmin, dec_rmax) = resolve_cand_slot_cost_range(
                    &b.actors[uid],
                    cand.slot_idx,
                    SSID_DECAPITATE,
                    b.actors[uid].pri_ap as i16,
                    20,
                    1,
                    1,
                );
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                if b.actors[uid].same_layer(&b.actors[ti])
                    && d >= dec_rmin && d <= dec_rmax
                    && (b.actors[uid].is_airborne() || (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1)
                {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_decap = true;
                    p.ap_cost = dec_ap;
                    p.fat_cost = dec_fat;
                    p.fat_is_final = true;
                    p.min_r = dec_rmin;
                    p.max_r = dec_rmax;
                    if execute_attack(b, uid, ti, &p) { return 1; }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        12 => {
            let (ta_ap, ta_fat) = b.actors[uid].slot_ap_fat(SSID_TAKE_AIM, 2, 25);
            if b.actors[uid].ap >= ta_ap && (b.actors[uid].effects & EFF_TAKE_AIM) == 0
                && b.actors[uid].can_afford_skill_fat(ta_fat)
            {
                b.actors[uid].ap -= ta_ap;
                b.actors[uid].spend_skill_fat(ta_fat);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_TAKE_AIM;
                on_non_free_skill_executed(b, uid, ta_ap, false, false, false, false, false);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        13 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() {
                let (as_ap, as_fat, as_rmin, as_rmax) =
                    resolve_cand_slot_cost_range(&b.actors[uid], cand.slot_idx, SSID_AIMED_SHOT, 7, 20, 2, 8);
                let as_dmg = if cand.slot_idx >= 0 && (cand.slot_idx as usize) < (b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                    let sl = &b.actors[uid].skill_slots[cand.slot_idx as usize];
                    if sl.dmg_mult_pct > 0 { (sl.dmg_mult_pct as f32) * 0.01 } else { 1.10 }
                } else {
                    b.actors[uid].find_skill_slot(SSID_AIMED_SHOT)
                        .map(|sl| if sl.dmg_mult_pct > 0 { (sl.dmg_mult_pct as f32) * 0.01 } else { 1.10 })
                        .unwrap_or(1.10)
                };
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_ranged = true;
                p.is_aimed = true;
                p.ap_cost = as_ap;
                p.fat_cost = as_fat;
                p.fat_is_final = true;
                p.min_r = as_rmin;
                p.max_r = as_rmax;
                p.hit_bonus += 10;
                p.dmg_mult = as_dmg;
                if execute_attack(b, uid, ti, &p) { return 1; }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        14 => {
            if try_rotate(b, uid, cand.target_uid as usize, cand.slot_idx) {
                1
            } else {
                step_actor_regime(b, uid, fallback_regime)
            }
        }
        15 | 16 | MOVE_ENGAGE_KIND | MOVE_RETREAT_KIND | MOVE_SCREEN_KIND | MOVE_ANTI_CHARGE_KIND | MOVE_OCCUPY_CORPSE_KIND => {
            let dest = cand.dest_tile;
            if dest >= 0 && (dest as usize) < b.map.n_tiles && b.occ_actor[dest as usize] < 0 {
                let rg = compute_reachable(b, uid, b.actors[uid].ap);
                let du = dest as usize;
                if rg.best_ap[du] < 99 && walk_along(b, uid, dest, &rg) {
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        STEP_AND_ATTACK_KIND => {
            let dest = cand.dest_tile;
            let ti = cand.target_uid as usize;
            let slot_opt = if cand.slot_idx >= 0 {
                Some(cand.slot_idx as usize)
            } else {
                b.actors[uid].primary_attack_slot_idx()
            };
            let live_slot_ok = ((b.actors[uid].flags2 & FL2_LIVE_SKILLS) == 0 || slot_opt.is_some())
                && slot_opt.map_or(true, |si| !b.actors[uid].is_live_slot_idx_root_unusable(si));
            if !live_slot_ok {
                return 0;
            }
            let p = AttackProfile::primary_slot_of(&b.actors[uid], cand.slot_idx);
            let pre_atk_ok = live_slot_ok
                && ti < b.n_actors
                && b.actors[ti].alive_on_map()
                && (b.actors[uid].disarm_turns == 0 || p.is_zombie_orc_bite)
                && (!p.is_ranged || has_usable_ammo(&b.actors[uid]));
            if pre_atk_ok && dest >= 0 && (dest as usize) < b.map.n_tiles {
                let du = dest as usize;
                let (can_reach, mv_ap, mv_fat, mv_steps) = if dest == b.actors[uid].tile {
                    (true, 0i16, 0i16, 0i8)
                } else if b.occ_actor[du] < 0 {
                    let rg = compute_reachable(b, uid, b.actors[uid].ap);
                    if rg.best_ap[du] < 99 {
                        (true, rg.best_ap[du], rg.best_fat[du], rg.best_steps[du])
                    } else {
                        (false, 99, 0, 0)
                    }
                } else {
                    (false, 99, 0, 0)
                };
                let d_dest = b.map.tile_dist(dest, b.actors[ti].tile);
                let air = b.actors[uid].is_airborne();
                let both_air = air && b.actors[ti].is_airborne();
                let dl_dest = if both_air { 0 } else { (b.map.levels[du] - b.map.levels[b.actors[ti].tile as usize]) as i32 };
                let max_r_eff = p.max_r + if p.is_ranged { dl_dest.max(0) } else { 0 };
                let geom_ok = d_dest >= p.min_r
                    && d_dest <= max_r_eff
                    && (p.is_ranged || (b.actors[uid].same_layer(&b.actors[ti]) && (air || dl_dest.abs() <= 1)))
                    && (!p.is_ranged || (zoc_count_at_layer(b, dest, b.actors[uid].side, air) == 0 && has_los_actors(b, uid, dest, ti, b.actors[ti].tile)));
                let (post_ap_c, post_fat_c) = p.cost_after_move(&b.actors[uid], mv_steps);
                let res_ok = b.actors[uid].ap >= mv_ap + post_ap_c
                    && b.actors[uid].can_afford_skill_fat(mv_fat + post_fat_c);
                if can_reach && geom_ok && res_ok {
                    let moved = if dest == b.actors[uid].tile {
                        true
                    } else {
                        move_actor(b, uid, dest, mv_ap, mv_fat, mv_steps)
                    };
                    if moved && b.actors[uid].alive_on_map() && b.actors[ti].alive_on_map() {
                        let p_post = AttackProfile::primary_slot_of(&b.actors[uid], cand.slot_idx);
                        if execute_attack(b, uid, ti, &p_post) {
                            return 1;
                        }
                    }
                    if moved {
                        return 1;
                    }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        17 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() && (b.actors[ti].perks2 & PERK2_IMM_LEG) == 0 {
                let (ak_ap, ak_fat, ak_rmin, ak_rmax) =
                    resolve_cand_slot_cost_range(&b.actors[uid], cand.slot_idx, SSID_ARROW_KNEE, 4, 20, 2, 7);
                let mut p = AttackProfile::primary_of(&b.actors[uid]);
                p.is_ranged = true;
                p.is_knee_arrow = true;
                p.ap_cost = ak_ap;
                p.fat_cost = ak_fat;
                p.fat_is_final = true;
                p.min_r = ak_rmin;
                p.max_r = ak_rmax;
                p.hit_bonus = -10;
                p.dist_pen = b.actors[uid].quoted_dist(SSID_ARROW_KNEE, -4);
                p.dmg_mult = 1.0;
                if execute_attack(b, uid, ti, &p) { return 1; }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        18 => {
            let au = cand.target_uid as usize;
            if execute_cover_ally_rs(b, uid, au) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        19 => {
            let dest = cand.dest_tile;
            let (fw_ap, fw_fat) = b.actors[uid].slot_ap_fat(SSID_FOOTWORK, 3, 20);
            let cur_t = b.actors[uid].tile;
            if dest >= 0 && (dest as usize) < b.map.n_tiles && b.occ_actor[dest as usize] < 0
                && !b.actors[uid].is_airborne()
                && !b.actors[uid].is_rooted()
                && !b.actors[uid].mount.wheeled
                && zoc_count_at(b, cur_t, side) >= 1
                && b.map.tile_dist(cur_t, dest) == 1
                && (b.map.levels[dest as usize] - b.map.levels[cur_t as usize]).abs() <= 1
                && b.actors[uid].ap >= fw_ap && b.actors[uid].can_afford_skill_fat(fw_fat)
            {
                if move_actor_opts(b, uid, dest, fw_ap, fw_fat, 1, true) {
                    b.actors[uid].used_skill = 1;
                    on_non_free_skill_executed(b, uid, fw_ap, false, false, false, false, false);
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        // Mentor atomic spells (24..31)
        24 => {
            let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
            let slot_want_zombie = slot_opt.and_then(|si| {
                let a = &b.actors[uid];
                if si < (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
                    match a.skill_slots[si].ssid {
                        SSID_PALE_SUMMON_ZOMBIE => Some(true),
                        SSID_PALE_SUMMON => Some(false),
                        _ => None,
                    }
                } else {
                    None
                }
            });
            let want_zombie = slot_want_zombie.or(match cand.target_uid {
                SUMMON_SUB_ZOMBIE => Some(true),
                SUMMON_SUB_SKELETON => {
                    if b.actor_skel_free(uid) > 0 && (b.actors[uid].skills & SK_SUMMON_SKEL) != 0 {
                        Some(false)
                    } else {
                        None
                    }
                }
                _ => None,
            });
            if execute_pale_summon_rs(b, uid, cand.dest_tile, want_zombie, slot_opt) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        25 => {
            let rt = cand.dest_tile;
            let is_bgp = (b.actors[uid].skills & SK_BGP_RAISE) != 0;
            if execute_raise_undead_skill(b, uid, rt, is_bgp) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        26 => {
            if execute_corpse_explosion_skill(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        27 => {
            let ct = if cand.dest_tile >= 0
                && (cand.dest_tile as usize) < b.map.n_tiles
                && cand.dest_tile != b.actors[uid].tile
            {
                cand.dest_tile
            } else if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
                b.actors[cand.target_uid as usize].tile
            } else {
                -1
            };
            if execute_curse_of_ages_tile_rs(b, uid, ct) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        NETHER_STEP_KIND | BANSHEE_WAIL_KIND | HORRIFIC_WAIL_KIND | GHOST_TOUCH_KIND => {
            if execute_ghost_skill(b, uid, cand.kind, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        28 => {
            if execute_weaken(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        29 => {
            let ti = cand.target_uid as usize;
            if execute_necro_infusion_rs(b, uid, ti) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        30 => {
            let ti = cand.target_uid as usize;
            if execute_possess_skill(b, uid, ti) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        31 => {
            let ti = cand.target_uid as usize;
            if execute_flesh_reforge(b, uid, ti) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        32 => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() && b.actors[uid].same_layer(&b.actors[ti]) && b.actors[uid].has_shield() && (b.actors[ti].flags2 & FL2_IMM_DAZE) == 0 {
                let (sb_ap, sb_fat, sb_rmin, sb_rmax) = resolve_cand_slot_cost_range(
                    &b.actors[uid],
                    cand.slot_idx,
                    SSID_SHIELD_BASH,
                    4,
                    shield_bash_fat(&b.actors[uid]),
                    1,
                    1,
                );
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                if d >= sb_rmin && d <= sb_rmax && (b.actors[uid].is_airborne() || (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1) {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_shield_bash = true;
                    p.ap_cost = sb_ap;
                    p.fat_cost = sb_fat;
                    p.fat_is_final = true;
                    p.min_r = sb_rmin;
                    p.max_r = sb_rmax;
                    p.hit_bonus = 25;
                    if execute_attack(b, uid, ti, &p) { return 1; }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        33 => {
            // Split Shield: auto-hits target shield (`a.sh_dmg`), deals equal Fatigue to living target! Unified `slot_ap_fat` + `slot_range` + `|ΔLevel| <= 1`!
            let ti = cand.target_uid as usize;
            let (ss_ap, fc, ss_rmin, ss_rmax) = resolve_cand_slot_cost_range(
                &b.actors[uid],
                cand.slot_idx,
                SSID_SPLIT_SHIELD,
                if b.actors[uid].is_2h() { 6 } else { 4 },
                18,
                1,
                1,
            );
            if ti < b.n_actors && b.actors[ti].alive_on_map() && b.actors[uid].same_layer(&b.actors[ti]) && b.actors[uid].disarm_turns == 0 && b.actors[ti].has_shield()
                && { let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile); d >= ss_rmin && d <= ss_rmax }
                && (b.actors[uid].is_airborne() || (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1)
                && b.actors[uid].ap >= ss_ap
                && b.actors[uid].can_afford_skill_fat(fc)
            {
                #[cfg(feature="decision-trace")]
                crate::policy::observation::mark(b,uid,None,"actives.split_shield",ti as i16,b.actors[ti].tile);
                b.actors[uid].ap -= ss_ap;
                b.actors[uid].spend_skill_fat(fc);
                b.actors[uid].used_skill = 1;
                apply_fly_swarm_action_fatigue(b, uid);
                on_non_free_skill_executed(b, uid, ss_ap, true, false, false, false, false);
                let sh_dmg: i16 = if b.actors[uid].sh_dmg > 0 { b.actors[uid].sh_dmg } else if b.actors[uid].is_2h() { 36 } else { 24 };
                damage_shield(b, ti, sh_dmg);
                if b.actors[ti].uses_fatigue() {
                    b.actors[ti].fat = (b.actors[ti].fat + sh_dmg).min(b.actors[ti].fat_max);
                }
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        34 => {
            // Gen 88 (#57): Prefer concrete bound slot when `cand.slot_idx >= 0`, else Pocket Sand before Throw Dirt!
            let ti = cand.target_uid as usize;
            let n_sl = (b.actors[uid].n_skill_slots as usize).min(MAX_SKILL_SLOTS);
            let (use_ps, use_td, sand_ssid) = if cand.slot_idx >= 0 && (cand.slot_idx as usize) < n_sl {
                let sl_ssid = b.actors[uid].skill_slots[cand.slot_idx as usize].ssid;
                if sl_ssid == SSID_POCKET_SAND {
                    (b.actors[uid].pocket_sand_uses > 0, false, SSID_POCKET_SAND)
                } else {
                    (false, true, SSID_THROW_DIRT)
                }
            } else {
                let ps = (b.actors[uid].skills & SK_POCKET_SAND) != 0
                    && b.actors[uid].pocket_sand_uses > 0
                    && !b.actors[uid].is_live_slot_root_unusable(SSID_POCKET_SAND);
                let td = !ps
                    && (b.actors[uid].skills & SK_THROW_DIRT) != 0
                    && !b.actors[uid].is_live_slot_root_unusable(SSID_THROW_DIRT);
                (ps, td, if ps { SSID_POCKET_SAND } else { SSID_THROW_DIRT })
            };
            let (td_ap, fc, td_rmin, td_rmax) =
                resolve_cand_slot_cost_range(&b.actors[uid], cand.slot_idx, sand_ssid, 3, 5, 1, 1);
            if (use_ps || use_td) && ti < b.n_actors && b.actors[ti].alive_on_map()
                && !b.actors[uid].is_airborne() && !b.actors[ti].is_airborne()
                && { let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile); d >= td_rmin && d <= td_rmax }
                && (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1
                && b.actors[uid].ap >= td_ap
                && b.actors[uid].can_afford_skill_fat(fc)
            {
                b.actors[uid].ap -= td_ap;
                b.actors[uid].spend_skill_fat(fc);
                b.actors[uid].used_skill = 1;
                if use_ps {
                    b.actors[uid].pocket_sand_uses = b.actors[uid].pocket_sand_uses.saturating_sub(1);
                    if b.actors[uid].pocket_sand_uses == 0 {
                        b.actors[uid].skills &= !SK_POCKET_SAND;
                    }
                }
                b.distract(ti);
                on_non_free_skill_executed(b, uid, td_ap, true, false, false, false, false);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        35 => {
            // Spearwall: exact `slot_ap_fat(SSID_SPEARWALL, 4, 30)`, blocks rushing beasts/melee with AoO!
            let (spw_ap, fc) = b.actors[uid].slot_ap_fat(SSID_SPEARWALL, 4, 30);
            if !b.actors[uid].is_airborne() && (b.actors[uid].skills & SK_SPEARWALL) != 0 && (b.actors[uid].effects & EFF_SPEARWALL) == 0
                && b.actors[uid].ap >= spw_ap && b.actors[uid].can_afford_skill_fat(fc)
            {
                b.actors[uid].ap -= spw_ap;
                b.actors[uid].spend_skill_fat(fc);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_SPEARWALL;
                on_non_free_skill_executed(b, uid, spw_ap, false, false, false, false, false);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        36 => {
            // Authentic Unhold `SK_FLING_BACK` (used by Unhold HVT Min-nodes!)
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && execute_fling_back(b, uid, ti) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        37 => {
            // Billhook / Polearm `actives.hook`: pulls target from dist 2 to adjacent tile & staggers (zero double-discount!)
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() && b.actors[uid].same_layer(&b.actors[ti]) && b.actors[uid].disarm_turns == 0 {
                let (hk_ap, hk_fat, hk_rmin, hk_rmax) = resolve_cand_slot_cost_range(
                    &b.actors[uid],
                    cand.slot_idx,
                    SSID_HOOK,
                    (b.actors[uid].hook_ap as i16).clamp(1, 9),
                    (b.actors[uid].hook_fat as i16).max(0),
                    2,
                    2,
                );
                let d = b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile);
                if d >= hk_rmin && d <= hk_rmax
                    && (b.actors[uid].is_airborne() || (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1)
                {
                    let mut p = AttackProfile::primary_of(&b.actors[uid]);
                    p.is_ranged = false;
                    p.is_hook = true;
                    p.ap_cost = hk_ap;
                    p.fat_cost = hk_fat;
                    p.fat_is_final = true;
                    p.min_r = hk_rmin;
                    p.max_r = hk_rmax;
                    if execute_attack(b, uid, ti, &p) { return 1; }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        AOE_SWING_KIND | AOE_SPLIT_KIND | AOE_REAP_THRESH_KIND | AOE_THRESH_KIND => {
            if try_execute_aoe_kind(b, uid, cand.kind, cand.slot_idx, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        FIRE_HANDGONNE_KIND => {
            let a = b.actors[uid];
            let aim = cand.dest_tile;
            let (hg_ap, fc) = a.slot_ap_fat(SSID_FIRE_HANDGONNE, 3, 4);
            if (a.skills & SK_FIRE_HANDGONNE) != 0 && (a.flags & FL_IS_LOADED) != 0
                && zoc_count_at_layer(b, a.tile, side, a.is_airborne()) == 0 && a.ap >= hg_ap
                && a.can_afford_skill_fat(fc)
            {
                let aimed_air = aim >= 0
                    && (aim as usize) < b.map.n_tiles
                    && b.occ_actor[aim as usize] >= 0
                    && b.actors[b.occ_actor[aim as usize] as usize].is_airborne();
                let (cone, nc) = handgonne_cone_tiles(&b.map, a.tile, aim, (a.effects & EFF_TAKE_AIM) != 0);
                let (nf_hit, nal_hit, _, _) = eval_aoe_tiles_layer(b, side, &cone[..nc], Some(aimed_air));
                if nal_hit == 0 && nf_hit >= 1 {
                    let mut tgts = [0usize; 9];
                    let mut nt = 0usize;
                    for &t in &cone[..nc] {
                        if t >= 0 && b.occ_actor[t as usize] >= 0 {
                            let u = b.occ_actor[t as usize] as usize;
                            if b.actors[u].alive()
                                && b.actors[u].is_airborne() == aimed_air
                                && !b.actors[u].non_combatant()
                                && b.actors[u].side != side
                            {
                                tgts[nt] = u;
                                nt += 1;
                            }
                        }
                    }
                    if nt >= 1 {
                        let mut p = AttackProfile::primary_of(&a);
                        p.is_ranged = true;
                        p.is_aoe = true;
                        p.is_handgonne = true;
                        p.ap_cost = hg_ap;
                        p.fat_cost = fc;
                        p.fat_is_final = true;
                        p.min_r = 2;
                        p.max_r = 3;
                        p.hit_bonus += 10;
                        p.dist_pen = a.quoted_dist(SSID_FIRE_HANDGONNE, -10);
                        if let Some((_, dm)) = a.find_skill_slot_with_meta(SSID_FIRE_HANDGONNE) {
                            p.dmg_meta = dm;
                            p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
                        }
                        p.defer_aoe_retrib_clear = true;
                        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
                        execute_attack(b, uid, tgts[0], &p);
                        b.actors[uid].flags &= !FL_IS_LOADED;
                        for &extra_u in &tgts[1..nt] {
                            if b.actors[uid].alive() && b.actors[extra_u].alive() {
                                let mut p_free = p;
                                p_free.ap_cost = 0;
                                p_free.fat_cost = 0;
                                p_free.later_hit = true;
                                execute_attack(b, uid, extra_u, &p_free);
                            }
                        }
                        b.actors[uid].retribution_stacks = 0;
                        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
                        if b.death_burst_defer_depth == 0 {
                            flush_pending_death_bursts(b);
                        }
                        return 1;
                    }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PUNCTURE_KIND => {
            let ti = cand.target_uid as usize;
            if ti < b.n_actors && b.actors[ti].alive_on_map() && b.actors[uid].same_layer(&b.actors[ti]) && b.actors[uid].disarm_turns == 0
                && (b.actors[uid].skills & SK_PUNCTURE) != 0
                && b.map.tile_dist(b.actors[uid].tile, b.actors[ti].tile) == 1
                && (b.actors[uid].is_airborne() || (b.map.levels[b.actors[uid].tile as usize] - b.map.levels[b.actors[ti].tile as usize]).abs() <= 1)
            {
                let p = puncture_profile(&b.actors[uid]);
                if execute_attack(b, uid, ti, &p) {
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        RIPOSTE_KIND => {
            let (rip_ap, fc) = b.actors[uid].slot_ap_fat(SSID_RIPOSTE, 4, 25);
            if !b.actors[uid].is_airborne() && (b.actors[uid].skills & SK_RIPOSTE) != 0 && (b.actors[uid].effects & EFF_RIPOSTE) == 0
                && b.actors[uid].disarm_turns == 0 && b.actors[uid].ap >= rip_ap
                && b.actors[uid].can_afford_skill_fat(fc)
            {
                b.actors[uid].ap -= rip_ap;
                b.actors[uid].spend_skill_fat(fc);
                b.actors[uid].used_skill = 1;
                b.actors[uid].effects |= EFF_RIPOSTE;
                on_non_free_skill_executed(b, uid, rip_ap, false, false, false, false, false);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        HOLD_PASS_KIND => {
            // Gen 86 P0 #2 / Gen 87 Riposte Hold: Clean in-place Hold/Pass ending turn without advancing or feeding Riposte.
            b.actors[uid].ap = 0;
            b.actors[uid].is_turn_done = 1;
            on_actor_turn_end(b, uid);
            0
        }
        JUGGERNAUT_CHARGE_KIND => {
            if execute_juggernaut_charge(b, uid, cand.dest_tile, cand.target_uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        QH_SWAP_KIND => {
            if execute_qh_swap(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        RELOAD_KIND => {
            let a = b.actors[uid];
            if (a.skills & SK_RELOAD) != 0
                && (a.flags & FL_IS_LOADED) == 0
                && !a.cannot_reload_in_saddle()
                && !is_ranged_ammo_depleted(&a)
                && zoc_count_at_layer(b, a.tile, side, a.is_airborne()) == 0
            {
                let is_fa_rl = (a.flags2 & FL2_HAS_FIREARM) != 0;
                let (rl_ap, rl_fat) = if is_fa_rl {
                    a.slot_ap_fat(SSID_RELOAD_HANDGONNE, 6, 15)
                } else {
                    a.slot_ap_fat(SSID_RELOAD, 4, 15)
                };
                if a.ap >= rl_ap && a.can_afford_skill_fat(rl_fat) {
                    b.actors[uid].ap -= rl_ap;
                    b.actors[uid].spend_skill_fat(rl_fat);
                    b.actors[uid].flags |= FL_IS_LOADED;
                    if b.actors[uid].ammo > 0 {
                        b.actors[uid].ammo -= 1;
                    }
                    b.actors[uid].used_skill = 1;
                    on_non_free_skill_executed(b, uid, rl_ap, false, false, false, false, false);
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PASSING_STEP_KIND => {
            if take_passing_step(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        HOLD_STEADY_KIND => {
            if execute_hold_steady_rs(b, uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        BREAK_FREE_KIND => {
            if execute_break_free_rs(b, uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        HOOK_SHIELD_KIND => {
            if execute_hook_shield_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        LINE_BREAKER_KIND => {
            if execute_line_breaker_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        SM_TACKLE_KIND => {
            if execute_sm_tackle_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        SM_STANCE_KIND => {
            if execute_sm_stance_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        OFFICER_CMD_KIND => {
            if execute_officer_cmd_rs(b, uid, cand.target_uid as usize, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        COMPANY_ORDER_KIND => {
            if execute_company_order_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        TACTICAL_BUFF_KIND => {
            if execute_tactical_buff_targeted_rs(b, uid, cand.dest_tile, cand.target_uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        ALLY_RESCUE_KIND => {
            if execute_ally_rescue_rs(b, uid, cand.target_uid as usize, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        THROW_BOMB_KIND => {
            if cand.slot_idx == SLOT_IDX_BAG {
                if execute_throw_bomb_bag_rs(b, uid, cand.dest_tile, cand.target_uid) {
                    return 1;
                }
            } else {
                let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
                if execute_throw_bomb_slot_rs(b, uid, cand.dest_tile, cand.target_uid, slot_opt) {
                    return 1;
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        UNLEASH_PET_KIND => {
            let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
            if execute_unleash_pet_slot_rs(b, uid, cand.dest_tile, slot_opt) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_HEX_KIND => {
            if execute_mon_hex_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_CHARM_KIND => {
            if execute_mon_charm_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_FEAST_KIND => {
            if execute_mon_feast_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_SWALLOW_KIND => {
            if execute_mon_swallow_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_SERPENT_HOOK_KIND => {
            if execute_mon_serpent_hook_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_TAIL_SLAM_KIND => {
            if execute_mon_tail_slam_sub_rs(b, uid, cand.dest_tile, cand.target_uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_GROW_SHIELD_KIND => {
            if execute_mon_grow_shield_rs(b, uid) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_CRUSADER_KIND => {
            if execute_crusader_skill_rs(b, uid, cand.target_uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PALE_CORPSE_SHOT_KIND => u8::from(super::field_skills::fire_shot(b, uid, cand.target_uid as usize)),
        GRANT_NIGHT_VISION_KIND => u8::from(super::field_skills::grant_night(b, uid, cand.dest_tile)),
        PALE_SOUL_STRIKE_KIND => {
            if execute_pale_soul_strike_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PALE_SOUL_CHAIN_KIND => {
            if execute_pale_soul_chain_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PALE_SOUL_BIND_KIND => {
            if execute_pale_soul_bind_rs(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        DEVASTATING_SWEEP_KIND => {
            let aim = if cand.dest_tile >= 0 {
                cand.dest_tile
            } else if cand.target_uid >= 0 && (cand.target_uid as usize) < b.n_actors {
                b.actors[cand.target_uid as usize].tile
            } else {
                -1
            };
            if execute_devastating_sweep_rs(b, uid, aim) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        BGP_FEINT_KIND => {
            if execute_bgp_feint_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        RF_NET_PULL_KIND => {
            if execute_rf_net_pull_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        RF_SANGUINE_CURSE_KIND => {
            if execute_rf_sanguine_curse_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        RF_WAIL_KIND => {
            if execute_rf_wail_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        MON_SCHRAT_SMALL_ROOT_KIND => {
            if execute_schrat_small_root_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        VAMPIRE_BITE_KIND => {
            if execute_vampire_bite_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        DYNAMIC_DUO_SHUFFLE_KIND => {
            if execute_dynamic_duo_shuffle_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        DYNAMIC_DUO_SELECT_KIND => {
            if execute_dynamic_duo_select_rs(b, uid, cand.target_uid as usize) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        PALE_ARROW_RAIN_KIND => {
            let a = b.actors[uid];
            let center = cand.dest_tile;
            let (ar_ap, fc) = a.slot_ap_fat(SSID_PALE_ARROW_RAIN, 5, 25);
            let (ar_rmin, ar_rmax) = a.slot_range(SSID_PALE_ARROW_RAIN, 2, 7);
            if a.has_skill_slot(SSID_PALE_ARROW_RAIN)
                && center >= 0
                && (center as usize) < b.map.n_tiles
                && zoc_count_at_layer(b, a.tile, side, a.is_airborne()) == 0
                && (a.ammo > 0 || (a.flags & FL_IS_RANGED) == 0)
                && a.ap >= ar_ap
                && a.can_afford_skill_fat(fc)
            {
                let d = b.map.tile_dist(a.tile, center);
                let dl = ((b.map.levels[a.tile as usize] - b.map.levels[center as usize]) as i32).max(0);
                if d >= ar_rmin && d <= ar_rmax + dl && (a.is_airborne() || has_los(&b.map, a.tile, center)) {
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
                    let (nf_hit, nal_hit, _, _) = eval_aoe_tiles(b, side, &cluster[..nc]);
                    if nal_hit == 0 && nf_hit >= 1 {
                        let mut tgts = [0usize; 7];
                        let mut nt = 0usize;
                        for &t in &cluster[..nc] {
                            if t >= 0 && b.occ_actor[t as usize] >= 0 {
                                let u = b.occ_actor[t as usize] as usize;
                                if b.actors[u].alive() && !b.actors[u].non_combatant() && b.actors[u].side != side {
                                    tgts[nt] = u;
                                    nt += 1;
                                }
                            }
                        }
                        if nt >= 1 {
                            let mut p = AttackProfile::primary_of(&a);
                            p.is_ranged = true;
                            p.is_aoe = true;
                            p.ap_cost = ar_ap;
                            p.fat_cost = fc;
                            p.fat_is_final = true;
                            p.min_r = ar_rmin;
                            p.max_r = ar_rmax;
                            p.dmg_mult *= 0.65;
                            p.defer_aoe_retrib_clear = true;
                            b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
                            execute_attack(b, uid, tgts[0], &p);
                            for &extra_u in &tgts[1..nt] {
                                if b.actors[uid].alive() && b.actors[extra_u].alive() {
                                    let mut p_free = p;
                                    p_free.ap_cost = 0;
                                    p_free.fat_cost = 0;
                                    p_free.later_hit = true;
                                    execute_attack(b, uid, extra_u, &p_free);
                                }
                            }
                            b.actors[uid].retribution_stacks = 0;
                            b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
                            if b.death_burst_defer_depth == 0 {
                                flush_pending_death_bursts(b);
                            }
                            return 1;
                        }
                    }
                }
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        RALLY_KIND => {
            let a = b.actors[uid];
            let (ral_ap, ral_fat) = a.slot_ap_fat(SSID_RALLY, 5, 25);
            let (_, ral_rng) = a.slot_range(SSID_RALLY, 0, 4);
            if (a.skills & SK_RALLY) != 0 && a.ap >= ral_ap && a.can_afford_skill_fat(ral_fat) {
                b.actors[uid].ap -= ral_ap;
                b.actors[uid].spend_skill_fat(ral_fat);
                b.actors[uid].used_skill = 1;
                let rally_bonus = (b.actor_effective_bravery(uid) * 0.40).round() as i32;
                for i in 0..b.n_actors {
                    if i == uid || !b.actors[i].alive() || b.actors[i].side != side || b.actors[i].tile < 0 {
                        continue;
                    }
                    let d = b.map.tile_dist(a.tile, b.actors[i].tile);
                    if d > ral_rng {
                        continue;
                    }
                    if b.actors[i].is_sleeping() {
                        b.actors[i].effects &= !EFF_SLEEPING;
                    }
                    if !b.actors[i].is_undead()
                        && b.actors[i].morale != MORALE_IGNORE
                        && b.actors[i].morale < MORALE_STEADY
                    {
                        let ban_b = banner_resolve_aura_bonus(b, i);
                        let chance = (b.actor_effective_bravery(i).round() as i32 + ban_b + rally_bonus - d * 10).clamp(5, 95);
                        if b.rng.randint(1, 100) <= chance {
                            b.actors[i].morale = (b.actors[i].morale + 1).min(MORALE_STEADY);
                        }
                    }
                }
                on_non_free_skill_executed(b, uid, ral_ap, false, false, false, false, false);
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        UC_BLOOD_FLIGHT_KIND => {
            let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
            if execute_uc_blood_flight_rs(b, uid, cand.dest_tile, slot_opt) {
                return 1;
            }
            0
        }
        UC_CONSUME_LIFE_KIND => {
            let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
            if execute_uc_consume_life_rs(b, uid, slot_opt) {
                return 1;
            }
            0
        }
        UC_FUNERAL_SHROUDS_KIND => {
            let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
            if execute_uc_funeral_shrouds_rs(b, uid, slot_opt) {
                return 1;
            }
            0
        }
        UC_INFECT_CORPSE_KIND => {
            let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
            if execute_uc_infect_corpse_rs(b, uid, cand.dest_tile, slot_opt) {
                return 1;
            }
            0
        }
        UC_NECROSAVANT_BITE_KIND => {
            let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
            if execute_uc_necrosavant_bite_rs(b, uid, cand.target_uid as usize, slot_opt) {
                return 1;
            }
            0
        }
        UC_RAISE_DEAD_KIND => {
            let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
            if execute_uc_raise_dead_rs(b, uid, cand.dest_tile, slot_opt) {
                return 1;
            }
            0
        }
        // Item summons are represented in live slots but never automatic actions.
        UC_SUMMON_MINION_KIND => 0,
        UC_WAVE_OF_TERROR_KIND => {
            let slot_opt = if cand.slot_idx >= 0 { Some(cand.slot_idx as usize) } else { None };
            if execute_uc_wave_of_terror_rs(b, uid, slot_opt) {
                return 1;
            }
            0
        }
        PASS_UNDER_KIND => {
            if execute_pass_under(b, uid, cand.dest_tile) {
                return 1;
            }
            step_actor_regime(b, uid, fallback_regime)
        }
        _ => step_actor_regime(b, uid, fallback_regime),
    }
}


/// `actives.rf_gain_ground`, `rf_passing_step` or `rf_move_under_cover`, whichever comes first and is ready.
pub(crate) fn take_passing_step(b: &mut FlatBattleState, uid: usize, dest: i16) -> bool {
    // The price is that of the tile he leaves. Reforged movement skills are grounded-only (§2.9.4 #4).
    let a = b.actors[uid];
    if a.is_airborne() {
        return false;
    }
    let ok_gg = (a.tac_abil_mask & TAC_RF_GAIN_GROUND) != 0
        && !a.is_live_slot_root_unusable(SSID_GAIN_GROUND)
        && a.has_gain_ground_tile(dest);
    let ok_ps = (a.skills & SK_PASSING_STEP) != 0
        && a.passing_step_ready != 0
        && !a.has_shield()
        && !a.is_live_slot_root_unusable(SSID_PASSING_STEP)
        && dest >= 0
        && (dest as usize) < b.map.n_tiles
        && has_adjacent_hostile_within_lvl1(b, dest, a.side);
    let ok_mc = (a.move_under_cover_ready != 0
        || ((a.tac_abil_mask & TAC_RF_MOVE_UNDER_COVER) != 0 && (a.effects & EFF_COVERED_BY_ALLY) != 0))
        && !a.is_live_slot_root_unusable(SSID_MOVE_UNDER_COVER);
    let mode: u8 = if ok_gg {
        1
    } else if ok_ps {
        2
    } else if ok_mc {
        3
    } else {
        0
    };
    if mode != 0
        && !a.is_rooted()
        && dest >= 0
        && (dest as usize) < b.map.n_tiles
        && b.occ_actor[dest as usize] < 0
        && b.map.static_blocked[dest as usize] == 0
        && b.map.tile_dist(a.tile, dest) == 1
        && (b.map.levels[dest as usize] - b.map.levels[a.tile as usize]).abs() <= 1
    {
        let (ps_ap, ps_fat) = a.passing_step_mode_ap_fat(b.map.movement_key(a.tile as usize), mode);
        if a.ap >= ps_ap && a.can_afford_skill_fat(ps_fat) {
            if mode == 2 {
                b.actors[uid].passing_step_ready = 0;
            }
            if move_actor_opts(b, uid, dest, ps_ap, ps_fat, 1, true) {
                // The skill itself is over before he arrives.
                let vanquishing = b.actors[uid].talents.drive.vanquishing;
                on_actor_used_active_skill(b, uid, false);
                on_non_free_skill_executed(b, uid, ps_ap, false, false, false, false, false);
                b.actors[uid].talents.drive.vanquishing = vanquishing;
                if mode == 3 {
                    clear_cover_ally_link(b, uid);
                    b.actors[uid].move_under_cover_ready = 0;
                }
                return true;
            }
        }
    }
    false
}
