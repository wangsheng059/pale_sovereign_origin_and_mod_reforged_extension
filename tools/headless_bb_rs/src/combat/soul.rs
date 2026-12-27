//! Champion soul traits (`pale_pet_trait.nut`), crusader auras, desecrated weapons and marked prey.

use super::morale::{check_mental, low_morale};
use super::profile::AttackProfile;
use super::talents;
use crate::state::*;

/// `S.isChief || S.isChampionActor || S.isFriendlyUndead`: the undead of the player and of his animals.
fn hunts_prey(a: &FlatActor) -> bool {
    a.is_chief() || a.is_pale_exclusive_champion()
        || a.side == 0 && a.faction <= 2 && (a.is_undead() || a.is_pale_undead_actor())
}

/// `effects.pale_prey`.
pub(super) fn is_marked_prey(target: &FlatActor) -> bool {
    target.prey_turns > 0 || target.effects & EFF_PALE_PREY != 0
}

pub(super) fn is_prey_for(a: &FlatActor, target: &FlatActor) -> bool {
    is_marked_prey(target) && a.side != target.side && hunts_prey(a)
}

/// `hasNegativeEffectOnTarget` of the bounty hunter soul.
pub(super) fn poisoned(t: &FlatActor) -> bool {
    t.poison_turns > 0 || t.spider_poison_turns > 0 || t.soul.venom > 0 || t.soul.paralysis > 0
        || t.effects & EFF_POISONED != 0 || t.effects2 & EFF2_SPIDER_POISON != 0
}

fn sky_target(t: &FlatActor) -> bool {
    t.is_airborne() || t.is_rooted() || t.soul.injured
}

pub(super) fn soul_accuracy(a: &FlatActor, t: &FlatActor) -> i32 {
    let hunter = a.soul.has(SOUL_SKY_HUNTER) && sky_target(t);
    let wing = a.soul.has(SOUL_ROYAL_PEGASUS) && (t.stagger_turns > 0 || t.effects & EFF_STAGGERED != 0 || low_morale(t));
    i32::from(hunter) * 10 + i32::from(wing) * 8
}

pub(super) fn has_negative_effect(t: &FlatActor) -> bool {
    low_morale(t) || poisoned(t) || t.soul.swarm > 0 || t.soul.talon > 0 || t.soul.totem_hex > 0
        || t.crus_indicted_turns > 0
        || t.curse_turns > 0
        || t.soul.blind_turns > 0
        || t.bleed_stacks > 0
        || t.poison_turns > 0
        || t.spider_poison_turns > 0
        || t.daze_turns > 0
        || t.rf_dazed_turns > 0
        || t.stagger_turns > 0
        || t.is_stunned()
        || t.is_rooted()
        || t.overwhelm_stacks > 0
        || t.effects & (EFF_CRUS_INDICTED | EFF_CURSED | EFF_POISONED | EFF_DAZED | EFF_STAGGERED) != 0
        || t.effects2 & EFF2_SPIDER_POISON != 0
}

fn below_half(a: &FlatActor) -> bool {
    i32::from(a.hp) * 2 < i32::from(a.hp_max)
}

/// `DamageTotalMult` / `MeleeDamageMult` factors that depend on the current battle state.
pub(super) fn soul_attack_mult(a: &FlatActor, target: &FlatActor, profile: &AttackProfile) -> f32 {
    let mut mult = 1.0;
    if is_prey_for(a, target) {
        mult *= 1.20;
    }
    if a.crusader_aura_tier > 0 && target.is_crusader_undead_target() {
        mult *= if a.crusader_aura_tier == 4 { 1.15 } else { 1.10 };
    }
    if a.soul.desecrated_weapon && target.effects2 & EFF2_CONSECRATED_CORPSE != 0
        && (profile.dmg_meta & SDMG_KNOWN == 0 || profile.dmg_meta & SDMG_IS_WEAPON != 0)
    {
        mult *= 1.20;
    }
    let s = &a.soul;
    if s.has(SOUL_CHOSEN) && !profile.is_ranged { mult *= s.chosen_mult(a.hp, a.hp_max); }
    if s.has(SOUL_HUNTER) && has_negative_effect(target) { mult *= 1.15; }
    if s.has(SOUL_DAVKUL) { mult *= s.kills_mult(); }
    if s.has(SOUL_DARK_PRIOR) && (low_morale(target) || below_half(target)) { mult *= 1.15; }
    if s.has(SOUL_EXECUTIONER) && below_half(target) { mult *= 1.15; }
    if s.has(SOUL_GRYPHON) && below_half(target) { mult *= 1.15; }
    if s.has(SOUL_SKY_HUNTER) && sky_target(target) { mult *= 1.15; }
    if s.has(SOUL_COURT) && poisoned(target) { mult *= 1.12; }
    if s.has(SOUL_SOUTHERN_GOLD) && (target.soul.eagle_mark || target.soul.talon > 0 || target.soul.burning || poisoned(target)) { mult *= 1.15; }
    mult *= 1.0 + s.steps_bonus();
    if s.totem_on { mult *= 1.08; }
    if s.totem_hex > 0 { mult *= 0.90; }
    mult
}

/// Damage the defender's soul shaves off this hit.
pub(super) fn soul_received_mult(b: &FlatBattleState, target: usize, attacker: usize) -> f32 {
    let t = &b.actors[target];
    let mut aura = talents::legion_mult(b, target) * talents::company_mult(t);
    if t.crusader_aura_tier == 4 {
        aura *= 0.95;
    }
    if t.soul.cleric_on {
        aura *= 0.95;
    }
    if attacker == target {
        return aura;
    }
    if t.soul.has(SOUL_PALADIN) && t.soul.first_hit_round != b.round { aura *= 0.85; }
    if t.soul.has(SOUL_IRONBREAKER) && b.round <= 2 { aura *= 0.85; }
    if t.soul.has(SOUL_GUARD) && guard_ready(b, target, attacker) { aura *= 0.5; }
    aura
}

fn guard_ready(b: &FlatBattleState, target: usize, attacker: usize) -> bool {
    let t = &b.actors[target];
    !t.soul.intercepted && b.actors[attacker].side != t.side && b.actors[..b.n_actors].iter()
        .any(|c| c.is_chief() && c.side == t.side && c.alive_on_map() && b.map.tile_dist(c.tile, t.tile) == 1)
}

pub(super) fn heal_share(a: &mut FlatActor, share: f32) {
    if a.hp > 0 {
        let amount = ((f32::from(a.hp_max) * share) + 1e-4).floor().max(1.0) as i16;
        a.hp = (a.hp + amount).min(a.hp_max);
    }
}

/// Runs before the damage is applied: spends one-shot protections. `soul_received_mult` was already used.
pub(super) fn spend_soul_protection(b: &mut FlatBattleState, target: usize, attacker: usize) {
    if b.actors[target].soul.has(SOUL_GUARD) && guard_ready(b, target, attacker) {
        b.actors[target].soul.intercepted = true;
    }
}

/// `onDamageReceived` of both sides, then `onTargetHit` of the attacker.
pub(super) fn after_soul_hit(b: &mut FlatBattleState, attacker: usize, target: usize, profile: &AttackProfile, is_head: bool, hp_dmg: i32) {
    talents::after_hit(b, attacker, target, profile, hp_dmg);
    super::beasts::after_blow(b, attacker, target, profile, hp_dmg);
    super::doubles::champion_hit(b, attacker, target, hp_dmg);
    super::doubles::after_hit(b, attacker, target, profile, is_head);
    if b.actors[target].soul.has(SOUL_PALADIN) {
        b.actors[target].soul.first_hit_round = b.round;
    }
    if b.actors[target].soul.has(SOUL_BANSHEE) && !profile.is_ranged && b.actors[attacker].alive() {
        check_mental(b, attacker, -1, -10);
    }
    if b.actors[attacker].flags2 & FL2_IS_ORC_BERSERKER != 0 {
        b.actors[attacker].add_rage(2);
    }
    let alive = b.actors[target].alive();
    let s = b.actors[attacker].soul;
    if s.has(SOUL_BLOODTHIRST) && hp_dmg > 0 && b.actors[attacker].alive() {
        let a = &mut b.actors[attacker];
        a.hp = (a.hp + ((hp_dmg / 4).max(1)) as i16).min(a.hp_max);
    }
    if alive && s.has(SOUL_PRIEST) { b.actors[target].soul.blind_turns = 1; }
    if alive && hp_dmg > 0 {
        for id in [SOUL_DAVKUL, SOUL_BANSHEE, SOUL_GRYPHON] {
            if s.has(id) && (id != SOUL_GRYPHON || !profile.is_ranged) { check_mental(b, target, -1, -10); }
        }
    }
    if s.has(SOUL_IRONBREAKER) && !profile.is_ranged && alive {
        let t = &mut b.actors[target];
        let armor = if is_head { &mut t.head_arm } else { &mut t.body_arm };
        if *armor > 0 { *armor = (*armor - (*armor / 10).clamp(1, 30)).max(0); }
    }
    if b.actors[attacker].side == b.actors[target].side { return; }
    trigger_swarm(b, attacker, target);
    if !profile.is_ranged && alive { trigger_swarm(b, target, attacker); }
    if !alive { return; }
    let t = &mut b.actors[target];
    if !t.is_undead() && t.perks2 & PERK2_IMM_POISON == 0 {
        if s.has(SOUL_WYVERN) && !profile.is_ranged && hp_dmg > 0 {
            if t.soul.venom == 0 { t.add_init_base(-10); }
            t.soul.venom = t.soul.venom.max(2);
            t.soul.venom_damage = t.soul.venom_damage.max(10);
        }
        if s.has(SOUL_COURT) && b.rng.randint(1, 100) <= 40 {
            if t.soul.paralysis == 0 {
                t.add_init_base(-10);
                t.ap_max = (t.ap_max - 1).max(0);
                t.ap = t.ap.min(t.dynamic_ap_max());
            }
            t.soul.paralysis = 2;
        }
    }
    if s.has(SOUL_TOTEM) {
        if t.soul.totem_hex == 0 { t.add_flat_defense(-8, -8); }
        t.soul.totem_hex = 1;
    }
    if s.has(SOUL_EAGLE) {
        if t.soul.talon == 0 { t.add_flat_skill(-10, 0); t.add_flat_defense(0, -10); t.add_init_base(-15); }
        t.soul.talon = 1;
    }
}

fn trigger_swarm(b: &mut FlatBattleState, source: usize, center: usize) {
    let s = b.actors[source].soul;
    if !s.has(SOUL_ARCH_SHAMAN) || s.swarm_spent || !b.actors[source].alive() { return; }
    b.actors[source].soul.swarm_spent = true;
    let tile = b.actors[center].tile;
    let side = b.actors[source].side;
    if tile < 0 { return; }
    for t in &mut b.actors[..b.n_actors] {
        if !t.alive_on_map() || t.side == side || t.is_undead() || b.map.tile_dist(tile, t.tile) > 1 { continue; }
        if t.soul.swarm == 0 { t.add_flat_skill(-10, -10); t.add_init_base(-15); }
        t.soul.swarm = 1;
    }
}

pub(super) fn expire_effects(a: &mut FlatActor) {
    if a.soul.venom == 1 { a.add_init_base(10); }
    a.soul.venom = a.soul.venom.saturating_sub(1);
    if a.soul.totem_hex == 1 { a.add_flat_defense(8,8); }
    if a.soul.talon == 1 { a.add_flat_skill(10,0); a.add_flat_defense(0,10); a.add_init_base(15); }
    if a.soul.swarm == 1 { a.add_flat_skill(10,10); a.add_init_base(15); }
    if a.soul.paralysis == 1 { a.add_init_base(10); a.ap_max += 1; }
    a.soul.paralysis = a.soul.paralysis.saturating_sub(1);
    a.soul.totem_hex = 0;
    a.soul.talon = 0;
    a.soul.swarm = 0;
}

/// `onTargetKilled`.
pub(super) fn on_soul_kill(a: &mut FlatActor) {
    if a.soul.has(SOUL_WARLORD) { a.ap = (a.ap + 3).min(a.dynamic_ap_max()); }
    if a.soul.has(SOUL_GHOUL) { heal_share(a, 0.20); }
    if a.soul.has(SOUL_DAVKUL) { a.soul.kills = (a.soul.kills + 1).min(4); }
    if a.soul.has(SOUL_ROYAL_GRYPHON) {
        if a.mount.riding { a.mount.fat = (a.mount.fat - 10).max(0); }
        else { a.fat = (a.fat - 10).max(0); }
    }
    if a.soul.has(SOUL_SOUTHERN_GOLD) && !a.soul.first_kill_ap_spent {
        a.soul.first_kill_ap_spent = true;
        a.ap = (a.ap + 2).min(a.dynamic_ap_max());
    }
}

pub(super) fn on_soul_turn_start(b: &mut FlatBattleState, uid: usize) {
    talents::turn_start(b, uid);
    let a = &mut b.actors[uid];
    if a.soul.has(SOUL_UNHOLD) { heal_share(a, 0.10); }
    if a.soul.has(SOUL_DARK_PRIOR) { heal_share(a, 0.05); }
    if a.soul.stride_round != b.round {
        a.soul.stride_round = b.round;
        a.soul.strides = 0;
    }
    b.sync_aura_receivers(uid);
}
