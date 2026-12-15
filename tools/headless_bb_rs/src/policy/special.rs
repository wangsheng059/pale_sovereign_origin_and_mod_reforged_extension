//! Soul skills, devastating sweep, feint and net pull.

use super::geometry::aoe_swing_tiles;
use crate::combat::{
    AttackProfile, apply_devastating_shockwave, apply_direct_hp_damage,
    apply_fly_swarm_action_fatigue, check_morale_drop_did_drop,
    consume_offhand_training_if_active, execute_attack, flush_pending_death_bursts,
    on_actor_killed, on_actor_used_active_skill, on_non_free_skill_executed,
    validate_cover_ally_links,
};
use crate::state::*;

/// Gen 88 (#29): Pale Soul Strike (`actives.pale_soul_strike`, r=1..2, dynamic 6/5/4 AP & 16 Fat, unique global Prey).
pub fn execute_pale_soul_strike_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.skills & SK_PALE_SOUL_STRIKE) == 0
        || a.disarm_turns != 0
        || t.side == a.side
        || a.is_live_slot_root_unusable(SSID_PALE_SOUL_STRIKE)
    {
        return false;
    }
    let (ss_ap, ss_fat) = a.slot_ap_fat(SSID_PALE_SOUL_STRIKE, 6, 16);
    let (ss_rmin, ss_rmax) = a.slot_range(SSID_PALE_SOUL_STRIKE, 1, 2);
    let d = b.map.tile_dist(a.tile, t.tile);
    if d < ss_rmin
        || d > ss_rmax
        || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 1
        || a.ap < ss_ap
        || (a.uses_fatigue() && a.fat + ss_fat > a.fat_max)
    {
        return false;
    }
    let mut p = AttackProfile::primary_of(&a);
    p.is_ranged = false;
    p.is_soul_strike = true;
    p.ap_cost = ss_ap;
    p.fat_cost = ss_fat;
    p.fat_is_final = true;
    p.min_r = ss_rmin;
    p.max_r = ss_rmax;
    execute_attack(b, uid, ti, &p)
}

/// Gen 88 (#30): Pale Soul Chain (`actives.pale_soul_chain`, dynamic `soul_chain_thr` & `soul_chain_avail` resource gate).
pub fn execute_pale_soul_chain_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let e = b.actors[ti];
    if (a.skills & SK_PALE_SOUL_CHAIN) == 0
        || b.soul_chain_avail == 0
        || b.soul_chain_marked_uid >= 0
        || e.side == a.side
        || (e.flags2 & FL2_SOUL_COLLECTIBLE) == 0
        || a.is_live_slot_root_unusable(SSID_PALE_SOUL_CHAIN)
    {
        return false;
    }
    let thr = if b.soul_chain_thr > 0 { b.soul_chain_thr as i32 } else { 30 };
    if (e.hp as i32) * 100 > (e.hp_max.max(1) as i32) * thr {
        return false;
    }
    let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_PALE_SOUL_CHAIN, 4, 16);
    let (sc_rmin, sc_rmax) = a.slot_range(SSID_PALE_SOUL_CHAIN, 1, 6);
    let d = b.map.tile_dist(a.tile, e.tile);
    if d < sc_rmin || d > sc_rmax || a.ap < sc_ap || (a.uses_fatigue() && a.fat + sc_fat > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= sc_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + sc_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, sc_ap, false, false, false, false, false);
    b.soul_chain_marked_uid = ti as i16;
    b.actors[ti].effects |= EFF_PALE_BOUND_SOUL;
    if b.actors[ti].morale == MORALE_FLEEING {
        b.actors[ti].morale = MORALE_BREAKING;
    }
    super::necromancy::trigger_grandmaster_pulse(b, uid);
    true
}

/// Gen 88 (#30): Pale Soul Bind (`actives.pale_soul_bind`, `soul_bind_avail` & 1/battle gate, spawns 9-AP Soulbinder elite).
pub fn execute_pale_soul_bind_rs(b: &mut FlatBattleState, uid: usize, bt: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.n_actors >= MAX_ACTORS {
        return false;
    }
    let a = b.actors[uid];
    if (a.skills & SK_PALE_SOUL_BIND) == 0
        || b.soul_bind_avail == 0
        || b.soul_bind_used != 0
        || bt < 0
        || (bt as usize) >= b.map.n_tiles
        || a.is_live_slot_root_unusable(SSID_PALE_SOUL_BIND)
    {
        return false;
    }
    let btu = bt as usize;
    let cf = b.corpse_tile[btu];
    if (cf & CORPSE_PRESENT) == 0 || (cf & CORPSE_GUARD) != 0 || (cf & CORPSE_SOULBIND) == 0 || b.occ_actor[btu] >= 0 {
        return false;
    }
    let (sb_ap, sb_fat) = a.slot_ap_fat(SSID_PALE_SOUL_BIND, 4, 20);
    let (sb_rmin, sb_rmax) = a.slot_range(SSID_PALE_SOUL_BIND, 1, 99);
    let d = b.map.tile_dist(a.tile, bt);
    if d < sb_rmin || d > sb_rmax || a.ap < sb_ap || (a.uses_fatigue() && a.fat + sb_fat > a.fat_max) {
        return false;
    }
    let r_hp = b.corpse_max_hp[btu].clamp(115, 280);
    let r_arm = b.corpse_armor[btu].clamp(90, 300);
    b.consume_corpse(btu);
    b.actors[uid].ap -= sb_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + sb_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, sb_ap, false, false, false, false, false);
    b.soul_bind_used = 1;
    let nu = b.n_actors;
    let mut z = FlatActor::default();
    z.uid = nu as u16;
    z.side = a.side;
    z.orig_side = a.side;
    z.faction = a.faction;
    z.tile = bt;
    z.flags = FL_ALIVE | FL_UNDEAD | FL_IS_ZOMBIE | FL_SUMMON;
    z.skills = SK_PRIMARY_MELEE;
    z.morale = MORALE_IGNORE;
    z.ap_max = 9;
    z.ap = 9;
    z.hp_max = r_hp;
    z.hp = r_hp;
    z.body_arm_max = r_arm;
    z.body_arm = r_arm;
    z.head_arm_max = ((r_arm as i32 * 4) / 5).max(80) as i16;
    z.head_arm = z.head_arm_max;
    if (a.perks & PERK_FLESH_OF_IRON) != 0 {
        let foi_bonus = 20 + (a.effective_necro_will() / 4);
        z.head_arm = z.head_arm.saturating_add(foi_bonus);
        z.head_arm_max = z.head_arm_max.saturating_add(foi_bonus);
        z.body_arm = z.body_arm.saturating_add(foi_bonus);
        z.body_arm_max = z.body_arm_max.saturating_add(foi_bonus);
    }
    z.effects2 |= EFF2_NECRO_MINION;
    z.fat_max = 120;
    z.init = 100;
    z.base_init = 100;
    z.r1_init_base = 100;
    z.msk = 78;
    z.r1_msk_unbaked = 78.0;
    z.mdef = 18;
    z.r1_mdef_unbaked = 18.0;
    z.rdef = 15;
    z.r1_rdef_unbaked = 15.0;
    z.dmg_min = 50;
    z.dmg_max = 75;
    z.pri_ap = 4;
    z.pri_fat = 8;
    z.master_uid = uid as i16;
    if (a.perks & PERK_NECRO_FLY_SWARM) != 0 {
        z.perks2 |= PERK2_FLY_SWARM_MINION;
    }
    z.hydrate_default_skill_slots();
    b.actors[nu] = z;
    b.occ_actor[btu] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
    super::necromancy::trigger_grandmaster_pulse(b, uid);
    true
}

/// Gen 88 (#34): BGP Devastating Sweep (`actives.bgp_devastating_sweep`):
/// - 6 AP / 35 Fat, shared 3-round cooldown (`b.round > devastating_cd_until`, sets `b.round + 2`);
/// - Strikes primary target + adjacent 2 flank enemies ONLY (no friendly fire, NO `-15` sweep hit penalty);
/// - `1.40x` dmg, `+0.30` direct dmg, `+35` head chance, followed by 3-behind + center shockwave even on miss!
pub fn execute_devastating_sweep_rs(b: &mut FlatBattleState, uid: usize, aim_tile: i16) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    let a = b.actors[uid];
    if a.disarm_turns != 0
        || b.round <= a.devastating_cd_until
        || (a.find_skill_slot(SSID_DEVASTATING_SWEEP).is_none() && (a.perks2 & PERK2_BGP_DEVASTATING_BLOW) == 0)
        || a.is_live_slot_root_unusable(SSID_DEVASTATING_SWEEP)
    {
        return false;
    }
    if aim_tile < 0 || (aim_tile as usize) >= b.map.n_tiles {
        return false;
    }
    if b.map.tile_dist(a.tile, aim_tile) != 1
        || (b.map.levels[a.tile as usize] - b.map.levels[aim_tile as usize]).abs() > 1
    {
        return false;
    }
    let (sw_ap, sw_fat) = a.slot_ap_fat(SSID_DEVASTATING_SWEEP, 6, 35);
    if a.ap < sw_ap || (a.uses_fatigue() && a.fat + sw_fat > a.fat_max) {
        return false;
    }
    let (arc, na) = aoe_swing_tiles(&b.map, a.tile, aim_tile);
    let mut tgts = [0usize; 6];
    let mut nt = 0usize;
    let primary_occ = b.occ_actor[aim_tile as usize];
    if primary_occ >= 0 {
        let pu = primary_occ as usize;
        if b.actors[pu].alive() && !b.actors[pu].non_combatant() && b.actors[pu].side != a.side {
            tgts[nt] = pu;
            nt += 1;
        }
    }
    for &t in &arc[..na] {
        if t < 0 || t == aim_tile {
            continue;
        }
        let occ = b.occ_actor[t as usize];
        if occ >= 0 {
            let u = occ as usize;
            if b.actors[u].alive() && !b.actors[u].non_combatant() && b.actors[u].side != a.side {
                tgts[nt] = u;
                nt += 1;
            }
        }
    }
    if nt == 0 {
        return false;
    }
    let mut p = AttackProfile::primary_of(&a);
    p.is_ranged = false;
    p.is_aoe = true;
    p.is_devastating = true;
    p.sec_flags |= SEC_FL_DEVASTATING_BLOW;
    p.ap_cost = sw_ap;
    p.fat_cost = sw_fat;
    p.fat_is_final = true;
    p.min_r = 1;
    p.max_r = 1;
    p.dmg_mult = 1.40;
    p.dir_mult = (p.dir_mult + 0.30).min(1.0);
    if let Some((sl, dm)) = a.find_skill_slot_with_meta(SSID_DEVASTATING_SWEEP) {
        if sl.dmg_mult_pct > 0 {
            p.dmg_mult = (sl.dmg_mult_pct as f32) * 0.01;
        }
        p.hit_bonus += sl.hit_bonus as i32;
        p.dmg_meta = dm;
        p.no_hitchance = (dm & SDMG_NO_HITCHANCE) != 0;
    }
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
    if b.actors[uid].alive() {
        apply_devastating_shockwave(b, uid, aim_tile);
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
    true
}

/// Gen 88 (#42): BGP Feint (`actives.bgp_feint`) — 3 AP / 15 Fat, r=1..2, strictly `PERK2_FRIENDLY_BEAST` (`PlayerAnimals`) at BOTH d=1 & d=2;
/// beast gains `EFF2_FEINT_GUARD` (+15 MDef until beast turn end), caster gains `EFF2_FEINT_HASTE` (+30 Init cross-round).
pub fn execute_bgp_feint_rs(b: &mut FlatBattleState, uid: usize, au: usize) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au || !b.actors[uid].alive_on_map() || !b.actors[au].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let al = b.actors[au];
    let is_friendly_beast = al.side == a.side && (al.perks2 & PERK2_FRIENDLY_BEAST) != 0;
    if (a.tac_abil_mask & TAC_BGP_FEINT) == 0
        || !is_friendly_beast
        || a.is_rooted()
        || al.is_rooted()
        || al.is_stunned()
        || al.is_immobile_mortar()
        || (al.effects & EFF_UNHOLD_RACIAL) != 0
        || a.is_live_slot_root_unusable(SSID_BGP_FEINT)
    {
        return false;
    }
    let (f_ap, f_fat) = a.slot_ap_fat(SSID_BGP_FEINT, 3, 15);
    let (f_rmin, f_rmax) = a.slot_range(SSID_BGP_FEINT, 1, 2);
    let t_me = a.tile;
    let t_al = al.tile;
    let d = b.map.tile_dist(t_me, t_al);
    if d < f_rmin
        || d > f_rmax
        || (b.map.levels[t_me as usize] - b.map.levels[t_al as usize]).abs() > 1
        || a.ap < f_ap
        || (a.uses_fatigue() && a.fat + f_fat > a.fat_max)
    {
        return false;
    }
    b.actors[uid].ap -= f_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + f_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].deep_cuts_target_uid = -1;
    on_non_free_skill_executed(b, uid, f_ap, false, false, false, false, false);
    b.actors[uid].tile = t_al;
    b.actors[au].tile = t_me;
    b.occ_actor[t_al as usize] = uid as i16;
    b.occ_actor[t_me as usize] = au as i16;
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    b.actors[au].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, uid);
    validate_cover_ally_links(b, au);
    b.actors[au].effects2 |= EFF2_FEINT_GUARD;
    b.actors[uid].effects2 |= EFF2_FEINT_HASTE;
    b.actors[uid].feint_haste_round = b.round;
    true
}

/// Gen 88 (#56): Reforged `actives.rf_net_pull` — 6 AP / 25 Fat, exact range 2, auto-hit pull (`pull_lvl <= user_lvl`),
/// strips Shieldwall/Spearwall/Riposte, applies falling damage (`max(0, |Δlvl|-1)*10` HP + 5 Fat), consumes net -> Double Grip,
/// and if target survives applies Net (6 AP Angler break-free) + Staggered!
pub fn execute_rf_net_pull_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.tac_abil_mask & TAC_RF_NET_PULL) == 0
        || t.side == a.side
        || t.is_rooted()
        || (t.flags & (FL_IMM_ROOT | FL_IMM_KB)) != 0
        || (t.effects & (EFF_INDOMITABLE | EFF_HOLD_STEADY)) != 0
        || t.base_reach >= 9
        || a.is_live_slot_root_unusable(SSID_RF_NET_PULL)
    {
        return false;
    }
    let (np_ap, np_fat) = a.slot_ap_fat(SSID_RF_NET_PULL, 6, 25);
    let (np_rmin, np_rmax) = a.slot_range(SSID_RF_NET_PULL, 2, 2);
    let at = a.tile;
    let tt = t.tile;
    let d = b.map.tile_dist(at, tt);
    if d < np_rmin
        || d > np_rmax
        || (b.map.levels[at as usize] - b.map.levels[tt as usize]).abs() > 1
        || a.ap < np_ap
        || (a.uses_fatigue() && a.fat + np_fat > a.fat_max)
    {
        return false;
    }
    let mut pull_t: i16 = -1;
    let user_lvl = b.map.levels[at as usize];
    for dir in 0..6 {
        let nb = b.map.neighbors[at as usize][dir];
        if nb >= 0
            && (nb as usize) < b.map.n_tiles
            && b.occ_actor[nb as usize] < 0
            && b.map.static_blocked[nb as usize] == 0
            && b.map.levels[nb as usize] <= user_lvl
            && b.map.tile_dist(nb, tt) == 1
        {
            pull_t = nb;
            break;
        }
    }
    if pull_t < 0 {
        return false;
    }
    b.actors[uid].ap -= np_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + np_fat).min(b.actors[uid].fat_max);
    }
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].skills &= !SK_THROW_NET;
    b.actors[uid].flags2 &= !FL2_HAS_OFFHAND_NET;
    b.actors[uid].tac_abil_mask &= !TAC_RF_NET_PULL;
    if !b.actors[uid].is_2h() && !b.actors[uid].has_shield() && (b.actors[uid].flags2 & FL2_GAINED_DOUBLE_GRIP) == 0 {
        b.actors[uid].melee_mult *= 1.25;
        b.actors[uid].flags2 |= FL2_GAINED_DOUBLE_GRIP;
    }
    let orig_tgt_lvl = b.map.levels[tt as usize];
    let pull_lvl = b.map.levels[pull_t as usize];
    b.occ_actor[tt as usize] = -1;
    b.occ_actor[pull_t as usize] = ti as i16;
    b.actors[ti].tile = pull_t;
    b.actors[ti].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, ti);
    let lvl_drop = (orig_tgt_lvl as i32 - pull_lvl as i32).abs();
    if lvl_drop >= 2 {
        let fdmg = ((lvl_drop - 1) * 10) as i16;
        apply_direct_hp_damage(b, uid, ti, fdmg);
        if b.actors[ti].alive() && b.actors[ti].uses_fatigue() {
            b.actors[ti].fat = (b.actors[ti].fat + 5).min(b.actors[ti].fat_max);
        }
    }
    if b.actors[ti].alive() {
        b.actors[ti].effects |= EFF_NET | EFF_STAGGERED;
        b.actors[ti].stagger_turns = b.actors[ti].stagger_turns.max(1);
        b.actors[ti].effects2 |= EFF2_ANGLER_NET_6AP;
        for si in 0..(b.actors[ti].n_skill_slots as usize).min(MAX_SKILL_SLOTS) {
            if b.actors[ti].skill_slots[si].ssid == SSID_BREAK_FREE {
                let cur_ap = b.actors[ti].skill_slots[si].ap_cost;
                b.actors[ti].skill_slots[si].ap_cost = ((cur_ap as f32) * 1.5).floor().clamp(4.0, 9.0) as i8;
            }
        }
    }
    consume_offhand_training_if_active(b, uid);
    on_non_free_skill_executed(b, uid, np_ap, false, false, false, false, false);
    true
}

/// Gen 88 (#66): Reforged Sanguine Curse (`actives.rf_sanguine_curse`, 3 AP / 0 Fat, r=1..7, |dL|<=4, single-victim lock).
pub fn execute_rf_sanguine_curse_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.tac_abil_mask & TAC_RF_SANGUINE_CURSE) == 0
        || t.side == a.side
        || t.non_combatant()
        || (t.effects2 & EFF2_SANGUINE_CURSE) != 0
        || t.sanguine_turns > 0
        || a.is_live_slot_root_unusable(SSID_RF_SANGUINE_CURSE)
    {
        return false;
    }
    // Single active victim per caster (Reforged `isUsable(): ::MSU.isNull(this.m.Victim)`).
    if a.sanguine_victim_uid >= 0 {
        let vu = a.sanguine_victim_uid as usize;
        if vu < b.n_actors
            && b.actors[vu].alive()
            && ((b.actors[vu].effects2 & EFF2_SANGUINE_CURSE) != 0 || b.actors[vu].sanguine_turns > 0)
        {
            return false;
        }
        b.actors[uid].sanguine_victim_uid = -1;
    }
    let (sc_ap, sc_fat) = a.slot_ap_fat(SSID_RF_SANGUINE_CURSE, 3, 0);
    let (sc_rmin, sc_rmax) = a.slot_range(SSID_RF_SANGUINE_CURSE, 1, 7);
    let d = b.map.tile_dist(a.tile, t.tile);
    if d < sc_rmin
        || d > sc_rmax
        || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 4
        || a.ap < sc_ap
        || (a.uses_fatigue() && a.fat + sc_fat > a.fat_max)
    {
        return false;
    }
    b.actors[uid].ap -= sc_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + sc_fat).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].sanguine_victim_uid = ti as i16;
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    on_non_free_skill_executed(b, uid, sc_ap, true, false, false, false, false);

    // Apply `effects.rf_sanguine_curse` (2 turns, StaminaMult *= 0.8, FatigueRecoveryRate -= 3, 10 direct drain / 10 heal).
    let prev_fmax = b.actors[ti].fat_max;
    b.actors[ti].sanguine_saved_fat_max = prev_fmax;
    if prev_fmax > 0 {
        b.actors[ti].fat_max = ((prev_fmax as f32) * 0.80).floor().max(1.0) as i16;
        if b.actors[ti].fat > b.actors[ti].fat_max {
            b.actors[ti].fat = b.actors[ti].fat_max;
        }
    }
    b.actors[ti].sanguine_caster_uid = uid as i16;
    b.actors[ti].sanguine_turns = 2;
    b.actors[ti].effects2 |= EFF2_SANGUINE_CURSE;
    true
}

/// Gen 88 (#67): Reforged Wail (`actives.rf_wail`, 6 AP / 0 Fat, caster-centered 1..=6 morale checks with -5*(7-d) penalty -> Grieving Malaise).
pub fn execute_rf_wail_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.tac_abil_mask & TAC_RF_WAIL) == 0
        || t.side == a.side
        || t.non_combatant()
        || a.is_live_slot_root_unusable(SSID_RF_WAIL)
    {
        return false;
    }
    let (w_ap, w_fat) = a.slot_ap_fat(SSID_RF_WAIL, 6, 0);
    let (w_rmin, w_rmax) = a.slot_range(SSID_RF_WAIL, 1, 6);
    let d_tgt = b.map.tile_dist(a.tile, t.tile);
    if d_tgt < w_rmin
        || d_tgt > w_rmax
        || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 4
        || a.ap < w_ap
        || (a.uses_fatigue() && a.fat + w_fat > a.fat_max)
    {
        return false;
    }
    b.actors[uid].ap -= w_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + w_fat).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    on_non_free_skill_executed(b, uid, w_ap, true, false, false, false, false);

    let at = a.tile;
    let side = a.side;
    for j in 0..b.n_actors {
        if !b.actors[j].alive_on_map() || b.actors[j].non_combatant() || b.actors[j].side == side {
            continue;
        }
        let dj = b.map.tile_dist(at, b.actors[j].tile);
        if dj >= 1 && dj <= w_rmax {
            // Exact Reforged `rf_wail_skill.nut`: difficulty = -5 * maxRange - (-5) * (d - 1) = -5 * (maxRange + 1 - d).
            let pen = -5 * (w_rmax + 1 - dj);
            if check_morale_drop_did_drop(b, j, pen) {
                b.actors[j].pale.malaise = true;
            }
        }
    }
    true
}

/// Gen 88 (#68): Reforged Schrat Sapling Root (`actives.rf_schrat_small_root`, 6 AP / 25 Fat, r=1, |dL|<=1, roots target & sacrifices caster).
pub fn execute_schrat_small_root_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.tac_abil_mask & TAC_SCHRAT_SMALL_ROOT) == 0
        || t.side == a.side
        || t.non_combatant()
        || t.is_rooted()
        || (t.flags & FL_IMM_ROOT) != 0
        || a.is_live_slot_root_unusable(SSID_SCHRAT_SMALL_ROOT)
    {
        return false;
    }
    let (r_ap, r_fat) = a.slot_ap_fat(SSID_SCHRAT_SMALL_ROOT, 6, 25);
    let (r_rmin, r_rmax) = a.slot_range(SSID_SCHRAT_SMALL_ROOT, 1, 1);
    let d = b.map.tile_dist(a.tile, t.tile);
    if d < r_rmin
        || d > r_rmax
        || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 1
        || a.ap < r_ap
        || (a.uses_fatigue() && a.fat + r_fat > a.fat_max)
    {
        return false;
    }
    b.actors[uid].ap -= r_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + r_fat).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    // Root target (entrapment enables `execute_break_free_rs` via `is_rooted()`).
    b.actors[ti].effects |= EFF_ROOTED;
    validate_cover_ally_links(b, ti);
    // Sapling sacrifices itself: clears tile, marks dead, drops from future turn activations.
    b.actors[uid].hp = 0;
    on_actor_killed(b, None, uid, false);
    true
}

/// Gen 88 (#70): Reforged Vampire Bite (`actives.rf_vampire_bite`, 4 AP / 10 Fat, unarmed or disarmed, 20-35 dmg, 0.5x arm, +35 head, +15 MSk).
pub fn execute_vampire_bite_rs(b: &mut FlatBattleState, uid: usize, ti: usize) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if (a.tac_abil_mask & TAC_VAMPIRE_BITE) == 0
        || (a.pri_is_wep != 0 && a.disarm_turns == 0)
        || t.side == a.side
        || t.non_combatant()
        || a.is_live_slot_root_unusable(SSID_VAMPIRE_BITE)
    {
        return false;
    }
    let d = b.map.tile_dist(a.tile, t.tile);
    if d != 1 || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 1 {
        return false;
    }
    let p = AttackProfile::vampire_bite_of(&a);
    execute_attack(b, uid, ti, &p)
}

/// Gen 88 (#72): Reforged Dynamic Duo Shuffle (`actives.rf_dynamic_duo_shuffle`, 1+step AP / 2+step Fat, 1/turn, partner only, moves partner to TQ front).
pub fn execute_dynamic_duo_shuffle_rs(b: &mut FlatBattleState, uid: usize, au: usize) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au || !b.actors[uid].alive_on_map() || !b.actors[au].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let al = b.actors[au];
    if (a.tac_abil_mask & TAC_DYNAMIC_DUO_SHUFFLE) == 0
        || a.duo_shuffle_spent != 0
        || a.duo_partner_uid != au as i16
        || al.side != a.side
        || a.is_rooted()
        || al.is_rooted()
        || al.is_stunned()
        || al.is_immobile_mortar()
        || (al.effects & EFF_UNHOLD_RACIAL) != 0
        || a.is_live_slot_root_unusable(SSID_DYNAMIC_DUO_SHUFFLE)
    {
        return false;
    }
    let t_me = a.tile;
    let t_al = al.tile;
    if b.map.tile_dist(t_me, t_al) != 1 || (b.map.levels[t_me as usize] - b.map.levels[t_al as usize]).abs() > 1 {
        return false;
    }
    let (step_ap, step_fat) = a.step_ap_fat(b.map.bad_terrain[t_me as usize], 0);
    let (sh_ap, sh_fat) = if a.tiles_moved == 0 {
        a.slot_ap_fat(SSID_DYNAMIC_DUO_SHUFFLE, step_ap + 1, if a.uses_fatigue() { step_fat + 2 } else { 0 })
    } else {
        a.adjust_dynamic_skill_ap_fat(None, SSID_DYNAMIC_DUO_SHUFFLE, step_ap + 1, if a.uses_fatigue() { step_fat + 2 } else { 0 })
    };
    if a.ap < sh_ap || (a.uses_fatigue() && a.fat + sh_fat > a.fat_max) {
        return false;
    }
    b.actors[uid].ap -= sh_ap;
    if b.actors[uid].uses_fatigue() {
        b.actors[uid].fat = (b.actors[uid].fat + sh_fat).min(b.actors[uid].fat_max);
    }
    b.actors[uid].used_skill = 1;
    b.actors[uid].duo_shuffle_spent = 1;
    on_actor_used_active_skill(b, uid, false);
    apply_fly_swarm_action_fatigue(b, uid);
    on_non_free_skill_executed(b, uid, sh_ap, false, false, false, false, false);

    b.actors[uid].tile = t_al;
    b.actors[uid].deep_cuts_target_uid = -1;
    b.actors[au].tile = t_me;
    b.occ_actor[t_al as usize] = uid as i16;
    b.occ_actor[t_me as usize] = au as i16;
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    b.actors[au].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    validate_cover_ally_links(b, uid);
    validate_cover_ally_links(b, au);
    // Reforged `TurnSequenceBar.moveEntityToFront(partner.getID())` (no-op if partner already finished turn).
    b.move_actor_to_tq_front(au);
    true
}

/// Gen 88 (#72): Reforged Dynamic Duo Select Partner (`actives.rf_dynamic_duo_select_partner`, 0 AP / 0 Fat, binds unbound same-side ally).
pub fn execute_dynamic_duo_select_rs(b: &mut FlatBattleState, uid: usize, au: usize) -> bool {
    if uid >= b.n_actors || au >= b.n_actors || uid == au || !b.actors[uid].alive_on_map() || !b.actors[au].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let al = b.actors[au];
    if (a.tac_abil_mask & TAC_DYNAMIC_DUO_SELECT) == 0
        || a.duo_partner_uid >= 0
        || al.side != a.side
        || al.non_combatant()
        || al.duo_partner_uid >= 0
        || (al.perks2 & PERK2_DYNAMIC_DUO) != 0
        || a.is_live_slot_root_unusable(SSID_DYNAMIC_DUO_SELECT)
    {
        return false;
    }
    b.actors[uid].duo_partner_uid = au as i16;
    b.actors[au].duo_partner_uid = uid as i16;
    b.actors[uid].perks2 |= PERK2_DYNAMIC_DUO;
    b.actors[au].perks2 |= PERK2_DYNAMIC_DUO;
    b.actors[uid].tac_abil_mask = (b.actors[uid].tac_abil_mask & !TAC_DYNAMIC_DUO_SELECT) | TAC_DYNAMIC_DUO_SHUFFLE;
    b.actors[au].tac_abil_mask |= TAC_DYNAMIC_DUO_SHUFFLE;
    b.actors[uid].used_skill = 1;
    on_non_free_skill_executed(b, uid, 0, false, false, false, false, false);
    true
}
