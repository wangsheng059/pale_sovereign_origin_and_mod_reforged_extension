//! The whole turn of an enemy who rides, planned the way `mounts_ai*.nut` plans it: let the enemy come, ride to where
//! the next charge can start, charge, strike, bite, wheel about, and hold afterwards.
//!
//! The live game picks the option with the highest score, a plain attack being worth about 1. So does this script.

use super::charges::{self, has_line, Run};
use super::moves::idle;
use super::rites;
use super::strike::{best_blow, hurt, in_reach, is_all_in, mount_fatigue_price, swing_hurt, target_value, weigh, Blow};
use super::survey::{acts_before, is_bad_tile, Foe, Outlook, Survey, PURSUE, PURSUE_IDLE, PURSUE_OTHER};
use crate::combat::{
    can_web, corpse_to_devour, execute_attack, execute_charge, execute_devour, execute_strike, execute_web, execute_wheel, hostiles_around, lane_open,
    move_actor, mount_strike, wheel_tiles, AttackProfile, MountStrike,
};
use crate::hex::{compute_reachable, zoc_count_at_layer, ReachGrid};
use crate::policy::cavalry::prefer_exchange;
use crate::policy::{execute_candidate_rs, shieldwall_costs, CandidateAction, REGIME_NO_FALLBACK, SHIELDWALL_KIND};
use crate::state::*;

/// `AI.Tactics`.
const ENGAGE: f32 = 0.95;
const ENGAGE_CONTACT: f32 = 1.30;
const JOIN: f32 = 0.70;
const STAGE_FLOOR: f32 = 0.22;
const STAGE_FLOOR_CONTACT: f32 = 0.60;
const STAGE_STALE: f32 = 0.35;
const STAGE_STALE_LINE: f32 = 0.06;
const STAGE_BARREN: f32 = 0.25;
const STAGE_CHECKS: usize = 6;
const STAGE_GAIN: f32 = 0.06;
const STAGE_AGAIN: f32 = 0.35;
const LINE_GAP_STAGE: f32 = 0.10;
const WAIT_CONTACT: f32 = 0.35;
const STAGE_STEPS: i8 = 4;

/// `AI.Turn`.
const LIFE_HURT: f32 = 1.6;
const LATER: f32 = 0.8;
const STAY: f32 = 0.85;
const CHASE: f32 = 0.65;
const RAM_GAIN: f32 = 1.25;
const BLOW_GAIN: f32 = 1.3;
const LEAVE_BACKLINER: f32 = 40.0;
const SHARED: f32 = 0.5;
const SURROUND: f32 = 0.06;
const CHARGE_HURT: f32 = 32.0;
const MIN_TOTAL: f32 = 4.0;

/// `findBestMountWebOption`: a web is kept for a target worth this much.
const MIN_WEB: f32 = 1.05;
/// What another enemy around a tile and another step cost when he picks where to come into contact. Vanilla's own
/// weights are encrypted, so both are unmeasured.
const CONTACT_CROWD: f32 = 0.10;
const CONTACT_STEP: f32 = 0.08;

/// `Score.Attack`: what the live scores call 1 here.
const ATTACK: f32 = 130.0;
/// `ai_protect` scores 2000 against some 150 for a charge.
const DUTY: f32 = 0.93;
/// Roots against a better place for a shaman, by recorded scores (510 and 390).
const CAST: f32 = 0.6;

#[derive(Copy, Clone, Debug)]
enum Act {
    Charge(Run),
    Strike(Blow),
    Bite(usize),
    Wheel(i16),
    Web(usize),
    Devour,
    Ride(i16),
    Rite(rites::Rite),
}

#[derive(Default)]
struct Picks(Option<(f32, Act)>);

impl Picks {
    fn offer(&mut self, score: f32, act: Act) {
        if score > 0.0 && self.0.as_ref().is_none_or(|(best, _)| score > *best) {
            self.0 = Some((score, act));
        }
    }

    fn score(&self) -> f32 {
        self.0.as_ref().map_or(0.0, |(score, _)| *score)
    }
}

/// One step of an enemy rider with the codes of `step_actor_regime`; `None` leaves it to the ordinary policy.
pub(in crate::policy) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if !a.alive_on_map() || a.morale == MORALE_FLEEING || a.is_stunned() || a.is_sleeping() {
        return None;
    }
    if prefer_exchange(b, uid) {
        return Some(1);
    }
    let field = Survey::of(b, uid);
    if field.foes.is_empty() {
        return None;
    }
    if super::crusaders::indict(b, uid) {
        return Some(1);
    }
    if b.rng.next_f32() < DUTY {
        if let Some(result) = super::humans::stand_guard(b, uid) {
            return Some(result);
        }
    }
    if b.actors[uid].has_skill_slot(SSID_SHAMAN_ROOT) {
        return (b.rng.next_f32() < CAST && super::humans::cast(b, uid)).then_some(1);
    }
    if b.actors[uid].is_ranged() {
        return super::archers::step(b, uid, &field);
    }
    let blow = best_blow(b, uid);
    let standing = blow.as_ref().map_or(0.0, |(x, _)| standing_score(b, x));
    let runs = charges::choose(b, uid, &field, standing, None);
    let mut picks = Picks::default();
    if let Some(run) = runs.best {
        picks.offer(run.net, Act::Charge(run));
    }
    if let Some((target, value)) = best_web(b, uid) {
        picks.offer(value, Act::Web(target));
    }
    picks.offer(devour_value(b, uid, blow.as_ref().is_some_and(|(x, _)| is_lethal(b, x))), Act::Devour);
    if standing <= 0.0 {
        if let Some((tile, value)) = camel_screen(b, uid, &field) {
            picks.offer(value, Act::Ride(tile));
        }
    }
    if let Some((rite, value, comes_first)) = rites::from_saddle(b, uid, &field, standing) {
        if comes_first && carry_out(b, uid, &Act::Rite(rite)) {
            return Some(1);
        }
        picks.offer(value, Act::Rite(rite));
    }
    let hold = match plan_ahead(b, uid, &field, &picks) {
        Ahead::Wait => return Some(2),
        Ahead::Hold(tile, value) => {
            if let Some(tile) = tile {
                picks.offer(0.9 + value, Act::Ride(tile));
            }
            true
        }
        Ahead::Nothing => false,
    };
    if let Some(act) = plan_blows(b, uid, &field, blow) {
        let score = if matches!(act, Act::Strike(_)) { standing } else { standing.max(1.0) };
        picks.offer(score, act);
    }
    if picks.0.is_none() && !hold {
        if let Some(run) = runs.spare {
            picks.offer(MIN_TOTAL, Act::Charge(run));
        }
    }
    let blows = matches!(picks.0, Some((_, Act::Strike(_) | Act::Bite(_) | Act::Wheel(_))));
    if super::humans::instead_of(b, uid, picks.score() * ATTACK, blows) {
        return Some(1);
    }
    if let Some((_, act)) = &picks.0 {
        if matches!(act, Act::Strike(_)) && super::humans::from_saddle(b, uid) {
            return Some(1);
        }
        return carry_out(b, uid, act).then_some(1);
    }
    if hold {
        return Some(idle(b, uid));
    }
    approach(b, uid, &field)
}

// The party compares charges using the same tactical survey as a native
// rider. The rest of the party policy (orders, waits, weapons) stays separate.
fn party_run(b: &FlatBattleState, uid: usize, grid: Option<&ReachGrid>) -> Option<Run> {
    let a = &b.actors[uid];
    let m = &a.mount;
    if !m.riding || m.cooldown > 0 || m.charged || m.wheeled || m.disengaged
        || a.is_rooted() || a.is_stunned() || !a.alive_on_map() {
        return None;
    }
    let (ap, fat, _) = crate::combat::charge_price(b, uid, false)?;
    if a.ap < ap || !a.can_afford_skill_fat(fat) || grid.is_some() && a.ap == ap {
        return None;
    }
    let limit = i32::from(crate::combat::charge_range(a)) + 1 + i32::from(a.ap - ap);
    if !b.actors[..b.n_actors].iter().any(|t| t.side != a.side && t.alive_on_map()
        && b.map.tile_dist(a.tile, t.tile) <= limit) {
        return None;
    }
    let field = Survey::of(b, uid);
    let standing = best_blow(b, uid).as_ref().map_or(0.0, |(x, _)| standing_score(b, x));
    charges::choose(b, uid, &field, standing, grid).best
}

pub(in crate::policy) fn party_charge(b: &mut FlatBattleState, uid: usize) -> bool {
    party_run(b, uid, None).is_some_and(|run| carry_out(b, uid, &Act::Charge(run)))
}

pub(in crate::policy) fn party_launch(b: &FlatBattleState, uid: usize, grid: &ReachGrid) -> Option<i16> {
    party_run(b, uid, Some(grid)).filter(|run| run.steps > 0).map(|run| run.start.tile)
}

fn carry_out(b: &mut FlatBattleState, uid: usize, act: &Act) -> bool {
    match act {
        Act::Charge(run) => {
            if run.start.tile != b.actors[uid].tile {
                let order = PendingCharge {
                    origin: run.start.tile,
                    landing: run.plan.landing(),
                    target: run.plan.target as u16,
                    target_tile: b.actors[run.plan.target].tile,
                    sequence: b.skill_exec_seq,
                };
                if !move_actor(b, uid, run.start.tile, run.walk_ap, run.start.fat, run.steps) {
                    return false;
                }
                let a = &mut b.actors[uid];
                if a.alive_on_map() && a.mount.riding && a.tile == order.origin && b.skill_exec_seq == order.sequence {
                    a.mount.pending_charge = Some(order);
                }
                return true;
            }
            execute_charge(b, uid, &run.plan)
        }
        Act::Strike(blow) => execute_attack(b, uid, blow.target, &blow.profile),
        Act::Bite(foe) => execute_strike(b, uid, *foe),
        Act::Wheel(tile) => execute_wheel(b, uid, *tile),
        Act::Web(foe) => execute_web(b, uid, *foe),
        Act::Devour => execute_devour(b, uid),
        Act::Ride(tile) => {
            let grid = compute_reachable(b, uid, b.actors[uid].ap);
            ride_to(b, uid, &grid, *tile)
        }
        Act::Rite(rite) => rite.perform(b, uid),
    }
}

fn ride_to(b: &mut FlatBattleState, uid: usize, grid: &ReachGrid, tile: i16) -> bool {
    let t = tile as usize;
    grid.best_ap[t] < 999 && move_actor(b, uid, tile, grid.best_ap[t], grid.best_fat[t], grid.best_steps[t])
}

/// `estimateNormalBaseline`: the score vanilla gives the attack.
pub(super) fn standing_score(b: &FlatBattleState, blow: &Blow) -> f32 {
    target_value(b, blow.target, &blow.hurt).max(0.4) * if is_lethal(b, blow) { 1.35 } else { 1.0 }
}

pub(super) fn is_lethal(b: &FlatBattleState, blow: &Blow) -> bool {
    blow.hurt.raw >= f32::from(b.actors[blow.target].hp) && blow.hurt.hit >= 0.45
}

enum Ahead {
    Nothing,
    /// Let the others move first.
    Wait,
    /// Stay out of contact until the next charge, after riding to this tile.
    Hold(Option<i16>, f32),
}

/// How to treat an enemy who stands still and offered no line for a charge this turn.
#[derive(Copy, Clone, PartialEq)]
enum Barren {
    No,
    Yes,
    /// Try the lines from the tile in question.
    Check,
}

/// `AI.planRiderTurn`.
fn plan_ahead(b: &mut FlatBattleState, uid: usize, field: &Survey, picks: &Picks) -> Ahead {
    let a = &b.actors[uid];
    if a.mount.wheeled {
        return Ahead::Hold(None, 0.0);
    }
    if a.is_rooted() || is_all_in(a) || zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) > 0 {
        return Ahead::Nothing;
    }
    let outlook = Outlook::of(b, uid, 0, 0);
    if !outlook.ready {
        return Ahead::Nothing;
    }
    let ready_now = a.mount.cooldown == 0 && a.ap >= outlook.cost.0 && a.can_afford_skill_fat(outlook.cost.1)
        && a.mount.fat_left() >= outlook.cost.2;
    if ready_now && a.wait_spent == 0 && waits(b, uid, field, picks.score()) {
        return Ahead::Wait;
    }
    if picks.0.is_some() {
        return Ahead::Nothing;
    }
    let stale = f32::from(a.mount.idle_rounds(b.round)) * if field.line_holds { STAGE_STALE_LINE } else { STAGE_STALE };
    let (tile, value) = best_stage(b, uid, field, &outlook, ready_now, stale);
    let floor = if field.contact { STAGE_FLOOR_CONTACT } else { STAGE_FLOOR };
    if value < floor || value <= engage_value(b, uid, field) {
        return Ahead::Nothing;
    }
    let round = b.round;
    b.actors[uid].mount.note_idle(round);
    Ahead::Hold(tile, value)
}

/// Enemies who are still to walk come closer by themselves, as long as they do not reach the rider first.
fn waits(b: &FlatBattleState, uid: usize, field: &Survey, best: f32) -> bool {
    let origin = b.actors[uid].tile;
    let mut untouched = 1.0;
    let mut unacted = false;
    for f in field.foes.iter().filter(|f| !f.fleeing && b.actors[f.uid].is_turn_done == 0) {
        unacted = true;
        let distance = b.map.tile_dist(origin, f.tile);
        if f.free && f.pursue > 0.0 && distance - f.walk <= 1 {
            untouched *= 1.0 - if f.nearest_ally + 1 < distance { PURSUE_OTHER } else { f.pursue };
        }
    }
    let helpers = field.allies.iter().any(|x| x.walker && !x.ranged && b.actors[x.uid].is_turn_done == 0);
    unacted && 1.0 - untouched <= WAIT_CONTACT && best < if helpers { 1.35 } else { 1.0 }
}

/// The best tile to end the turn on with the next charge in mind; `None` = right here.
fn best_stage(b: &FlatBattleState, uid: usize, field: &Survey, outlook: &Outlook, ready_now: bool, stale: f32) -> (Option<i16>, f32) {
    let a = &b.actors[uid];
    let barren = if ready_now { Barren::Yes } else { Barren::No };
    let mut best = (None, stage_value(b, uid, field, outlook, a.tile, barren) - stale);
    if a.ap < 2 {
        return best;
    }
    let bar = |best: &(Option<i16>, f32)| best.1 + match best.0 {
        Some(_) => 0.0,
        None if a.mount.moved => STAGE_AGAIN,
        None => STAGE_GAIN,
    };
    let grid = compute_reachable(b, uid, a.ap);
    // The next charge still has to be paid for.
    let room = a.mount.fat_left() + a.mount.fat_rec - outlook.cost.2;
    let someone_idles = field.foes.iter().any(|f| f.pursue <= PURSUE_IDLE);
    let mut hopes: Vec<(f32, f32, i16)> = Vec::new();
    for &tile in &grid.reachable[..grid.n_reach] {
        let t = tile as usize;
        if grid.best_steps[t] > STAGE_STEPS || grid.best_fat[t] > room || zoc_count_at_layer(b, tile, a.side, a.is_airborne()) > 0 || is_bad_tile(b, uid, tile) {
            continue;
        }
        let gap = field.ally_distance(b, tile);
        let price = stale + f32::from(grid.best_ap[t]) * 0.008 + LINE_GAP_STAGE * field.line_gap(b, tile)
            + if (6..99).contains(&gap) { 0.05 * (gap - 5) as f32 } else { 0.0 };
        if ready_now && someone_idles {
            hopes.push((stage_value(b, uid, field, outlook, tile, Barren::No) - price, price, tile));
        }
        let value = stage_value(b, uid, field, outlook, tile, barren) - price;
        if value > bar(&best) {
            best = (Some(tile), value);
        }
    }
    // An enemy who stands still may be open to a charge from another side.
    hopes.sort_by(|x, y| y.0.total_cmp(&x.0));
    for &(hope, price, tile) in hopes.iter().take(STAGE_CHECKS) {
        if hope <= bar(&best) {
            break;
        }
        let value = stage_value(b, uid, field, outlook, tile, Barren::Check) - price;
        if value > bar(&best) {
            best = (Some(tile), value);
        }
    }
    best
}

/// `AI.evaluateStageTile`.
fn stage_value(b: &FlatBattleState, uid: usize, field: &Survey, outlook: &Outlook, tile: i16, barren: Barren) -> f32 {
    let (mut best, mut sum, mut free, mut exposure) = (0.0f32, 0.0, 1.0, 0.0);
    for f in &field.foes {
        let distance = b.map.tile_dist(tile, f.tile);
        let chance = if f.nearest_ally + 1 < distance { f.pursue.min(PURSUE_OTHER) } else { f.pursue };
        let closed = (distance - f.walk).max(1);
        let mut value = (outlook.band(distance) * (1.0 - chance) + outlook.band(closed) * chance) * f.weight(b, uid);
        if value > 0.0 && barren != Barren::No && f.pursue <= PURSUE_IDLE && distance <= outlook.range + 1 + outlook.steps
            && (barren == Barren::Yes || !has_line(b, uid, tile, f.uid))
        {
            value *= STAGE_BARREN;
        }
        sum += value;
        best = best.max(value);
        if distance <= 1 && f.free {
            free = 0.0;
        } else if chance > 0.0 && closed <= 1 {
            free *= 1.0 - chance;
        }
        if f.free && distance <= f.reach + i32::from((b.actors[f.uid].ap_max - f.swing_ap).max(0) / 2) {
            exposure += 0.07 * chance;
        }
        if f.ranged && distance <= 7 {
            exposure += 0.06;
        }
    }
    let gain = (best + 0.12 * (sum - best).min(3.0)) * free;
    let rest = f32::from(b.map.levels[tile as usize]) * 0.03 - exposure;
    if gain <= 0.0 { rest } else { gain * lanes(b, uid, field, tile) + rest }
}

/// `AI.getLaneFactor`: how much of the way to the enemy lies open for a gallop.
fn lanes(b: &FlatBattleState, uid: usize, field: &Survey, tile: i16) -> f32 {
    let (mut seen, mut open, mut total) = (0u8, 0, 0);
    for f in field.foes.iter().filter(|f| !f.fleeing) {
        if total >= 5 {
            break;
        }
        let dir = b.map.direction_to(tile, f.tile);
        for way in [dir, (dir + 1) % 6, (dir + 5) % 6] {
            if seen >> way & 1 != 0 {
                continue;
            }
            seen |= 1 << way;
            total += 1;
            open += i32::from(lane_open(b, uid, tile, way));
        }
    }
    if total == 0 { 1.0 } else { 0.30 + 0.70 * (open as f32 * 1.6 / total as f32).min(1.0) }
}

/// What walking up to strike is worth instead.
fn engage_value(b: &FlatBattleState, uid: usize, field: &Survey) -> f32 {
    let a = &b.actors[uid];
    let swing = AttackProfile::reaction_of(a);
    if !a.can_afford_skill_fat(swing.fat_cost) || a.mount.fat_left() < 2 {
        return 0.0;
    }
    let steps = i32::from((a.ap - swing.ap_cost).max(0) / 2);
    let walk = i32::from(a.ap.max(0) / 2);
    field.foes.iter().map(|f| {
        let distance = b.map.tile_dist(a.tile, f.tile);
        if distance <= steps + swing.max_r {
            f.weight(b, uid) * if field.contact { ENGAGE_CONTACT } else { ENGAGE }
        } else if field.contact && (f.held || f.pursue <= PURSUE_IDLE) && distance <= walk + swing.max_r {
            f.weight(b, uid) * JOIN
        } else {
            0.0
        }
    }).fold(0.0, f32::max)
}

struct Bite {
    foe: usize,
    worth: f32,
    ap: i16,
    fatigue: i16,
    kills: bool,
}

struct Wheel {
    tile: i16,
    worth: f32,
    ap: i16,
    fatigue: i16,
}

/// `AI.planMeleeTurn`: strikes, the bite and the wheel compared as one turn; returns the step that comes first.
fn plan_blows(b: &FlatBattleState, uid: usize, field: &Survey, blow: Option<(Blow, f32)>) -> Option<Act> {
    let a = &b.actors[uid];
    let bite = best_bite(b, uid);
    let wheel = best_wheel(b, uid, field, blow.as_ref().map(|(x, _)| x), bite.as_ref());
    let swing = AttackProfile::reaction_of(a);
    let room = if a.uses_fatigue() { a.fat_max - a.fat } else { i16::MAX };
    let mut best: Option<(f32, i16, bool, bool)> = None;
    for (bites, wheels) in [(false, false), (false, true), (true, false), (true, true)] {
        let bite = bite.as_ref().filter(|_| bites);
        let wheel = wheel.as_ref().filter(|_| wheels);
        if bites != bite.is_some() || wheels != wheel.is_some() {
            continue;
        }
        let left = a.ap - bite.map_or(0, |x| x.ap) - wheel.map_or(0, |x| x.ap);
        if left < 0 || a.mount.fat_left() < bite.map_or(0, |x| x.fatigue) + wheel.map_or(0, |x| x.fatigue) {
            continue;
        }
        let mut value = bite.map_or(0.0, |x| x.worth) + wheel.map_or(0.0, |x| x.worth);
        let mut count = 0;
        if let Some((first, filler)) = blow.as_ref().filter(|(x, _)| x.worth > 0.0 && x.profile.ap_cost <= left && x.profile.fat_cost <= room) {
            let more = ((left - first.profile.ap_cost) / swing.ap_cost.max(1)).min((room - first.profile.fat_cost) / swing.fat_cost.max(1)).max(0);
            count = 1 + more;
            // Once the first blow kills, the others do not find the same prize again.
            value += first.worth + f32::from(more) * 0.9 * (filler * (1.0 - first.kill) + first.hurt.dealt() * first.kill);
        }
        if best.is_none_or(|(v, ..)| value > v) {
            best = Some((value, count, bites, wheels));
        }
    }
    let strike = blow.map(|(x, _)| Act::Strike(x));
    let Some((_, count, bites, _)) = best.filter(|x| x.0 >= MIN_TOTAL && (x.2 || x.3)) else { return strike };
    if bites {
        let x = bite.as_ref()?;
        // Venom goes in before the blows that feed on it.
        let venom_first = a.mount.family == MountFamily::Serpent && a.mount.grave_ride && b.actors[x.foe].mount.venom_turns == 0;
        if count == 0 || x.ap == 0 || x.kills || venom_first {
            return Some(Act::Bite(x.foe));
        }
    }
    if count > 0 { strike } else { wheel.map(|x| Act::Wheel(x.tile)) }
}

/// `AI.findBite` with `AI.getBiteWorth`.
fn best_bite(b: &FlatBattleState, uid: usize) -> Option<Bite> {
    let a = &b.actors[uid];
    let p = mount_strike(a)?;
    let venom = p.mount_strike == MountStrike::Venom;
    let fatigue = if venom { FAT_SERPENT_BITE } else { FAT_BITE };
    (0..b.n_actors).filter(|&o| {
        let t = &b.actors[o];
        let reach_ok = if a.is_airborne() {
            (p.min_r.max(1)..=p.max_r).contains(&b.map.tile_dist(a.tile, t.tile))
        } else {
            in_reach(b, a.tile, t.tile, &p)
        };
        t.side != a.side && t.alive_on_map() && !t.non_combatant() && a.same_layer(t) && reach_ok
    }).map(|o| {
        let t = &b.actors[o];
        let blow = weigh(b, uid, o, p, false);
        let hurt = blow.hurt;
        let mut worth = blow.worth;
        if venom && t.perks2 & PERK2_IMM_POISON == 0 && t.mount.venom_turns == 0 {
            worth += hurt.hit * ((f32::from(t.hp) - hurt.raw).clamp(0.0, 20.0) * 1.3 + 4.0);
        } else if a.mount.breed == MountBreed::UndeadDirewolf && t.is_turn_done == 0 {
            worth += hurt.hit * 5.0;
        } else if a.mount.breed == MountBreed::TamedDirewolf && (t.bleed_stacks > 0 || t.mount.mounted_bleed_ticks > 0) {
            worth += hurt.dealt() * 0.25;
        }
        worth -= mount_fatigue_price(a, fatigue);
        Bite { foe: o, worth, ap: p.ap_cost, fatigue, kills: hurt.raw >= f32::from(t.hp) }
    }).max_by(|x, y| x.worth.total_cmp(&y.worth))
}

/// `AI.findWheel`: the blows it spares him and the charge it opens, against going on where he stands.
fn best_wheel(b: &FlatBattleState, uid: usize, field: &Survey, strike: Option<&Blow>, bite: Option<&Bite>) -> Option<Wheel> {
    let a = &b.actors[uid];
    if !a.mount.can_wheel() || hostiles_around(b, uid, a.tile) == 0 || a.mount.wheel_rounds > 0 || is_all_in(a) {
        return None;
    }
    let tiles: Vec<i16> = wheel_tiles(b, uid).into_iter().filter(|&t| !is_bad_tile(b, uid, t)).collect();
    if tiles.is_empty() {
        return None;
    }
    let (ap, fatigue) = a.mount.wheel_cost();
    let swing = AttackProfile::reaction_of(a);
    let outlook = Outlook::of(b, uid, strike.map_or(0, |x| x.profile.fat_cost), fatigue);
    let fresh = if a.uses_fatigue() { a.fat_max - (a.fat - a.fat_rec).max(0) } else { i16::MAX };
    if !outlook.ready && fresh < swing.fat_cost {
        return None;
    }
    let blow = strike.map_or(25.0, |x| (x.hurt.dealt() * BLOW_GAIN).clamp(12.0, 80.0));
    let nip = bite.map_or(0.0, |x| x.worth.max(0.0));
    // A turn of blows from its beginning.
    let full = |ap: i16, first: f32| {
        let swings = (ap / swing.ap_cost.max(1)).min(fresh / swing.fat_cost.max(1)).max(0);
        let rest = ap - swings * swing.ap_cost;
        let count = if swings > 1 { 1.0 + 0.9 * f32::from(swings - 1) } else { f32::from(swings) };
        first + blow * count + if rest >= 3 { nip } else { 0.0 }
    };
    let stay = STAY * full(a.ap_max, 0.0);
    let bound = field.foes.iter().filter(|f| f.backliner && !f.fleeing && b.map.tile_dist(a.tile, f.tile) == 1).count() as f32 * LEAVE_BACKLINER;
    let again = if outlook.ready { full(a.ap_max - outlook.cost.0, blow + RAM_GAIN * coming_ram(a, &outlook)) } else { 0.0 };
    let life = if a.hp_pct() < 0.4 { LIFE_HURT } else { 1.0 };
    let hurts: Vec<f32> = field.foes.iter().map(|f| swing_hurt(b, f.uid, uid)).collect();
    let here = harm_at(b, uid, field, &hurts, a.tile);
    let chase = CHASE * full(a.ap_max - 2, 0.0);
    tiles.into_iter().map(|tile| {
        let next = if outlook.ready { chase.max(stage_value(b, uid, field, &outlook, tile, Barren::No) * again) } else { chase };
        let climb = f32::from(b.map.levels[tile as usize] - b.map.levels[a.tile as usize]) * 4.0;
        let worth = life * (here - harm_at(b, uid, field, &hurts, tile)) + LATER * (next - stay) - bound + climb
            - mount_fatigue_price(a, fatigue);
        Wheel { tile, worth, ap, fatigue }
    }).max_by(|x, y| x.worth.total_cmp(&y.worth))
}

/// The ram of a middling charge next turn.
fn coming_ram(a: &FlatActor, outlook: &Outlook) -> f32 {
    let run = RamInput {
        mass: a.mass,
        distance: outlook.range.min(3),
        initiative: a.stat_initiative() as i32,
        mount_fat: (a.mount.fat - a.mount.fat_rec).max(0).into(),
        ..RamInput::default()
    };
    ram(&a.mount, &run).total as f32
}

/// `AI.getRiderHarm`: damage to expect on a tile until the rider's next turn.
fn harm_at(b: &FlatBattleState, uid: usize, field: &Survey, hurts: &[f32], tile: i16) -> f32 {
    let a = &b.actors[uid];
    let next_to = |at: i16| field.foes.iter().filter(|f| !f.fleeing && b.map.tile_dist(at, f.tile) == 1).count() as f32;
    let crowd = (1.0 + SURROUND * (next_to(tile) - next_to(a.tile))).max(0.7);
    field.foes.iter().zip(hurts).map(|(f, &hurt)| {
        let t = &b.actors[f.uid];
        if f.fleeing || f.ranged || t.is_stunned() {
            return 0.0;
        }
        let turns = i32::from(t.is_turn_done == 0) + i32::from(t.effective_initiative() > a.effective_initiative());
        if turns == 0 {
            return 0.0;
        }
        let distance = b.map.tile_dist(tile, f.tile);
        let steps = (distance - f.reach).max(0);
        let mut swings = f32::from(((t.ap_max - steps as i16 * 2).max(0) / f.swing_ap).min(2));
        let mut extra = 0.0;
        let chance = if steps == 0 {
            if field.allies.iter().any(|x| b.map.tile_dist(x.tile, f.tile) <= f.reach) { SHARED } else { 0.95 }
        } else if t.is_rooted() {
            return 0.0;
        } else {
            if !f.held && distance >= 2 && could_charge(b, f, distance) {
                swings = swings.max(1.5);
                extra = CHARGE_HURT;
            } else if f.walk > 0 && steps > f.walk {
                return 0.0;
            }
            if f.held || f.nearest_ally <= f.reach {
                0.12
            } else if f.nearest_ally + 1 < distance {
                PURSUE_OTHER
            } else {
                PURSUE
            }
        };
        if swings <= 0.0 { 0.0 } else { chance * (1.0 + 0.7 * (turns - 1) as f32) * (swings * hurt * crowd + extra) }
    }).sum()
}

pub(super) fn could_charge(b: &FlatBattleState, foe: &Foe, distance: i32) -> bool {
    let t = &b.actors[foe.uid];
    super::strike::can_couch_a_charge(t) && t.mount.cooldown <= t.is_turn_done.min(1) && distance <= i32::from(t.mount.charge.range) + 2
}

/// `AI.findBestMountWebOption`.
fn best_web(b: &FlatBattleState, uid: usize) -> Option<(usize, f32)> {
    let a = &b.actors[uid];
    if a.mount.family != MountFamily::Spider || a.mount.webs_left == 0 {
        return None;
    }
    let swing = AttackProfile::primary_of(a);
    (0..b.n_actors).filter(|&o| can_web(b, uid, o)).filter_map(|o| {
        let t = &b.actors[o];
        let mut worth = target_value(b, o, &hurt(b, uid, o, &swing));
        let around = hostiles_around(b, o, t.tile);
        if t.mount.riding {
            if super::strike::can_couch_a_charge(t) && t.mount.cooldown == 0 {
                worth *= 1.5;
            } else if around >= 2 {
                worth *= 0.6;
            }
        }
        let mut value = worth.max(0.35);
        if t.is_2h() && !t.is_ranged() {
            value += 0.60;
        }
        if t.effects & EFF_CHAMPION != 0 {
            value += 0.45;
        }
        if t.stat_initiative() >= 110.0 || t.mount.is_cavalry() && around < 2 {
            value += 0.30;
        }
        if a.mount.breed == MountBreed::VenomfangSpider && t.perks2 & PERK2_IMM_POISON == 0 && t.hp >= 70 {
            value += 0.25;
        }
        if t.morale == MORALE_FLEEING {
            value *= 0.30;
        }
        (value >= MIN_WEB).then_some((o, value * 1.15))
    }).max_by(|x, y| x.1.total_cmp(&y.1))
}

/// `AI.findBestMountDevourOption`; 0 when the mount has no need of it. `lethal`: a blow now would kill.
fn devour_value(b: &FlatBattleState, uid: usize, lethal: bool) -> f32 {
    if corpse_to_devour(b, uid).is_none() {
        return 0.0;
    }
    let a = &b.actors[uid];
    let m = &a.mount;
    let missing = m.dur_max - m.dur;
    let hurt = if m.breed == MountBreed::FrenziedRottenHyena { a.hp_max - a.hp } else { 0 };
    if missing <= 3 && hurt < 8 {
        return 0.0;
    }
    let shaky = i32::from(m.dur) * 100 < i32::from(m.pull_threshold) * i32::from(m.dur_max);
    let healed = missing.min(20 + 10 * i16::from(m.tier));
    let value = 0.70 + f32::from(healed) * 0.045
        + if hurt >= 8 { (f32::from(hurt) * 0.04).min(0.60) } else { 0.0 }
        + if shaky { 1.10 } else { 0.0 }
        + if a.ap <= 4 { 0.45 } else { 0.0 };
    if lethal && !shaky { value * 0.65 } else { value }
}

/// Case B of `AI.findBestPositioningOption`: the camel takes its smell to where the enemy's horses stand.
fn camel_screen(b: &FlatBattleState, uid: usize, field: &Survey) -> Option<(i16, f32)> {
    let a = &b.actors[uid];
    if a.mount.family != MountFamily::Camel || a.ap < 2 {
        return None;
    }
    let horses: Vec<i16> = field.foes.iter().filter(|f| {
        let m = &b.actors[f.uid].mount;
        !f.fleeing && m.riding && m.family == MountFamily::Horse
    }).map(|f| f.tile).collect();
    let near = |tile: i16| horses.iter().filter(|&&h| b.map.tile_dist(tile, h) <= 2).count();
    if horses.is_empty() || near(a.tile) > 0 {
        return None;
    }
    let grid = compute_reachable(b, uid, a.ap);
    grid.reachable[..grid.n_reach].iter().copied().filter(|&t| grid.best_steps[t as usize] <= 2 && !is_bad_tile(b, uid, t)).filter_map(|t| {
        let around = hostiles_around(b, uid, t);
        let covered = near(t);
        if covered == 0 || around >= 3 {
            return None;
        }
        let archers = field.allies.iter().any(|x| x.ranged && b.map.tile_dist(x.tile, t) <= 3);
        Some((t, 1.25 + covered as f32 * 0.45 - around as f32 * 0.20 + if archers { 0.35 } else { 0.0 }))
    }).max_by(|x, y| x.1.total_cmp(&y.1))
}

/// What vanilla's `ai_engage_melee` does for a rider, without the steps `AI.isPointlessApproach` forbids: into contact
/// only with enough points left for a blow, or to someone who does not hit back.
fn approach(b: &mut FlatBattleState, uid: usize, field: &Survey) -> Option<u8> {
    let a = &b.actors[uid];
    let air = a.is_airborne();
    let engaged = zoc_count_at_layer(b, a.tile, a.side, air) > 0;
    if engaged || a.is_rooted() {
        return stand(b, uid, field);
    }
    let swing = AttackProfile::reaction_of(a);
    let nearest = field.foes.iter()
        .filter(|f| b.actors[f.uid].is_airborne() == air)
        .map(|f| b.map.tile_dist(a.tile, f.tile))
        .min()
        .unwrap_or(99);
    // Out of everyone's way the ordinary march is as good.
    if nearest > i32::from(a.ap / 2) + swing.max_r.max(1) {
        return None;
    }
    let grid = compute_reachable(b, uid, a.ap);
    let mut contact: Option<(f32, i16)> = None;
    let mut pointless = false;
    for &tile in &grid.reachable[..grid.n_reach] {
        let t = tile as usize;
        if is_bad_tile(b, uid, tile) {
            continue;
        }
        let left = a.ap - a.net_move_ap(grid.best_ap[t], grid.best_steps[t]);
        let (ap, fatigue) = swing.cost_after_move(a, grid.best_steps[t]);
        let can_strike = left >= ap && a.can_afford_skill_fat(fatigue);
        for f in &field.foes {
            if b.actors[f.uid].is_airborne() != air {
                continue;
            }
            let reach_ok = if air {
                (swing.min_r.max(1)..=swing.max_r).contains(&b.map.tile_dist(tile, f.tile))
            } else {
                in_reach(b, tile, f.tile, &swing)
            };
            if !reach_ok {
                continue;
            }
            if !can_strike && !(f.backliner || f.fleeing || f.held || b.actors[f.uid].stood_still) {
                pointless = true;
                continue;
            }
            let value = f.weight(b, uid) + if can_strike { 1.0 } else { 0.0 } - hostiles_around(b, uid, tile) as f32 * CONTACT_CROWD
                - f32::from(grid.best_steps[t]) * CONTACT_STEP;
            if contact.is_none_or(|(v, _)| value > v) {
                contact = Some((value, tile));
            }
        }
    }
    match contact {
        Some((_, tile)) if ride_to(b, uid, &grid, tile) => Some(1),
        None if !pointless => None,
        _ => stand(b, uid, field),
    }
}

/// Nothing left to do on the spot but to raise the shield, unless that eats the stamina of the next charge.
fn stand(b: &mut FlatBattleState, uid: usize, field: &Survey) -> Option<u8> {
    let a = &b.actors[uid];
    let (ap, fatigue) = shieldwall_costs(b, uid);
    let threatened = field.foes.iter().any(|f| {
        !f.fleeing && acts_before(b, f.uid, uid) && (f.ranged || b.map.tile_dist(a.tile, f.tile) <= f.walk + f.reach)
    });
    let costs_a_charge = Outlook::of(b, uid, 0, 0).ready && !Outlook::of(b, uid, fatigue, 0).ready;
    let can = a.skills & SK_SHIELDWALL != 0 && a.has_shield() && a.effects & EFF_SHIELDWALL == 0 && a.ap >= ap
        && a.can_afford_skill_fat(fatigue) && !a.is_live_slot_root_unusable(SSID_SHIELDWALL);
    if !can || !threatened || costs_a_charge {
        return Some(idle(b, uid));
    }
    Some(execute_candidate_rs(b, uid, &CandidateAction::new(SHIELDWALL_KIND, a.tile, -1, 0), REGIME_NO_FALLBACK))
}
