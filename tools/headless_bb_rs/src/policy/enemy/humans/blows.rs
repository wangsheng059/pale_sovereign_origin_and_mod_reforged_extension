//! Which of his weapon's blows an enemy strikes with.
//!
//! The live AI has one behavior for each kind of blow, scores them all and picks one at random, in proportion to
//! the scores. The scores here are those of `Const.AI.Behavior.Score`, the conditions those of `ai_attack_*`.

use crate::combat::{calc_hitchance, deathblow_applies, expected_damage_against, AttackProfile};
use crate::hex::has_los;
use crate::state::*;

const ATTACK: f32 = 130.0;
const CRUSH_ARMOR: f32 = 80.0;
const DEATHBLOW: f32 = 180.0;
const DEEP_IMPACT: f32 = 100.0;
const GASH: f32 = 150.0;
const LASH: f32 = 130.0;
/// `ConsiderBehaviorsCutoff`: anything below this part of the best score is not considered.
const CUTOFF: f32 = 0.25;
/// `AttackRangedChancePOW`: a bow's skills are drawn by this power of their value.
const RANGED_POWER: f32 = 1.9;

/// The blow an enemy strikes at `target` with where it has decided to attack: its plain attack or another
/// single-target skill of the weapon.
pub(crate) fn blow_against(b: &mut FlatBattleState, uid: usize, target: usize, plain: AttackProfile) -> AttackProfile {
    let a = &b.actors[uid];
    if a.side != 1 || b.is_mirror {
        return plain;
    }
    let (slots, n) = a.secondary_attack_slot_indices();
    let others: Vec<AttackProfile> = slots[..n].iter().filter_map(|&i| ready(b, uid, target, i, plain.is_ranged)).collect();
    if others.is_empty() {
        return plain;
    }
    if plain.is_ranged {
        let blows: Vec<_> = std::iter::once(plain).chain(others)
            .map(|p| (value(b, uid, target, &p).powf(RANGED_POWER), p))
            .collect();
        return draw(b, &blows);
    }
    let mut common = vec![(ease(a, &plain), plain)];
    let mut blows = Vec::new();
    let mut attack = ATTACK;
    for p in others {
        if !is_special(&p) {
            common.push((ease(a, &p), p));
        } else if let Some(score) = score(b, uid, target, &p) {
            if p.sec_flags & SEC_FL_DEATHBLOW != 0 {
                attack = ATTACK * 0.25;
            }
            blows.push((score, p));
        }
    }
    let usual = draw(b, &common);
    blows.push((attack * value(b, uid, target, &usual), usual));
    draw(b, &blows)
}

/// The profile of a slot that can be paid for and reaches the target.
fn ready(b: &FlatBattleState, uid: usize, target: usize, slot: usize, ranged: bool) -> Option<AttackProfile> {
    let (a, o) = (&b.actors[uid], &b.actors[target]);
    let ssid = a.skill_slots[slot].ssid;
    if !matches!(ssid, SSID_SECONDARY_ATTACK | SSID_RUPTURE | SSID_SPLIT_MAN) || a.is_live_slot_idx_root_unusable(slot) {
        return None;
    }
    let p = AttackProfile::secondary_slot_of(a, slot as i16)?;
    let rise = i32::from(b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]);
    let reach = p.min_r..=p.max_r + if ranged { rise.max(0) } else { 0 };
    let fits = p.is_ranged == ranged && !p.is_lunge && !p.is_devastating
        && a.ap >= p.ap_cost && a.can_afford_skill_fat(p.fat_cost)
        && reach.contains(&b.map.tile_dist(a.tile, o.tile)) && (ranged || rise.abs() <= 1)
        && has_los(&b.map, a.tile, o.tile) && b.is_root_skill_target_ok(uid, Some(slot), ssid, target);
    fits.then_some(p)
}

/// Blows with a behavior of their own. The others share `ai_attack_default` with the plain attack.
fn is_special(p: &AttackProfile) -> bool {
    const OWN: u16 = SEC_FL_MIN10_ARMOR_ONLY | SEC_FL_DEATHBLOW | SEC_FL_BLEED_GASH | SEC_FL_GOUGE | SEC_FL_FORCE_HEAD | SEC_FL_DEEP_IMPACT;
    p.sec_flags & OWN != 0 && !p.is_rupture
}

/// `None` where the behavior would pass over the target.
fn score(b: &FlatBattleState, uid: usize, target: usize, p: &AttackProfile) -> Option<f32> {
    let (a, o) = (&b.actors[uid], &b.actors[target]);
    let (hp, wear) = expected_damage_against(b, uid, target, p);
    let health = o.hp_pct();
    let hit = calc_hitchance(b, uid, target, p) as f32 * 0.01;
    match p.sec_flags {
        f if f & SEC_FL_MIN10_ARMOR_ONLY != 0 => {
            let usual = usual_damage(a) * a.arm_mult;
            (o.body_arm > 40 && armor_in_the_way(o) > wear).then(|| CRUSH_ARMOR * wear / usual.max(1.0) * health * hit)
        }
        f if f & SEC_FL_DEATHBLOW != 0 => deathblow_applies(o).then(|| DEATHBLOW * value(b, uid, target, p)),
        f if f & SEC_FL_DEEP_IMPACT != 0 => Some(DEEP_IMPACT * health * hit),
        f if f & SEC_FL_FORCE_HEAD != 0 => {
            let ratio = f32::from(o.body_arm.max(1)) / f32::from(o.head_arm.max(1));
            (ratio > 1.0).then(|| LASH * value(b, uid, target, p) * (0.33 * ratio).min(3.0))
        }
        _ => {
            // A gash is for wounding: the hit must hurt badly enough and not kill anyway.
            let share = hp / f32::from(o.hp_max.max(1)) / if a.perks & PERK_MAST_SWORD != 0 { 0.5 } else { 0.66 };
            let wounds = hp >= 10.0 && share > 0.25 && o.perks2 & PERK2_IMM_INJURY == 0;
            (wounds && health > 0.4 && hp < f32::from(o.hp)).then(|| {
                GASH * value(b, uid, target, p) * if share > 0.5 { 1.5 } else { 1.0 } * if o.injury_count == 0 { 1.25 } else { 1.0 }
            })
        }
    }
}

/// `selectSkill` draws among the skills of one behavior by the points and the fatigue they leave.
fn ease(a: &FlatActor, p: &AttackProfile) -> f32 {
    f32::from(3 * (a.ap - p.ap_cost) + a.fat_max - p.fat_cost).max(1.0)
}

/// `queryTargetValue` with the weights most agents use, less what is the same for every blow at one target.
fn value(b: &FlatBattleState, uid: usize, target: usize, p: &AttackProfile) -> f32 {
    let (a, o) = (&b.actors[uid], &b.actors[target]);
    let hit = calc_hitchance(b, uid, target, p) as f32 * 0.01;
    let (hp, wear) = expected_damage_against(b, uid, target, p);
    let usual = usual_damage(a) * (1.0 + a.arm_mult);
    let share = 0.5 * (hp / f32::from(o.hp.max(1))).min(1.0) + 0.5 * (wear / armor_in_the_way(o).max(1.0)).min(1.0);
    let value = 0.55 * hit + 0.2 * (hp + wear) / usual.max(1.0) + 0.3 * share;
    if hp * 1.25 >= f32::from(o.hp) { value * (3.0 * hit).max(1.0) } else { value }
}

fn usual_damage(a: &FlatActor) -> f32 {
    0.5 * f32::from(a.dmg_min + a.dmg_max)
}

fn armor_in_the_way(o: &FlatActor) -> f32 {
    0.75 * f32::from(o.body_arm) + 0.25 * f32::from(o.head_arm)
}

fn draw(b: &mut FlatBattleState, blows: &[(f32, AttackProfile)]) -> AttackProfile {
    let best = blows.iter().fold(0.0f32, |best, &(w, _)| best.max(w));
    let considered = || blows.iter().filter(|&&(w, _)| w >= best * CUTOFF);
    let mut left = b.rng.next_f32() * considered().map(|&(w, _)| w).sum::<f32>();
    for &(w, p) in considered() {
        left -= w;
        if left < 0.0 {
            return p;
        }
    }
    blows[blows.len() - 1].1
}
