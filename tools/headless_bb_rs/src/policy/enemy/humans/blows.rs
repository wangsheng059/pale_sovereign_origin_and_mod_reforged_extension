//! Which of his weapon's blows an enemy strikes with.
//!
//! The live AI has one behavior for each kind of blow, scores them all and picks one at random, in proportion to
//! the scores. The scores here are those of `Const.AI.Behavior.Score`, the conditions those of `ai_attack_*`.

use super::CUTOFF;
use crate::combat::{
    ai_hitchance, calc_hitchance, deathblow_applies, execute_attack, forecast_damage, AttackProfile,
};
use crate::hex::{can_aim, has_los_actors, zoc_count_at_layer};
use crate::policy::enemy::{moves::is_shooter, strike::main_hand_skill};
use crate::policy::has_usable_ammo;
use crate::state::*;

const ATTACK: f32 = 130.0;
const CRUSH_ARMOR: f32 = 80.0;
const DEATHBLOW: f32 = 180.0;
const DEEP_IMPACT: f32 = 100.0;
const DECAPITATE: f32 = 150.0;
const GASH: f32 = 150.0;
/// `GashTargetUninjuredMult`.
const UNINJURED: f32 = 1.25;
const LASH: f32 = 130.0;
const PUNCTURE: f32 = 120.0;
/// No attack that is thought of at all scores less.
pub(super) const LEAST: f32 = 10.0;
/// What a stunning blow scores next to the plain one, by recorded enemies: it is meant for two-handed weapons.
const STUN_TWO_HANDED: f32 = 2.8;
/// `actives.strike_down` scored about as much as the plain blow, `actives.knock_out` more than twice as much.
const STRIKE_DOWN: f32 = 0.45;
/// Who is that tired is no danger any more.
const EXHAUSTED: f32 = 0.9;
/// `AttackRangedChancePOW`: a bow's skills are drawn by this power of their value.
const RANGED_POWER: f32 = 1.9;

/// `TargetPriorityFleeingMult` of nearly every agent.
const RUNNER: f32 = 0.5;
/// `GlobalHitchanceValueMult`.
const HIT_VALUE: f32 = 1.1;

/// `AdditionalHitChance` of `actives.aimed_shot`.
const AIMED_PER_TILE: i32 = -2;

/// The blow an enemy strikes at `target` with where it has decided to attack: its plain attack or another
/// single-target skill of the weapon.
pub(crate) fn blow_against(b: &mut FlatBattleState, uid: usize, target: usize, plain: AttackProfile) -> AttackProfile {
    let a = &b.actors[uid];
    if !b.has_own_ai(uid) || b.is_mirror {
        return plain;
    }
    let usual = a.primary_attack_slot_idx();
    let slots = (0..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)).filter(|&i| Some(i) != usual);
    let others: Vec<AttackProfile> = slots.filter_map(|i| ready(b, uid, target, i, plain.is_ranged)).collect();
    if others.is_empty() {
        return plain;
    }
    if plain.is_ranged {
        let blows: Vec<_> = std::iter::once(plain).chain(others)
            .map(|p| (value(b, uid, target, &p).powf(RANGED_POWER), p))
            .collect();
        return draw(b, &blows);
    }
    let blows = scored(b, uid, target, plain, others);
    draw(b, &blows)
}

/// The melee blows at hand against `target` with the scores of their behaviors.
fn scored(b: &mut FlatBattleState, uid: usize, target: usize, plain: AttackProfile, others: Vec<AttackProfile>) -> Vec<(f32, AttackProfile)> {
    let a = &b.actors[uid];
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
            blows.push((score.max(LEAST), p));
        }
    }
    let usual = draw(b, &common);
    blows.push(((attack * value(b, uid, target, &usual)).max(LEAST), usual));
    blows
}

/// What the melee behaviors score together on the best enemy in reach, and the best of them; nothing without a target.
pub(in crate::policy::enemy) fn attack_scores(b: &mut FlatBattleState, uid: usize) -> Option<(f32, f32)> {
    let (target, _) = best_target(b, uid)?;
    let plain = AttackProfile::primary_of(&b.actors[uid]);
    if plain.is_ranged {
        return None;
    }
    let a = &b.actors[uid];
    let usual = a.primary_attack_slot_idx();
    let slots = (0..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)).filter(|&i| Some(i) != usual);
    let others = slots.filter_map(|i| ready(b, uid, target, i, false)).collect();
    let scores = scored(b, uid, target, plain, others);
    let best = scores.iter().fold(0.0f32, |best, s| best.max(s.0));
    Some((scores.iter().map(|s| s.0).filter(|&s| s >= best * CUTOFF).sum(), best))
}

/// A gash, a deathblow and the like where they score more than the blows a rider compares himself.
pub(super) fn rival(b: &mut FlatBattleState, uid: usize) -> bool {
    const APART: u16 = SEC_FL_DEATHBLOW | SEC_FL_BLEED_GASH | SEC_FL_GOUGE | SEC_FL_FORCE_HEAD;
    let Some((target, _)) = best_target(b, uid) else { return false };
    let plain = AttackProfile::primary_of(&b.actors[uid]);
    if plain.is_ranged {
        return false;
    }
    let usual = b.actors[uid].primary_attack_slot_idx();
    let slots = (0..usize::from(b.actors[uid].n_skill_slots).min(MAX_SKILL_SLOTS)).filter(|&i| Some(i) != usual);
    let others = slots.filter_map(|i| ready(b, uid, target, i, false)).collect();
    let apart = |p: &AttackProfile| p.is_puncture || p.sec_flags & APART != 0 && !p.is_rupture;
    let (rivals, own): (Vec<_>, Vec<_>) = scored(b, uid, target, plain, others).into_iter().partition(|x| apart(&x.1));
    let best = |blows: &[(f32, AttackProfile)]| blows.iter().fold(0.0f32, |best, x| best.max(x.0));
    if best(&rivals) <= best(&own).max(stun(b, uid).map_or(0.0, |x| x.0)) {
        return false;
    }
    let blow = draw(b, &rivals);
    execute_attack(b, uid, target, &blow)
}

/// The stunning blow (`ai_attack_knock_out`) with its score and target: somebody who has yet to act this round, can do harm
/// and would survive a plain blow.
pub(super) fn stun(b: &FlatBattleState, uid: usize) -> Option<(f32, usize, AttackProfile)> {
    let a = &b.actors[uid];
    let slot = a.find_skill_slot_idx(SSID_STUN).filter(|&i| !a.is_live_slot_idx_root_unusable(i))?;
    let mut p = main_hand_skill(a, slot);
    if a.disarm_turns > 0 || a.ap < p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {
        return None;
    }
    let plain = AttackProfile::primary_of(a);
    (p.is_stun, p.dmg_mult) = (true, 0.5);
    let worth = |i: usize| {
        let o = &b.actors[i];
        let near = o.side != a.side && o.alive_on_map() && a.same_layer(o) && (p.min_r..=p.max_r).contains(&b.map.tile_dist(a.tile, o.tile))
            && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]).abs() <= 1);
        let harmless = o.is_turn_done != 0 || o.is_stunned() || o.flags & FL_IMM_STUN != 0 || o.effects & EFF_INDOMITABLE != 0
            || o.morale == MORALE_FLEEING || f32::from(o.fat) >= EXHAUSTED * f32::from(o.fat_max);
        if !near || harmless || forecast_damage(b, uid, i, &plain).0 * 1.25 >= f32::from(o.hp) {
            return None;
        }
        let clumsy = if a.is_2h() { STRIKE_DOWN } else { 1.0 };
        Some((ATTACK * value(b, uid, i, &plain) * if o.is_2h() { STUN_TWO_HANDED } else { 1.0 } * clumsy, i))
    };
    let (score, target) = (0..b.n_actors).filter_map(worth).max_by(|x, y| x.0.total_cmp(&y.0))?;
    Some((score.max(LEAST), target, p))
}

/// Score of the plain attack on the best enemy in reach, 0 without one.
pub(super) fn best_attack(b: &FlatBattleState, uid: usize) -> f32 {
    best_target(b, uid).map_or(0.0, |(_, value)| (ATTACK * value).max(LEAST))
}

/// Whether a fighter can strike somebody from where he stands. Hardly anyone walks away from that (12 of 872 recorded turns).
pub(crate) fn has_blow_at_hand(b: &FlatBattleState, uid: usize) -> bool {
    !b.actors[uid].is_ranged() && best_target(b, uid).is_some()
}

/// With something to throw in hand and somebody in range, nobody walks.
pub(super) fn throw(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    a.is_ranged() && !is_shooter(a) && zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) == 0 && has_usable_ammo(a) && strike_from_here(b, uid)
}

/// Strikes the best enemy in reach without a step.
pub(super) fn strike_from_here(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some((mut target, _)) = best_target(b, uid) else { return false };
    if b.actors[uid].is_ranged() {
        target = pick_shot(b, uid).unwrap_or(target);
    }
    let plain = AttackProfile::primary_of(&b.actors[uid]);
    let blow = blow_against(b, uid, target, plain);
    execute_attack(b, uid, target, &blow)
}

/// The enemies he can strike or shoot from where he stands.
fn in_reach<'a>(b: &'a FlatBattleState, uid: usize, p: &AttackProfile) -> impl Iterator<Item = usize> + 'a {
    let a = &b.actors[uid];
    let (min_r, max_r, ranged) = (p.min_r, p.max_r, p.is_ranged);
    (0..b.n_actors).filter(move |&i| {
        if !a.alive_on_map() {
            return false;
        }
        let o = &b.actors[i];
        if o.side == a.side || !o.alive_on_map() || (!ranged && !a.same_layer(o)) {
            return false;
        }
        let rise = if a.is_airborne() && o.is_airborne() {
            0
        } else {
            i32::from(b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize])
        };
        let eff_max = max_r + if ranged { rise.max(0) } else { 0 };
        (min_r..=eff_max).contains(&b.map.tile_dist(a.tile, o.tile))
            && (ranged || a.is_airborne() || rise.abs() <= 1)
            && can_aim(b, uid, a.tile, o.tile)
    })
}

fn best_target(b: &FlatBattleState, uid: usize) -> Option<(usize, f32)> {
    let a = &b.actors[uid];
    let plain = AttackProfile::primary_of(a);
    if a.primary_attack_slot_idx().is_none() || a.disarm_turns > 0 || a.ap < plain.ap_cost || !a.can_afford_skill_fat(plain.fat_cost) {
        return None;
    }
    let reached = in_reach(b, uid, &plain);
    if plain.is_ranged {
        let shots = reached.map(|i| (i, shot(b, uid, i, &plain)));
        return shots.max_by(|x, y| x.1.total_cmp(&y.1)).map(|(i, _)| (i, value(b, uid, i, &plain)));
    }
    reached.map(|i| (i, value(b, uid, i, &plain))).max_by(|x, y| x.1.total_cmp(&y.1))
}

/// The wolf under a goblin bites once a turn, at any time among his own blows (`actives.wolf_bite`).
pub(super) fn bite(b: &mut FlatBattleState, uid: usize) -> bool {
    /// Seven of twelve recorded turns began with a blow of his own.
    const FIRST: f32 = 0.45;
    let a = &b.actors[uid];
    if !a.beast.steed_bites || a.beast.uses > 0 {
        return false;
    }
    let mut p = AttackProfile::fists_of(a);
    let mean = 0.5 * f32::from(a.dmg_min + a.dmg_max);
    (p.ap_cost, p.fat_cost, p.dmg_mult, p.arm_mult, p.dir_mult) = (0, 10, 30.0 / mean.max(1.0), 0.4, 0.15);
    p.dmg_meta = SDMG_KNOWN | SDMG_CUTTING;
    if !a.can_afford_skill_fat(p.fat_cost) || a.ap >= i16::from(a.pri_ap) && a.primary_attack_slot_idx().is_some() && b.rng.next_f32() >= FIRST {
        return false;
    }
    let done = strike_beside(b, uid, p);
    if done {
        b.actors[uid].beast.uses = 1;
    }
    done
}

/// Without his weapon he uses his fists (`actives.hand_to_hand`).
pub(super) fn punch(b: &mut FlatBattleState, uid: usize) -> bool {
    let p = AttackProfile::fists_of(&b.actors[uid]);
    strike_beside(b, uid, p)
}

/// A blow without a slot of its own at whom it is worth most.
fn strike_beside(b: &mut FlatBattleState, uid: usize, mut p: AttackProfile) -> bool {
    let a = &b.actors[uid];
    if a.ap < p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {
        return false;
    }
    let near = |o: &FlatActor| {
        o.side != a.side && o.alive_on_map() && a.same_layer(o) && b.map.tile_dist(a.tile, o.tile) == 1
            && (a.is_airborne() || (b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]).abs() <= 1)
    };
    let reached = (0..b.n_actors).filter(|&i| near(&b.actors[i]));
    let Some(target) = reached.max_by(|&i, &j| value(b, uid, i, &p).total_cmp(&value(b, uid, j, &p))) else { return false };
    p.no_hitchance = false;
    execute_attack(b, uid, target, &p)
}

/// What a shot at `target` is worth (`ai_attack_bow`): a miss still flies into the crowd around him, so whoever stands
/// beside him counts, and a friend there is a reason against it. Fitted to 201 recorded shots.
fn shot(b: &FlatBattleState, uid: usize, target: usize, p: &AttackProfile) -> f32 {
    const BESIDE: f32 = 0.9;
    const FRIEND: f32 = 0.45;
    let a = &b.actors[uid];
    let tile = b.actors[target].tile;
    let mut score = value(b, uid, target, p);
    if b.map.tile_dist(a.tile, tile) > 2 {
        for t in b.map.neighbors[tile as usize].into_iter().filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0) {
            let i = b.occ_actor[t as usize] as usize;
            if !b.actors[i].same_layer(&b.actors[target]) {
                continue;
            }
            score += if b.actors[i].side == a.side { -FRIEND } else { BESIDE * value(b, uid, i, p) };
        }
    }
    score
}

/// Whom a shooter picks: `selectBestTargetAndSkill` draws by a power of the scores and hardly leaves anybody out.
fn pick_shot(b: &mut FlatBattleState, uid: usize) -> Option<usize> {
    const POWER: f32 = 2.3;
    const FLOOR: f32 = 0.1;
    const LEFT_OUT: f32 = 0.05;
    let plain = AttackProfile::primary_of(&b.actors[uid]);
    let shots: Vec<(f32, usize)> = in_reach(b, uid, &plain).map(|i| (shot(b, uid, i, &plain).max(FLOOR).powf(POWER), i)).collect();
    let best = shots.iter().fold(0.0f32, |m, s| m.max(s.0));
    let considered = || shots.iter().filter(|s| s.0 >= best * LEFT_OUT);
    let mut left = b.rng.next_f32() * considered().map(|s| s.0).sum::<f32>();
    considered().find(|s| { left -= s.0; left < 0.0 }).or(considered().last()).map(|s| s.1)
}

/// Whom an enemy who has decided to shoot at `target` really aims at.
pub(crate) fn aim(b: &mut FlatBattleState, uid: usize, target: usize) -> usize {
    let a = &b.actors[uid];
    if !a.is_ranged() || a.flags2 & FL2_HAS_FIREARM != 0 || !b.has_own_ai(uid) || b.is_mirror
        || b.map.tile_dist(a.tile, b.actors[target].tile) > AttackProfile::primary_of(a).max_r
    {
        return target;
    }
    if best_target(b, uid).is_none() { target } else { pick_shot(b, uid).unwrap_or(target) }
}

/// The profile of a slot that can be paid for and reaches the target.
fn ready(b: &FlatBattleState, uid: usize, target: usize, slot: usize, ranged: bool) -> Option<AttackProfile> {
    let (a, o) = (&b.actors[uid], &b.actors[target]);
    let ssid = a.skill_slots[slot].ssid;
    let is_blow = matches!(ssid, SSID_SECONDARY_ATTACK | SSID_RUPTURE | SSID_SPLIT_MAN | SSID_AIMED_SHOT | SSID_DECAPITATE | SSID_PUNCTURE);
    if !is_blow || a.slot_wep_meta[slot] & SWEP_SLAY_MOUNT != 0 || a.is_live_slot_idx_root_unusable(slot) {
        return None;
    }
    let p = blow_of(a, slot);
    let rise = if a.is_airborne() && o.is_airborne() {
        0
    } else {
        i32::from(b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize])
    };
    let reach = p.min_r..=p.max_r + if ranged { rise.max(0) } else { 0 };
    let fits = p.is_ranged == ranged && !p.is_lunge && !p.is_devastating
        && a.ap >= p.ap_cost && a.can_afford_skill_fat(p.fat_cost)
        && reach.contains(&b.map.tile_dist(a.tile, o.tile))
        && (ranged || (a.same_layer(o) && (a.is_airborne() || rise.abs() <= 1)))
        && (!ranged || has_los_actors(b, uid, a.tile, target, o.tile))
        && b.is_root_skill_target_ok(uid, Some(slot), ssid, target);
    fits.then_some(p)
}

fn blow_of(a: &FlatActor, slot: usize) -> AttackProfile {
    if matches!(a.skill_slots[slot].ssid, SSID_DECAPITATE | SSID_PUNCTURE) {
        let mut p = AttackProfile::primary_of(a);
        (p.ap_cost, p.fat_cost) = a.blow_cost(slot);
        p.fat_is_final = true;
        p.is_decap = a.skill_slots[slot].ssid == SSID_DECAPITATE;
        if !p.is_decap {
            (p.is_puncture, p.dir_mult, p.arm_mult) = (true, 1.0, 0.0);
            p.hit_bonus -= 15;
        }
        return p;
    }
    let mut p = AttackProfile::from_secondary_slot(a, a.skill_slots[slot], a.slot_dmg_meta[slot], Some(slot));
    p.is_aimed = a.skill_slots[slot].ssid == SSID_AIMED_SHOT;
    if p.is_aimed && a.dist_of(Some(slot)).is_none() {
        p.dist_pen = AIMED_PER_TILE;
    }
    p
}

/// The aimed shot at its own price, range and accuracy.
pub(crate) fn aimed_shot(a: &FlatActor) -> Option<AttackProfile> {
    a.find_skill_slot_idx(SSID_AIMED_SHOT).map(|slot| blow_of(a, slot))
}

/// Blows with a behavior of their own. The others share `ai_attack_default` with the plain attack.
fn is_special(p: &AttackProfile) -> bool {
    const OWN: u16 = SEC_FL_MIN10_ARMOR_ONLY | SEC_FL_DEATHBLOW | SEC_FL_BLEED_GASH | SEC_FL_GOUGE | SEC_FL_FORCE_HEAD | SEC_FL_DEEP_IMPACT;
    p.is_decap || p.is_puncture || p.sec_flags & OWN != 0 && !p.is_rupture
}

/// `None` where the behavior would pass over the target.
fn score(b: &FlatBattleState, uid: usize, target: usize, p: &AttackProfile) -> Option<f32> {
    let (a, o) = (&b.actors[uid], &b.actors[target]);
    let (hp, wear) = forecast_damage(b, uid, target, p);
    let health = o.hp_pct();
    let hit = calc_hitchance(b, uid, target, p) as f32 * 0.01;
    if p.is_decap {
        // For the wounded whom a plain blow would not finish.
        return (health <= 0.8 && f32::from(o.hp) > usual_damage(a)).then(|| DECAPITATE * value(b, uid, target, p));
    }
    if p.is_puncture {
        // However slim the chance: thick armor is what counts.
        return Some(PUNCTURE * value(b, uid, target, p) * (armor_in_the_way(o) * 0.01).powf(1.1));
    }
    match p.sec_flags {
        f if f & SEC_FL_MIN10_ARMOR_ONLY != 0 => {
            let usual = usual_damage(a) * a.arm_mult;
            (o.body_arm > 40 && armor_in_the_way(o) > wear).then(|| CRUSH_ARMOR * wear / usual.max(1.0) * health * hit)
        }
        f if f & SEC_FL_DEATHBLOW != 0 => deathblow_applies(o).then(|| DEATHBLOW * value(b, uid, target, p)),
        f if f & SEC_FL_DEEP_IMPACT != 0 => Some(DEEP_IMPACT * health * hit),
        // The behavior knows the skill, but recorded enemies thought of it once in twenty chances.
        f if f & SEC_FL_GOUGE != 0 => None,
        // `fault_finder_agent` knows of no gash.
        f if f & SEC_FL_BLEED_GASH != 0 && b.actors[uid].has_skill_slot(SSID_BURST_CORPSE) => None,
        f if f & SEC_FL_FORCE_HEAD != 0 => {
            let ratio = f32::from(o.body_arm.max(1)) / f32::from(o.head_arm.max(1));
            (ratio > 1.0).then(|| LASH * value(b, uid, target, p) * (0.33 * ratio).min(3.0))
        }
        _ => {
            // A gash is for wounding, through thick armor as well, but not a man who is half dead.
            let fresh = if o.injury_count == 0 { UNINJURED } else { 1.0 };
            (health > 0.4 && hp < f32::from(o.hp) && o.perks2 & PERK2_IMM_INJURY == 0).then(|| GASH * fresh * value(b, uid, target, p))
        }
    }
}

/// `selectSkill` draws among the skills of one behavior by the points and the fatigue they leave.
fn ease(a: &FlatActor, p: &AttackProfile) -> f32 {
    f32::from(3 * (a.ap - p.ap_cost) + a.fat_max - p.fat_cost).max(1.0)
}

/// `queryTargetValue`, less what is the same for every blow at one target.
pub(super) fn value(b: &FlatBattleState, uid: usize, target: usize, p: &AttackProfile) -> f32 {
    let (a, o) = (&b.actors[uid], &b.actors[target]);
    let hit = ai_hitchance(b, uid, target, p);
    let lodges_sh = p.lodges_in_shield_of(o);
    let (hp, wear) = if lodges_sh {
        let sh = f32::from(crate::combat::throw_spear_shield_damage(a, o));
        (0.0, sh)
    } else {
        forecast_damage(b, uid, target, p)
    };
    let usual = usual_damage(a) * (1.0 + a.arm_mult);
    let armor = if lodges_sh { f32::from(o.sh_cond.max(1)) } else { armor_in_the_way(o) };
    let wound = (hp / f32::from(o.hp.max(1))).min(1.0);
    let share = if lodges_sh {
        (wear / armor).min(1.0)
    } else if p.is_puncture || armor <= 1.0 {
        wound
    } else {
        0.5 * wound + 0.5 * (wear / armor).min(1.0)
    };
    let part = |weight: u16| f32::from(weight) * 0.01;
    let gain = HIT_VALUE * part(a.taste.hit) * hit + part(a.taste.damage) * (hp + wear) / usual.max(1.0) + part(a.taste.wound) * share;
    // Heavy armor puts most of them off, unless their weapon is made for it or the blow goes past it.
    let plate = f32::from(o.body_arm + o.head_arm) / 500.0;
    let keen = part(a.taste.armor) * (0.75 + 0.25 * a.arm_mult);
    let armored = if p.is_puncture || lodges_sh { 0.0 } else if keen < 1.0 { -0.5 * plate * (1.0 - keen) } else { 0.5 * (1.0 - plate * keen).abs() };
    let timid = part(a.taste.bravery) * (1.0 - f32::from(o.effective_bravery()) * 0.01);
    let value = (gain + armored + timid).max(0.01)
        * if o.morale == MORALE_FLEEING { RUNNER } else { 1.0 }
        * o.effective_tgt_attr()
        * crate::policy::cavalry_weight(b, uid, target, p);
    if !lodges_sh && hp * 1.25 >= f32::from(o.hp) { value * (3.0 * hit).max(1.0) } else { value }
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
