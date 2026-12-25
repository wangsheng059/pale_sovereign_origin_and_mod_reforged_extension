//! Crusader rites and the devastating blow: who may use them now, and what they are worth from the saddle
//! (`mounts_ai_crusader.nut`). On foot `crusaders.rs` decides.

use super::strike::{fatigue_price, hurt, is_all_in, swing_hurt, target_value, Hurt, DAMAGE_VALUE};
use super::survey::{Outlook, Survey};
use crate::combat::{execute_attack, hostiles_around, AttackProfile};
use crate::policy::actions::*;
use crate::policy::crusader::execute_crusader_skill_rs;
use crate::policy::geometry::aoe_swing_tiles;
use crate::policy::special::execute_devastating_sweep_rs;
use crate::state::*;

/// `AI.Crusader.MaxRatio`: one skill never counts for more than this many plain swings.
const MAX_RATIO: f32 = 2.6;
const LETHAL: f32 = 1.35;
/// Holy damage of the smite.
const HOLY: f32 = 28.0;
const HOLY_UNDEAD: f32 = 35.0;
/// Mercy on the undead: the touch, then the baptism burn over two turns.
const MERCY_TOUCH: f32 = 13.0;
const MERCY_BURN: f32 = 40.0 * 0.85;
const MERCY_BURNING: f32 = 25.0;
/// Fatigue the inspiration takes off, action points it gives.
const INSPIRED_REST: i16 = 22;
const INSPIRED_AP: i16 = 3;

#[derive(Copy, Clone, Debug)]
pub(super) enum Rite {
    /// `CRUS_SUB_*` on this actor (-1 for the crusader himself).
    Skill(i16, i16),
    Blow(usize, AttackProfile),
    /// Aimed at this tile.
    Sweep(i16),
}

impl Rite {
    pub fn perform(&self, b: &mut FlatBattleState, uid: usize) -> bool {
        match *self {
            Rite::Skill(sub, target) => execute_crusader_skill_rs(b, uid, target, sub),
            Rite::Blow(target, profile) => execute_attack(b, uid, target, &profile),
            Rite::Sweep(tile) => execute_devastating_sweep_rs(b, uid, tile),
        }
    }
}

/// What a skill costs and how far it reaches.
#[derive(Copy, Clone, Debug)]
pub(super) struct Terms {
    pub ap: i16,
    pub fatigue: i16,
    min_r: i32,
    max_r: i32,
    /// Highest difference in height between the two.
    climb: i8,
}

impl Terms {
    pub fn reaches(&self, b: &FlatBattleState, from: i16, to: i16) -> bool {
        (self.min_r..=self.max_r).contains(&b.map.tile_dist(from, to))
            && (b.map.levels[from as usize] - b.map.levels[to as usize]).abs() <= self.climb
    }
}

/// `AI.getReadySkill`: `None` unless he can use the skill right now.
pub(super) fn ready(b: &FlatBattleState, uid: usize, sub: i16) -> Option<Terms> {
    let a = &b.actors[uid];
    let indicted_before = a.crus_indict_last_round >= 0 && a.crus_indict_last_round != b.round as i16;
    let pistol = a.is_crusader_indict_xbow();
    // Skill bit, slot, cost, range, whether nothing else forbids it, whether the live slot flag is out of date.
    let (bit, ssid, cost, range, open, stale) = match sub {
        CRUS_SUB_HOLY_SMITE => {
            (TAC_CRUS_HOLY_SMITE, SSID_CRUS_HOLY_SMITE, (4, 18), (1, 1), a.disarm_turns == 0 && a.can_use_holy_smite_wrath(), a.holy_wrath_known)
        }
        CRUS_SUB_INDICTMENT => {
            let open = a.crus_indict_uses > 0 && a.crus_indict_last_round != b.round as i16 && (!pistol || a.hp > 4);
            (TAC_CRUS_INDICTMENT, SSID_CRUS_INDICTMENT, (0, if pistol { 20 } else { 8 }), (1, 8), open, indicted_before)
        }
        CRUS_SUB_SANCTIFY => (TAC_CRUS_SANCTIFY, SSID_CRUS_SANCTIFY, (5, 22), (2, 6), a.crus_sanctify_cd == 0, false),
        CRUS_SUB_REDEMPTION => {
            (TAC_CRUS_REDEMPTION, SSID_CRUS_REDEMPTION, (5, 25), (1, 5), a.crus_redemption_cd == 0 && a.crus_redemption_uses > 0, false)
        }
        CRUS_SUB_BLESSING => (TAC_CRUS_BLESSING, SSID_CRUS_BLESSING, (4, 18), (1, 5), a.crus_blessing_cd == 0, false),
        CRUS_SUB_INSPIRATION => (TAC_CRUS_INSPIRATION, SSID_CRUS_INSPIRATION, (4, 20), (1, 2), a.crus_inspiration_uses > 0, false),
        CRUS_SUB_MERCY => (TAC_CRUS_MERCY, SSID_CRUS_MERCY, (4, 18), (1, 2), a.crus_mercy_cd == 0, false),
        CRUS_SUB_CLEANSE => (TAC_CRUS_CLEANSE, SSID_CRUS_CLEANSE, (4, 14), (1, 1), a.crus_cleanse_cd == 0, false),
        CRUS_SUB_FLAGELLATE => (TAC_CRUS_FLAGELLATE, SSID_CRUS_FLAGELLATE, (2, 0), (0, 0), a.crus_flagellate_cd == 0, false),
        _ => return None,
    };
    if a.tac_abil_mask & bit == 0 || !open || !stale && a.is_live_slot_root_unusable(ssid) {
        return None;
    }
    let (ap, fatigue) = a.slot_ap_fat(ssid, cost.0, cost.1);
    let (min_r, max_r) = a.slot_range(ssid, range.0, range.1);
    let climb = if sub == CRUS_SUB_HOLY_SMITE { 1 } else { 4 };
    (a.ap >= ap && a.can_afford_skill_fat(fatigue)).then_some(Terms { ap, fatigue, min_r, max_r, climb })
}

/// The devastating blow and the sweep share one cooldown.
pub(super) fn devastating_blow(b: &FlatBattleState, uid: usize) -> Option<AttackProfile> {
    let a = &b.actors[uid];
    if a.disarm_turns != 0 || b.round <= a.devastating_cd_until {
        return None;
    }
    let slot = (0..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)).find(|&i| {
        let s = &a.skill_slots[i];
        s.ssid == SSID_SECONDARY_ATTACK && s.sec_flags16() & SEC_FL_DEVASTATING_BLOW != 0 && !a.is_live_slot_idx_root_unusable(i)
    })?;
    AttackProfile::secondary_slot_of(a, slot as i16).filter(|p| a.ap >= p.ap_cost && a.can_afford_skill_fat(p.fat_cost))
}

pub(super) fn devastating_sweep(b: &FlatBattleState, uid: usize) -> Option<AttackProfile> {
    let a = &b.actors[uid];
    if a.disarm_turns != 0 || b.round <= a.devastating_cd_until || a.find_skill_slot(SSID_DEVASTATING_SWEEP).is_none()
        || a.is_live_slot_root_unusable(SSID_DEVASTATING_SWEEP)
    {
        return None;
    }
    let mut p = AttackProfile::primary_of(a);
    (p.ap_cost, p.fat_cost) = a.slot_ap_fat(SSID_DEVASTATING_SWEEP, 6, 35);
    p.fat_is_final = true;
    p.is_aoe = true;
    p.is_devastating = true;
    (p.min_r, p.max_r) = (1, 1);
    (a.ap >= p.ap_cost && a.can_afford_skill_fat(p.fat_cost)).then_some(p)
}

/// Enemies a sweep aimed at `tile` hits besides the one in front.
pub(super) fn swept(b: &FlatBattleState, uid: usize, tile: i16) -> Vec<usize> {
    let a = &b.actors[uid];
    let (arc, n) = aoe_swing_tiles(&b.map, a.tile, tile);
    arc[..n].iter().filter(|&&t| t != tile).map(|&t| b.occ_actor[t as usize]).filter(|&o| o >= 0).map(|o| o as usize)
        .filter(|&o| b.actors[o].side != a.side && b.actors[o].alive_on_map() && !b.actors[o].non_combatant()).collect()
}

/// `AI.getDealtValue`: damage in units of a plain attack, a plain swing at the same enemy being one.
fn dealt_value(b: &FlatBattleState, uid: usize, foe: usize, swing: &AttackProfile, dealt: f32) -> f32 {
    let usual = hurt(b, uid, foe, swing);
    target_value(b, foe, &usual).max(0.4) * (dealt / usual.dealt().max(8.0)).min(MAX_RATIO)
}

/// `AI.findBestCrusaderOption`: the best rite, its score, and whether it goes before everything else.
pub(super) fn from_saddle(b: &FlatBattleState, uid: usize, field: &Survey, standing: f32) -> Option<(Rite, f32, bool)> {
    let a = &b.actors[uid];
    let swing = AttackProfile::reaction_of(a);
    let mut best: Option<(Rite, f32, bool)> = None;
    let mut offer = |rite: Rite, value: f32, first: bool| {
        if value > 0.0 && best.as_ref().is_none_or(|x| value > x.1) {
            best = Some((rite, value, first));
        }
    };
    devastate(b, uid, field, &swing, &mut offer);
    if a.tac_abil_mask & TAC_CRUS_ANY != 0 {
        smite(b, uid, field, &swing, &mut offer);
        inspire(b, uid, field, standing, &swing, &mut offer);
        pity(b, uid, field, &swing, &mut offer);
    }
    best
}

/// `AI.scoreHolySmite`. Each hit adds wrath, so when both fit he swings first and smites afterwards.
fn smite(b: &FlatBattleState, uid: usize, field: &Survey, swing: &AttackProfile, offer: &mut impl FnMut(Rite, f32, bool)) {
    let a = &b.actors[uid];
    let Some(terms) = ready(b, uid, CRUS_SUB_HOLY_SMITE) else { return };
    let both = a.ap >= swing.ap_cost + terms.ap && a.can_afford_skill_fat(swing.fat_cost + terms.fatigue);
    let p = AttackProfile::primary_of(a);
    for f in field.foes.iter().filter(|f| terms.reaches(b, a.tile, f.tile)) {
        let t = &b.actors[f.uid];
        let undead = t.is_crusader_undead_target();
        let holy = if undead { HOLY_UNDEAD } else { HOLY };
        let blow = hurt(b, uid, f.uid, &p);
        let left = f32::from(t.hp);
        let kills = blow.raw + holy >= left && blow.hit >= 0.45;
        if both && !kills {
            continue;
        }
        let mut dealt = blow.damage + holy.min(left - blow.raw).max(0.0);
        if undead && !kills && t.crus_baptism_burn_turns <= 0 {
            dealt += (left - blow.raw - holy).clamp(0.0, 40.0) * 0.8;
        }
        let value = dealt_value(b, uid, f.uid, swing, dealt * blow.hit) * if kills { LETHAL } else { 1.0 } + 0.10 * blow.hit;
        offer(Rite::Skill(CRUS_SUB_HOLY_SMITE, f.uid as i16), value - fatigue_price(a, terms.fatigue) * DAMAGE_VALUE, false);
    }
}

/// `AI.scoreDevastatingBlow`: damage, the turns its shockwave costs the enemy, and a way out for the next charge.
fn devastate(b: &FlatBattleState, uid: usize, field: &Survey, swing: &AttackProfile, offer: &mut impl FnMut(Rite, f32, bool)) {
    let a = &b.actors[uid];
    let skills = [(devastating_blow(b, uid), false), (devastating_sweep(b, uid), true)];
    let alone = hostiles_around(b, uid, a.tile) == 1;
    for (p, sweeps) in skills.into_iter().filter_map(|(p, sweeps)| p.map(|p| (p, sweeps))) {
        for f in field.foes.iter().filter(|f| super::strike::in_reach(b, a.tile, f.tile, &p) && b.map.tile_dist(a.tile, f.tile) == 1) {
            let t = &b.actors[f.uid];
            let blow: Hurt = hurt(b, uid, f.uid, &p);
            let mut value = dealt_value(b, uid, f.uid, swing, blow.dealt());
            if blow.raw >= f32::from(t.hp) && blow.hit >= 0.45 {
                value *= LETHAL;
            }
            if sweeps {
                let sides = swept(b, uid, f.tile);
                if sides.is_empty() {
                    continue;
                }
                value += sides.iter().map(|&o| dealt_value(b, uid, o, swing, hurt(b, uid, o, &p).dealt()) * 0.9).sum::<f32>();
            }
            let behind = b.map.neighbors[f.tile as usize][b.map.direction_to(a.tile, f.tile)];
            let behind = if behind >= 0 { b.occ_actor[behind as usize] } else { -1 };
            for o in std::iter::once(f.uid).chain((behind >= 0).then_some(behind as usize)) {
                let shaken = &b.actors[o];
                if shaken.side != a.side && shaken.alive_on_map() && shaken.flags & FL_IMM_STUN == 0 && !shaken.is_stunned() {
                    value += 0.5 * DAMAGE_VALUE * swing_hurt(b, o, uid) * 1.5;
                }
            }
            if alone && t.flags & FL_IMM_KB == 0 && !t.is_rooted() && Outlook::of(b, uid, p.fat_cost, 0).ready {
                value += 0.35;
            }
            let rite = if sweeps { Rite::Sweep(f.tile) } else { Rite::Blow(f.uid, p) };
            offer(rite, value - fatigue_price(a, p.fat_cost) * DAMAGE_VALUE, false);
        }
    }
}

/// `AI.getInspirationValue`: three action points for two turns are worth the blows they buy.
fn inspiration_value(b: &FlatBattleState, field: &Survey, ally: usize) -> f32 {
    let a = &b.actors[ally];
    if a.is_ranged() || a.morale == MORALE_FLEEING || a.is_stunned() {
        return 0.0;
    }
    let Some((distance, foe)) = field.foes.iter().filter(|f| !f.fleeing).map(|f| (b.map.tile_dist(a.tile, f.tile), f.uid)).min() else {
        return 0.0;
    };
    let swing = AttackProfile::reaction_of(a);
    let cost = swing.ap_cost.max(1);
    let swings = a.ap_max / cost;
    let extra = (a.ap_max + INSPIRED_AP) / cost - swings;
    let mut reach = i32::from((a.ap_max + INSPIRED_AP - cost) / 2) + swing.max_r;
    if super::strike::can_couch_a_charge(a) && a.mount.cooldown <= 1 {
        reach = reach.max(i32::from(a.mount.charge.range) + 2);
    }
    let mut timing = match distance {
        d if d <= reach => 1.0,
        d if d <= reach + 3 => 0.55,
        _ => return 0.0,
    };
    if a.uses_fatigue() && a.fat_max - a.fat + INSPIRED_REST < swing.fat_cost * (swings + extra) {
        timing *= 0.6;
    }
    let mut value = DAMAGE_VALUE * swing_hurt(b, ally, foe) * 2.0 * timing * (f32::from(extra) + f32::from(swings) * 0.20);
    if a.uses_fatigue() && a.fat * 2 >= a.fat_max {
        value += 0.25;
    }
    if a.morale < MORALE_STEADY {
        value += 0.20;
    }
    if a.is_turn_done != 0 { value * 0.9 } else { value }
}

/// `AI.scoreInspiration`: free when his own charge or swing still fits behind it, otherwise it costs him that.
fn inspire(
    b: &FlatBattleState, uid: usize, field: &Survey, standing: f32, swing: &AttackProfile, offer: &mut impl FnMut(Rite, f32, bool),
) {
    let a = &b.actors[uid];
    let Some(terms) = ready(b, uid, CRUS_SUB_INSPIRATION) else { return };
    let mut price = fatigue_price(a, terms.fatigue) * DAMAGE_VALUE;
    let mut keeps = true;
    let left = a.ap - terms.ap;
    let short = |fatigue: i16| !a.can_afford_skill_fat(terms.fatigue + fatigue);
    let outlook = Outlook::of(b, uid, 0, 0);
    let can_charge_now = a.mount.cooldown == 0 && !a.mount.wheeled && !a.mount.charged && !a.is_rooted();
    if can_charge_now && outlook.ready && (left < outlook.cost.0 || short(outlook.cost.1)) {
        price += if field.line_holds { 0.25 } else { 0.90 };
        keeps = false;
    }
    if standing > 0.0 && (left < swing.ap_cost || short(swing.fat_cost)) {
        price += standing;
        keeps = false;
    }
    for ally in field.allies.iter().filter(|x| b.actors[x.uid].crus_prayer_turns <= 0 && terms.reaches(b, a.tile, x.tile)) {
        let value = inspiration_value(b, field, ally.uid) - price;
        offer(Rite::Skill(CRUS_SUB_INSPIRATION, ally.uid as i16), value, keeps && value >= 0.55);
    }
}

/// `AI.scoreMercy`: frees an ally of what weighs on him, or burns the undead past their armor.
fn pity(b: &FlatBattleState, uid: usize, field: &Survey, swing: &AttackProfile, offer: &mut impl FnMut(Rite, f32, bool)) {
    let a = &b.actors[uid];
    let Some(terms) = ready(b, uid, CRUS_SUB_MERCY) else { return };
    let price = fatigue_price(a, terms.fatigue) * DAMAGE_VALUE;
    for ally in field.allies.iter().filter(|x| terms.reaches(b, a.tile, x.tile)) {
        let t = &b.actors[ally.uid];
        let value = debuff_worth(t);
        if value > 0.0 {
            let value = value + 0.07 * hostiles_around(b, ally.uid, t.tile) as f32 + (1.0 - t.hp_pct()) * 0.3 - price;
            offer(Rite::Skill(CRUS_SUB_MERCY, ally.uid as i16), value, false);
        }
    }
    for f in field.foes.iter().filter(|f| b.actors[f.uid].is_crusader_undead_target() && terms.reaches(b, a.tile, f.tile)) {
        let t = &b.actors[f.uid];
        let left = f32::from(t.hp);
        let dealt = if t.crus_baptism_burn_turns > 0 { MERCY_BURNING } else { MERCY_TOUCH + MERCY_BURN }.min(left);
        let ends = match t.hp { ..=13 => 1.35, 14..=33 => 1.15, _ => 1.0 };
        offer(Rite::Skill(CRUS_SUB_MERCY, f.uid as i16), dealt_value(b, uid, f.uid, swing, dealt) * ends - price, false);
    }
}

/// `AI.Crusader.Debuffs`.
fn debuff_worth(t: &FlatActor) -> f32 {
    let when = |yes: bool, worth: f32| if yes { worth } else { 0.0 };
    when(t.is_sleeping(), if t.is_turn_done != 0 { 0.45 } else { 0.90 }) + when(is_dazed(t), 0.35) + when(is_bleeding(t), 0.30)
        + when(has_spider_poison(t), 0.25) + when(is_poisoned(t), 0.25)
}

pub(super) fn is_dazed(t: &FlatActor) -> bool {
    t.daze_turns > 0 || t.effects & EFF_DAZED != 0 || t.rf_dazed_turns > 0
}

pub(super) fn is_bleeding(t: &FlatActor) -> bool {
    t.bleed_stacks > 0 || t.bleed_turns > 0 || t.mp_dot_mask & MP_DOT_BLEED != 0
}

pub(super) fn has_spider_poison(t: &FlatActor) -> bool {
    t.spider_poison_turns > 0 || t.spider_poison_stacks > 0 || t.effects2 & EFF2_SPIDER_POISON != 0
}

pub(super) fn is_poisoned(t: &FlatActor) -> bool {
    t.poison_turns > 0 || t.effects & EFF_POISONED != 0 || t.effects2 & EFF2_HAS_GEN_POISON != 0
}

/// `AI.getSmiteFollowUp`: holy damage of the smite that still fits after a charge; the hit of the lance gives the
/// second stack of wrath.
pub(super) fn smite_after_charge(a: &FlatActor, ap: i16, fatigue_spent: i16) -> f32 {
    if a.tac_abil_mask & TAC_CRUS_HOLY_SMITE == 0 || a.holy_wrath < 1 {
        return 0.0;
    }
    let (cost, fatigue) = a.slot_ap_fat(SSID_CRUS_HOLY_SMITE, 4, 18);
    if ap >= cost && (is_all_in(a) || a.can_afford_skill_fat(fatigue_spent + fatigue)) { HOLY } else { 0.0 }
}
