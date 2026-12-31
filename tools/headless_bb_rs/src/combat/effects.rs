//! Direct damage, cover links, fatigue triggers and periodic effects.

use super::ghost::try_ghost_reform;
use super::death::{flush_pending_death_bursts, on_actor_killed, try_command_link_share_death};
use super::morale::check_morale_dir;
use crate::state::*;

pub fn apply_direct_hp_damage(b: &mut FlatBattleState, attacker: usize, target: usize, damage: i16) {
    direct_damage(b, Some(attacker), target, damage);
}

pub(super) fn apply_unowned_damage(b: &mut FlatBattleState, target: usize, damage: i16) {
    direct_damage(b, None, target, damage);
}

fn direct_damage(b: &mut FlatBattleState, attacker: Option<usize>, target: usize, damage: i16) {
    if damage <= 0 || !b.actors[target].alive() {
        return;
    }
    let original_hp = b.actors[target].hp;
    let victim = &mut b.actors[target];
    victim.apply_hp_damage_uc_aware(damage);
    try_ghost_reform(victim);
    if victim.hp == 0 && (victim.perks & PERK_PALE_UNLIFE) != 0 && victim.unlife_used == 0 {
        victim.unlife_used = 1;
        if victim.is_uc_deathless() {
            victim.set_uc_pool_pct(0.30);
        } else {
            victim.hp = ((i32::from(victim.hp_max) * 30 / 100) as i16).max(1);
        }
        victim.bleed_stacks = 0;
        victim.poison_turns = 0;
        victim.undead_poison_turns = 0;
        victim.corpse_poison_turns = 0;
        victim.spider_poison_turns = 0;
        victim.spider_poison_stacks = 0;
        victim.spider_poison_unticked = 0;
        victim.effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
        victim.effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
    } else if trigger_nine_lives_if_eligible(b, target) {
    } else if try_uc_rise_from_bones(b, target) {
    } else if try_uc_deferred_death(b, target) {
    }
    let saved_by_share = if b.actors[target].hp <= 0 {
        try_command_link_share_death(b, target, i32::from(damage))
    } else {
        false
    };
    let lost_hp = i32::from((original_hp - b.actors[target].hp).max(0));
    super::uc_cloud::on_hit(b, target, lost_hp);
    super::talents::on_wounded(b, target, lost_hp);
    super::frontier::wounded(b,attacker,target,lost_hp);
    if attacker.map_or(b.actors[target].side != 0, |i| b.actors[i].side == 0) {
        b.p_dmg += lost_hp;
    } else {
        b.e_dmg += lost_hp;
    }
    if b.actors[target].hp <= 0 {
        on_actor_killed(b, attacker, target, false);
    } else {
        super::flight::check_wing_injury(b, target);
        if lost_hp > 0 && !saved_by_share {
            check_command_link_pain_trigger(b, target, false);
        }
    }
}

/// Gen 88 Round 5.3: Exact BGP `effects.bgp_command_link` ("千面归一·苦痛转嫁", `Count >= 5`) -> `effects.bgp_frenzy`.
/// Triggers once per victim per battle when HP drops strictly below 25% (`0 < hp < hp_max * 0.25`) or on lethal death.
/// Recipient rule: if any other living company bro has `cultist_tier >= 4`, grant to them (unless victim itself has `>= 4`);
/// otherwise sort all living company bros (including victim) by `actor_level` descending and grant to top 3 (unless victim is in top 3).
pub fn check_command_link_pain_trigger(b: &mut FlatBattleState, victim_uid: usize, is_lethal: bool) {
    if victim_uid >= b.n_actors {
        return;
    }
    let v = b.actors[victim_uid];
    if v.cmd_link_count < 5 || v.cmd_pain_done != 0 {
        return;
    }
    let hp_trig = !is_lethal && v.hp > 0 && (v.hp as i32) * 4 < (v.hp_max.max(1) as i32);
    if !is_lethal && !hp_trig {
        return;
    }
    b.actors[victim_uid].cmd_pain_done = 1;
    let v_side = v.side;
    let mut others = [0usize; MAX_ACTORS];
    let mut n_others = 0usize;
    let mut high = [0usize; MAX_ACTORS];
    let mut n_high = 0usize;
    for u in 0..b.n_actors {
        if u == victim_uid {
            continue;
        }
        let a = &b.actors[u];
        // getCompany considers living, placed faction members, not the whole allied side.
        // Recipients need not own the triggering effect themselves.
        if a.alive() && a.tile >= 0 && a.side == v_side && a.faction == v.faction {
            others[n_others] = u;
            n_others += 1;
            if a.cultist_tier >= 4 {
                high[n_high] = u;
                n_high += 1;
            }
        }
    }
    let mut recip = [0usize; MAX_ACTORS];
    let mut n_recip = 0usize;
    if n_high > 0 {
        if v.cultist_tier >= 4 {
            return;
        }
        recip[..n_high].copy_from_slice(&high[..n_high]);
        n_recip = n_high;
    } else {
        let mut all = [0usize; MAX_ACTORS];
        all[..n_others].copy_from_slice(&others[..n_others]);
        all[n_others] = victim_uid;
        let n_all = n_others + 1;
        all[..n_all].sort_by(|&u1, &u2| {
            b.actors[u2].actor_level.cmp(&b.actors[u1].actor_level).then_with(|| u1.cmp(&u2))
        });
        let top_k = n_all.min(3);
        for &u in &all[..top_k] {
            if u == victim_uid {
                return;
            }
            recip[n_recip] = u;
            n_recip += 1;
        }
    }
    for &ru in &recip[..n_recip] {
        let old_s = b.actors[ru].frenzy_stacks;
        let new_s = (old_s + 1).min(2);
        if new_s > old_s {
            let old_m = 1.0 + 0.10 * (old_s as f32);
            let new_m = 1.0 + 0.10 * (new_s as f32);
            b.actors[ru].dmg_tot_mult *= new_m / old_m;
            b.actors[ru].frenzy_stacks = new_s;
        }
        b.actors[ru].frenzy_pending_ap = 1;
    }
}

/// Gen 88 (#37): Clear bidirectional Cover Ally link from either provider or protected ally.
pub fn clear_cover_ally_link(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors {
        return;
    }
    let cov_t = b.actors[uid].cover_ally_uid;
    if cov_t >= 0 {
        b.actors[uid].cover_ally_uid = -1;
        b.actors[uid].effects2 &= !EFF2_COVERING_ALLY;
        let tu = cov_t as usize;
        if tu < b.n_actors && b.actors[tu].covered_by_uid == uid as i16 {
            b.actors[tu].covered_by_uid = -1;
            b.actors[tu].effects &= !EFF_COVERED_BY_ALLY;
            b.actors[tu].move_under_cover_ready = 0;
        }
    }
    let cov_by = b.actors[uid].covered_by_uid;
    if cov_by >= 0 {
        b.actors[uid].covered_by_uid = -1;
        b.actors[uid].effects &= !EFF_COVERED_BY_ALLY;
        b.actors[uid].move_under_cover_ready = 0;
        let pu = cov_by as usize;
        if pu < b.n_actors && b.actors[pu].cover_ally_uid == uid as i16 {
            b.actors[pu].cover_ally_uid = -1;
            b.actors[pu].effects2 &= !EFF2_COVERING_ALLY;
        }
    }
    if (b.actors[uid].effects2 & EFF2_COVERING_ALLY) != 0 && b.actors[uid].cover_ally_uid < 0 {
        b.actors[uid].effects2 &= !EFF2_COVERING_ALLY;
    }
    if (b.actors[uid].effects & EFF_COVERED_BY_ALLY) != 0 && b.actors[uid].covered_by_uid < 0 {
        b.actors[uid].effects &= !EFF_COVERED_BY_ALLY;
        b.actors[uid].move_under_cover_ready = 0;
    }
}

/// Gen 88 (#37): Validate Cover Ally preconditions (distance <= 1, provider alive/shield/not stunned/rooted/fleeing).
pub fn validate_cover_ally_links(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors {
        return;
    }
    let cov_t = b.actors[uid].cover_ally_uid;
    if cov_t >= 0 {
        let tu = cov_t as usize;
        let a = &b.actors[uid];
        let broken = !a.alive()
            || !a.has_shield()
            || a.is_stunned()
            || a.is_rooted()
            || a.morale == MORALE_FLEEING
            || tu >= b.n_actors
            || !b.actors[tu].alive()
            || b.map.tile_dist(a.tile, b.actors[tu].tile) > 1;
        if broken {
            clear_cover_ally_link(b, uid);
        }
    }
    let cov_by = b.actors[uid].covered_by_uid;
    if cov_by >= 0 {
        let pu = cov_by as usize;
        let broken = !b.actors[uid].alive()
            || pu >= b.n_actors
            || !b.actors[pu].alive()
            || !b.actors[pu].has_shield()
            || b.actors[pu].is_stunned()
            || b.actors[pu].is_rooted()
            || b.actors[pu].morale == MORALE_FLEEING
            || b.map.tile_dist(b.actors[uid].tile, b.actors[pu].tile) > 1;
        if broken {
            clear_cover_ally_link(b, uid);
        }
    }
}

/// Gen 88 (#43): Add +4 Fatigue (capped at `fat_max`) to a living actor adjacent to >= 1 eligible Fly Swarm enemy minion.
#[inline]
pub fn apply_fly_swarm_action_fatigue(b: &mut FlatBattleState, uid: usize) {
    if uid < b.n_actors
        && b.actors[uid].alive()
        && !b.actors[uid].is_undead()
        && b.actors[uid].uses_fatigue()
        && b.fly_swarm_adj_minions(uid) > 0
    {
        b.actors[uid].fat = (b.actors[uid].fat + 4).min(b.actors[uid].fat_max);
    }
}

/// Gen 88 (#27/#39/#40): Common side effects when an actor executes an active skill (clears Sprint, Hooked Shield, and optionally Gain Ground).
#[inline]
pub fn on_actor_used_active_skill(b: &mut FlatBattleState, uid: usize, keep_gain_ground: bool) {
    if uid >= b.n_actors {
        return;
    }
    b.actors[uid].va_tiles = 0;
    b.actors[uid].effects &= !(EFF_SPRINT | EFF_HOOKED_SHIELD);
    if !keep_gain_ground {
        b.actors[uid].clear_gain_ground_tiles();
    }
}

/// Gen 88 Round 5 (#73/#74/#75/#77/#82): Centralized post-execution perk hook for non-free active skills.
#[inline]
pub fn on_non_free_skill_executed(
    b: &mut FlatBattleState,
    uid: usize,
    pre_ap_cost: i16,
    is_attack: bool,
    is_ranged: bool,
    is_aoe: bool,
    is_quick_shot: bool,
    is_throwing_attack: bool,
) {
    if uid >= b.n_actors {
        return;
    }
    let a = &mut b.actors[uid];
    // Extra fatigue is charged after a paid action, not part of affordability.
    a.pay_shock();
    a.va_tiles = 0;
    // #73 `perk.rf_combo`: toggles off on discounted skill; else activates if pre-execution AP cost != 0.
    if (a.perks2 & PERK2_COMBO) != 0 {
        if a.combo_active != 0 {
            a.combo_active = 0;
        } else if pre_ap_cost > 0 {
            a.combo_active = 1;
        }
    }
    a.talents.drive.vanquishing = false;
    // `perk.rf_swift_stabs` sees to its own attacks as they land.
    a.talents.drive.stabbing &= is_attack;
    // #74 `perk.rf_double_strike`: non-attack or ranged/AoE skills clear Double Strike immediately.
    if !is_attack || is_ranged || is_aoe {
        a.double_strike_active = 0;
    }
    // #75 `perk.rf_hip_shooter`: increments fatigue escalation count after each `actives.quick_shot`.
    if is_quick_shot && (a.perks2 & PERK2_HIP_SHOOTER) != 0 {
        a.hip_shooter_cnt = a.hip_shooter_cnt.saturating_add(1).min(10);
    }
    // #77 `perk.rf_opportunist`: valid throwing attack decrements AttacksRemaining; ANY skill clears IsPrimed.
    if (a.perks2 & PERK2_OPPORTUNIST) != 0 {
        if is_throwing_attack && a.opp_attacks_rem > 0 {
            a.opp_attacks_rem -= 1;
        }
        a.opp_primed = 0;
    }
    // #82 `perk.rf_battle_fervor` & Round 5.2 `perk.rf_unstoppable`: any attack marks turn attack flag.
    if is_attack {
        a.bfv_attacked_turn = 1;
        a.uc_attacked_this_turn = 1;
        if (a.perks2 & PERK2_UNSTOPPABLE) != 0 {
            a.unstoppable_gaining = 1;
        }
    } else {
        // #91 `perk.rf_deep_cuts`: any non-attack active skill clears primed target.
        a.deep_cuts_target_uid = -1;
    }
    // #89 `perk.rf_fresh_and_furious`: first non-free non-zero AP active skill refunds floor(AP * 0.5) capped at dynamic_ap_max.
    // 0-AP skills do NOT consume IsSpent; Recover already sets faf_req_recover=0 & faf_spent=1 before reaching here.
    if (a.perks2 & PERK2_FRESH_AND_FURIOUS) != 0
        && a.faf_spent == 0
        && a.faf_req_recover == 0
        && pre_ap_cost > 0
    {
        a.faf_spent = 1;
        let refund = pre_ap_cost / 2;
        let max_ap = a.dynamic_ap_max();
        a.ap = (a.ap + refund).min(max_ap);
    }
}

/// Gen 88 (#90): Consume `perk.rf_offhand_training` once-per-turn charge when any non-free offhand item skill runs on own turn.
#[inline]
pub fn consume_offhand_training_if_active(b: &mut FlatBattleState, uid: usize) {
    if uid < b.n_actors
        && (b.actors[uid].perks2 & PERK2_OFFHAND_TRAINING) != 0
        && b.actors[uid].offhand_train_spent == 0
        && (b.active_uid < 0 || b.active_uid == uid as i16)
    {
        b.actors[uid].offhand_train_spent = 1;
    }
}

/// Gen 88 (#66): Bidirectional `effects.rf_sanguine_curse` unlink & `StaminaMult` (`fat_max`) restoration.
pub fn clear_sanguine_curse_link(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors {
        return;
    }
    let caster = b.actors[uid].sanguine_caster_uid;
    if caster >= 0 {
        b.actors[uid].sanguine_caster_uid = -1;
        let cu = caster as usize;
        if cu < b.n_actors && b.actors[cu].sanguine_victim_uid == uid as i16 {
            b.actors[cu].sanguine_victim_uid = -1;
        }
    }
    if b.actors[uid].sanguine_turns > 0 || (b.actors[uid].effects2 & EFF2_SANGUINE_CURSE) != 0 {
        b.actors[uid].sanguine_turns = 0;
        b.actors[uid].effects2 &= !EFF2_SANGUINE_CURSE;
        if b.actors[uid].sanguine_saved_fat_max > 0 {
            b.actors[uid].fat_max = b.actors[uid].sanguine_saved_fat_max;
            b.actors[uid].sanguine_saved_fat_max = 0;
        }
    }
    let vic = b.actors[uid].sanguine_victim_uid;
    if vic >= 0 {
        b.actors[uid].sanguine_victim_uid = -1;
        let vu = vic as usize;
        if vu < b.n_actors && b.actors[vu].sanguine_caster_uid == uid as i16 {
            // Reforged `rf_sanguine_curse_skill::onDeath -> onRemoved` removes the curse effect from the victim immediately.
            b.actors[vu].sanguine_caster_uid = -1;
            b.actors[vu].sanguine_turns = 0;
            b.actors[vu].effects2 &= !EFF2_SANGUINE_CURSE;
            if b.actors[vu].sanguine_saved_fat_max > 0 {
                b.actors[vu].fat_max = b.actors[vu].sanguine_saved_fat_max;
                b.actors[vu].sanguine_saved_fat_max = 0;
            }
        }
    }
}

/// Gen 88 (#69): Eligibility check matching `rf_throw_grave_chill_bomb_skill.nut::isActorValid`.
#[inline]
pub fn is_grave_chill_valid(a: &FlatActor) -> bool {
    a.alive() && !a.is_undead() && a.uses_fatigue() && (a.perks2 & PERK2_IMM_POISON) == 0
}

/// `shield.applyShieldDamage`: a shield that gives way leaves the hand empty.
pub fn damage_shield(b: &mut FlatBattleState, uid: usize, damage: i16) {
    let a = &mut b.actors[uid];
    if !a.has_shield() || damage <= 0 {
        return;
    }
    a.sh_cond = (a.sh_cond - damage).max(0);
    if a.sh_cond > 0 {
        return;
    }
    a.flags &= !FL_HAS_SHIELD;
    a.effects &= !EFF_SHIELDWALL;
    a.sh_mdef = 0;
    a.sh_rdef = 0;
    a.mdef -= a.r1_sh_mdef;
    a.rdef -= a.r1_sh_rdef;
    a.lose_offhand();
    validate_cover_ally_links(b, uid);
    b.refresh_postures();
}

/// Gen 88 (#69): Apply/refresh `effects.rf_grave_chill` with status resistance.
pub fn try_apply_grave_chill(b: &mut FlatBattleState, tgt_uid: usize) -> bool {
    if tgt_uid >= b.n_actors || !is_grave_chill_valid(&b.actors[tgt_uid]) {
        return false;
    }
    let already = b.actors[tgt_uid].grave_chill_turns > 0 || (b.actors[tgt_uid].effects2 & EFF2_GRAVE_CHILL) != 0;
    if !already {
        if b.resists_status(tgt_uid, true) {
            return false;
        }
    }
    let dur = (2
        + b.actors[tgt_uid].neg_status_dur
        + if (b.actors[tgt_uid].perks2 & PERK2_AILING) != 0 { 1 } else { 0 }
        - if (b.actors[tgt_uid].perks2 & PERK2_RESILIENT) != 0 && b.actors[tgt_uid].neg_status_dur == 0 { 1 } else { 0 })
        .max(1);
    b.actors[tgt_uid].grave_chill_turns = b.actors[tgt_uid].grave_chill_turns.max(dur);
    b.actors[tgt_uid].effects2 |= EFF2_GRAVE_CHILL;
    true
}

/// Gen 88 (#76): Apply/refresh vanilla `effects.shellshocked` (3-turn -5%*t 7-stat malus + initial morale check).
pub fn try_apply_shellshocked(b: &mut FlatBattleState, tgt_uid: usize) -> bool {
    if tgt_uid >= b.n_actors
        || !b.actors[tgt_uid].alive()
        || b.actors[tgt_uid].morale == MORALE_IGNORE
    {
        return false;
    }
    let dur = (3
        + b.actors[tgt_uid].neg_status_dur
        - if (b.actors[tgt_uid].perks2 & PERK2_RESILIENT) != 0 && b.actors[tgt_uid].neg_status_dur == 0 { 1 } else { 0 })
        .max(1);
    let already = b.actors[tgt_uid].shellshocked_turns > 0 || (b.actors[tgt_uid].effects2 & EFF2_SHELLSHOCKED) != 0;
    if already {
        b.actors[tgt_uid].shellshocked_turns = dur;
        b.actors[tgt_uid].effects2 |= EFF2_SHELLSHOCKED;
        return true;
    }
    if b.resists_status(tgt_uid, false) {
        return false;
    }
    b.actors[tgt_uid].shellshocked_turns = dur;
    b.actors[tgt_uid].effects2 |= EFF2_SHELLSHOCKED;
    check_morale_dir(b, tgt_uid, -1, 0);
    true
}

/// Round 14 (#151): Exact `jade_ops.nut:596-648` death prevention short-circuit order:
/// 1. Jade Shell (`20%` MaxHP, cleanse `stunned`/`rooted`/`net`/`bleeding`, 1-turn `×0.50` ward)
/// 2. Jade Undying (if living on-map Sovereign on same side: `35%` + DoT clear solo;
///    merged with unspent Soulbind -> `50%` MaxHP, `-25` Fat, DoT clear, 2-turn `×0.50` ward)
/// 3. Independent Soulbind (`30%` MaxHP)
#[inline]
pub fn try_pale_death_prevention(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || b.actors[uid].hp > 0 {
        return false;
    }
    let side = b.actors[uid].side;
    // 1. Jade Shell
    let shell_ready = b.actors[uid].jade_shell_state == 1
        || (b.actors[uid].jade_shell_state == 0
            && (b.actors[uid].effects2 & EFF2_PALE_JADE_SHELL) != 0);
    if shell_ready {
        let a = &mut b.actors[uid];
        a.jade_shell_state = 2;
        a.effects2 &= !EFF2_PALE_JADE_SHELL;
        let saved_hp = ((a.hp_max as f32) * 0.20).floor().max(1.0) as i16;
        a.hp = saved_hp;
        a.stun_turns = 0;
        a.bleed_stacks = 0;
        a.bleed_turns = 0;
        a.mp_dot_mask &= !MP_DOT_BLEED;
        a.effects &= !(EFF_STUNNED | EFF_ROOTED | EFF_NET);
        a.jade_guard_turns = a.jade_guard_turns.max(1);
        a.effects2 |= EFF2_PALE_JADE_GUARD;
        return true;
    }
    // 2. Jade Undying (requires living on-map Pale Chief on same side)
    if b.actors[uid].jade_undying_state == 1 && b.has_living_pale_chief_on_map(side) {
        let a = &mut b.actors[uid];
        a.jade_undying_state = 2;
        let merged = a.shackle_state == 1;
        if merged {
            a.shackle_state = 2;
        }
        let pct = if merged { 0.50f32 } else { 0.35f32 };
        let saved_hp = ((a.hp_max as f32) * pct).floor().max(1.0) as i16;
        a.hp = saved_hp;
        a.cleanse_all_dots();
        if merged {
            a.fat = (a.fat - 25).max(0);
            a.jade_guard_turns = a.jade_guard_turns.max(2);
            a.effects2 |= EFF2_PALE_JADE_GUARD;
        }
        return true;
    }
    // 3. Independent Soulbind (Shackle)
    if b.actors[uid].shackle_state == 1 {
        let a = &mut b.actors[uid];
        a.shackle_state = 2;
        let saved_hp = ((a.hp_max as f32) * 0.30).floor().max(1.0) as i16;
        a.hp = saved_hp;
        return true;
    }
    false
}

/// Legacy alias delegating to the full `#151` short-circuit chain.
#[inline]
pub fn try_pale_jade_shell_if_eligible(b: &mut FlatBattleState, uid: usize) -> bool {
    try_pale_death_prevention(b, uid)
}

/// Gen 88 (#25) + Gen 89 (#126) + Round 14 (#151): Pale death prevention then Nine Lives cheat-death trigger.
/// Living actors recover 11..=15 HP; `UC_IsDeathless` actors restore 50% of their fatigue/HP pool.
#[inline]
pub fn trigger_nine_lives_if_eligible(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    if try_pale_death_prevention(b, uid) {
        return true;
    }
    if b.actors[uid].hp <= 0
        && (b.actors[uid].perks & PERK_NINE_LIVES) != 0
        && b.actors[uid].nine_lives_used == 0
    {
        b.actors[uid].nine_lives_used = 1;
        if b.actors[uid].is_uc_deathless() {
            b.actors[uid].set_uc_pool_pct(0.50);
        } else {
            b.actors[uid].hp = if b.expected_afterstate_mode { 13 } else { b.rng.randint(11, 15) as i16 };
        }
        b.actors[uid].bleed_stacks = 0;
        b.actors[uid].poison_turns = 0;
        b.actors[uid].undead_poison_turns = 0;
        b.actors[uid].corpse_poison_turns = 0;
        b.actors[uid].spider_poison_turns = 0;
        b.actors[uid].spider_poison_stacks = 0;
        b.actors[uid].spider_poison_unticked = 0;
        b.actors[uid].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
        b.actors[uid].effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
        b.actors[uid].effects2 |= EFF2_NINE_LIVES_BUFF;
        b.actors[uid].nine_lives_buff_turns = 1;
        return true;
    }
    super::talents::cheat_death(b, uid)
}

/// Gen 89 (#126): UC Skeleton `effects.uc_rise_from_bones` -> `EFF2_UC_BONE_PILE`.
/// Runs AFTER Nine Lives when a deathless skeleton reaches `hp <= 0` with `uc_rise_charges > 0`.
#[inline]
pub fn try_uc_rise_from_bones(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let a = &mut b.actors[uid];
    if a.hp <= 0 && a.is_uc_deathless() && a.uc_form == 1 && a.uc_rise_charges > 0 {
        a.uc_rise_charges -= 1;
        a.effects2 |= EFF2_UC_BONE_PILE;
        a.set_uc_pool_pct(0.0);
        a.effects &= !(EFF_SHIELDWALL | EFF_SPEARWALL | EFF_RIPOSTE);
        a.is_turn_done = 1;
        return true;
    }
    false
}

/// Gen 89 (#126): UC Skeleton `perk.uc_deferred_death` saves an adjacent living ally at 1 HP with `EFF2_UC_ON_THE_EDGE`.
#[inline]
pub fn try_uc_deferred_death(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    let v = b.actors[uid];
    if v.hp > 0 || v.is_undead() || (v.effects2 & EFF2_UC_ON_THE_EDGE) != 0 || v.tile < 0 {
        return false;
    }
    let tu = v.tile as usize;
    if tu >= b.map.n_tiles {
        return false;
    }
    for d in 0..6 {
        let nb = b.map.neighbors[tu][d];
        if nb >= 0 && (nb as usize) < b.map.n_tiles && b.occ_actor[nb as usize] >= 0 {
            let au = b.occ_actor[nb as usize] as usize;
            if au == uid || au >= b.n_actors {
                continue;
            }
            let al = &b.actors[au];
            if al.alive()
                && al.side == v.side
                && (al.uc_perks & UCPERK_DEFERRED_DEATH) != 0
                && !al.is_stunned()
                && !al.is_rooted()
                && (al.effects2 & EFF2_UC_BONE_PILE) == 0
            {
                b.actors[uid].hp = 1;
                b.actors[uid].effects2 |= EFF2_UC_ON_THE_EDGE;
                return true;
            }
        }
    }
    false
}

/// Gen 88 (#32): Reforged `bleeding_effect.nut` single-tick-per-round settlement (`floor(stacks * mult)`, segmented <=10, no auto-clear).
pub fn tick_rf_bleeding_once(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].bleed_stacks <= 0 {
        return uid < b.n_actors && b.actors[uid].alive();
    }
    let cur_r = b.round.max(1);
    if b.actors[uid].bleed_ticked_round == cur_r {
        return true;
    }
    b.actors[uid].bleed_ticked_round = cur_r;
    let total_dmg = ((b.actors[uid].bleed_stacks as f32) * b.actors[uid].rf_bleeding_mult()).floor() as i32;
    if total_dmg <= 0 {
        return true;
    }
    let mut rem = total_dmg;
    while rem > 0 && b.actors[uid].alive() {
        let chunk = rem.min(10) as i16;
        rem -= chunk as i32;
        let chunk = super::mount::tick_damage(b, uid, chunk);
        b.actors[uid].apply_hp_damage_uc_aware(chunk);
        super::talents::on_wounded(b, uid, chunk.into());
        try_ghost_reform(&mut b.actors[uid]);
        if b.actors[uid].hp <= 0 && (b.actors[uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[uid].unlife_used == 0 {
            b.actors[uid].unlife_used = 1;
            if b.actors[uid].is_uc_deathless() {
                b.actors[uid].set_uc_pool_pct(0.30);
            } else {
                b.actors[uid].hp = ((b.actors[uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
            }
            b.actors[uid].bleed_stacks = 0;
            b.actors[uid].poison_turns = 0;
            b.actors[uid].undead_poison_turns = 0;
            b.actors[uid].corpse_poison_turns = 0;
            b.actors[uid].spider_poison_turns = 0;
            b.actors[uid].spider_poison_stacks = 0;
            b.actors[uid].spider_poison_unticked = 0;
            b.actors[uid].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
            b.actors[uid].effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
            break;
        }
        if trigger_nine_lives_if_eligible(b, uid) {
            break;
        }
        if try_uc_rise_from_bones(b, uid) || try_uc_deferred_death(b, uid) {
            break;
        }
        let saved_by_share = if b.actors[uid].hp <= 0 {
            try_command_link_share_death(b, uid, i32::from(chunk))
        } else {
            false
        };
        if b.actors[uid].hp <= 0 {
            on_actor_killed(b, None, uid, false);
            return false;
        }
        if !saved_by_share {
            check_command_link_pain_trigger(b, uid, false);
        }
    }
    b.actors[uid].alive()
}

/// Gen 88 (#60): Vanilla `effects.spider_poison` per-instance single-tick-per-round DoT
/// (`5 * stacks` direct body HP on Wait or TurnEnd, plus partial-round ticking for newly added coated stacks).
pub fn tick_spider_poison_once(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors || !b.actors[uid].alive() {
        return false;
    }
    if b.actors[uid].is_undead()
        || b.actors[uid].spider_poison_turns <= 0
        || (b.actors[uid].effects2 & EFF2_SPIDER_POISON) == 0
    {
        return true;
    }
    let cur_r = b.round.max(1);
    let stacks_to_tick: u8 = if b.actors[uid].spider_poison_ticked_round == cur_r {
        if b.actors[uid].spider_poison_unticked == 0 {
            return true;
        }
        let rem = b.actors[uid].spider_poison_unticked.min(b.actors[uid].spider_poison_stacks.max(1));
        b.actors[uid].spider_poison_unticked = 0;
        rem
    } else {
        b.actors[uid].spider_poison_ticked_round = cur_r;
        b.actors[uid].spider_poison_unticked = 0;
        b.actors[uid].spider_poison_stacks.max(1)
    };
    let dmg = super::mount::tick_damage(b, uid, 5) * i16::from(stacks_to_tick);
    b.actors[uid].apply_hp_damage_uc_aware(dmg);
    super::talents::on_wounded(b, uid, dmg.into());
    try_ghost_reform(&mut b.actors[uid]);
    if b.actors[uid].hp <= 0 && (b.actors[uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[uid].unlife_used == 0 {
        b.actors[uid].unlife_used = 1;
        b.actors[uid].hp = ((b.actors[uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
        b.actors[uid].bleed_stacks = 0;
        b.actors[uid].poison_turns = 0;
        b.actors[uid].undead_poison_turns = 0;
        b.actors[uid].corpse_poison_turns = 0;
        b.actors[uid].spider_poison_turns = 0;
        b.actors[uid].spider_poison_stacks = 0;
        b.actors[uid].spider_poison_unticked = 0;
        b.actors[uid].effects &= !(EFF_POISONED | EFF_UNDEAD_POISON);
        b.actors[uid].effects2 &= !(EFF2_PALE_CORPSE_POISON | EFF2_SPIDER_POISON);
    } else if trigger_nine_lives_if_eligible(b, uid) {
    } else if try_uc_deferred_death(b, uid) {
    }
    let saved_by_share = if b.actors[uid].hp <= 0 {
        try_command_link_share_death(b, uid, i32::from(dmg))
    } else {
        false
    };
    if b.actors[uid].hp <= 0 {
        on_actor_killed(b, None, uid, false);
        return false;
    }
    if !saved_by_share {
        check_command_link_pain_trigger(b, uid, false);
    }
    b.actors[uid].alive()
}

/// Gen 88 (#36): Vanilla `tactical_entity_common.nut::onApplyFire` ground fire damage
/// (`15..=30` reg, `15..=30` arm, `0.10` direct to Body, FatalityChanceMult = 0.0).
pub fn apply_fire_tile_damage(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].non_combatant() || b.actors[uid].is_airborne() {
        return;
    }
    if (b.actors[uid].effects2 & EFF2_IMM_FIRE) != 0 {
        return;
    }
    let tile = b.actors[uid].tile;
    if tile < 0 || (tile as usize) >= b.map.n_tiles || b.fire_tile_turns[tile as usize] == 0 {
        return;
    }
    let raw_reg = if b.expected_afterstate_mode { 22.5 } else { b.rng.randint(15, 30) as f32 };
    let raw_arm = if b.expected_afterstate_mode { 22.5 } else { b.rng.randint(15, 30) as f32 };
    if b.actors[uid].elem.enabled() {
        super::elements::deal(b,None,uid,FIRE,raw_arm,ARMOR_SHARE[FIRE],super::elements::Mode::Ground,false,true,false,b.skill_exec_seq);
        return;
    }
    let tgt = &b.actors[uid];
    let mummy_cov = tgt.is_uc_mummy_part_covered(false);
    let cur_arm = if mummy_cov { tgt.uc_mummy_shell[0].max(0) as f32 } else { tgt.body_arm as f32 };
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32 + (tgt.uc_mummy_wraps_armor() as f32);
    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    ob_reg *= tgt.recv_fire * tgt.hide().factor(DamageKind::Burning, false);
    if tgt.is_uc_deathless() && tgt.uc_form == 2 {
        ob_tot *= 1.25;
    }
    if mummy_cov {
        ob_tot *= 0.75;
    }
    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        ob_arm *= (1.0 - 0.0005 * arm_tot).max(0.0);
    }
    // Nimble and Poise only answer to attack rolls.
    if (tgt.effects & EFF_UNYIELDING) != 0 && tgt.hp_pct() < 0.5 {
        ob_tot *= 0.85;
    }
    if tgt.possessed_turns > 0 || (tgt.effects & EFF_POSSESSED) != 0 {
        if tgt.possess_will > 0 {
            let red = ((tgt.possess_will as f32) * 0.25 - 5.0).clamp(0.0, 30.0) * 0.01;
            ob_tot *= 1.0 - red;
        } else {
            ob_tot *= 0.75;
        }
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
    let mut recv_tot = tgt.taken_mult() * ob_tot * super::talents::faith_mult(tgt) * super::talents::company_mult(tgt);
    ob_reg *= super::talents::pact_mult(tgt);
    if (tgt.effects & EFF_INDOMITABLE) != 0 {
        recv_tot *= 0.50;
    }
    if tgt.jade_guard_turns > 0 || (tgt.effects2 & EFF2_PALE_JADE_GUARD) != 0 {
        recv_tot *= 0.50;
    }
    let a_in = raw_arm * tgt.recv_arm * ob_arm * recv_tot;
    let a_hit = a_in.max(0.0).min(cur_arm);
    let rem_a = cur_arm - a_hit;
    let arm_loss = if a_hit > 0.0 { (a_hit.ceil() as i32).min(cur_arm as i32) } else { 0 };
    let r_in = raw_reg * tgt.recv_reg * ob_reg * recv_tot;
    let mut dmg = (r_in * 0.10 - rem_a * 0.10).max(0.0);
    if rem_a <= 0.0 {
        dmg += (r_in * 0.90 - a_hit).max(0.0);
    }
    let hp_dmg = (dmg.floor() as i32).max(0);
    if mummy_cov {
        b.actors[uid].uc_mummy_shell[0] = (b.actors[uid].uc_mummy_shell[0] as i32 - arm_loss).max(0) as i16;
    } else {
        b.actors[uid].body_arm = (b.actors[uid].body_arm as i32 - arm_loss).max(0) as i16;
    }
    if hp_dmg > 0 {
        b.actors[uid].apply_hp_damage_uc_aware(hp_dmg as i16);
    }
    super::mount::scorch(b, uid, raw_reg * b.actors[uid].recv_fire, 0.10, hp_dmg + arm_loss);
    super::uc_cloud::on_hit(b, uid, hp_dmg + arm_loss);
    super::talents::on_wounded(b, uid, hp_dmg);
    if b.actors[uid].side == 1 {
        b.p_dmg += hp_dmg + arm_loss;
    } else {
        b.e_dmg += hp_dmg + arm_loss;
    }
    if b.actors[uid].hp <= 0 {
        try_ghost_reform(&mut b.actors[uid]);
        if b.actors[uid].hp <= 0 && (b.actors[uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[uid].unlife_used == 0 {
            b.actors[uid].unlife_used = 1;
            if b.actors[uid].is_uc_deathless() {
                b.actors[uid].set_uc_pool_pct(0.30);
            } else {
                b.actors[uid].hp = ((b.actors[uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
            }
        } else if trigger_nine_lives_if_eligible(b, uid) {
        } else if try_uc_rise_from_bones(b, uid) {
        } else if try_uc_deferred_death(b, uid) {
        }
        let saved_by_share = if b.actors[uid].hp <= 0 {
            try_command_link_share_death(b, uid, hp_dmg)
        } else {
            false
        };
        if b.actors[uid].hp <= 0 {
            on_actor_killed(b, None, uid, false);
        } else if hp_dmg > 0 && !saved_by_share {
            check_command_link_pain_trigger(b, uid, false);
        }
    } else if hp_dmg > 0 {
        check_command_link_pain_trigger(b, uid, false);
    }
    super::mount::settle(b, uid);
}

/// `fire_mortar_skill.onImpact`: the marked tile and the ring around it are hit, friend and foe.
pub(super) fn land_shell(b: &mut FlatBattleState, mortar: usize) {
    let mark = std::mem::replace(&mut b.actors[mortar].mortar_target_tile, -1);
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_add(1);
    for i in 0..b.n_actors {
        let o = &b.actors[i];
        if !o.alive_on_map() || o.is_airborne() || o.is_immobile_mortar() || b.map.tile_dist(mark, o.tile) > 1 {
            continue;
        }
        try_apply_shellshocked(b, i);
        let blast = b.rng.randint(20, 40) as f32;
        let o = &mut b.actors[i];
        let worn = o.body_arm.min((blast * 0.7) as i16);
        o.body_arm -= worn;
        let mut hurt = (blast * 0.2 - f32::from(o.body_arm) * 0.1).max(0.0);
        if o.body_arm <= 0 {
            hurt += (blast * 0.8 - f32::from(worn)).max(0.0);
        }
        apply_unowned_damage(b, i, hurt.round() as i16);
    }
    b.death_burst_defer_depth = b.death_burst_defer_depth.saturating_sub(1);
    if b.death_burst_defer_depth == 0 {
        flush_pending_death_bursts(b);
    }
}
