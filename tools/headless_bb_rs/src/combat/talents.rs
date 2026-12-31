//! Undead ascension talents, undead traits, soulbound perks and the saints' perks in battle.
//!
//! Mirrors `pale_tier_attack_effect`, `pale_ranged_talent`, `pale_tier_status`, `tier_combat.nut`,
//! `pale_undead_trait`, `pale_sb_perk`, `perk_bgp_arena_veteran`, the two undying saints, the crusader monks,
//! the inscriptions and the grave pact, and the perks of duelists, beast masters and ghostlike fighters.

use super::death::tier_stagger;
use super::effects::apply_direct_hp_damage;
use super::mount::fire_chance;
use super::morale::{check_mental, check_morale_dir, check_morale_drop_did_drop, low_morale};
use super::soul::{heal_share, is_marked_prey};
use crate::hex::surrounded_count;
use super::profile::AttackProfile;
use super::veterans;
use crate::state::*;

/// `effects.rf_barrow_chant`: chance of each draugr to turn restless when a shaman dies.
const RESTLESS_CHANCE: i32 = 50;

/// `Const.Combat.InjuryMinDamage`: a wound this deep breaks a necromancer's hold on the one he possesses.
const INJURY_MIN_DAMAGE: i32 = 10;

fn below_steady(a: &FlatActor) -> u8 {
    if a.morale == MORALE_IGNORE { 0 } else { (MORALE_STEADY - a.morale).max(0) as u8 }
}

impl FlatActor {
    /// Damage of the feast, the barrow lord and the grave chant as they stand now.
    pub(crate) fn standing_talent_mult(&self) -> f32 {
        self.talents.standing_damage_mult(self.hp, self.hp_max, below_steady(self))
    }

    /// `MeleeDamageMult` of the penitents and of the shieldless duelist.
    pub(crate) fn standing_melee_mult(&self) -> f32 {
        let own = &self.talents;
        let mut mult = 1.0 + 0.04 * f32::from(own.penance);
        if own.has(Talent::Penitent) && self.hp_pct() < 0.5 { mult *= 1.20; }
        if own.has(Talent::DuelistWrist) && !self.has_shield() { mult *= 1.05; }
        mult
    }

    /// `isDamageEnabled` of `perk.rf_ghostlike`: no weapon or a short one.
    fn haunts(&self) -> bool {
        self.talents.has(Talent::Ghostlike) && !self.is_ranged() && self.wep_reach <= 4
    }
}

fn bit(target: &FlatActor) -> u64 {
    1 << target.uid.min(63)
}

fn resonates(b: &FlatBattleState, a: &FlatActor, t: &FlatActor) -> bool {
    a.talents.has(Talent::InscribedResonance) && a.talents.resonance_round != b.round && is_marked_prey(t)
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

/// `effects.rf_barrow_chant_debuff`: 15% less damage per step below Confident. The script makes no exception for those
/// without morale, who count as one step above it.
fn chant_mult(b: &FlatBattleState, a: &FlatActor) -> f32 {
    if b.is_chanted(a.side) { (1.0 - 0.15 * f32::from(MORALE_CONFIDENT - a.morale)).max(0.0) } else { 1.0 }
}

/// `DamageTotalMult` of an attack.
pub(super) fn attack_mult(b: &FlatBattleState, a: &FlatActor, t: &FlatActor, prof: &AttackProfile) -> f32 {
    let mut mult = a.standing_talent_mult() * chant_mult(b, a);
    let own = &a.talents;
    if !prof.is_ranged {
        mult *= a.standing_melee_mult();
    }
    if !own.any() {
        return mult;
    }
    if own.has(Talent::SanctumAvenger) && t.effects2 & EFF2_CONSECRATED_CORPSE != 0 { mult *= 1.10; }
    if own.has(Talent::ChainHold) && t.is_chief() { mult *= 0.80; }
    if own.has(Talent::OneStrike) && own.met & bit(t) == 0 { mult *= if t.is_turn_done == 0 { 1.5 } else { 1.3 }; }
    if own.has(Talent::SwordSaint) && low_morale(t) { mult *= 1.2; }
    if own.haunted & bit(t) != 0 && a.haunts() { mult *= 1.25; }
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
    if prof.is_ranged {
        return if own.has(Talent::ArmorShattering) { 1.5 } else { 1.0 };
    }
    let mut mult = if own.has(Talent::PlateBreaker) { 1.2 } else { 1.0 };
    if own.has(Talent::ArmorBreaker) { mult *= 1.15; }
    if own.has(Talent::IronSinew) { mult *= 1.10; }
    mult
}

/// `DamageDirectAdd` of an attack.
pub(super) fn direct_bonus(b: &FlatBattleState, a: &FlatActor, t: &FlatActor, prof: &AttackProfile) -> f32 {
    let own = &a.talents;
    let bonus = |on: bool, value: f32| if on { value } else { 0.0 };
    let edge = own.has(Talent::InscribedEdge) && (is_marked_prey(t) || i32::from(t.hp) * 2 <= i32::from(t.hp_max));
    veterans::direct_bonus(a, t, prof) + bonus(resonates(b, a, t), 0.15) + bonus(edge, 0.15) + bonus(own.haunted & bit(t) != 0 && a.haunts(), 0.20)
        + if prof.is_ranged {
            bonus(own.has(Talent::BonePiercing), 0.20) + bonus(own.has(Talent::SlitAim), 0.08)
        } else {
            bonus(own.has(Talent::ColdEdge), 0.10) + bonus(own.has(Talent::ArmorBreaker), 0.05) + 0.03 * f32::from(own.penance)
        }
}

/// Skill gained against this target, before the skill multiplier.
pub(super) fn skill_bonus(b: &FlatBattleState, a: &FlatActor, t: &FlatActor, prof: &AttackProfile) -> f32 {
    let own = &a.talents;
    let mut bonus = 0.0;
    if !own.any() {
        return bonus;
    }
    if resonates(b, a, t) { bonus += 15.0; }
    if own.has(Talent::SwordSaint) && !prof.is_ranged && a.flags2 & FL2_HAS_SWORD_WEP != 0 && t.has_shield()
        && (prof.dmg_meta & SDMG_KNOWN == 0 || prof.dmg_meta & SDMG_IS_WEAPON != 0)
    {
        // The shield counts for nothing and its wall for half.
        let shield = t.shield_item_defense().0;
        bonus += shield + if t.effects & EFF_SHIELDWALL != 0 { (shield * 0.5).floor() } else { 0.0 };
    }
    if prof.is_ranged {
        if own.has(Talent::HollowWatch) && b.map.tile_dist(a.tile, t.tile) >= 5 { bonus += 5.0; }
        if own.has(Talent::FixedShot) && a.tiles_moved == 0 { bonus += 10.0 / a.skill_factor(false); }
    } else {
        bonus += own.drive.insight(t.uid.into());
        // The two-handed, or a free second hand.
        if own.has(Talent::OathWrath) && a.pri_is_wep != 0 && !a.is_ranged() && (a.is_2h() || !a.has_offhand()) { bonus += 15.0; }
        if own.has(Talent::SlaughterInstinct) && t.hp_pct() < 0.75 { bonus += 6.0; }
        if own.has(Talent::CrimsonAristocrat) && is_wounded(t) { bonus += 6.0; }
    }
    bonus
}

/// Extra chance to hit the head.
pub(super) fn head_bonus(b: &FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile) -> i32 {
    veterans::head_bonus(b, atk, tgt, prof) + if locks_soul(b, &b.actors[atk], &b.actors[tgt]) { 25 } else { 0 }
}

/// Melee defense against an attack.
pub(super) fn guard_bonus(b: &FlatBattleState, uid: usize, attacker: usize) -> f32 {
    let a = &b.actors[uid];
    let insight = a.talents.drive.insight(attacker);
    if !a.talents.has(Talent::ArenaVeteran) {
        return insight;
    }
    insight + 4.0 * adjacent(b, uid).filter(|o| o.side != a.side).count() as f32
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
        if own.has(Talent::EternalHelm) { mult *= 0.85; }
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

/// `DamageReceivedTotalMult` of penance, feral rage, sanctuary and shared hatred, for damage of any kind.
pub(super) fn company_mult(a: &FlatActor) -> f32 {
    a.talents.stacks_received() * a.talents.posture.received_mult() * if a.talents.posture.paired { 0.8 } else { 1.0 }
}

/// `DamageReceivedRegularMult` while the grave pact's champion or a linked soul takes his share.
pub(super) fn pact_mult(a: &FlatActor) -> f32 {
    let posture = &a.talents.posture;
    let pact = if posture.warded { 0.65 } else { 1.0 };
    pact * if posture.linked { 0.6 } else { 1.0 }
}

/// Whether a wound of `hp_dmg` shakes its victim (`trait.pale_crusader_monk_stoic`).
pub(super) fn feels_wound(a: &FlatActor, hp_dmg: i32) -> bool {
    !a.talents.has(Talent::Stoic) || hp_dmg >= (i32::from(a.hp_max) / 4).max(15)
}

/// `onDamageReceived` with lost hitpoints that no blow took.
pub(super) fn on_wounded(b: &mut FlatBattleState, uid: usize, hp_dmg: i32) {
    if hp_dmg > 0 {
        let skill_use = b.skill_exec_seq;
        veterans::on_hurt(&mut b.actors[uid], skill_use);
        wound(b, uid, hp_dmg);
    }
}

fn wound(b: &mut FlatBattleState, uid: usize, hp_dmg: i32) {
    if hp_dmg >= INJURY_MIN_DAMAGE && b.actors[uid].has_skill_slot(SSID_POSSESS_UNDEAD) {
        lose_focus(b, uid);
    }
    super::beasts::on_hurt(b, uid, hp_dmg);
    let own = b.actors[uid].talents;
    if hp_dmg <= 0 || !own.any() {
        return;
    }
    let a = &mut b.actors[uid];
    if own.has(Talent::Penitent) {
        a.talents.penance = (own.penance + 1).min(4);
    }
    if own.has(Talent::Vengeance) && own.vengeance < own.vengeance_max {
        a.talents.vengeance += 1;
        a.dmg_min += 3;
        a.dmg_max += 3;
    }
    if let (true, Some(champion)) = (own.posture.warded, own.champion) {
        let c = &mut b.actors[usize::from(champion)];
        let share = (hp_dmg as f32 * 0.35 / 0.65 + 1e-4).floor().max(1.0) as i16;
        c.hp = (c.hp - share).max(1);
        // The pact always goes with an inscription.
        if c.talents.rage < 3 {
            c.talents.rage += 1;
            c.add_flat_skill(5, 0);
        }
    }
    if own.posture.linked {
        veterans::share_pain(b, uid, hp_dmg);
    }
    if own.has(Talent::StormRift) {
        b.refresh_postures();
    }
}

/// The target of one blow as it was before, for what its result sets off.
#[derive(Copy, Clone)]
pub(super) struct Blow {
    target: usize,
    hp: i16,
    injuries: u8,
    bleeding: i32,
    armor: [i16; 2],
    resonant: bool,
}

impl Blow {
    pub(super) fn aim(b: &FlatBattleState, atk: usize, target: usize) -> Option<Self> {
        let t = &b.actors[target];
        (b.actors[atk].talents.any() || t.talents.any()).then(|| Self {
            target,
            hp: t.hp,
            injuries: t.injury_count as u8,
            bleeding: t.bleed_stacks.into(),
            armor: [t.head_arm, t.body_arm],
            resonant: resonates(b, &b.actors[atk], t),
        })
    }
}

/// `onTargetHit` / `onTargetMissed` of the attacker's perks once the blow is done, and what grows on both sides.
pub(super) fn after_blow(b: &mut FlatBattleState, atk: usize, blow: Blow, prof: &AttackProfile, landed: bool) {
    let t = &b.actors[blow.target];
    let (lost, injured) = (i32::from(blow.hp) - i32::from(t.hp), t.injury_count as u8 > blow.injuries);
    veterans::exchange(b, atk, blow.target, prof, landed, lost, injured);
    let own = b.actors[atk].talents;
    if !own.any() {
        return;
    }
    let (t, round) = (b.actors[blow.target], b.round);
    let a = &mut b.actors[atk];
    if own.has(Talent::OneStrike) { a.talents.met |= bit(&t); }
    a.talents.haunted &= !bit(&t);
    if blow.resonant {
        a.talents.resonance_round = round;
        if landed { a.ap = (a.ap + 2).min(a.dynamic_ap_max()).max(a.ap); }
    }
    if !landed || !t.alive() || t.hp <= 0 {
        return;
    }
    if own.has(Talent::SwordSaint) && t.injury_count as u8 > blow.injuries {
        spread_fear(b, atk);
    }
    if own.has(Talent::Beast) && t.side != b.actors[atk].side && i32::from(t.bleed_stacks) > blow.bleeding {
        spread_fever(b);
    }
    let broken = blow.armor.iter().zip([t.head_arm, t.body_arm]).any(|(&before, now)| before > 0 && now <= 0);
    if own.has(Talent::PlateBreaker) && broken {
        check_morale_dir(b, blow.target, -1, -20);
    }
}

/// `perk.bgp_sword_saint`: every enemy within 2 tiles is shaken.
fn spread_fear(b: &mut FlatBattleState, uid: usize) {
    let (side, tile) = (b.actors[uid].side, b.actors[uid].tile);
    for i in 0..b.n_actors {
        let o = &b.actors[i];
        if o.side != side && o.alive_on_map() && o.morale != MORALE_FLEEING && b.map.tile_dist(tile, o.tile) <= 2 {
            check_morale_dir(b, i, -1, -10);
        }
    }
}

/// `triggerHuntingFever`: masters and beasts together.
fn spread_fever(b: &mut FlatBattleState) {
    let n = b.n_actors;
    if !b.actors[..n].iter().any(|a| a.alive() && a.talents.has(Talent::HuntingFever)) {
        return;
    }
    for a in b.actors[..n].iter_mut().filter(|a| a.alive() && a.talents.has_any(&[Talent::HuntingFever, Talent::Beast])) {
        if a.talents.fever < 3 {
            a.talents.fever += 1;
            a.add_init_base(15);
        }
    }
}

/// `triggerSharedHatred`: the master and his own pets.
fn share_hatred(b: &mut FlatBattleState, master: usize) {
    if !b.actors[master].alive() || !b.actors[master].talents.has(Talent::SharedHatred) {
        return;
    }
    let n = b.n_actors;
    for a in b.actors[..n].iter_mut().filter(|a| a.alive()) {
        if usize::from(a.uid) == master || a.talents.master.map(usize::from) == Some(master) {
            a.talents.hatred = (a.talents.hatred + 1).min(3);
        }
    }
}

/// `inscription.terrify`: the living around are shaken, and whoever breaks deals half damage for 2 turns.
fn terrify(b: &mut FlatBattleState, uid: usize) {
    let a = b.actors[uid];
    let led = b.actors[..b.n_actors].iter()
        .any(|o| o.is_chief() && o.side == a.side && o.alive_on_map() && b.map.tile_dist(o.tile, a.tile) <= 4);
    for i in 0..b.n_actors {
        let o = &b.actors[i];
        if o.side == a.side || o.is_undead() || !o.alive_on_map() || b.map.tile_dist(o.tile, a.tile) > 2 {
            continue;
        }
        if check_morale_drop_did_drop(b, i, if led { -15 } else { -10 }) && b.actors[i].alive() {
            b.actors[i].talents.daunted = 2;
        }
    }
}

/// `effects.pale_crusader_hq_sanctuary` when a pillar falls: without another one the ward bursts and shakes its side.
pub(super) fn after_fall(b: &mut FlatBattleState, victim: usize, tile: i16) {
    veterans::after_fall(b, victim, tile);
    super::bursts::skull_bursts(b, victim, tile);
    if b.actors[victim].has_skill_slot(SSID_POSSESS_UNDEAD) {
        lose_focus(b, victim);
    }
    if b.actors[victim].talents.has(Talent::ShamanChant) {
        end_chant(b, victim);
    }
    if is_cultist_priest(&b.actors[victim]) {
        priest_fell(b, victim);
    }
    let (side, n) = (b.actors[victim].side, b.n_actors);
    if !b.actors[victim].talents.has(Talent::Pillar) || b.pillar_stands(side)
        || !b.actors[..n].iter().any(|a| a.side == side && a.alive() && a.talents.has(Talent::Sanctuary))
    {
        return;
    }
    for a in &mut b.actors[..n] {
        if a.side == side { a.talents.forget(Talent::Sanctuary); }
    }
    b.refresh_postures();
    for uid in 0..n {
        if b.actors[uid].side == side && b.actors[uid].alive() {
            check_mental(b, uid, -1, -20);
        }
    }
}

/// Keep the unknown-caster fallback for native zombies in legacy snapshots only.
fn lose_focus(b: &mut FlatBattleState, caster: usize) {
    let side = b.actors[caster].side;
    for a in &mut b.actors[..b.n_actors] {
        if a.possessed_turns > 0 && (a.possessor == caster as i16 ||
            (a.side == side && a.possessor < 0 && a.possess_will == 0)) {
            a.possessor = -1;
            a.possess_will = 0;
            a.possessed_turns = 0;
            a.effects &= !EFF_POSSESSED;
            a.ap = a.ap.min(a.dynamic_ap_max());
        }
    }
}

/// `onDeath` of `effects.rf_barrow_chant`: `effects.rf_draugr_restless` for each draugr on his side, by chance.
fn end_chant(b: &mut FlatBattleState, shaman: usize) {
    b.hear_chants();
    let side = b.actors[shaman].side;
    for uid in 0..b.n_actors {
        let a = &b.actors[uid];
        let calm = a.alive() && a.side == side && a.talents.has(Talent::Draugr) && a.perks & PERK_OVERWHELM == 0;
        if calm && (b.expected_afterstate_mode || b.rng.randint(1, 100) <= RESTLESS_CHANCE) {
            let a = &mut b.actors[uid];
            a.stat_mult[0] *= 1.1;
            a.init_mult *= 1.5;
            a.perks |= PERK_OVERWHELM;
        }
    }
}

/// `onDeath` of `mod_cultist_priest`: mental morale check on living cultists, and remaining sacrifices perish if no priest is left.
fn is_cultist_priest(a: &FlatActor) -> bool {
    (1..=4).contains(&a.beast.cult_kind) || a.has_skill_slot(SSID_SACRIFICE)
}

fn priest_fell(b: &mut FlatBattleState, priest: usize) {
    let (side, faction) = (b.actors[priest].side, b.actors[priest].faction);
    let is_lamb = |a: &FlatActor| {
        (a.flags & (FL_BEAST | FL_SUMMON)) == 0 && (a.beast.cult_kind == 8 || a.tgt_attr <= 0.15)
    };
    for uid in 0..b.n_actors {
        let a = &b.actors[uid];
        if uid != priest && a.alive_on_map() && a.side == side && a.faction == faction
            && !is_cultist_priest(a) && !is_lamb(a)
        {
            check_mental(b, uid, -1, 0);
        }
    }
    let any_priest_left = (0..b.n_actors).any(|u| {
        let a = &b.actors[u];
        u != priest && a.alive() && a.side == side && a.faction == faction && is_cultist_priest(a)
    });
    if !any_priest_left {
        let lambs: Vec<usize> = (0..b.n_actors)
            .filter(|&u| {
                let a = &b.actors[u];
                u != priest && a.alive() && a.side == side && a.faction == faction && is_lamb(a)
            })
            .collect();
        for s in lambs {
            if b.actors[s].alive() {
                b.actors[s].hp = 0;
                super::death::on_actor_killed(b, None, s, false);
            }
        }
    }
}

/// `perk.rf_ghostlike` after a walk: enemies already pressed by others are caught off guard.
pub(super) fn after_walk(b: &mut FlatBattleState, uid: usize) {
    if !b.actors[uid].talents.has(Talent::Ghostlike) {
        return;
    }
    let side = b.actors[uid].side;
    let caught = adjacent(b, uid).filter(|o| o.side != side && surrounded_count(b, usize::from(o.uid)) > 1).fold(0, |m, o| m | bit(o));
    b.actors[uid].talents.haunted = if b.actors[uid].haunts() { caught } else { 0 };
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

fn mend(a: &mut FlatActor, hp: i16) {
    if a.hp > 0 {
        a.heal_hp_uc_aware(hp);
    }
}

/// `onDamageReceived` of the target, then `onTargetHit` of the attacker.
pub(super) fn after_hit(b: &mut FlatBattleState, atk: usize, tgt: usize, prof: &AttackProfile, hp_dmg: i32) {
    wound(b, tgt, hp_dmg);
    if prof.slot_wep_meta & SWEP_STUNS != 0 && b.actors[tgt].alive() && b.actors[tgt].flags & FL_IMM_STUN == 0 {
        b.stun(tgt, 1);
    }
    let (own, theirs) = (b.actors[atk].talents, b.actors[tgt].talents);
    if !own.any() && !theirs.any() {
        return;
    }
    let melee = !prof.is_ranged;
    if theirs.has(Talent::ToxicFlesh) && hp_dmg > 0 && !b.actors[atk].is_undead()
        && b.map.tile_dist(b.actors[atk].tile, b.actors[tgt].tile) <= 1
    {
        b.actors[atk].add_fatigue(5);
    }
    if own.has(Talent::Gnawing) && melee {
        mend(&mut b.actors[atk], 5);
    }
    if own.has(Talent::Vampire) && hp_dmg > 0 {
        let blood = b.apply_crusader_t4_heal_suppression(atk, hp_dmg.min(i16::MAX.into()) as i16);
        mend(&mut b.actors[atk], blood);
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
        t.add_fatigue(6);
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
    let theirs = b.actors[tgt].talents;
    if prof.is_ranged || !theirs.any() {
        return;
    }
    let distance = b.map.tile_dist(b.actors[atk].tile, b.actors[tgt].tile);
    if theirs.has(Talent::IceShroud) && !b.actors[atk].is_undead() && distance <= 2 {
        b.actors[atk].add_fatigue(6);
    }
    if theirs.has(Talent::Penitent) {
        b.actors[tgt].talents.penance = (theirs.penance + 1).min(4);
        if distance == 1 {
            let a = &mut b.actors[atk];
            a.add_fatigue(6);
            if a.talents.drive.numb == 0 { a.add_flat_skill(-5, 0); }
            // `shake_off` does not hear of a shove.
            a.talents.drive.numb = if prof.is_knockback { 1 } else { 2 };
        }
    }
}

/// `effects.pale_crusader_recoil_daze` after a blow of its bearer: the next one after its cause ends it.
pub(super) fn shake_off(a: &mut FlatActor, prof: &AttackProfile) {
    if a.talents.drive.numb == 0 || prof.is_knockback { return; }
    a.talents.drive.numb -= 1;
    if a.talents.drive.numb == 0 { a.add_flat_skill(5, 0); }
}

/// `onTargetKilled`.
pub(super) fn after_kill(b: &mut FlatBattleState, killer: usize, hostile: bool) {
    veterans::after_kill(b, killer, hostile);
    let round = b.round;
    let a = &mut b.actors[killer];
    if hostile && a.talents.has(Talent::ChainSlash) && a.talents.slash_round != round {
        a.talents.slash_round = round;
        a.ap = (a.ap + 4).min(a.dynamic_ap_max());
    }
    if hostile && a.talents.has(Talent::BarrowFrostbite) {
        a.shed_fatigue(8);
    }
    if a.talents.has(Talent::BloodFeast) {
        a.talents.feast = a.talents.feast.saturating_add(1);
        a.add_init_base(20);
    }
    let own = a.talents;
    if own.has(Talent::InscribedEdge) {
        heal_share(a, 0.15);
        a.head_arm = (a.head_arm + 25).min(a.head_arm_max).max(a.head_arm);
        a.body_arm = (a.body_arm + 25).min(a.body_arm_max).max(a.body_arm);
    }
    if own.has(Talent::InscribedDread) {
        terrify(b, killer);
    }
    if hostile && own.has(Talent::SwordSaint) {
        spread_fear(b, killer);
    }
    if hostile && own.has(Talent::Beast) {
        spread_fever(b);
        if let Some(master) = own.master {
            share_hatred(b, master.into());
        }
    }
    if hostile {
        share_hatred(b, killer);
    }
}

pub(super) fn turn_start(b: &mut FlatBattleState, uid: usize) {
    veterans::turn_start(b, uid);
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
        a.add_fatigue(8);
        if a.talents.stench == 0 { a.brav -= 5; }
        a.talents.stench = 1;
    }
    if !own.has(Talent::Warmth) {
        let cold = adjacent(b, uid).filter(|o| o.side != side && o.talents.has(Talent::Frostbound)).count();
        if cold > 0 { b.actors[uid].add_fatigue(2 * cold as i16); }
    }
}

/// `special.rf_frostbound_manager` and `special.rf_unnerving_presence_manager` as a turn ends next to hostile draugr:
/// each of them drains 5% of the hitpoints and heals twice as much, and some shake the nerves.
pub(super) fn endure_draugr(b: &mut FlatBattleState, uid: usize) {
    if !b.actors[uid].alive_on_map() {
        return;
    }
    let (side, warm) = (b.actors[uid].side, b.actors[uid].talents.has(Talent::Warmth));
    let near: Vec<(usize, bool)> = adjacent(b, uid)
        .filter(|o| o.side != side && o.talents.has_any(&[Talent::Frostbound, Talent::Unnerving]))
        .map(|o| (usize::from(o.uid), o.talents.has(Talent::Unnerving)))
        .collect();
    for &(foe, _) in near.iter().filter(|_| !warm) {
        if !b.actors[foe].talents.has(Talent::Frostbound) {
            continue;
        }
        let share = (f32::from(b.actors[uid].hp_max) * 0.05).round();
        let felt = share * plain_received_mult(&b.actors[uid]);
        apply_direct_hp_damage(b, foe, uid, felt.round() as i16);
        mend(&mut b.actors[foe], 2 * share as i16);
        if !b.actors[uid].alive() {
            return;
        }
    }
    for _ in near.iter().filter(|(_, unnerves)| *unnerves) {
        check_mental(b, uid, -1, -10);
    }
}

/// `DamageReceivedTotalMult` and `DamageReceivedRegularMult` against damage that is no attack.
pub(super) fn plain_received_mult(t: &FlatActor) -> f32 {
    t.taken_mult() * t.recv_reg * company_mult(t) * if t.effects & EFF_INDOMITABLE != 0 { 0.5 } else { 1.0 }
}

pub(super) fn turn_end(a: &mut FlatActor, round: u16) {
    veterans::turn_end(a, round);
    let ends = |turns: &mut u8| {
        let was = *turns;
        *turns = was.saturating_sub(1);
        was == 1
    };
    if std::mem::take(&mut a.talents.drive.numb) > 0 { a.add_flat_skill(5, 0); }
    if ends(&mut a.talents.grave_blade) { a.effects &= !EFF_PALE_GRAVE_BLADE; }
    if ends(&mut a.talents.bone_break) { a.add_flat_defense(5, 0); }
    if ends(&mut a.talents.stench) { a.brav += 5; }
    if ends(&mut a.talents.hex_domain) { a.brav += 10; }
    ends(&mut a.talents.chant);
    ends(&mut a.talents.daunted);
    a.talents.haunted = 0;
    a.talents.forget(Talent::Drummed);
    if a.talents.frenzy_until > 0 && round >= a.talents.frenzy_until {
        a.talents.frenzy_until = 0;
    }
}
