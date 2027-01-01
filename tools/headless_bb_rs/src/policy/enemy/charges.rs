//! Which charge an enemy rider makes, or whether he makes none (`scoreChargePlan`, `findBestChargeOption`,
//! `findBestSpectralChargeOption` of `mounts_ai.nut`). Values are in units of a plain attack's score.

use super::rites::smite_after_charge;
use super::strike::{
    fatigue_price, hurt, in_reach, is_backliner, kill_share, mount_fatigue_price, target_value, toughness, turn_threat,
    weigh, Hurt, DAMAGE_VALUE,
};
use super::survey::{can_follow, is_bad_tile, is_bracing, Survey};
use crate::combat::{
    can_charge_from, charge_price, charge_price_at, charge_range, charge_strike, each_charge, hostiles_around_layer, is_startled_at, smashed_shield, spectral_damage, AttackProfile,
    ChargeMode, ChargePlan, Launch,
};
use crate::hex::{compute_reachable, zoc_count_at_layer, ReachGrid};
use crate::state::*;

/// A charge worth no more than this is not made for its own sake.
const MIN_NET: f32 = 0.35;
/// `AI.keepSpareCharge`: still better than walking into the same contact.
const MIN_SPARE: f32 = -0.60;
/// Tiles to start from that get a full search.
const MAX_LAUNCHES: usize = 16;
const TARGET: f32 = 1.15;
const KILL: f32 = 0.95;
const FOCUS: f32 = 2.5;
const LINE_GAP: f32 = 0.30;
const LONE_RISK: f32 = 0.10;
/// What a follow-up blow, an ally's cover and the like count per point of damage.
const FOLLOW_UP: f32 = 0.012;

#[derive(Copy, Clone, Debug)]
pub(super) struct Run {
    pub start: Launch,
    pub steps: i8,
    /// Gross grid quote, before after_move credits eligible steps.
    pub walk_ap: i16,
    pub plan: ChargePlan,
    pub net: f32,
}

#[derive(Default)]
pub(super) struct Choice {
    pub best: Option<Run>,
    /// Too weak to be made for its own sake, but without a trap at its end.
    pub spare: Option<Run>,
}

// One call to choose() evaluates multiple paths on one immutable board.
// Only reuse terms independent of the start, route, landing and ram damage.
#[derive(Default)]
struct TargetScores {
    threat: Option<f32>,
    brace: Option<Hurt>,
    last_weapon: Option<(AttackProfile, Hurt)>,
    follow: [Option<f32>; 2],
}

#[derive(Default)]
struct RouteScores(Vec<(usize, TargetScores)>);

impl RouteScores {
    fn for_target(&mut self, target: usize) -> &mut TargetScores {
        // Most charges have one or two targets. Allocate only on a legal route.
        let i = self.0.iter().position(|(id, _)| *id == target).unwrap_or_else(|| {
            self.0.push((target, TargetScores::default()));
            self.0.len() - 1
        });
        &mut self.0[i].1
    }
}

/// What the plan does to its target (`estimateChargeOutcome`).
struct Outcome {
    /// Chance that the target meets the horse with his spear, and what that costs the rider.
    brace_hit: f32,
    brace_hurt: f32,
    weapon: Hurt,
    total: f32,
    lethal: f32,
    ram_kills: bool,
    ram_dismounts: bool,
    pull_dismounts: f32,
}

/// The seat of an enemy rider after the ram.
struct Seat {
    dur: i32,
    thrown: bool,
}

fn ram_damage(b: &FlatBattleState, target: usize, ram: f32) -> (f32, f32, Option<Seat>) {
    let t = &b.actors[target];
    let armor = f32::from(t.body_arm.max(0));
    let hp = ram * 0.2 + (ram * 0.8 - armor).max(0.0);
    let wear = armor.min(ram);
    let m = &t.mount;
    if !m.is_solid() {
        return (hp, wear, None);
    }
    let out = split(&SplitInput {
        hp: hp as i32, wear: wear as i32, raw_hp: hp as i32, raw_wear: wear as i32, share: m.share,
        durability: m.dur.into(), saddle: m.saddle.into(), direct: 0.2, kind: HitKind::Normal, loss_mult: 1.0,
        wing_floor: 0,
    });
    let dur = i32::from(m.dur) - out.durability_loss;
    (out.rider_hp as f32, wear, Some(Seat { dur, thrown: dur <= 0 }))
}

fn outcome(b: &FlatBattleState, uid: usize, plan: &ChargePlan, scores: &mut TargetScores) -> Outcome {
    let (a, t) = (&b.actors[uid], &b.actors[plan.target]);
    let (mut brace_hit, mut brace_hurt) = (0.0, 0.0);
    if plan.brace {
        let blow = *scores.brace.get_or_insert_with(|| hurt(b, plan.target, uid, &AttackProfile::primary_of(t)));
        brace_hit = blow.hit;
        brace_hurt = blow.dealt() * if a.mount.blocks_spears && a.mount.saddle > 0 { 0.75 } else { 1.0 };
    }
    // A thrust that lands leaves only half the weight behind the ram.
    let ram = brace_hit * plan.ram.braced_total as f32 + (1.0 - brace_hit) * plan.ram.total as f32;
    let (ram_hp, wear, seat) = ram_damage(b, plan.target, ram);
    let hp = f32::from(t.hp);
    let ram_kills = ram_hp >= hp;
    let ram_dismounts = seat.as_ref().is_some_and(|s| s.thrown);
    let mut weapon = Hurt::default();
    let mut total = ram_hp + wear * 0.35;
    let mut lethal = 1.0;
    if let Some(p) = charge_strike(b, uid, plan).filter(|_| !ram_kills) {
        // Check the whole resolved profile, including lance run, pincer and dive modifiers.
        weapon = match &scores.last_weapon {
            Some((prev, value)) if *prev == p => *value,
            _ => {
                let value = hurt(b, uid, plan.target, &p);
                scores.last_weapon = Some((p, value));
                value
            }
        };
        total += weapon.dealt() + smashed_shield(b, uid, plan.target, &p, weapon.hit);
        let mut on_hit = weapon.raw + wear * 0.25;
        if a.mount.has_perk(HORSE_TRAMPLE) && plan.len >= usize::from(a.mount.charge.trample_min) {
            let (low, high) = TRAMPLE_DAMAGE[usize::from(a.mount.tier).min(5)];
            let hooves = (low + high) as f32 * 0.5;
            total += hooves * weapon.hit;
            on_hit += hooves * 0.45;
        }
        lethal = weapon.hit * kill_share(on_hit, hp - ram_hp);
    }
    let shaky = seat.is_some_and(|s| {
        !s.thrown && (s.dur * 100 < i32::from(t.mount.pull_threshold) * i32::from(t.mount.dur_max) || s.dur <= i32::from(t.mount.pull_loss))
    });
    let pull_dismounts = if a.mount.charge.push > 0 && shaky && !ram_kills && !t.is_rooted() { weapon.hit } else { 0.0 };
    Outcome { brace_hit, brace_hurt, weapon, total, lethal, ram_kills, ram_dismounts, pull_dismounts }
}

/// `AI.predictWallSlam`: `(pushed, slammed into something, levels fallen)`.
fn push(b: &FlatBattleState, plan: &ChargePlan, tiles: u8) -> (bool, bool, i32) {
    let t = &b.actors[plan.target];
    if tiles == 0 || t.is_rooted() || t.flags & FL_IMM_KB != 0 || t.mount.is_solid() {
        return (false, false, 0);
    }
    let Some(dir) = b.map.neighbors[plan.landing() as usize].iter().position(|&n| n == t.tile) else { return (false, false, 0) };
    let level = |tile: i16| i32::from(b.map.levels[tile as usize]);
    let open = |from: i16, way: usize| {
        let next = b.map.neighbors[from as usize][way];
        (next >= 0 && b.occ_actor[next as usize] < 0 && b.map.static_blocked[next as usize] == 0 && level(next) - level(from) <= 1)
            .then_some(next)
    };
    let fall = |to: i16| (level(t.tile) - level(to) - 1).max(0);
    if tiles == 1 {
        return match [0, 5, 1].into_iter().find_map(|turn| open(t.tile, (dir + turn) % 6)) {
            Some(to) => (true, false, fall(to)),
            None => (false, true, 0),
        };
    }
    let mut at = t.tile;
    for _ in 0..tiles {
        match open(at, dir) {
            Some(next) => at = next,
            None => return (at != t.tile, true, fall(at)),
        }
    }
    (true, false, fall(at))
}

/// `AI.countEscapeTiles` is zero: no way out of the landing tile.
fn is_trapped(b: &FlatBattleState, uid: usize, landing: i16, end_air: bool) -> bool {
    let a = &b.actors[uid];
    let free = |from: i16| {
        b.map.neighbors[from as usize].into_iter().filter(move |&n| {
            n >= 0 && b.occ_actor[n as usize] < 0 && b.map.static_blocked[n as usize] == 0
                && (end_air || (b.map.levels[n as usize] - b.map.levels[from as usize]).abs() <= 1)
        })
    };
    let calm = |tile: i16| zoc_count_at_layer(b, tile, a.side, end_air) == 0;
    !free(landing).any(|n| calm(n) || a.mount.wheel_range >= 2 && free(n).any(calm))
}

/// `AI.isHighValueUndead`.
fn is_undead_leader(t: &FlatActor) -> bool {
    t.is_pale_mentor() || t.is_lich() || t.is_pale_ghost() || t.effects & EFF_GHOST_RACIAL != 0
        || t.is_pale_perm_undead() && (t.hp_max >= 85 || t.body_arm_max >= 180)
}

/// Another ally with a horse still to come from the other side (`AI.getPincerSetup`).
fn pincer_setup(b: &FlatBattleState, field: &Survey, plan: &ChargePlan) -> f32 {
    let tile = b.actors[plan.target].tile;
    if b.cavalry_round.pincered >> plan.target.min(63) & 1 != 0 {
        return 0.0;
    }
    let mine = b.map.direction_to(tile, plan.landing());
    field.allies.iter().filter(|a| can_follow(b, a.uid, tile)).map(|a| {
        let gap = b.map.direction_to(tile, a.tile).abs_diff(mine);
        match gap.min(6 - gap) { 3 => 0.10, 2 => 0.07, _ => 0.0 }
    }).fold(0.0, f32::max)
}

/// The preferences of each kind of mount and each army.
fn family_bonus(b: &FlatBattleState, uid: usize, field: &Survey, plan: &ChargePlan, crowd: i32) -> f32 {
    let (a, t) = (&b.actors[uid], &b.actors[plan.target]);
    let rules = &a.mount.charge;
    let landing = plan.landing();
    // Vanilla terrain types; the map holds them one higher.
    let on = |tile: i16, kind: u8| b.map.tile_types[tile as usize] == kind + 1;
    let (forest, swamp) = (4, 6);
    let backliner = is_backliner(t);
    let wounded = t.hp_pct() <= 0.60;
    let fleeing = t.morale == MORALE_FLEEING;
    let pushed = push(b, plan, rules.push);
    let crowded = |cost: f32| if crowd >= 3 { -cost } else { 0.0 };
    let when = |yes: bool, value: f32| if yes { value } else { 0.0 };
    match a.mount.family {
        MountFamily::Horse => {
            let straight = plan.turn_at.is_none() && plan.len >= 3;
            let mut bonus = when(straight, 0.35 + (plan.len as f32 - 3.0) * 0.20)
                - when(plan.turn_at.is_some() && rules.flags & CHARGE_TURN_DOWNGRADES != 0, 0.18)
                + when(pushed.2 > 0, 0.30)
                - when(is_bracing(t) && plan.pincer == 0, 0.35);
            if t.effects & (EFF_SHIELDWALL | EFF_RIPOSTE) != 0 {
                bonus += if pushed.0 { 0.35 } else { -0.15 };
            }
            bonus + army_bonus(b, uid, field, plan)
        }
        MountFamily::Wolf => {
            when(on(landing, forest) || on(a.tile, forest), 0.35) + when(wounded, 0.50) + when(backliner, 0.55) + when(fleeing, 0.30)
                + when(t.flags & FL_IMM_BLEED == 0, 0.20)
                - when(t.has_shield() && t.body_arm >= 180 && t.hp_pct() > 0.70, 0.45) + crowded(0.40)
        }
        MountFamily::Hyena => {
            when((80..=280).contains(&t.body_arm), 0.40) + when(wounded || backliner, 0.45) + when(fleeing, 0.25) + crowded(0.35)
        }
        MountFamily::Boar => {
            let movable = t.flags & FL_IMM_KB == 0;
            let stuns = pushed.1 && t.flags & FL_IMM_STUN == 0 && !t.is_stunned() && movable && !t.is_rooted();
            let slam = if stuns { 0.85 } else { when(pushed.0, 0.25 + pushed.2 as f32 * 0.25) };
            slam + when(on(landing, swamp), 0.30) - when(!movable || t.flags & FL_IMM_STUN != 0, 0.55) + when(t.body_arm >= 150, 0.20)
        }
        MountFamily::Camel => {
            let near = |tile: i16, range: i32| b.map.tile_dist(tile, landing) <= range;
            let horses = field.foes.iter().filter(|f| {
                let m = &b.actors[f.uid].mount;
                m.riding && m.family == MountFamily::Horse && near(f.tile, 2)
            }).count();
            when(a.mount.bog_tolerance && crowd == 2, 0.25) + 0.50 * horses.min(2) as f32
                + when(field.allies.iter().any(|a| a.ranged && near(a.tile, 3)), 0.25)
        }
        MountFamily::Hellhound => {
            when(backliner, 0.85) + when(t.is_turn_done == 0 && t.grave_chill_turns <= 0, 0.25) + when(plan.zones > 0, 0.20) + crowded(0.50)
        }
        MountFamily::Serpent => {
            when(on(landing, swamp), 0.20) + when(t.body_arm >= 100, 0.20) + when(backliner, 0.40) + crowded(0.30)
        }
        MountFamily::Pegasus => {
            let straight = plan.turn_at.is_none() && plan.len >= 3;
            when(straight, 0.40) + when(backliner, 0.65) + when(pushed.0, 0.25) - when(is_bracing(t) && plan.pincer == 0, 0.45) + crowded(0.45)
        }
        MountFamily::Gryphon => {
            when(t.body_arm >= 120, 0.35) + when(backliner, 0.55) + when(wounded, 0.30) - when(is_bracing(t) && plan.pincer == 0, 0.35) + crowded(0.25)
        }
        MountFamily::Wyvern => {
            when(!t.is_undead(), 0.25) + when(backliner, 0.55) + when(t.body_arm >= 100, 0.20) + crowded(0.30)
        }
        MountFamily::Raptor | MountFamily::Vulture | MountFamily::GiantBat => {
            when(backliner, 0.70) + when(wounded, 0.55) + when(fleeing, 0.35) - when(t.body_arm >= 160 && t.hp_pct() > 0.65, 0.50) + crowded(0.60)
        }
        MountFamily::Mammoth => crate::combat::mammoth::line(b, uid, plan.target, landing, true).bonus(b,uid),
        MountFamily::Spider | MountFamily::Other => 0.0,
    }
}

/// Heavy horse keeps to the army it belongs to.
fn army_bonus(b: &FlatBattleState, uid: usize, field: &Survey, plan: &ChargePlan) -> f32 {
    let a = &b.actors[uid];
    let landing = plan.landing();
    let allies = |walkers: bool| {
        field.allies.iter().filter(|x| x.walker || !walkers).map(|x| b.map.tile_dist(x.tile, landing)).min().unwrap_or(99)
    };
    if a.tac_abil_mask & TAC_CRUS_ANY != 0 {
        let company = if allies(false) <= 3 { 0.20 } else if b.round <= 2 { -0.45 } else { 0.0 };
        return company + if is_undead_leader(&b.actors[plan.target]) { 0.55 } else { 0.0 };
    }
    if a.mount.light {
        return 0.0;
    }
    if a.flags & FL_SKELETON != 0 {
        return match allies(true) {
            ..=4 => 0.25,
            99 => 0.0,
            far => -0.35 * (far - 4) as f32,
        };
    }
    // Knights do not throw themselves at the enemy before the infantry has met him.
    let lone = b.round <= 2 && plan.pincer == 0 && !field.contact && allies(false) >= 4;
    if lone && !a.is_undead() { -1.35 } else { 0.0 }
}

/// Dangers every landing shares: no help, a wounded rider, the price in stamina.
fn landing_risk(b: &FlatBattleState, uid: usize, field: &Survey, plan: &ChargePlan, start: &Launch) -> f32 {
    let a = &b.actors[uid];
    let Some((_, fatigue, mount_fat)) = charge_price_at(b, uid, plan.spectral, start.tile) else { return 99.0 };
    LONE_RISK * field.unsupported(b, plan.landing()) + LINE_GAP * field.line_gap(b, plan.landing())
        + (fatigue_price(a, fatigue) + mount_fatigue_price(a, mount_fat + start.fat)) * DAMAGE_VALUE
        + (0.45 - a.hp_pct()).max(0.0) * 1.8
}

/// `AI.getChargeFollowUp`: what the points left at the landing tile still buy.
fn follow_up(b: &FlatBattleState, uid: usize, plan: &ChargePlan, start: &Launch, lethal: f32, scores: &mut RouteScores) -> f32 {
    let a = &b.actors[uid];
    let Some((ap, fatigue, mount_fat)) = charge_price_at(b, uid, plan.spectral, start.tile) else { return 0.0 };
    let left = a.ap - start.ap - ap;
    let landing = plan.landing();
    let mut around = |p: &AttackProfile, slot: usize| {
        (0..b.n_actors).filter(|&o| {
            let t = &b.actors[o];
            t.side != a.side && t.alive_on_map() && !t.non_combatant() && in_reach(b, landing, t.tile, p)
        }).map(|o| {
            // Both profiles are fixed for the rider. Reach and survival vary by route.
            let worth = *scores.for_target(o).follow[slot].get_or_insert_with(|| weigh(b, uid, o, *p, false).worth);
            worth * if o == plan.target { 1.0 - lethal } else { 1.0 }
        }).fold(0.0, f32::max)
    };
    let swing = AttackProfile::reaction_of(a);
    let mut best = 0.0f32;
    if left >= swing.ap_cost && (!a.uses_fatigue() || a.fat_max - a.fat - fatigue >= swing.fat_cost) {
        best = around(&swing, 0);
    }
    if a.mount.fat_left() - start.fat - mount_fat >= FAT_BITE && left >= 3 {
        if let Some(bite) = crate::combat::mount_strike(a) {
            best = best.max(around(&bite, 1));
        }
    }
    best
}

/// The smite a crusader can still land behind his charge: on top of a second swing, or in place of it.
fn smite_value(b: &FlatBattleState, uid: usize, start: &Launch, weapon: &Hurt) -> f32 {
    let a = &b.actors[uid];
    let Some((ap, fatigue, _)) = charge_price_at(b, uid, false, start.tile) else { return 0.0 };
    let left = a.ap - start.ap - ap;
    let holy = smite_after_charge(a, left, fatigue);
    if holy <= 0.0 {
        0.0
    } else if left >= AttackProfile::reaction_of(a).ap_cost {
        holy * weapon.hit * FOLLOW_UP
    } else {
        0.15 + (weapon.damage + holy * weapon.hit) * weapon.hit * FOLLOW_UP
    }
}

/// Net worth of a charge on hooves (`AI.scoreChargePlan`).
fn net_of(b: &FlatBattleState, uid: usize, field: &Survey, plan: &ChargePlan, start: &Launch, scores: &mut RouteScores) -> f32 {
    let (a, t) = (&b.actors[uid], &b.actors[plan.target]);
    let m = &a.mount;
    let target = scores.for_target(plan.target);
    let out = outcome(b, uid, plan, target);
    let landing = plan.landing();
    let end_air = plan.mode == ChargeMode::Air;
    let crowd = hostiles_around_layer(b, a.side, landing, end_air);
    let focus = (out.total / toughness(t)).min(1.0) * *target.threat.get_or_insert_with(|| turn_threat(b, plan.target, uid));
    let mut value = target_value(b, plan.target, &out.weapon) * TARGET + (out.total + FOCUS * focus) * DAMAGE_VALUE
        + (if out.ram_kills { KILL + 0.10 } else { KILL }) * out.lethal
        + if out.ram_dismounts { 0.55 } else { 0.0 } + 0.75 * out.pull_dismounts
        + match plan.pincer { 0 => pincer_setup(b, field, plan), 1 => 0.45, _ => 0.80 };
    if m.has_perk(HORSE_TRAMPLE) {
        value += 0.35 * out.lethal;
    }
    if m.has_perk(HORSE_HOOVES) {
        value += 0.15 * crowd.min(3) as f32;
    }
    value += follow_up(b, uid, plan, start, out.lethal, scores) * FOLLOW_UP;
    if !out.ram_kills {
        value += smite_value(b, uid, start, &out.weapon);
    }

    let mut risk = plan.hazard as f32 * if plan.mode.ignores_pushback(a) { 0.45 } else { 2.20 };
    if plan.brace {
        let ram_loss = (plan.ram.total - plan.ram.braced_total) as f32 * out.brace_hit;
        risk += 0.55 + out.brace_hurt * 0.022 + ram_loss * 0.025;
    }
    if m.charge.flags & CHARGE_IGNORE_ZOC == 0 {
        risk += plan.zones as f32 * 0.70;
    }
    if plan.startled {
        risk += 0.45;
    }
    // `M.bog`: a tolerant mount takes two enemies for one.
    let bogged = if m.bog_tolerance && crowd == 2 { 1 } else { crowd };
    risk += match bogged { ..=1 => 0.0, 2 => 0.30, 3 => 0.95, n => 1.85 + 0.40 * (n - 4) as f32 };
    if i32::from(m.dur) * 100 < i32::from(m.pull_threshold) * i32::from(m.dur_max) {
        risk += 0.50 + crowd as f32 * 0.25 + if is_bracing(t) { 0.45 } else { 0.0 };
    }
    if crowd >= 2 {
        if is_trapped(b, uid, landing, end_air) {
            risk += 0.55;
        }
        let gap = field.ally_distance(b, landing);
        if gap >= 5 {
            risk += 0.45 + (gap.min(20) - 4) as f32 * 0.15;
        }
    }
    risk += f32::from(start.ap) * 0.08 + f32::from(start.fat) * 0.008 + landing_risk(b, uid, field, plan, start);
    if super::strike::is_all_in(a) {
        risk *= 0.2;
    }
    value + family_bonus(b, uid, field, plan, crowd) - risk
}

/// Net worth of a charge through the ranks: the souls it drains on the way count as well.
fn spectral_net(b: &FlatBattleState, uid: usize, field: &Survey, plan: &ChargePlan, scores: &mut RouteScores) -> f32 {
    let (a, t) = (&b.actors[uid], &b.actors[plan.target]);
    let start = Launch { tile: a.tile, ap: 0, fat: 0 };
    let (per_passed, impact) = spectral_damage(b, uid);
    let impact = impact as f32;
    let weapon = hurt(b, uid, plan.target, &AttackProfile::reaction_of(a));
    let bonus = (plan.ram.distance + plan.ram.tier) as f32 * if plan.brace { 0.40 } else { 1.0 };
    let lethal = weapon.hit * kill_share(weapon.raw + impact + bonus * 0.65, f32::from(t.hp));
    let value = target_value(b, plan.target, &weapon) * 1.05
        + plan.passed as f32 * (0.40 + per_passed as f32 * 0.025)
        + weapon.hit * (impact * 0.032 + bonus * 0.024 + weapon.damage * DAMAGE_VALUE) + KILL * lethal
        + follow_up(b, uid, plan, &start, lethal, scores) * FOLLOW_UP
        + match plan.pincer { 0 => 0.0, 1 => 0.40, _ => 0.70 }
        + if t.body_arm >= 150 { 0.45 } else { 0.15 } + if is_backliner(t) { 0.35 } else { 0.0 };
    let end_air = plan.mode == ChargeMode::Air;
    let mut risk = plan.hazard as f32 * 2.0 + if plan.brace { 0.55 } else { 0.0 } + if plan.startled { 0.60 } else { 0.0 }
        + hostiles_around_layer(b, a.side, plan.landing(), end_air) as f32 * 0.28 + landing_risk(b, uid, field, plan, &start);
    if super::strike::is_all_in(a) {
        risk *= 0.2;
    }
    value - risk
}

fn unsafe_landing(b: &FlatBattleState, uid: usize, plan: &ChargePlan) -> bool {
    let a = &b.actors[uid];
    let t = plan.landing();
    plan.mode != ChargeMode::Air
        && (crate::policy::frontier_skills::exposure::harmful_on_landing(b, a, t)
            || !a.front.has(crate::state::frontier::BOG) && b.field.muddy(t, b.round))
}

/// Resolve a real second decision. A target change, an interrupted move,
/// another skill or an occupied landing cancels the order without spending AP.
pub(crate) fn resume(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(order) = b.actors[uid].mount.pending_charge.take() else { return false };
    let a = &b.actors[uid];
    let target = usize::from(order.target);
    if b.skill_exec_seq != order.sequence || a.tile != order.origin || !a.alive_on_map()
        || !a.mount.riding || a.is_turn_done != 0 || a.is_captive() || a.is_sleeping()
        || a.is_rider_stunned_aloft() || a.morale == MORALE_FLEEING || target >= b.n_actors
        || b.actors[target].tile != order.target_tile || !RiderAction::Charge.ready(a) {
        return false;
    }
    let here = Launch { tile: a.tile, ap: 0, fat: 0 };
    if !can_charge_from(b, uid, &here, false) {
        return false;
    }
    let mut selected: Option<ChargePlan> = None;
    each_charge(b, uid, &here, target, false, |p| {
        if p.landing() == order.landing && !unsafe_landing(b, uid, &p)
            && selected.is_none_or(|prev| p.score > prev.score) {
            selected = Some(p);
        }
    });
    selected.is_some_and(|p| crate::combat::execute_charge(b, uid, &p))
}

/// `AI.findBestChargeOption` and the spectral one. `standing`: worth of the best attack without a charge.
pub(super) fn choose(
    b: &FlatBattleState, uid: usize, field: &Survey, standing: f32, grid: Option<&ReachGrid>,
) -> Choice {
    let mut out = Choice::default();
    let a = &b.actors[uid];
    if (!a.is_flyer() && a.mount.charge.ram_len == 0) || a.mount.cooldown > 0
        || a.mount.charged || a.mount.wheeled || a.mount.disengaged || a.is_rooted() || a.is_stunned() {
        return out;
    }
    let bar = MIN_NET.max(standing * 0.98);
    let mut scores = RouteScores::default();
    let here = Launch { tile: a.tile, ap: 0, fat: 0 };
    if RiderAction::Spectral.ready(a) && can_charge_from(b, uid, &here, true) {
        for foe in &field.foes {
            each_charge(b, uid, &here, foe.uid, true, |plan| {
                if unsafe_landing(b, uid, &plan) {
                    return;
                }
                let net = spectral_net(b, uid, field, &plan, &mut scores);
                if net > bar && out.best.is_none_or(|o| net > o.net) {
                    out.best = Some(Run { start: here, steps: 0, walk_ap: 0, plan, net });
                }
            });
        }
    }
    if RiderAction::Charge.ready(a) && can_charge_from(b, uid, &here, false) {
        search(b, uid, field, &here, (0, 0), bar, &mut out, &mut scores);
    }
    let engaged = zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) > 0;
    let Some((ap, fat, mount_fat)) = charge_price(b, uid, false).filter(|_| !engaged) else { return out };
    // The flight grid already quotes the discounted price. A ground mount
    // must front gross AP and receives the refund at movement finish.
    let refund = if a.mount.light && !a.is_airborne() { 2 - i16::from(a.mount.refunded.min(2)) } else { 0 };
    let budget = (a.ap - ap + refund).min(a.ap);
    let range = i32::from(charge_range(a));
    if a.ap <= ap || budget < 1 || !a.can_afford_skill_fat(fat) || range < 2
        || !field.foes.iter().any(|f| b.map.tile_dist(a.tile, f.tile) <= range + 1 + i32::from(a.ap - ap)) {
        return out;
    }
    let own_grid;
    let grid = match grid {
        Some(g) => g,
        None => {
            own_grid = compute_reachable(b, uid, budget);
            &own_grid
        }
    };
    let spare = if a.mount.mammoth_trait(MountState::SNOW_HARNESS) {
        // A different origin may carry the snow discount. The exact price
        // is checked before ranking, even on a path crossing a snow line.
        a.mount.fat_left()
    } else {
        a.mount.fat_left() - mount_fat
    };
    for tile in launch_tiles(b, uid, field, grid, spare, a.ap - ap) {
        let t = tile as usize;
        let start = Launch { tile, ap: a.net_move_ap(grid.best_ap[t], grid.best_steps[t]), fat: grid.best_fat[t] };
        if can_charge_from(b, uid, &start, false) {
            search(b, uid, field, &start, (grid.best_steps[t], grid.best_ap[t]), bar, &mut out, &mut scores);
        }
    }
    out
}

/// Tiles worth starting from, the longest runs at the best targets first.
fn launch_tiles(b: &FlatBattleState, uid: usize, field: &Survey, grid: &ReachGrid, spare_fat: i16, spare_ap: i16) -> Vec<i16> {
    let a = &b.actors[uid];
    let range = i32::from(charge_range(a));
    let mut tiles: Vec<(f32, i16)> = grid.reachable[..grid.n_reach].iter().filter_map(|&tile| {
        let t = tile as usize;
        if grid.best_ap[t] > a.ap || a.net_move_ap(grid.best_ap[t], grid.best_steps[t]) > spare_ap
            || grid.best_fat[t] > spare_fat || zoc_count_at_layer(b, tile, a.side, a.is_airborne()) > 0 || is_bad_tile(b, uid, tile)
            || is_startled_at(b, uid, tile)
        {
            return None;
        }
        if a.mount.mammoth_trait(MountState::SNOW_HARNESS)
            && charge_price_at(b, uid, false, tile).is_none_or(|(_, _, mf)| mf + grid.best_fat[t] > spare_fat) {
            return None;
        }
        let best = field.foes.iter().filter_map(|f| {
            let distance = b.map.tile_dist(tile, f.tile);
            (2..=range + 1).contains(&distance).then(|| (distance as f32 - 1.0) / range as f32 + f.weight(b, uid))
        }).fold(f32::NEG_INFINITY, f32::max);
        best.is_finite().then(|| (best - b.map.tile_dist(a.tile, tile) as f32 * 0.08, tile))
    }).collect();
    tiles.sort_by(|x, y| y.0.total_cmp(&x.0));
    tiles.truncate(MAX_LAUNCHES);
    tiles.into_iter().map(|(_, tile)| tile).collect()
}

fn search(
    b: &FlatBattleState, uid: usize, field: &Survey, start: &Launch, (steps, walk_ap): (i8, i16),
    bar: f32, out: &mut Choice, scores: &mut RouteScores,
) {
    let origin = b.actors[uid].tile;
    for foe in &field.foes {
        // Only the strongest run to each landing tile is weighed.
        let mut runs: Vec<ChargePlan> = Vec::new();
        each_charge(b, uid, start, foe.uid, false, |plan| {
            match runs.iter_mut().find(|p| p.landing() == plan.landing()) {
                Some(known) if known.score >= plan.score => {}
                Some(known) => *known = plan,
                None => runs.push(plan),
            }
        });
        let detour = if b.map.tile_dist(start.tile, foe.tile) > b.map.tile_dist(origin, foe.tile) { 0.16 } else { 0.0 };
        for plan in runs {
            if unsafe_landing(b, uid, &plan) {
                continue;
            }
            let net = net_of(b, uid, field, &plan, start, scores) - detour;
            let found = Run { start: *start, steps, walk_ap, plan, net };
            if net > bar {
                if out.best.is_none_or(|o| net > o.net) {
                    out.best = Some(found);
                }
            } else if net >= MIN_SPARE && net <= MIN_NET && plan.hazard == 0 && plan.zones == 0 && !plan.brace
                && hostiles_around_layer(b, b.actors[uid].side, plan.landing(), plan.mode == ChargeMode::Air) <= 2
                && out.spare.is_none_or(|o| net > o.net)
            {
                out.spare = Some(found);
            }
        }
    }
}

/// Whether any line at all leads from `tile` to this foe.
pub(super) fn has_line(b: &FlatBattleState, uid: usize, tile: i16, foe: usize) -> bool {
    let mut found = false;
    each_charge(b, uid, &Launch { tile, ap: 0, fat: 0 }, foe, false, |_| found = true);
    found
}
