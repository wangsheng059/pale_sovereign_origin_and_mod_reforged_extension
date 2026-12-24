//! Undead ascension talents, undead traits, soulbound perks and the saints' perks in battle.
//!
//! Mirrors `pale_tier_attack_effect`, `pale_ranged_talent`, `pale_tier_status`, `tier_combat.nut`,
//! `pale_undead_trait`, `pale_sb_perk`, `perk_bgp_arena_veteran` and the two undying saints.

use super::death::tier_stagger;
use super::mount::fire_chance;
use super::morale::{check_morale_dir, low_morale};
use super::profile::AttackProfile;
use crate::state::*;

fn below_steady(a: &FlatActor) -> u8 {
    if a.morale == MORALE_IGNORE { 0 } else { (MORALE_STEADY - a.morale).max(0) as u8 }
}

impl FlatActor {
    /// Damage of the feast, the barrow lord and the grave chant as they stand now.
    pub(crate) fn standing_talent_mult(&self) -> f32 {
        self.talents.standing_damage_mult(self.hp, self.hp_max, below_steady(self))
    }
}

fn adjacent(b: &FlatBattleState, uid: usize) -> impl Iterator<Item = &FlatActor> {
    let tile = b.actors[uid].tile;
    let around = if tile >= 0 { b.map.neighbors[tile as usize] } else { [-1; 6] };
    around.into_iter().filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0)
        .map(|t| &b.actors[b.occ_actor[t as usize] as usize])
        .filter(|a| a.alive())
}

fn is_wounded(t: &FlatActor) -> bool {
    t.bleed_stacks > 0 || t.injury_count > 0
}

fn is_poisoned(t: &FlatActor) -> bool {
    t.undead_poison_turns > 0 || t.poison_turns > 0 || t.spider_poison_turns > 0
        || t.effects & (EFF_UNDEAD_POISON | EFF_POISONED) != 0 || t.effects2 & EFF2_SPIDER_POISON != 0
}

fn locks_soul(b: &FlatBattleState, a: &FlatActor, t: &FlatActor) -> bool {
    a.talents.has(Talent::SoulfireLock) && a.side != t.side
        && (t.weaken_turns > 0 || t.curse_turns > 0 || t.effects & EFF_CURSED != 0 || b.map.tile_dist(a.tile, t.tile) > 4)
}

/// `DamageTotalMult` of an attack.
pub(super) fn attack_mult(b: &FlatBattleState, a: &FlatActor, t: &FlatActor, prof: &AttackProfile) -> f32 {
    let mut mult = a.standing_talent_mult();
    let own = &a.talents;
    if !own.any() {
        return mult;
    }
    if own.has(Talent::Grudge) && a.hp_pct() < 0.5 { mult *= 1.15; }
    if own.has(Talent::FlawGaze) && low_morale(t) { mult *= 1.15; }
    if locks_soul(b, a, t) { mult *= 1.25; }
    if prof.is_ranged {
        if own.has(Talent::HollowWatch) && b.map.tile_dist(a.tile, t.tile) >= 5 { mult *= 1.10; }
        if own.has(Talent::VenomBodkin) && is_poisoned(t) { mult *= 1.10; }
        if own.has(Talent::FixedShot) && a.tiles_moved == 0 { mult *= 1.15; }
    } else {
        if own.has(Talent::ColdEdge) { mult *= 1.05; }
        if own.has(Talent::SlaughterInstinct) && t.hp_pct() < 0.75 { mult *= 1.10; }
        if own.has(Talent::CrimsonAristocrat) && is_wounded(t) { mult *= 1.10; }
    }
    mult
}

/// `DamageArmorMult` of an attack.
pub(super) fn armor_mult(a: &FlatActor, prof: &AttackProfile) -> f32 {
    let own = &a.talents;
    match prof.is_ranged {
        true if own.has(Talent::ArmorShattering) => 1.5,
        false if own.has(Talent::ArmorBreaker) => 1.15,
        false if own.has(Talent::IronSinew) => 1.10,
        _ => 1.0,
    }
}

/// `DamageDirectAdd` of an attack.
pub(super) fn direct_bonus(a: &FlatActor, prof: &AttackProfile) -> f32 {
    let bonus = |talent, value| if a.talents.has(talent) { value } else { 0.0 };
    if prof.is_ranged {
        bonus(Talent::BonePiercing, 0.20) + bonus(Talent::SlitAim, 0.08)
    } else {
        bonus(Talent::ColdEdge, 0.10) + bonus(Talent::ArmorBreaker, 0.05)
    }
}

/// Skill gained against this target, before the skill multiplier.
pub(super) fn skill_bonus(b: &FlatBattleState, a: &FlatActor, t: &FlatActor, prof: &AttackProfile) -> f32 {
    let own = &a.talents;
    let mut bonus = 0.0;
    if !own.any() {
        return bonus;
    }
    if prof.is_ranged {
        if own.has(Talent::HollowWatch) && b.map.tile_dist(a.tile, t.tile) >= 5 { bonus += 5.0; }
        if own.has(Talent::FixedShot) && a.tiles_moved == 0 { bonus += 10.0 / a.skill_factor(false); }
    } else {
        if own.has(Talent::SlaughterInstinct) && t.hp_pct() < 0.75 { bonus += 6.0; }
        if own.has(Talent::CrimsonAristocrat) && is_wounded(t) { bonus += 6.0; }
    }
    bonus
}

/// Extra chance to hit the head.
pub(super) fn head_bonus(b: &FlatBattleState, atk: usize, tgt: usize) -> i32 {
    if locks_soul(b, &b.actors[atk], &b.actors[tgt]) { 25 } else { 0 }
}

/// Melee defense against an attack.
pub(super) fn guard_bonus(b: &FlatBattleState, uid: usize) -> f32 {
    let a = &b.actors[uid];
    if !a.talents.has(Talent::ArenaVeteran) {
        return 0.0;
    }
    4.0 * adjacent(b, uid).filter(|o| o.side != a.side).count() as f32
}

/// `DamageReceivedTotalMult` of the target's traits for one hit.
pub(super) fn received_mult(t: &FlatActor, prof: &AttackProfile, is_head: bool) -> f32 {
    let own = &t.talents;
    if !own.any() {
        return 1.0;
    }
    let types = prof.dmg_meta & (SDMG_CUTTING | SDMG_BLUNT | SDMG_PIERCING);
    let share = |of: u8| (types & of).count_ones() as f32 / types.count_ones().max(1) as f32 * (1.0 - fire_chance(prof));
    let part = |of: u8, mult: f32| 1.0 + share(of) * (mult - 1.0);
    let mut mult = 1.0;
    if is_head {
        if own.has(Talent::HollowSkull) { mult *= 0.75; }
        if own.has(Talent::LooseSkull) { mult *= 1.15; }
    } else if own.has(Talent::CrackedRibs) {
        mult *= 1.10;
    }
    if own.has(Talent::FrailBone) { mult *= part(SDMG_BLUNT, 1.10); }
    if own.has(Talent::SeepingIchor) { mult *= part(SDMG_CUTTING | SDMG_PIERCING, 1.10); }
    if own.has(Talent::CharredCrust) {
        mult *= if prof.is_flames() || prof.is_handgonne { 0.65 } else { part(SDMG_CUTTING, 0.90) };
    }
    if own.has(Talent::BeaconMist) && !prof.is_ranged { mult *= 1.10; }
    mult
}

/// `BodyDamageMult` of a head hit as the target's skull takes it.
pub(super) fn skull_mult(t: &FlatActor, mult: f32) -> f32 {
    let kept = if t.talents.has(Talent::ThickHide) { 0.75 } else if t.talents.has(Talent::ImperialAegis) { 0.70 } else { 1.0 };
    if mult > 1.0 { 1.0 + (mult - 1.0) * kept } else { mult }
}

/// `eternal_legion`: less damage of any kind with allied undead around.
pub(super) fn legion_mult(b: &FlatBattleState, uid: usize) -> f32 {
    let a = &b.actors[uid];
    if !a.talents.has(Talent::EternalLegion) {
        return 1.0;
    }
    let legion = adjacent(b, uid).filter(|o| o.side == a.side && o.is_undead()).count().min(4);
    1.0 - 0.08 * legion as f32
}

/// The undying saints' resolve turned into protection. Their mounts get none of it.
pub(super) fn faith_mult(t: &FlatActor) -> f32 {
    let (per_point, most) = if t.talents.has(Talent::UndyingSaint) {
        (0.0015, 0.8)
    } else if t.talents.has(Talent::CrusaderSaint) {
        (0.001, 0.2)
    } else {
        return 1.0;
    };
    1.0 - (t.effective_bravery_with_delta(0.0).floor() * per_point).clamp(0.0, most)
}

/// `tryCheatDeath` of the undying saints.
pub(super) fn cheat_death(b: &mut FlatBattleState, uid: usize) -> bool {
    let round = b.round;
    let a = &mut b.actors[uid];
    let player = a.talents.has(Talent::UndyingSaint);
    if a.hp > 0 || a.talents.saint_spent || !player && !a.talents.has(Talent::CrusaderSaint) {
        return false;
    }
    a.talents.saint_spent = true;
    a.talents.frenzy_until = if player { round + 1 } else { 1 };
    a.hp = 1;
    true
}

fn tire(a: &mut FlatActor, fatigue: i16) {
    if a.uses_fatigue() {
        a.fat = (a.fat + fatigue).min(a.fat_max);
    }
}

fn mend(a: &mut FlatActor, hp: i16) {
    if a.hp > 0 {
        a.hp = (a.hp + hp).min(a.hp_max);
    }
}

/// `onDamageReceived` of the target, then `onTargetHit` of the attacker.
pub(super) fn after_hit(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, hp_dmg: i32) {
    let (own, theirs) = (b.actors[atk].talents, b.actors[tgt].talents);
    if !own.any() && !theirs.any() {
        return;
    }
    let melee = !prof.is_ranged;
    if theirs.has(Talent::ToxicFlesh) && hp_dmg > 0 && !b.actors[atk].is_undead()
        && b.map.tile_dist(b.actors[atk].tile, b.actors[tgt].tile) <= 1
    {
        tire(&mut b.actors[atk], 5);
    }
    if own.has(Talent::Gnawing) && melee {
        mend(&mut b.actors[atk], 5);
    }
    if own.has(Talent::BloodThirst) && hp_dmg >= 1 {
        mend(&mut b.actors[atk], ((hp_dmg * 35 / 100).max(1)) as i16);
    }
    if !b.actors[tgt].alive() || b.actors[tgt].hp <= 0 {
        return;
    }
    if own.has(Talent::BlindingHex) {
        b.actors[tgt].soul.blind_turns = 1;
    }
    if b.actors[tgt].side == b.actors[atk].side {
        return;
    }
    let weapon = prof.dmg_meta & SDMG_KNOWN == 0 || prof.dmg_meta & SDMG_IS_WEAPON != 0;
    let lucky = own.has(Talent::VenomBodkin) && (b.expected_afterstate_mode || b.rng.randint(1, 100) <= 50);
    let t = &mut b.actors[tgt];
    let living = !t.is_undead();
    if own.has(Talent::GraveBlade) {
        t.effects |= EFF_PALE_GRAVE_BLADE;
        t.talents.grave_blade = 2;
    }
    if own.has(Talent::BoneBreak) && weapon && melee {
        if t.talents.bone_break == 0 {
            t.add_flat_defense(-5, 0);
        }
        t.talents.bone_break = 2;
    }
    if own.has(Talent::FrostMarrow) && melee && living {
        tire(t, 6);
    }
    if lucky && !melee && hp_dmg >= 6 && living && t.perks2 & PERK2_IMM_POISON == 0
        && t.undead_poison_turns == 0 && t.effects & EFF_UNDEAD_POISON == 0
    {
        t.undead_poison_turns = 2;
        t.effects |= EFF_UNDEAD_POISON;
    }
    if own.has(Talent::ArmorShattering) && weapon && !melee {
        tier_stagger(b, tgt);
    }
    if own.has(Talent::DreadFlute) && melee && living && b.actors[tgt].morale != MORALE_IGNORE {
        check_morale_dir(b, tgt, -1, -5);
    }
}

/// `onMissed` of the target.
pub(super) fn after_miss(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile) {
    if b.actors[tgt].talents.has(Talent::IceShroud) && !prof.is_ranged && !b.actors[atk].is_undead()
        && b.map.tile_dist(b.actors[atk].tile, b.actors[tgt].tile) <= 2
    {
        tire(&mut b.actors[atk], 6);
    }
}

/// `onTargetKilled`.
pub(super) fn after_kill(b: &mut FlatBattleState, killer: usize, hostile: bool) {
    let round = b.round;
    let a = &mut b.actors[killer];
    if hostile && a.talents.has(Talent::ChainSlash) && a.talents.slash_round != round {
        a.talents.slash_round = round;
        a.ap = (a.ap + 4).min(a.dynamic_ap_max());
    }
    if hostile && a.talents.has(Talent::BarrowFrostbite) && a.uses_fatigue() {
        a.fat = (a.fat - 8).max(0);
    }
    if a.talents.has(Talent::BloodFeast) {
        a.talents.feast = a.talents.feast.saturating_add(1);
        a.add_init_base(20);
    }
}

pub(super) fn turn_start(b: &mut FlatBattleState, uid: usize) {
    let (side, tile, own) = (b.actors[uid].side, b.actors[uid].tile, b.actors[uid].talents);
    if own.has(Talent::BarrowLord) {
        mend(&mut b.actors[uid], 25);
    }
    let (hex, chant) = (own.has(Talent::HexDomain), own.has(Talent::BarrowChant));
    if hex || chant {
        for foe in 0..b.n_actors {
            if b.actors[foe].side == side || !b.actors[foe].alive_on_map() || b.map.tile_dist(tile, b.actors[foe].tile) > 3 {
                continue;
            }
            let t = &mut b.actors[foe];
            if hex {
                if t.talents.hex_domain == 0 { t.brav -= 10; }
                t.talents.hex_domain = 1;
            }
            if chant {
                t.talents.chant = 1;
            }
        }
    }
    if adjacent(b, uid).any(|o| o.side != side && o.talents.has(Talent::Stench)) {
        let a = &mut b.actors[uid];
        tire(a, 8);
        if a.talents.stench == 0 { a.brav -= 5; }
        a.talents.stench = 1;
    }
}

pub(super) fn turn_end(a: &mut FlatActor, round: u16) {
    let ends = |turns: &mut u8| {
        let was = *turns;
        *turns = was.saturating_sub(1);
        was == 1
    };
    if ends(&mut a.talents.grave_blade) { a.effects &= !EFF_PALE_GRAVE_BLADE; }
    if ends(&mut a.talents.bone_break) { a.add_flat_defense(5, 0); }
    if ends(&mut a.talents.stench) { a.brav += 5; }
    if ends(&mut a.talents.hex_domain) { a.brav += 10; }
    ends(&mut a.talents.chant);
    if a.talents.frenzy_until > 0 && round >= a.talents.frenzy_until {
        a.talents.frenzy_until = 0;
    }
}
