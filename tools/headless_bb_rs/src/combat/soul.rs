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
fn has_negative_effect(t: &FlatActor) -> bool {
    low_morale(t)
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
    match a.soul.species {
        SOUL_CHOSEN if !profile.is_ranged => mult *= a.soul.chosen_mult(a.hp, a.hp_max),
        SOUL_HUNTER if has_negative_effect(target) => mult *= 1.15,
        SOUL_DAVKUL => mult *= a.soul.kills_mult(),
        SOUL_DARK_PRIOR if low_morale(target) || below_half(target) => mult *= 1.15,
        SOUL_EXECUTIONER if below_half(target) => mult *= 1.15,
        _ => {}
    }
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
    aura * match t.soul.species {
        SOUL_PALADIN if t.soul.first_hit_round != b.round => 0.85,
        SOUL_IRONBREAKER if b.round <= 2 => 0.85,
        SOUL_GUARD if guard_ready(b, target, attacker) => 0.5,
        _ => 1.0,
    }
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
    if b.actors[target].soul.species == SOUL_GUARD && guard_ready(b, target, attacker) {
        b.actors[target].soul.intercepted = true;
    }
}

/// `onDamageReceived` of both sides, then `onTargetHit` of the attacker.
pub(super) fn after_soul_hit(b: &mut FlatBattleState, attacker: usize, target: usize, profile: &AttackProfile, is_head: bool, hp_dmg: i32) {
    talents::after_hit(b, attacker, target, profile, hp_dmg);
    super::beasts::after_blow(b, attacker, target, profile, hp_dmg);
    super::doubles::champion_hit(b, attacker, target, hp_dmg);
    super::doubles::after_hit(b, attacker, target, profile, is_head);
    if b.actors[target].soul.species == SOUL_PALADIN {
        b.actors[target].soul.first_hit_round = b.round;
    }
    if b.actors[target].soul.species == SOUL_BANSHEE && !profile.is_ranged && b.actors[attacker].alive() {
        check_mental(b, attacker, -1, -10);
    }
    if b.actors[attacker].flags2 & FL2_IS_ORC_BERSERKER != 0 {
        b.actors[attacker].add_rage(2);
    }
    let alive = b.actors[target].alive();
    match b.actors[attacker].soul.species {
        SOUL_BLOODTHIRST if hp_dmg >= 1 && b.actors[attacker].alive() => {
            let a = &mut b.actors[attacker];
            a.hp = (a.hp + ((hp_dmg / 4).max(1)) as i16).min(a.hp_max);
        }
        SOUL_PRIEST if alive => b.actors[target].soul.blind_turns = 1,
        SOUL_DAVKUL | SOUL_BANSHEE if hp_dmg >= 1 && alive => check_mental(b, target, -1, -10),
        SOUL_IRONBREAKER if !profile.is_ranged && alive => {
            let t = &mut b.actors[target];
            let armor = if is_head { &mut t.head_arm } else { &mut t.body_arm };
            if *armor > 0 {
                *armor = (*armor - (*armor / 10).clamp(1, 30)).max(0);
            }
        }
        _ => {}
    }
}

/// `onTargetKilled`.
pub(super) fn on_soul_kill(a: &mut FlatActor) {
    match a.soul.species {
        SOUL_WARLORD => a.ap = (a.ap + 3).min(a.dynamic_ap_max()),
        SOUL_GHOUL => heal_share(a, 0.20),
        SOUL_DAVKUL => a.soul.kills = (a.soul.kills + 1).min(4),
        _ => {}
    }
}

pub(super) fn on_soul_turn_start(b: &mut FlatBattleState, uid: usize) {
    talents::turn_start(b, uid);
    match b.actors[uid].soul.species {
        SOUL_UNHOLD => heal_share(&mut b.actors[uid], 0.10),
        SOUL_DARK_PRIOR => heal_share(&mut b.actors[uid], 0.05),
        _ => {}
    }
    b.sync_aura_receivers(uid);
}
