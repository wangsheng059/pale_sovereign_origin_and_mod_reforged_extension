//! Direct damage, cover links, fatigue triggers and periodic effects.

use super::ghost::try_ghost_reform;
use super::death::on_actor_killed;
use crate::state::*;

pub fn apply_direct_hp_damage(b: &mut FlatBattleState, attacker: usize, target: usize, damage: i16) {
    if damage <= 0 || !b.actors[target].alive() {
        return;
    }
    let original_hp = b.actors[target].hp;
    let victim = &mut b.actors[target];
    victim.hp = (original_hp - damage).max(0);
    try_ghost_reform(victim);
    if victim.hp == 0 && (victim.perks & PERK_PALE_UNLIFE) != 0 && victim.unlife_used == 0 {
        victim.unlife_used = 1;
        victim.hp = ((i32::from(victim.hp_max) * 30 / 100) as i16).max(1);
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
    }
    let lost_hp = i32::from((original_hp - b.actors[target].hp).max(0));
    if b.actors[attacker].side == 0 {
        b.p_dmg += lost_hp;
    } else {
        b.e_dmg += lost_hp;
    }
    if b.actors[target].hp == 0 {
        on_actor_killed(b, Some(attacker), target, false);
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
    b.actors[uid].effects &= !(EFF_SPRINT | EFF_HOOKED_SHIELD);
    if !keep_gain_ground {
        b.actors[uid].clear_gain_ground_tiles();
    }
}

/// Gen 88 (#25): Nine Lives cheat-death trigger (11..=15 HP, clears bleed/poison, grants +15 MDef/RDef/Brav/Init buff).
#[inline]
pub fn trigger_nine_lives_if_eligible(b: &mut FlatBattleState, uid: usize) -> bool {
    if uid >= b.n_actors {
        return false;
    }
    if b.actors[uid].hp <= 0
        && (b.actors[uid].perks & PERK_NINE_LIVES) != 0
        && b.actors[uid].nine_lives_used == 0
    {
        b.actors[uid].nine_lives_used = 1;
        b.actors[uid].hp = b.rng.randint(11, 15) as i16;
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
        b.actors[uid].hp -= chunk;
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
            break;
        }
        if trigger_nine_lives_if_eligible(b, uid) {
            break;
        }
        if b.actors[uid].hp <= 0 {
            on_actor_killed(b, None, uid, false);
            return false;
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
    let dmg = 5i16 * (stacks_to_tick as i16);
    b.actors[uid].hp -= dmg;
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
    }
    if b.actors[uid].hp <= 0 {
        on_actor_killed(b, None, uid, false);
        return false;
    }
    b.actors[uid].alive()
}

/// Gen 88 (#36): Vanilla `tactical_entity_common.nut::onApplyFire` ground fire damage
/// (`15..=30` reg, `15..=30` arm, `0.10` direct to Body, FatalityChanceMult = 0.0).
pub fn apply_fire_tile_damage(b: &mut FlatBattleState, uid: usize) {
    if uid >= b.n_actors || !b.actors[uid].alive() || b.actors[uid].non_combatant() {
        return;
    }
    if (b.actors[uid].effects2 & EFF2_IMM_FIRE) != 0 {
        return;
    }
    let tile = b.actors[uid].tile;
    if tile < 0 || (tile as usize) >= b.map.n_tiles || b.fire_tile_turns[tile as usize] == 0 {
        return;
    }
    let raw_reg = b.rng.randint(15, 30) as f32;
    let raw_arm = b.rng.randint(15, 30) as f32;
    let tgt = &b.actors[uid];
    let cur_arm = tgt.body_arm as f32;
    let arm_tot = (tgt.body_arm + tgt.head_arm) as f32;
    let mut ob_tot = 1.0f32;
    let mut ob_reg = 1.0f32;
    let mut ob_arm = 1.0f32;
    if (tgt.perks & PERK_BATTLE_FORGED) != 0 {
        ob_arm *= (1.0 - 0.0005 * arm_tot).max(0.0);
    }
    if (tgt.perks & PERK_NIMBLE) != 0 {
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
        if tgt.possess_will > 0 {
            let red = ((tgt.possess_will as f32) * 0.25 - 5.0).clamp(0.0, 30.0) * 0.01;
            ob_tot *= 1.0 - red;
        } else {
            ob_tot *= 0.75;
        }
    }
    let mut recv_tot = tgt.recv_tot * ob_tot;
    if (tgt.effects & EFF_INDOMITABLE) != 0 {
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
    b.actors[uid].body_arm = (b.actors[uid].body_arm as i32 - arm_loss).max(0) as i16;
    if hp_dmg > 0 {
        b.actors[uid].hp -= hp_dmg as i16;
    }
    if b.actors[uid].side == 1 {
        b.p_dmg += hp_dmg + arm_loss;
    } else {
        b.e_dmg += hp_dmg + arm_loss;
    }
    if b.actors[uid].hp <= 0 {
        try_ghost_reform(&mut b.actors[uid]);
        if b.actors[uid].hp <= 0 && (b.actors[uid].perks & PERK_PALE_UNLIFE) != 0 && b.actors[uid].unlife_used == 0 {
            b.actors[uid].unlife_used = 1;
            b.actors[uid].hp = ((b.actors[uid].hp_max as f32) * 0.30).floor().max(1.0) as i16;
        } else if trigger_nine_lives_if_eligible(b, uid) {
        }
        if b.actors[uid].hp <= 0 {
            on_actor_killed(b, None, uid, false);
        }
    }
}
