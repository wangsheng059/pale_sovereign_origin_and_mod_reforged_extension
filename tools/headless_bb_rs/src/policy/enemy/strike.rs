//! What one blow is worth, in points of damage (`mounts_ai_strike.nut`).
//!
//! The live AI weighs every weapon skill against every target on this scale: for riders always, for fighters
//! on foot while anyone rides.

use crate::combat::{ai_hitchance, calc_hitchance, expected_damage_against, AttackProfile};
use crate::state::*;

/// `Tactics.DamageValue`: one point of damage on the scale of the behavior scores.
pub(super) const DAMAGE_VALUE: f32 = 0.014;
/// `Tactics.FatigueDamage`.
const FATIGUE_DAMAGE: f32 = 2.0;
/// `AI.Strike`.
const RIDER_THREAT: f32 = 1.3;
const ARCHER_FLOOR: f32 = 20.0;
const PROGRESS: f32 = 3.5;
const STUN_THREAT: f32 = 1.25;
const STUN_OPENING: f32 = 0.15;
const KILL_PENDING: f32 = 1.8;
/// `getTurnThreat`: a caster is worth at least this.
const BACKLINER_THREAT: f32 = 55.0;
/// Armor worn off counts for this share of a hitpoint.
const WEAR: f32 = 0.35;

/// Stands in for vanilla's `queryTargetValue`, whose script is encrypted. The shape is unmeasured; it gives an
/// average target the 0.8 that `getArcherPlan` takes for normal.
const TARGET_BASE: f32 = 0.35;
const TARGET_HIT: f32 = 0.50;
const TARGET_HURT: f32 = 0.40;

/// `AI.getSkillHurt`.
#[derive(Copy, Clone, Debug, Default)]
pub(super) struct Hurt {
    pub hit: f32,
    /// Hitpoints a landed blow would take, overkill included.
    pub raw: f32,
    pub damage: f32,
}

impl Hurt {
    /// `blow.Hit * blow.Damage`.
    pub fn dealt(&self) -> f32 {
        self.hit * self.damage
    }
}

pub(super) fn hurt(b: &FlatBattleState, uid: usize, foe: usize, p: &AttackProfile) -> Hurt {
    if p.lodges_in_shield_of(&b.actors[foe]) {
        let sh = f32::from(crate::combat::throw_spear_shield_damage(&b.actors[uid], &b.actors[foe]).min(b.actors[foe].sh_cond.max(0)));
        return Hurt { hit: ai_hitchance(b, uid, foe, p), raw: 0.0, damage: sh * WEAR };
    }
    let (raw, wear, followup) = crate::combat::scored_damage(b, uid, foe, p);
    Hurt { hit: ai_hitchance(b, uid, foe, p), raw, damage: raw.min(f32::from(b.actors[foe].hp)) + wear * WEAR + followup }
}

/// `AI.getExpectedHurt`: what one free swing of `foe` does to `uid` on average.
pub(super) fn swing_hurt(b: &FlatBattleState, foe: usize, uid: usize) -> f32 {
    let p = AttackProfile::reaction_of(&b.actors[foe]);
    let (hp, wear) = expected_damage_against(b, foe, uid, &p);
    (hp + wear * WEAR) * calc_hitchance(b, foe, uid, &p) as f32 * 0.01
}

pub(super) fn target_value(b: &FlatBattleState, foe: usize, blow: &Hurt) -> f32 {
    TARGET_BASE + TARGET_HIT * blow.hit + TARGET_HURT * (blow.raw / f32::from(b.actors[foe].hp.max(1))).min(1.0)
}

/// `AI.isHighValueBackliner`.
pub(super) fn is_backliner(a: &FlatActor) -> bool {
    a.is_ranged() || a.flags & FL_HVT_CASTER != 0 || a.skills & SK_RALLY != 0
}

/// `AI.isChargeCapable`.
pub(super) fn can_couch_a_charge(a: &FlatActor) -> bool {
    a.mount.riding && a.mount.charge.ram_len != 0 && !a.is_ranged()
}

/// `AI.isAllIn`: nothing he keeps for later is of use to a man who falls when his turn ends.
pub(super) fn is_all_in(a: &FlatActor) -> bool {
    a.talents.frenzy_until > 0 && (a.tac_abil_mask & TAC_CRUS_ANY != 0 || a.talents.has(Talent::CrusaderSaint) || a.hp <= 5)
}

fn price(spent: i16, used: i16, limit: i16) -> f32 {
    let after = f32::from(used + spent) / f32::from(limit.max(1));
    f32::from(spent) * FATIGUE_DAMAGE * ((after - 0.35) / 0.40).clamp(0.0, 1.0)
}

/// `AI.getFatiguePrice` in points of damage: dearer the closer it brings him to his limit.
pub(super) fn fatigue_price(a: &FlatActor, fatigue: i16) -> f32 {
    if fatigue <= 0 || !a.uses_fatigue() || is_all_in(a) { 0.0 } else { price(fatigue, a.fat, a.fat_max) }
}

/// `AI.getMountFatiguePrice`.
pub(super) fn mount_fatigue_price(a: &FlatActor, fatigue: i16) -> f32 {
    if fatigue <= 0 || !a.mount.riding || is_all_in(a) { 0.0 } else { price(fatigue, a.mount.fat, a.mount.fat_max) }
}

/// `AI.getTurnThreat`: damage a foe can answer with in one turn.
pub(super) fn turn_threat(b: &FlatBattleState, foe: usize, uid: usize) -> f32 {
    let t = &b.actors[foe];
    if t.morale == MORALE_FLEEING {
        return 0.0;
    }
    let cost = AttackProfile::reaction_of(t).ap_cost.max(1);
    let swings = (t.ap_max / cost).clamp(1, 2);
    let threat = swing_hurt(b, foe, uid) * f32::from(swings) * if can_couch_a_charge(t) { RIDER_THREAT } else { 1.0 };
    if t.is_ranged() {
        return threat.max(ARCHER_FLOOR);
    }
    if is_backliner(t) { threat.max(BACKLINER_THREAT) } else { threat }
}

/// Hitpoints with the armor on top (`getFocusWorth`).
pub(super) fn toughness(t: &FlatActor) -> f32 {
    f32::from(t.hp.max(1)) + WEAR * f32::from(t.body_arm.max(0) + t.head_arm.max(0))
}

/// Chance of a kill for damage that spreads by a quarter around `raw`.
pub(in crate::policy) fn kill_share(raw: f32, left: f32) -> f32 {
    ((raw / left.max(1.0) - 0.75) / 0.5).clamp(0.0, 1.0)
}

/// One weapon skill at one target.
#[derive(Copy, Clone, Debug)]
pub(super) struct Blow {
    pub target: usize,
    pub profile: AttackProfile,
    pub worth: f32,
    pub hurt: Hurt,
    /// Chance of a kill.
    pub kill: f32,
    /// The plain swing that spends whatever points are left.
    pub is_swing: bool,
}

/// Melee allies next to `tile` who still have their turn before them.
fn helpers(b: &FlatBattleState, uid: usize, tile: i16) -> i32 {
    let side = b.actors[uid].side;
    b.map.neighbors[tile as usize].iter().filter(|&&t| t >= 0).map(|&t| b.occ_actor[t as usize]).filter(|&o| {
        o >= 0 && o as usize != uid && {
            let a = &b.actors[o as usize];
            a.side == side && a.alive_on_map() && !a.is_ranged() && a.is_turn_done == 0
        }
    }).count() as i32
}

/// `AI.Strike.StunChance`; a mace in trained hands never fails to stun.
fn stun_chance(a: &FlatActor) -> f32 {
    if a.perks & PERK_MAST_MACE != 0 { 1.0 } else { 0.75 }
}

/// `AI.getStrikeWorth`: damage, the share of the foe's answers it saves, a kill, a stun.
pub(super) fn weigh(b: &FlatBattleState, uid: usize, foe: usize, profile: AttackProfile, is_swing: bool) -> Blow {
    let (a, t) = (&b.actors[uid], &b.actors[foe]);
    let blow = hurt(b, uid, foe, &profile);
    let threat = turn_threat(b, foe, uid);
    let dealt = blow.dealt();
    let left = f32::from(t.hp.max(1));
    let kill = blow.hit * kill_share(blow.raw, left);
    let is_out = t.is_stunned();
    let pending = if t.is_turn_done != 0 || is_out { 1.0 } else { KILL_PENDING };
    let mut worth = dealt + (dealt / toughness(t)).min(1.0) * threat * PROGRESS + kill * (threat * pending + 10.0);
    let helpers = helpers(b, uid, t.tile);
    if profile.is_stun && !is_out && t.flags & FL_IMM_STUN == 0 {
        let swing = AttackProfile::primary_of(a);
        let more = (a.ap - profile.ap_cost).max(0) / swing.ap_cost.max(1);
        let follow = hurt(b, uid, foe, &swing).damage * (f32::from(more) + helpers as f32 * 1.7) * STUN_OPENING;
        worth += blow.hit * stun_chance(a) * (1.0 - kill) * (threat * STUN_THREAT + 10.0 + follow);
    }
    if profile.sec_flags & SEC_FL_DEEP_IMPACT != 0 {
        worth += blow.hit * (1.0 - kill) * (blow.raw / left).min(1.0) * threat * PROGRESS;
    }
    if !is_out && t.effects & EFF_RIPOSTE != 0 && b.map.tile_dist(a.tile, t.tile) == 1 {
        worth -= (1.0 - blow.hit) * swing_hurt(b, foe, uid);
    }
    worth *= 1.0 + 0.05 * helpers.min(3) as f32;
    if t.morale == MORALE_FLEEING {
        worth *= 0.5;
    }
    Blow { target: foe, profile, worth: worth - fatigue_price(a, profile.fat_cost), hurt: blow, kill, is_swing }
}

/// Weapon skills the live AI compares here. Sweeps, shoves and leaps have behaviors of their own.
fn skills(a: &FlatActor) -> Vec<(AttackProfile, bool)> {
    if a.is_ranged() || a.disarm_turns != 0 && a.pri_is_wep != 0 {
        return Vec::new();
    }
    let n = usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS);
    let swing = a.lance_thrust_slot().filter(|_| a.mount.riding).or_else(|| a.primary_attack_slot_idx());
    let mut out = Vec::with_capacity(4);
    if swing.is_none() {
        out.push((AttackProfile::primary_of(a), true));
    }
    const OTHERS: u16 = SEC_FL_LUNGE | SEC_FL_DEVASTATING_BLOW | SEC_FL_FLAMING_ARROWS | SEC_FL_SHIELD_BREAK;
    for i in 0..n {
        let slot = &a.skill_slots[i];
        if slot.flags & SSLOT_FL_RANGED != 0 || a.is_live_slot_idx_root_unusable(i) {
            continue;
        }
        let profile = match slot.ssid {
            _ if swing == Some(i) || a.lance_poke_slot() == Some(i) => AttackProfile::primary_slot_of(a, i as i8),
            _ if a.slot_wep_meta[i] & SWEP_SLAY_MOUNT != 0 => continue,
            SSID_SECONDARY_ATTACK | SSID_RUPTURE | SSID_SPLIT_MAN | SSID_RF_HEAVY_CLEAVE | SSID_RF_GREAT_CLEAVE
                if slot.sec_flags16() & OTHERS == 0 =>
            {
                AttackProfile::from_secondary_slot(a, *slot, a.slot_dmg_meta[i], Some(i))
            }
            SSID_STUN => {
                let mut p = main_hand_skill(a, i);
                p.is_stun = true;
                p.dmg_mult = 0.50;
                p
            }
            SSID_DECAPITATE => {
                let mut p = main_hand_skill(a, i);
                p.is_decap = true;
                p
            }
            _ => continue,
        };
        out.push((profile, swing == Some(i)));
    }
    out
}

/// The main weapon attack at the price and range of another skill in slot `i`.
pub(super) fn main_hand_skill(a: &FlatActor, i: usize) -> AttackProfile {
    let mut p = AttackProfile::primary_of(a);
    (p.ap_cost, p.fat_cost) = a.blow_cost(i);
    (p.min_r, p.max_r) = a.slot_range_by_idx(i, 1, 1);
    p.fat_is_final = true;
    if a.slot_dmg_meta[i] != 0 {
        p.dmg_meta = a.slot_dmg_meta[i];
        p.no_hitchance = a.slot_dmg_meta[i] & SDMG_NO_HITCHANCE != 0;
    }
    p
}

/// Whether a melee skill reaches from one tile to the other.
pub(super) fn in_reach(b: &FlatBattleState, from: i16, to: i16, p: &AttackProfile) -> bool {
    (p.min_r.max(1)..=p.max_r).contains(&b.map.tile_dist(from, to))
        && (b.map.levels[from as usize] - b.map.levels[to as usize]).abs() <= 1
}

/// Every blow `uid` can pay for from where he stands.
pub(super) fn blows(b: &FlatBattleState, uid: usize) -> Vec<Blow> {
    let a = &b.actors[uid];
    let mut out = Vec::new();
    for (p, is_swing) in skills(a) {
        if a.ap < p.ap_cost || !a.can_afford_skill_fat(p.fat_cost) {
            continue;
        }
        for foe in 0..b.n_actors {
            let t = &b.actors[foe];
            let reach_ok = if a.is_airborne() {
                (p.min_r.max(1)..=p.max_r).contains(&b.map.tile_dist(a.tile, t.tile))
            } else {
                in_reach(b, a.tile, t.tile, &p)
            };
            if t.side != a.side && t.alive_on_map() && !t.non_combatant() && a.same_layer(t) && reach_ok {
                out.push(weigh(b, uid, foe, p, is_swing));
            }
        }
    }
    out
}

/// `AI.findBestStrikeOption`: the first blow counts with the swings the rest of the turn still pays for.
pub(super) fn best_blow(b: &FlatBattleState, uid: usize) -> Option<(Blow, f32)> {
    let a = &b.actors[uid];
    let blows = blows(b, uid);
    let filler = blows.iter().filter(|x| x.is_swing).map(|x| x.worth).fold(0.0, f32::max);
    let swing = AttackProfile::primary_of(a);
    let total = |x: &Blow| {
        let by_ap = (a.ap - x.profile.ap_cost) / swing.ap_cost.max(1);
        let by_fatigue = if a.uses_fatigue() { (a.fat_max - a.fat - x.profile.fat_cost) / swing.fat_cost.max(1) } else { by_ap };
        x.worth + f32::from(by_ap.min(by_fatigue).max(0)) * filler * 0.9
    };
    // Between equals the first skill of the list stays.
    blows.into_iter().map(|x| (total(&x), x)).reduce(|best, x| if x.0 > best.0 { x } else { best }).map(|(_, x)| (x, filler))
}
