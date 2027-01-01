//! Corpse blasts, deferred death effects, unit removal and kill rewards.

use super::morale::check_morale_dir;
use super::ghost::try_ghost_reform;
use super::effects::{
    check_command_link_pain_trigger, clear_cover_ally_link, clear_sanguine_curse_link,
    trigger_nine_lives_if_eligible, try_uc_deferred_death, try_uc_rise_from_bones,
};
use crate::state::*;

/// Gen 88 (#98): BGP Command Link ("千面归一·深渊同体", `Count >= 7`, 1/battle per victim).
/// Runs AFTER Ghost Reform / Pale Unlife / Nine Lives and BEFORE `onLethal` / `on_actor_killed`.
/// Picks adjacent living non-summon same-faction company ally with highest HP ratio strictly > 50%;
/// sharer takes `ceil(dmg * 0.5)` (min 1 HP remaining), victim stays at 1 HP, and caller skips both death & pain trigger.
pub fn try_command_link_share_death(
    b: &mut FlatBattleState,
    victim_uid: usize,
    inflicted_hp_dmg: i32,
) -> bool {
    if victim_uid >= b.n_actors {
        return false;
    }
    let v = b.actors[victim_uid];
    if v.hp > 0 || v.cmd_link_count < 7 || v.cmd_share_used != 0 || v.tile < 0 {
        return false;
    }
    let mut best_u: Option<usize> = None;
    let mut best_ratio = 0.5f32;
    for au in 0..b.n_actors {
        if au == victim_uid {
            continue;
        }
        let al = &b.actors[au];
        if !al.alive()
            || al.is_summon()
            || al.non_combatant()
            || al.tile < 0
            || al.side != v.side
            || al.faction != v.faction
            || b.map.tile_dist(v.tile, al.tile) != 1
        {
            continue;
        }
        if (al.hp as i32) * 2 <= (al.hp_max.max(1) as i32) {
            continue;
        }
        let r = (al.hp as f32) / (al.hp_max.max(1) as f32);
        if r > best_ratio {
            best_ratio = r;
            best_u = Some(au);
        }
    }
    let Some(sharer_uid) = best_u else {
        return false;
    };
    let share = ((inflicted_hp_dmg.max(1) + 1) / 2) as i16;
    let max_take = (b.actors[sharer_uid].hp - 1).max(0);
    b.actors[sharer_uid].apply_hp_damage_uc_aware(share.min(max_take));
    if b.actors[victim_uid].is_uc_deathless() {
        b.actors[victim_uid].set_uc_pool_pct(0.0);
    } else {
        b.actors[victim_uid].hp = 1;
    }
    b.actors[victim_uid].cmd_share_used = 1;
    true
}

/// Shared exact corpse explosion stage (`necro.nut::applyBlast`) with Gen 88 (#18) once-per-blast Curse of Ages extra armor decay
/// and Round 14 (#150) Doom Guidance (`1.25x` for Corpse Explosion).
pub fn apply_corpse_blast_stage(
    b: &mut FlatBattleState,
    caster_uid: usize,
    tgt_uid: usize,
    raw_dmg: i32,
    arm_mult: f32,
    apply_curse_decay: bool,
) {
    apply_corpse_blast_stage_ex(b, caster_uid, tgt_uid, raw_dmg, arm_mult, apply_curse_decay, true);
}

pub fn apply_corpse_blast_stage_ex(
    b: &mut FlatBattleState,
    caster_uid: usize,
    tgt_uid: usize,
    raw_dmg: i32,
    arm_mult: f32,
    apply_curse_decay: bool,
    is_corpse_explosion: bool,
) {
    if raw_dmg <= 0 || tgt_uid >= b.n_actors || !b.actors[tgt_uid].alive() || b.actors[tgt_uid].is_airborne() {
        return;
    }
    let doom_m = b.doom_guidance_mult(tgt_uid, Some(caster_uid), is_corpse_explosion);
    let caster_side = b.actors[caster_uid].side;
    let is_head = b.rng.randint(1, 100) <= 25;
    let tgt = &b.actors[tgt_uid];
    let mummy_cov = tgt.is_uc_mummy_part_covered(is_head);
    let cur_arm = if mummy_cov {
        tgt.uc_mummy_shell[usize::from(is_head)].max(0) as f32
    } else if is_head {
        tgt.head_arm as f32
    } else {
        tgt.body_arm as f32
    };
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32 + (tgt.uc_mummy_wraps_armor() as f32);

    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    if mummy_cov {
        ob_tot *= 0.75;
    }
    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        ob_arm *= (1.0 - 0.0005 * arm_tot).max(0.0);
    }
    if (tgt.perks & PERK_NIMBLE) != 0 && !mummy_cov {
        ob_reg *= tgt.nimble_hp;
        ob_arm *= tgt.nimble_arm;
    }
    if (tgt.perks & PERK_POISE) != 0 {
        ob_reg *= tgt.poise_hp;
        ob_arm *= tgt.poise_arm;
    }
    if (tgt.effects & EFF_UNYIELDING) != 0 && tgt.hp_pct() < 0.5 {
        ob_tot *= 0.85;
    }
    if tgt.possessed_turns > 0 || (tgt.effects & EFF_POSSESSED) != 0 {
        ob_tot *= tgt.possessed_received_mult();
    }
    if (tgt.effects & EFF_CRUS_WARD) != 0 {
        ob_tot *= 0.85;
    }
    if tgt.crus_light_shield_turns > 0 {
        ob_tot *= 0.85;
    }
    ob_tot *= tgt.vessel_received();
    if tgt.crus_blessed_turns > 0 {
        ob_tot *= 0.83;
    }
    if tgt.crus_zeal_turns > 0 {
        ob_tot *= 0.90;
    }
    let mut recv_tot = tgt.taken_mult() * ob_tot * doom_m * super::talents::company_mult(tgt);
    if (tgt.effects & EFF_INDOMITABLE) != 0 {
        recv_tot *= 0.50;
    }
    if tgt.jade_guard_turns > 0 || (tgt.effects2 & EFF2_PALE_JADE_GUARD) != 0 {
        recv_tot *= 0.50;
    }
    let r_base = raw_dmg as f32;
    let a_in = (r_base * arm_mult) * tgt.recv_arm * ob_arm * recv_tot;
    let a_hit = a_in.max(0.0).min(cur_arm);
    let rem_a = cur_arm - a_hit;
    let arm_loss = if a_hit > 0.0 { (a_hit.ceil() as i32).min(cur_arm as i32) } else { 0 };
    let r_in = r_base * tgt.recv_reg * ob_reg * recv_tot * super::talents::pact_mult(tgt);
    let hp_dmg = if rem_a <= 0.0 {
        ((r_in - a_hit).max(0.0).floor() as i32).max(0)
    } else {
        0
    };

    if mummy_cov {
        let pi = usize::from(is_head);
        b.actors[tgt_uid].uc_mummy_shell[pi] = (b.actors[tgt_uid].uc_mummy_shell[pi] as i32 - arm_loss).max(0) as i16;
    } else if is_head {
        b.actors[tgt_uid].head_arm = (b.actors[tgt_uid].head_arm as i32 - arm_loss).max(0) as i16;
    } else {
        b.actors[tgt_uid].body_arm = (b.actors[tgt_uid].body_arm as i32 - arm_loss).max(0) as i16;
    }
    // Gen 88 (#18): Curse of Ages extra armor decay triggers ONCE per corpse blast (`apply_curse_decay == true` on Stage 1 only!)
    let mut extra_decay_loss = 0i32;
    if apply_curse_decay && (b.actors[tgt_uid].curse_turns > 0 || (b.actors[tgt_uid].effects & EFF_CURSED) != 0) {
        let dec = (b.actors[tgt_uid].curse_decay as i32).max(10);
        if is_head {
            let rem_h = b.actors[tgt_uid].head_arm as i32;
            extra_decay_loss = dec.min(rem_h);
            b.actors[tgt_uid].head_arm = (rem_h - extra_decay_loss).max(0) as i16;
        } else {
            let rem_b = b.actors[tgt_uid].body_arm as i32;
            extra_decay_loss = dec.min(rem_b);
            b.actors[tgt_uid].body_arm = (rem_b - extra_decay_loss).max(0) as i16;
        }
    }
    if hp_dmg > 0 {
        b.actors[tgt_uid].apply_hp_damage_uc_aware(hp_dmg as i16);
        super::talents::on_wounded(b, tgt_uid, hp_dmg);
    }
    let total_eff = hp_dmg + arm_loss + extra_decay_loss;
    if caster_side == 0 {
        b.p_dmg += total_eff;
    } else {
        b.e_dmg += total_eff;
    }
    if b.actors[tgt_uid].hp <= 0 {
        try_ghost_reform(&mut b.actors[tgt_uid]);
        if b.actors[tgt_uid].hp <= 0 && (b.actors[tgt_uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[tgt_uid].unlife_used == 0 {
            b.actors[tgt_uid].unlife_used = 1;
            if b.actors[tgt_uid].is_uc_deathless() {
                b.actors[tgt_uid].set_uc_pool_pct(0.30);
            } else {
                b.actors[tgt_uid].hp = ((b.actors[tgt_uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
            }
        } else if trigger_nine_lives_if_eligible(b, tgt_uid) {
        } else if try_uc_rise_from_bones(b, tgt_uid) {
        } else if try_uc_deferred_death(b, tgt_uid) {
        }
        let saved_by_share = if b.actors[tgt_uid].hp <= 0 {
            try_command_link_share_death(b, tgt_uid, hp_dmg)
        } else {
            false
        };
        if b.actors[tgt_uid].hp <= 0 {
            on_actor_killed(b, Some(caster_uid), tgt_uid, false);
        } else if hp_dmg > 0 && !saved_by_share {
            check_command_link_pain_trigger(b, tgt_uid, false);
        }
    } else if hp_dmg > 0 {
        check_command_link_pain_trigger(b, tgt_uid, false);
    }
}

/// Gen 88 (#31): `effects.pale_death_burst` deferred 2-hex double corpse explosion (2x Blunt + 2x Cutting + Tier Stagger + Morale)
/// using the DYING ACTOR'S SNAPSHOTTED OWN WILL, re-checking corpse presence / guard / pending-self-resurrection at burst time.
fn trigger_pale_death_burst(
    b: &mut FlatBattleState,
    victim_uid: usize,
    v_tile: i16,
    v_side: u8,
    w: i32,
    c_hp: f32,
    c_arm: f32,
) {
    if v_tile < 0 || (v_tile as usize) >= b.map.n_tiles {
        return;
    }
    let ctu = v_tile as usize;
    if (b.corpse_tile[ctu] & CORPSE_PRESENT) == 0 || (b.corpse_tile[ctu] & CORPSE_GUARD) != 0 {
        return;
    }
    let pending_res = (0..(b.n_self_res as usize).min(16)).any(|k| b.self_res[k].1 == v_tile);
    if pending_res {
        return;
    }
    // Consume the corpse
    b.consume_corpse(ctu);

    let blunt_raw = 2 * ((c_hp * (0.20 + (w as f32) / 400.0)).floor().max(1.0) as i32);
    let cut_raw = 2 * ((c_arm * 0.25).floor().max(0.0) as i32);
    let mut targets: [usize; MAX_ACTORS] = [0; MAX_ACTORS];
    let mut nt = 0usize;
    for i in 0..b.n_actors {
        if b.actors[i].alive() && !b.actors[i].non_combatant() && b.actors[i].side != v_side
            && b.map.tile_dist(v_tile, b.actors[i].tile) <= 2
        {
            targets[nt] = i;
            nt += 1;
        }
    }
    let mor_diff = -(w / 5);
    for idx in 0..nt {
        let ti = targets[idx];
        if !b.actors[ti].alive() { continue; }
        apply_corpse_blast_stage_ex(b, victim_uid, ti, blunt_raw, 1.0, true, false);
        if cut_raw > 0 && b.actors[ti].alive() {
            apply_corpse_blast_stage_ex(b, victim_uid, ti, cut_raw, 1.5, false, false);
        }
        if b.actors[ti].alive() {
            tier_stagger(b, ti);
            check_morale_dir(b, ti, -1, mor_diff);
        }
    }
}

/// `S.applyTierStagger`: until the end of this round's turn, or of the next one for a target that already acts or has acted.
pub(super) fn tier_stagger(b: &mut FlatBattleState, uid: usize) {
    let a = &mut b.actors[uid];
    let deferred = a.turn_started != 0 || a.is_turn_done != 0 || a.wait_spent != 0;
    let turns = if deferred { 2 } else { 1 };
    a.stagger_turns = a.stagger_turns.max(turns);
    a.effects |= EFF_STAGGERED;
    // applyTierStagger defers a started actor to the end of next round.
    // A still-pending first activation moves to the back of this round only.
    if deferred { a.tier_last_next = true; } else { b.push_back_tq(uid); }
}

/// Gen 88 (#31): Drain deferred Pale Death Burst queue in strict FIFO order (matches `+1 ms` `Time.scheduleEvent`).
pub fn flush_pending_death_bursts(b: &mut FlatBattleState) {
    let mut guard = 0usize;
    while b.n_pending_death_bursts > 0 && guard < 16 {
        guard += 1;
        let entry = b.pending_death_bursts[0];
        let rem = (b.n_pending_death_bursts as usize).min(b.pending_death_bursts.len());
        for k in 1..rem {
            b.pending_death_bursts[k - 1] = b.pending_death_bursts[k];
        }
        b.pending_death_bursts[rem - 1] = (0, -1, 0, 0, 0, 0, 0);
        b.n_pending_death_bursts = (rem - 1) as u8;

        let (dead_uid, v_tile, v_side, _flags, w, c_hp, c_arm) = entry;
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
        trigger_pale_death_burst(
            b,
            dead_uid as usize,
            v_tile,
            v_side,
            w as i32,
            c_hp.max(1) as f32,
            c_arm.max(0) as f32,
        );
        b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    }
}

/// Negative morale check convenience wrapper.
#[inline]
pub fn check_morale(b: &mut FlatBattleState, uid: usize, mod_val: i32) {
    check_morale_dir(b, uid, -1, mod_val);
}

/// Apply one of the 4 exact `perk.bgp_gods_gaze` (`perk_bgp_gods_gaze.nut:85-147`) kill rewards:
/// 1: +2 max AP (future turns, clamped <= 30, does not refill current AP)
/// 2: +1 MoveStack (-1 step AP min 1, -2 step Fat min 1)
/// 3: +20 HP / HP Max and +20 current/max armor on equipped Head & Body armor slots
/// 4: +1 next-attack-hit stun charge
pub fn apply_gods_gaze_on_kill(b: &mut FlatBattleState, k: usize, roll_1_to_4: u32) {
    if k >= b.n_actors || !b.actors[k].alive() {
        return;
    }
    match roll_1_to_4 {
        1 => {
            b.actors[k].ap_max = (b.actors[k].ap_max + 2).min(30);
        }
        2 => {
            b.actors[k].gods_gaze_new_move_stacks = b.actors[k].gods_gaze_new_move_stacks.saturating_add(1);
        }
        3 => {
            if b.actors[k].is_uc_deathless() {
                b.actors[k].fat_max = b.actors[k].fat_max.saturating_add(20);
                b.actors[k].hp_max = b.actors[k].fat_max;
                b.actors[k].hp = (b.actors[k].fat_max - b.actors[k].fat).max(1);
            } else {
                b.actors[k].hp_max = b.actors[k].hp_max.saturating_add(20);
                b.actors[k].heal_hp_uc_aware(20);
            }
            // Live payloads clamp unequipped 0-max armor to sentinel `1` with `arm == 0`; only buff equipped armor slots.
            if b.actors[k].head_arm_max > 1 || b.actors[k].head_arm > 0 {
                b.actors[k].head_arm_max = b.actors[k].head_arm_max.saturating_add(20);
                b.actors[k].head_arm = (b.actors[k].head_arm + 20).min(b.actors[k].head_arm_max);
            }
            if b.actors[k].body_arm_max > 1 || b.actors[k].body_arm > 0 {
                b.actors[k].body_arm_max = b.actors[k].body_arm_max.saturating_add(20);
                b.actors[k].body_arm = (b.actors[k].body_arm + 20).min(b.actors[k].body_arm_max);
            }
        }
        _ => {
            b.actors[k].gods_gaze_stun_charges = b.actors[k].gods_gaze_stun_charges.saturating_add(1);
        }
    }
}

/// `zombie.onActorKilled`: a man it kills will rise for it, and nobody else can use the body meanwhile.
fn infect(b: &mut FlatBattleState, killer: usize, victim: usize, tile: i16) {
    let v = &b.actors[victim];
    let raisable = b.corpse_raise_info(tile as usize).0 & CORPSE_RFLAG_UNRAISABLE == 0;
    if v.is_undead() || v.flags & (FL_BEAST | FL_IS_GOBLIN) != 0 || !raisable {
        return;
    }
    let due = b.round + b.rng.randint(2, 3) as u16;
    b.graves.infected.push((due, tile, killer as i16));
    b.corpse_tile[tile as usize] |= CORPSE_GUARD;
}

/// Handle actor death, corpse drop, Berserk/KF/BattleFlow/SoulSiphon/Sanguinary/Bloodlust,
/// undead self-resurrection scheduling, and morale cascade.
pub fn on_actor_killed_ext(
    b: &mut FlatBattleState,
    killer_uid: Option<usize>,
    victim_uid: usize,
    decapitated: bool,
    is_cleaver_melee: bool,
    is_fatality: bool,
) {
    // Gen 88 Round 5.3: Trigger BGP Command Link lethal pain transference before clearing victim alive flag.
    let owner = std::mem::replace(&mut b.actors[victim_uid].uc_owner, -1);
    if owner >= 0 && (owner as usize) < b.n_actors {
        let count = &mut b.actors[owner as usize].uc_minion_cnt;
        *count = count.saturating_sub(1);
    }
    b.uc_infections.retain(|&(_, caster)| caster != victim_uid as i16);
    check_command_link_pain_trigger(b, victim_uid, true);
    let v_tile = b.actors[victim_uid].tile;
    let v_side = b.actors[victim_uid].side;
    let v_fac = b.actors[victim_uid].faction;
    let v_xp = b.actors[victim_uid].xp_val;
    let v_flags = b.actors[victim_uid].flags;
    let v_flags2 = b.actors[victim_uid].flags2;
    let v_skel = (v_flags & FL_SKELETON) != 0;
    let v_ghost = (b.actors[victim_uid].effects & EFF_GHOST_RACIAL) != 0;
    let v_sum = b.actors[victim_uid].is_summon();
    let v_soulbound = (v_flags2 & FL2_SOULBOUND_CORPSE_SRC) != 0;
    let chained = b.soul_chain_marked_uid == victim_uid as i16
        || b.actors[victim_uid].effects & EFF_PALE_BOUND_SOUL != 0;
    let reserved = chained && b.oath == 2;
    let v_hp_max = b.actors[victim_uid].hp_max;
    let mut dawnstar_morale_uid: Option<usize> = None;
    if let Some(uid) = killer_uid {
        let killer = &mut b.actors[uid];
        if killer.side != v_side && killer.alive() {
            if killer.pale.followers & FOLLOWER_BLOOD != 0 {
                if killer.is_uc_deathless() {
                    killer.heal_hp_uc_aware(10);
                } else {
                    killer.heal_hp_uc_aware(10);
                }
            }
            if (killer.effects2 & EFF2_DAWNSTAR_SWORD) != 0 {
                killer.fat = (killer.fat - 10).max(0);
                dawnstar_morale_uid = Some(uid);
            }
        }
    }
    // Round 14 (#150): Lifeforce Reflux kill heal (+12 killer / +8 nearby jLead==2 leader; solo leader +20).
    if let Some(uid) = killer_uid {
        if uid < b.n_actors && b.actors[uid].side != v_side && b.actors[uid].alive_on_map() {
            if let Some(lu) = b.nearby_reflux_leaders(uid) {
                b.actors[uid].heal_hp_uc_aware(12);
                b.actors[lu].heal_hp_uc_aware(8);
            }
        }
    }
    if let Some(uid) = dawnstar_morale_uid {
        super::morale::check_morale_dir(b, uid, 1, 0);
    }
    if let Some(uid) = killer_uid {
        crate::policy::spread_ghost_grief(b, uid);
    }
    let v_arm = b.actors[victim_uid].body_arm.max(0);
    let v_valid_attr = b.actors[victim_uid].effective_tgt_attr() >= 0.5;
    let v_was_charm_caster = (b.actors[victim_uid].tac_abil_mask & TAC_MON_CHARM) != 0;
    let v_had_fly_swarm = (b.actors[victim_uid].perks & PERK_NECRO_FLY_SWARM) != 0;
    let v_had_death_burst = (b.actors[victim_uid].effects2 & EFF2_PALE_DEATH_BURST) != 0 && b.actors[victim_uid].death_burst_used == 0;
    let v_swallowed = b.actors[victim_uid].swallowed_uid;

    // Gen 88 (#37 & #66 & A5): Unlink Cover Ally, Sanguine Curse, Eagle Mark, and Taunt source before clearing alive flag
    clear_cover_ally_link(b, victim_uid);
    clear_sanguine_curse_link(b, victim_uid);
    super::flight::clear_eagle_mark_owned_by(b, victim_uid);
    for i in 0..b.n_actors {
        if b.actors[i].taunted_by_uid == victim_uid as i16 {
            b.actors[i].taunted_by_uid = -1;
            b.actors[i].taunt_def_pen = 0;
            b.actors[i].effects2 &= !EFF2_TAUNTED;
        }
    }

    b.actors[victim_uid].flags &= !FL_ALIVE;
    b.actors[victim_uid].hp = 0;
    if b.actors[victim_uid].flaws_commander {
        let side = b.actors[victim_uid].side;
        if !b.actors[..b.n_actors].iter().any(|a| a.flaws_commander && a.side == side && a.alive_on_map()) {
            for a in &mut b.actors[..b.n_actors] {
                if a.side == side {
                    a.fangs_ready = false;
                    a.fangs_eligible = false;
                }
            }
        }
    }
    super::flight::validate_kingfisher_links(b);
    // One Flesh stores an opening tally per holder. Only losing a holder can change
    // the maximum; the dying unit's own pain trigger has already used the old value.
    if b.actors[victim_uid].cmd_owner_count > 0 {
        let faction = b.actors[victim_uid].faction;
        let remaining = b.actors[..b.n_actors].iter()
            .filter(|a| a.alive() && a.tile >= 0 && a.faction == faction)
            .map(|a| a.cmd_owner_count)
            .max().unwrap_or(0);
        for a in &mut b.actors[..b.n_actors] {
            if a.faction == faction && a.cmd_link_count != 0 {
                a.cmd_link_count = remaining;
            }
        }
    }
    b.actors[victim_uid].is_turn_done = 1;
    b.actors[victim_uid].effects &= !EFF_HEX_MASTER;
    b.actors[victim_uid].hex_link_uid = -1;
    b.actors[victim_uid].hex_turns = 0;
    b.actors[victim_uid].swallowed_uid = -1;
    if let Some(k)=killer_uid.filter(|&k| k<b.n_actors && b.actors[k].alive() && b.actors[k].side!=v_side) {
        b.actors[k].gain_ire();
    }
    // Gen 88 (#39): Per-actor Gain Ground tiles ONLY for active killer on adjacent kill (never leaks across actors!)
    if let Some(ku) = killer_uid {
        if ku < b.n_actors
            && b.actors[ku].alive()
            && b.active_uid == ku as i16
            && v_tile >= 0
            && b.map.tile_dist(b.actors[ku].tile, v_tile) == 1
        {
            b.actors[ku].add_gain_ground_tile(v_tile);
        }
    }
    // Gen 88 (#43): Master death clears Fly Swarm minion status on all owned minions
    if v_had_fly_swarm {
        for i in 0..b.n_actors {
            if b.actors[i].master_uid == victim_uid as i16 {
                b.actors[i].perks2 &= !PERK2_FLY_SWARM_MINION;
            }
        }
    }
    // Gen 88 (#23): Per-caster uncharm on Hexe death (never uncharms victims of other living Hexen!)
    let any_other_charm_caster = (0..b.n_actors).any(|i| {
        i != victim_uid && b.actors[i].alive() && (b.actors[i].tac_abil_mask & TAC_MON_CHARM) != 0
    });
    for i in 0..b.n_actors {
        if b.actors[i].alive() && (b.actors[i].effects & EFF_CHARMED) != 0 {
            let match_caster = b.actors[i].charmed_by_uid == victim_uid as i16
                || (v_was_charm_caster && b.actors[i].charmed_by_uid == -1 && !any_other_charm_caster)
                || (b.actors[i].charmed_by_uid == CHARMED_BY_SONG && !(0..b.n_actors).any(|j| {
                    b.actors[j].alive() && !b.actors[j].non_combatant() && b.actors[j].side == b.actors[i].orig_side
                }));
            if match_caster {
                b.actors[i].effects &= !EFF_CHARMED;
                b.actors[i].charm_turns = 0;
                b.actors[i].charmed_by_uid = -1;
                b.actors[i].side = b.actors[i].orig_side;
            }
        }
    }
    let mut dropped_corpse = false;
    if v_tile >= 0 && (v_tile as usize) < b.map.n_tiles && b.occ_actor[v_tile as usize] == victim_uid as i16 {
        b.occ_actor[v_tile as usize] = -1;
        // Release brother swallowed by a Tier-3 Nachzehrer directly onto its vacated tile!
        if v_swallowed >= 0 && (v_swallowed as usize) < b.n_actors && b.actors[v_swallowed as usize].alive() {
            let sw = v_swallowed as usize;
            b.actors[sw].effects &= !EFF_SWALLOWED;
            b.actors[sw].tile = v_tile;
            b.occ_actor[v_tile as usize] = sw as i16;
        }
        let front=b.actors[victim_uid].front;
        if !b.field.guards.is_empty() {b.field.guards.retain(|&t|t!=v_tile);}
        if (!decapitated || reserved) && !v_ghost && !v_sum && !front.no_raise
            && (!v_skel || v_soulbound || front.eligible_guard || chained) {
            let victim = &b.actors[victim_uid];
            let is_self_res_corpse = !reserved && (v_flags & FL_IS_ZOMBIE) != 0 && (v_flags2 & FL2_HAS_SELF_RES) == 0;
            let is_high_wep = victim.is_2h() || victim.dmg_max >= 65;
            b.corpse_tile[v_tile as usize] = CORPSE_PRESENT
                | if v_soulbound && !reserved { CORPSE_SOULBIND } else { 0 }
                | if is_self_res_corpse { CORPSE_SELF_RES } else { 0 }
                | if is_high_wep { CORPSE_HIGH_WEP } else { 0 }
                | if v_side != 0 { CORPSE_SIDE1 } else { 0 };
            b.corpse_max_hp[v_tile as usize] = v_hp_max.max(1);
            b.corpse_armor[v_tile as usize] = v_arm;
            b.corpse_armor_parts[v_tile as usize] = [
                victim.head_arm.max(0), v_arm, victim.head_arm_max.max(0), victim.body_arm_max.max(0),
            ];
            let is_consecrated_corpse = (victim.effects2 & EFF2_CONSECRATED_CORPSE) != 0
                || (victim.tac_abil_mask & TAC_CRUS_ANY) != 0
                || victim.crusader_t4_aura_radius > 0;
            if reserved {
                b.set_corpse_raise_info(v_tile as usize, CORPSE_RFLAG_KNOWN | CORPSE_RFLAG_UNRAISABLE
                    | CORPSE_RFLAG_PALE_SOUL | CORPSE_RFLAG_NATIVE_KNOWN, 0, 0);
            } else if is_consecrated_corpse {
                // Consecrated Crusader corpses stay present for Corpse Explosion / Flesh Reforge,
                // but cannot be resurrected by player or enemy necromancers.
                b.set_corpse_raise_info(v_tile as usize, CORPSE_RFLAG_KNOWN | CORPSE_RFLAG_UNRAISABLE, 0, 0);
            } else {
                b.clear_corpse_raise_info(v_tile as usize);
            }
            dropped_corpse = true;
            if chained && !reserved {
                let (flags, hp, ap) = b.corpse_raise_info(v_tile as usize);
                b.set_corpse_raise_info(v_tile as usize, flags | CORPSE_RFLAG_PALE_SOUL, hp, ap);
            }
            if front.eligible_guard && !reserved { b.field.guards.push(v_tile); }
        }
    }
    if v_side == 1 {
        b.p_kills += 1;
    } else {
        b.e_kills += 1;
    }

    // Undead Self-Resurrection scheduling BEFORE Death Burst so `isPendingResurrection` skips scheduled corpses (#31)!
    if !reserved && (v_flags & FL_IS_ZOMBIE) != 0 && (v_flags2 & FL2_HAS_SELF_RES) == 0 && !v_sum && v_tile >= 0 {
        let is_hero = (v_flags2 & FL2_ZOMBIE_HERO) != 0;
        let is_knight = (v_flags2 & FL2_ZOMBIE_KNIGHT) != 0;
        let res_chance = if is_hero {
            90
        } else if decapitated {
            0
        } else if is_knight {
            60
        } else {
            66
        };
        if res_chance > 0 && (b.n_self_res as usize) < 16 && b.rng.randint(1, 100) <= res_chance {
            let due = b.round + (b.rng.randint(1, 2) as u16);
            let idx = b.n_self_res as usize;
            b.self_res[idx] = (due, v_tile, victim_uid as i16, if decapitated { 1 } else { 0 });
            b.n_self_res += 1;
        }
    }
    if let Some(killer) = killer_uid.filter(|&k| dropped_corpse && b.actors[k].flags & FL_IS_ZOMBIE != 0 && b.actors[k].side != v_side) {
        infect(b, killer, victim_uid, v_tile);
    }
    if v_had_death_burst && dropped_corpse && v_tile >= 0 {
        b.actors[victim_uid].death_burst_used = 1;
        let n_pb = b.n_pending_death_bursts as usize;
        if n_pb < b.pending_death_bursts.len() {
            let w_snap = b.actors[victim_uid].effective_necro_will();
            b.pending_death_bursts[n_pb] = (
                victim_uid as u16,
                v_tile,
                v_side,
                0,
                w_snap,
                v_hp_max.max(1),
                v_arm,
            );
            b.n_pending_death_bursts = (n_pb + 1) as u8;
        }
    }

    if let Some(ku) = killer_uid {
        if b.actors[ku].alive() {
            if (b.actors[ku].perks & PERK_BERSERK) != 0 && b.actors[ku].berserk_spent == 0 {
                b.actors[ku].berserk_spent = 1;
                let max_ap = b.actors[ku].dynamic_ap_max();
                b.actors[ku].ap = (b.actors[ku].ap + 4).min(max_ap);
            }
            // Local `bgp_seal_vanguard_effect.nut`: first kill per turn without shield restores +4 AP (capped at ap_max)
            if (b.actors[ku].effects & EFF_BGP_SEAL_VANGUARD) != 0
                && (b.actors[ku].effects & EFF_VANGUARD_KILL_USED) == 0
                && !b.actors[ku].has_shield()
            {
                b.actors[ku].effects |= EFF_VANGUARD_KILL_USED;
                b.actors[ku].zoc_pass = true;
                let max_ap = b.actors[ku].dynamic_ap_max();
                b.actors[ku].ap = (b.actors[ku].ap + 4).min(max_ap);
            }
            if (b.actors[ku].perks & PERK_KILLING_FRENZY) != 0 {
                b.actors[ku].kf_turns = 2;
            }
            if (b.actors[ku].perks & PERK_BATTLE_FLOW) != 0 && b.actors[ku].battle_flow_spent == 0 && b.actors[ku].uses_fatigue() {
                b.actors[ku].battle_flow_spent = 1;
                let rec = ((b.actors[ku].base_stamina as f32) * 0.10).round() as i16;
                if b.actors[ku].is_uc_deathless() {
                    b.actors[ku].heal_hp_uc_aware(rec);
                } else {
                    b.actors[ku].fat = (b.actors[ku].fat - rec).max(0);
                }
            }
            if (b.actors[ku].perks & PERK_PALE_SOUL_SIPHON) != 0 && (b.actors[ku].soul.endless_siphon || b.actors[ku].soul.siphon_round != b.round)
                && b.actors[ku].side != v_side
            {
                let (hp, fat) = (b.actors[ku].hp, b.actors[ku].fat);
                let heal = b.reflux_heal_amount(ku, 20.min(b.actors[ku].hp_max - hp).max(0));
                b.actors[ku].heal_hp_uc_aware(heal);
                b.actors[ku].shed_fatigue(20);
                // A kill at full health and without fatigue does not spend the round's use.
                if b.actors[ku].hp != hp || b.actors[ku].fat != fat {
                    b.actors[ku].soul.siphon_round = b.round;
                }
            }
            super::soul::on_soul_kill(&mut b.actors[ku]);
            super::talents::after_kill(b, ku, b.actors[ku].side != v_side);
            // Gen 89 (#126): `perk.uc_soul_harvest` (0..=3 charges) & `effects.uc_consume_life` primed kill restore (50% victim max HP)
            if b.actors[ku].side != v_side {
                if b.actors[ku].is_uc_deathless() && (b.actors[ku].uc_perks & UCPERK_SOUL_HARVEST) != 0 {
                    b.actors[ku].uc_soul_charges = b.actors[ku].uc_soul_charges.saturating_add(1).min(3);
                }
                if (b.actors[ku].effects2 & EFF2_UC_CONSUME_PRIMED) != 0 {
                    let heal = ((v_hp_max.max(1) as f32) * 0.50).round() as i16;
                    b.actors[ku].heal_hp_uc_aware(heal);
                }
            }
            // Exact Reforged `perk.rf_sanguinary` (#25: +3 AP on cleaver fatality, max 2/turn, max 1/attack skill!)
            // & `perk.rf_bloodlust` (+2 stacks on cleaver fatality, MaxStacks = 2!)
            if is_cleaver_melee && is_fatality && v_valid_attr {
                if (b.actors[ku].perks2 & PERK2_SANGUINARY) != 0
                    && b.actors[ku].sanguinary_uses > 0
                    && b.actors[ku].sanguinary_last_seq != b.skill_exec_seq
                {
                    b.actors[ku].sanguinary_uses -= 1;
                    b.actors[ku].sanguinary_last_seq = b.skill_exec_seq;
                    let max_ap = b.actors[ku].dynamic_ap_max();
                    b.actors[ku].ap = (b.actors[ku].ap + 3).min(max_ap);
                }
                if (b.actors[ku].perks2 & PERK2_BLOODLUST) != 0 {
                    b.actors[ku].bloodlust_stacks = (b.actors[ku].bloodlust_stacks + 2).min(2);
                }
            }
            // Exact Orc Berserker kill rage (`engine.py:4202-4205`: +10% dmg up to 1.60x, *0.92 dmg taken down to 0.55x)
            if (b.actors[ku].flags2 & FL2_IS_ORC_BERSERKER) != 0 {
                b.actors[ku].add_rage(5);
            }
            // Gen 88 Round 6.2: `perk.bgp_gods_gaze` (诸神注视) non-allied kill reward (4 equal branches)
            if ku != victim_uid && (b.actors[ku].effects2 & EFF2_GODS_GAZE) != 0 {
                let roll = b.rng.randint(1, 4) as u32;
                apply_gods_gaze_on_kill(b, ku, roll);
            }
        }
    }

    super::talents::after_fall(b, victim_uid, v_tile);
    // Exact Reforged `mod_reforged/hooks/entity/tactical/actor.nut:222-246` XP-ratio + distance morale cascade.
    // Living beast pets (`FL_BEAST && !FL_UNDEAD`) trigger enemy positive morale checks on death (faction=2 spares human brothers).
    let is_living_beast_pet = (v_flags & FL_UNDEAD) == 0 && (v_flags & FL_BEAST) != 0;
    if v_tile >= 0 && (!v_sum || is_living_beast_pet) && v_xp > 1 {
        let k_side = killer_uid.map(|ku| b.actors[ku].side);
        for i in 0..b.n_actors {
            if i == victim_uid || !b.actors[i].alive() || b.actors[i].is_undead() { continue; }
            let d = b.map.tile_dist(b.actors[i].tile, v_tile).max(0) as f32;
            let xp_ratio = (v_xp as f32) / (b.actors[i].xp_val.max(1) as f32);
            if b.actors[i].side == v_side && b.actors[i].faction == v_fac {
                // Nobody minds the loss of a dog; whoever killed it is glad all the same.
                if !v_valid_attr || b.actors[i].unmoved_by & 1 != 0 { continue; }
                super::morale::check(b, i, -1, 20.0 - (v_xp as f32) * 0.035 * xp_ratio + d.powf(2.4), false);
            } else if b.actors[i].side != v_side && (k_side.is_none() || k_side == Some(b.actors[i].side)) {
                let mut diff = -30.0 + (v_xp as f32) * 0.04 * xp_ratio - d.powf(3.0);
                if Some(i) == killer_uid {
                    diff += 15.0;
                }
                super::morale::check(b, i, 1, diff, false);
            }
        }
    }
    if b.death_burst_defer_depth == 0 && b.n_pending_death_bursts > 0 {
        flush_pending_death_bursts(b);
    }
    // Round 14 (#149/#150/#163): Recompute dynamic auras after death/swallow-release/uncharm.
    b.refresh_dynamic_auras();
    super::beasts::after_death(b, killer_uid, victim_uid, v_tile);
}

#[inline]
pub fn on_actor_killed(b: &mut FlatBattleState, killer_uid: Option<usize>, victim_uid: usize, decapitated: bool) {
    on_actor_killed_ext(b, killer_uid, victim_uid, decapitated, false, decapitated);
}
