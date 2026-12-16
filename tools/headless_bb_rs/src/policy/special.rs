//! Soul skills, devastating sweep, feint and net pull.

use super::geometry::aoe_swing_tiles;
use crate::combat::{
    AttackProfile, apply_devastating_shockwave, apply_direct_hp_damage,
    apply_fire_tile_damage, apply_fly_swarm_action_fatigue, check_morale_dir,
    check_morale_drop_did_drop, consume_offhand_training_if_active, execute_attack,
    flush_pending_death_bursts, on_actor_killed, on_actor_used_active_skill,
    on_non_free_skill_executed, validate_cover_ally_links,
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
        || !a.can_afford_skill_fat(ss_fat)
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
    if d < sc_rmin || d > sc_rmax || a.ap < sc_ap || !a.can_afford_skill_fat(sc_fat) {
        return false;
    }
    b.actors[uid].ap -= sc_ap;
    b.actors[uid].spend_skill_fat(sc_fat);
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
    if d < sb_rmin || d > sb_rmax || a.ap < sb_ap || !a.can_afford_skill_fat(sb_fat) {
        return false;
    }
    let r_hp = b.corpse_max_hp[btu].clamp(115, 280);
    let r_arm = b.corpse_armor[btu].clamp(90, 300);
    b.consume_corpse(btu);
    b.actors[uid].ap -= sb_ap;
    b.actors[uid].spend_skill_fat(sb_fat);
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
    z.set_init_base(100.0);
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
    if a.ap < sw_ap || !a.can_afford_skill_fat(sw_fat) {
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
        || !a.can_afford_skill_fat(f_fat)
    {
        return false;
    }
    b.actors[uid].ap -= f_ap;
    b.actors[uid].spend_skill_fat(f_fat);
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
        || !a.can_afford_skill_fat(np_fat)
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
    b.actors[uid].spend_skill_fat(np_fat);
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
        || !a.can_afford_skill_fat(sc_fat)
    {
        return false;
    }
    b.actors[uid].ap -= sc_ap;
    b.actors[uid].spend_skill_fat(sc_fat);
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
        || !a.can_afford_skill_fat(w_fat)
    {
        return false;
    }
    b.actors[uid].ap -= w_ap;
    b.actors[uid].spend_skill_fat(w_fat);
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
        || !a.can_afford_skill_fat(r_fat)
    {
        return false;
    }
    b.actors[uid].ap -= r_ap;
    b.actors[uid].spend_skill_fat(r_fat);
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
    if a.ap < sh_ap || !a.can_afford_skill_fat(sh_fat) {
        return false;
    }
    b.actors[uid].ap -= sh_ap;
    b.actors[uid].spend_skill_fat(sh_fat);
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

// =========================================================================
// Gen 89 Block 0 (#126): `mod_undead_curse` 0.32.0 active skill executions
// =========================================================================

#[inline]
fn resolve_uc_slot(a: &FlatActor, ssid: u8, slot_opt: Option<usize>) -> Option<usize> {
    let n_sl = (a.n_skill_slots as usize).min(MAX_SKILL_SLOTS);
    slot_opt
        .filter(|&si| si < n_sl && a.skill_slots[si].ssid == ssid)
        .or_else(|| a.find_skill_slot_idx(ssid))
}

fn spawn_uc_skeleton_minion(b: &mut FlatBattleState, uid: usize, tile: i16, corpse_gear: Option<CorpseGearInfo>) {
    if b.n_actors >= MAX_ACTORS || tile < 0 || (tile as usize) >= b.map.n_tiles {
        return;
    }
    let a = b.actors[uid];
    let nu = b.n_actors;
    let mut m = FlatActor::default();
    m.uid = nu as u16;
    m.side = a.side;
    m.orig_side = a.orig_side;
    m.faction = a.faction;
    m.tile = tile;
    m.flags = FL_ALIVE | FL_UNDEAD | FL_SKELETON | FL_SUMMON | FL_IMM_BLEED;
    m.perks2 |= PERK2_IMM_POISON;
    m.morale = MORALE_IGNORE;
    m.undead_fatigue_rule = 2; // Raised UC skeleton minions are fatigue-exempt
    m.ap_max = 9;
    m.ap = 9;
    m.hp_max = 60;
    m.hp = 60;
    m.fat_max = 100;
    m.base_stamina = 100;
    m.fat_rec = 15;
    m.init = 80;
    m.base_init = 80;
    m.set_init_base(80.0);
    m.msk = 65;
    m.mdef = 15;
    m.rdef = 10;
    m.base_mdef = 15;
    m.base_rdef = 10;
    m.r1_msk_unbaked = 65.0;
    m.r1_rsk_unbaked = 0.0;
    m.r1_mdef_unbaked = 15.0;
    m.r1_rdef_unbaked = 10.0;
    m.dmg_min = 25;
    m.dmg_max = 35;
    m.pri_ap = 4;
    m.pri_fat = 0;
    m.pri_min_r = 1;
    m.pri_max_r = 1;
    m.ideal_range = 1;
    m.skills = SK_PRIMARY_MELEE;
    let mut is_2h = false;
    if let Some(cg) = corpse_gear {
        if cg.dmg_max > 0 {
            m.dmg_min = cg.dmg_min.max(10);
            m.dmg_max = cg.dmg_max.max(m.dmg_min);
            m.pri_ap = cg.pri_ap.clamp(3, 6);
            m.pri_max_r = cg.max_r.clamp(1, 2);
            m.ideal_range = m.pri_max_r;
            m.pri_is_wep = 1;
            if (cg.wep_flags & (1 << 0)) != 0 {
                m.flags |= FL_IS_2H;
                is_2h = true;
            }
            if (cg.wep_flags & (1 << 1)) != 0 { m.flags2 |= FL2_HAS_FLAIL_WEP; }
            if (cg.wep_flags & (1 << 2)) != 0 { m.flags2 |= FL2_HAS_SWORD_WEP; }
            if (cg.wep_flags & (1 << 3)) != 0 { m.flags2 |= FL2_HAS_HAMMER_WEP; }
            if (cg.wep_flags & (1 << 4)) != 0 { m.flags2 |= FL2_HAS_MACE_WEP; }
            if (cg.wep_flags & (1 << 5)) != 0 { m.flags |= FL_HAS_CLEAVER_WEP; }
            if (cg.wep_flags & (1 << 6)) != 0 { m.flags2 |= FL2_HAS_SPEAR_WEP; }
            if (cg.wep_flags & (1 << 7)) != 0 { m.wep_is_axe = 1; }
        }
    }
    if (a.uc_perks & UCPERK_DOMINION) != 0 && !is_2h {
        m.flags |= FL_HAS_SHIELD;
        m.sh_cond = 24;
        m.sh_mdef = 15;
        m.sh_rdef = 15;
        m.r1_sh_mdef = 15;
        m.r1_sh_rdef = 15;
        m.mdef += 15;
        m.rdef += 15;
        m.r1_mdef_unbaked += 15.0;
        m.r1_rdef_unbaked += 15.0;
        m.skills |= SK_SHIELDWALL | SK_KNOCK_BACK;
    }
    m.master_uid = uid as i16;
    m.hydrate_default_skill_slots();
    b.actors[nu] = m;
    b.occ_actor[tile as usize] = nu as i16;
    b.push_tq(nu as u16);
    b.n_actors += 1;
}

/// #126: `actives.uc_blood_flight` — teleport `1..=max_r` to empty tile ignoring ZoC (no AoO).
pub fn execute_uc_blood_flight_rs(b: &mut FlatBattleState, uid: usize, dest_tile: i16, slot_opt: Option<usize>) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if a.is_rooted() || a.is_stunned() || dest_tile < 0 || dest_tile == a.tile || (dest_tile as usize) >= b.map.n_tiles {
        return false;
    }
    let du = dest_tile as usize;
    if b.occ_actor[du] >= 0 || b.map.static_blocked[du] != 0 {
        return false;
    }
    let Some(si) = resolve_uc_slot(&a, SSID_UC_BLOOD_FLIGHT, slot_opt) else {
        return false;
    };
    if a.is_live_slot_idx_root_unusable(si) || !b.is_root_skill_tile_ok(uid, SSID_UC_BLOOD_FLIGHT, dest_tile) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
    let def_max_r = 2 + if (a.uc_perks & UCPERK_CHILD_OF_NIGHT) != 0 && a.body_arm_max == 0 && a.head_arm_max == 0 { 1 } else { 0 };
    let (rmin, rmax) = a.slot_range_by_idx(si, 1, def_max_r);
    let d = b.map.tile_dist(a.tile, dest_tile);
    if d < rmin || d > rmax || a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    let old_tile = a.tile;
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    b.actors[uid].deep_cuts_target_uid = -1;
    b.occ_actor[old_tile as usize] = -1;
    b.occ_actor[du] = uid as i16;
    b.actors[uid].tile = dest_tile;
    b.actors[uid].effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
    b.actors[uid].effects2 |= EFF2_STEADY_BRACE_BROKEN;
    validate_cover_ally_links(b, uid);
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    if (b.actors[uid].effects2 & EFF2_IMM_FIRE) == 0 && b.fire_tile_turns[du] > 0 {
        apply_fire_tile_damage(b, uid);
    }
    true
}

/// #126: `actives.uc_consume_life` — untargeted self buff setting `EFF2_UC_CONSUME_PENDING` for next turn.
pub fn execute_uc_consume_life_rs(b: &mut FlatBattleState, uid: usize, slot_opt: Option<usize>) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    if (a.effects2 & (EFF2_UC_CONSUME_PENDING | EFF2_UC_CONSUME_PRIMED)) != 0 {
        return false;
    }
    let Some(si) = resolve_uc_slot(&a, SSID_UC_CONSUME_LIFE, slot_opt) else {
        return false;
    };
    if a.is_live_slot_idx_root_unusable(si) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    b.actors[uid].effects2 |= EFF2_UC_CONSUME_PENDING;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    true
}

/// #126: `actives.uc_funeral_shrouds` — untargeted stance toggle (`EFF2_UC_FUNERAL_SHROUDS`; free to turn off, unarmored to turn on).
pub fn execute_uc_funeral_shrouds_rs(b: &mut FlatBattleState, uid: usize, slot_opt: Option<usize>) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let Some(si) = resolve_uc_slot(&a, SSID_UC_FUNERAL_SHROUDS, slot_opt) else {
        return false;
    };
    if a.is_live_slot_idx_root_unusable(si) {
        return false;
    }
    let active = (a.effects2 & EFF2_UC_FUNERAL_SHROUDS) != 0;
    if active {
        b.actors[uid].effects2 &= !EFF2_UC_FUNERAL_SHROUDS;
        b.actors[uid].used_skill = 1;
        on_actor_used_active_skill(b, uid, false);
        on_non_free_skill_executed(b, uid, 0, false, false, false, false, false);
        return true;
    }
    let sl = a.skill_slots[si];
    let unarmored_ok = if a.armor_weight >= 0 {
        a.armor_weight == 0
    } else if (sl.flags & (SSLOT_FL_LIVE_CHECKED | SSLOT_FL_USABLE)) == (SSLOT_FL_LIVE_CHECKED | SSLOT_FL_USABLE) {
        true
    } else {
        a.body_arm_max == 0 && a.head_arm_max == 0
    };
    if !unarmored_ok {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    b.actors[uid].effects2 |= EFF2_UC_FUNERAL_SHROUDS;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    true
}

/// #126: `actives.uc_infect_corpse` — adjacent empty corpse tile -> deduct AP/Fat and infect corpse for miasma.
pub fn execute_uc_infect_corpse_rs(b: &mut FlatBattleState, uid: usize, ct: i16, slot_opt: Option<usize>) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() || ct < 0 || (ct as usize) >= b.map.n_tiles {
        return false;
    }
    let a = b.actors[uid];
    let ctu = ct as usize;
    if b.occ_actor[ctu] >= 0 || (b.corpse_tile[ctu] & CORPSE_PRESENT) == 0 {
        return false;
    }
    let Some(si) = resolve_uc_slot(&a, SSID_UC_INFECT_CORPSE, slot_opt) else {
        return false;
    };
    if a.is_live_slot_idx_root_unusable(si) || !b.is_root_skill_tile_ok(uid, SSID_UC_INFECT_CORPSE, ct) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
    let (rmin, rmax) = a.slot_range_by_idx(si, 1, 1);
    let d = b.map.tile_dist(a.tile, ct);
    if d < rmin || d > rmax || a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    true
}

/// #126: `actives.uc_necrosavant_bite` — ZERO physical damage, 2 mental Resolve checks (`-40`, `-50` at 3+ Soul Harvest)
/// + 50% `PERK2_STATUS_RES` resist check -> subjugates (`EFF_CHARMED`, flips `side`) for `2 + neg_status_dur (+1 Resonance)`.
pub fn execute_uc_necrosavant_bite_rs(b: &mut FlatBattleState, uid: usize, ti: usize, slot_opt: Option<usize>) -> bool {
    if uid >= b.n_actors || ti >= b.n_actors || !b.actors[uid].alive_on_map() || !b.actors[ti].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let t = b.actors[ti];
    if t.side == a.side || t.non_combatant() || t.is_undead() || (t.effects & EFF_CHARMED) != 0 || t.morale == MORALE_IGNORE {
        return false;
    }
    let Some(si) = resolve_uc_slot(&a, SSID_UC_NECROSAVANT_BITE, slot_opt) else {
        return false;
    };
    if a.is_live_slot_idx_root_unusable(si) || !b.is_root_skill_target_ok(uid, Some(si), SSID_UC_NECROSAVANT_BITE, ti) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
    let (rmin, rmax) = a.slot_range_by_idx(si, 1, 1);
    let d = b.map.tile_dist(a.tile, t.tile);
    if d < rmin
        || d > rmax
        || (b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).abs() > 1
        || a.ap < ap_c
        || !a.can_afford_skill_fat(fat_c)
    {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);

    let difficulty = -40 + if a.uc_soul_charges >= 3 { -10 } else { 0 };
    let mut resisted = false;
    for _ in 0..2 {
        let chance = (b.actors[ti].effective_bravery() as i32 + difficulty).clamp(5, 95);
        if b.rng.randint(1, 100) <= chance {
            resisted = true;
            break;
        }
    }
    if !resisted && (b.actors[ti].perks2 & PERK2_STATUS_RES) != 0 && b.rng.randint(1, 100) <= 50 {
        resisted = true;
    }
    if !resisted {
        let dur = (2 + b.actors[ti].neg_status_dur).max(1)
            + if (a.uc_perks & UCPERK_NECROTIC_RESONANCE) != 0 { 1 } else { 0 };
        b.actors[ti].effects |= EFF_CHARMED;
        b.actors[ti].charm_turns = dur;
        b.actors[ti].charmed_by_uid = uid as i16;
        b.actors[ti].side = a.side;
    }
    true
}

/// #126: `actives.uc_raise_dead` — raise adjacent empty corpse into a skeleton minion.
pub fn execute_uc_raise_dead_rs(b: &mut FlatBattleState, uid: usize, ct: i16, slot_opt: Option<usize>) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() || b.n_actors >= MAX_ACTORS || ct < 0 || (ct as usize) >= b.map.n_tiles {
        return false;
    }
    let a = b.actors[uid];
    let ctu = ct as usize;
    if b.occ_actor[ctu] >= 0
        || (b.corpse_tile[ctu] & CORPSE_PRESENT) == 0
        || (b.corpse_tile[ctu] & CORPSE_GUARD) != 0
        || (b.corpse_raise_info(ctu).0 & CORPSE_RFLAG_UNRAISABLE) != 0
    {
        return false;
    }
    let Some(si) = resolve_uc_slot(&a, SSID_UC_RAISE_DEAD, slot_opt) else {
        return false;
    };
    if a.is_live_slot_idx_root_unusable(si) || !b.is_root_skill_tile_ok(uid, SSID_UC_RAISE_DEAD, ct) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
    let (rmin, rmax) = a.slot_range_by_idx(si, 1, 1);
    let d = b.map.tile_dist(a.tile, ct);
    if d < rmin || d > rmax || a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    let corpse_gear = b.corpse_gear_info(ctu);
    b.consume_corpse(ctu);
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    spawn_uc_skeleton_minion(b, uid, ct, corpse_gear);
    true
}

/// #126: `actives.uc_summon_minion` — deploy skeleton minion from consumable bone sack onto adjacent empty tile.
pub fn execute_uc_summon_minion_rs(b: &mut FlatBattleState, uid: usize, st: i16, slot_opt: Option<usize>) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() || b.n_actors >= MAX_ACTORS || st < 0 || (st as usize) >= b.map.n_tiles {
        return false;
    }
    let a = b.actors[uid];
    let stu = st as usize;
    if b.occ_actor[stu] >= 0 || b.map.static_blocked[stu] != 0 {
        return false;
    }
    let Some(si) = resolve_uc_slot(&a, SSID_UC_SUMMON_MINION, slot_opt) else {
        return false;
    };
    if a.is_live_slot_idx_root_unusable(si) || !b.is_root_skill_tile_ok(uid, SSID_UC_SUMMON_MINION, st) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
    let (rmin, rmax) = a.slot_range_by_idx(si, 1, 1);
    let d = b.map.tile_dist(a.tile, st);
    if d < rmin || d > rmax || a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    b.actors[uid].skill_slots[si].flags &= !SSLOT_FL_USABLE;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    spawn_uc_skeleton_minion(b, uid, st, None);
    true
}

/// #126: `actives.uc_wave_of_terror` — untargeted mental morale check on adjacent living actors (skips allies iff `UCPERK_ROT_RESTRAINT`).
pub fn execute_uc_wave_of_terror_rs(b: &mut FlatBattleState, uid: usize, slot_opt: Option<usize>) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive_on_map() {
        return false;
    }
    let a = b.actors[uid];
    let Some(si) = resolve_uc_slot(&a, SSID_UC_WAVE_OF_TERROR, slot_opt) else {
        return false;
    };
    if a.is_live_slot_idx_root_unusable(si) {
        return false;
    }
    let (ap_c, fat_c) = a.slot_ap_fat_by_idx(si);
    if a.ap < ap_c || !a.can_afford_skill_fat(fat_c) {
        return false;
    }
    b.actors[uid].ap -= ap_c;
    b.actors[uid].spend_skill_fat(fat_c);
    b.actors[uid].used_skill = 1;
    on_actor_used_active_skill(b, uid, false);
    on_non_free_skill_executed(b, uid, ap_c, false, false, false, false, false);
    let skip_allies = (a.uc_perks & UCPERK_ROT_RESTRAINT) != 0;
    for dir in 0..6 {
        let nb = b.map.neighbors[a.tile as usize][dir];
        if nb >= 0 && b.occ_actor[nb as usize] >= 0 {
            let tu = b.occ_actor[nb as usize] as usize;
            let t = b.actors[tu];
            if t.alive()
                && !t.non_combatant()
                && !t.is_undead()
                && t.morale != MORALE_IGNORE
                && (!skip_allies || t.side != a.side)
            {
                check_morale_dir(b, tu, -1, 0);
            }
        }
    }
    true
}
