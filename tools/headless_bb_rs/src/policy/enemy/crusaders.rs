//! Crusaders and their priests on foot, and what fighters on foot do about riders.

use super::moves;
use super::rites::{
    devastating_blow, devastating_sweep, has_spider_poison, is_bleeding, is_dazed, is_poisoned, ready, swept, Rite, Terms,
};
use super::strike::{hurt, target_value};
use super::survey::is_bad_tile;
use crate::combat::{move_actor, AttackProfile};
use crate::hex::{adj_shieldwall_allies, compute_reachable, has_los, zoc_count_at};
use crate::policy::actions::*;
use crate::state::*;

/// Whether the scripts below decide on the rites of `uid`, so that the ordinary policy must keep its hands off them.
pub(crate) fn rules_rites(b: &FlatBattleState, uid: usize) -> bool {
    b.has_own_ai(uid) && !b.is_mirror
}

/// `AI.Behavior.Score` of the rites (`crusader_config.nut`).
const INDICTMENT: f32 = 180.0;
const REDEMPTION: f32 = 220.0;
const SMITE: f32 = 165.0;
const DEVASTATION: f32 = 160.0;
const BLESSING: f32 = 150.0;
const CLEANSING: f32 = 145.0;
const SANCTIFICATION: f32 = 145.0;
const INSPIRATION: f32 = 140.0;
const MERCY: f32 = 135.0;
const FLAGELLATION: f32 = 115.0;
/// What all his other choices are worth together, as recorded: a fighter in reach of the enemy, a priest in the grip of one,
/// a priest four to six tiles behind the line, anybody on the way.
const FIGHTING: f32 = 140.0;
const CORNERED: f32 = 350.0;
const BEHIND: f32 = 2.0;
const ON_THE_WAY: f32 = 100.0;

/// One of the rites or anything else, each as often as its score says; those far below the best never.
pub(super) fn step(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    const CUTOFF: f32 = 0.25;
    let a = &b.actors[uid];
    let on_foot = !a.mount.riding || a.is_ranged();
    let crusader = a.tac_abil_mask & TAC_CRUS_ANY != 0;
    // Devastating attacks can also belong to a non-crusader.
    if !crusader && (!on_foot || !a.skill_slots[..usize::from(a.n_skill_slots).min(MAX_SKILL_SLOTS)]
        .iter().any(|s| s.ssid == SSID_DEVASTATING_SWEEP
            || s.ssid == SSID_SECONDARY_ATTACK && s.sec_flags16() & SEC_FL_DEVASTATING_BLOW != 0))
    {
        return None;
    }
    let mut rites: Vec<(f32, Rite)> = Vec::new();
    let mut offer = |score: f32, rite: Option<Rite>| rites.extend(rite.map(|r| (score, r)));
    if crusader {
        offer(INDICTMENT, indictment(b, uid));
        offer(REDEMPTION, redemption(b, uid));
        offer(BLESSING, blessing(b, uid));
        offer(CLEANSING, cleansing(b, uid));
        offer(SANCTIFICATION, sanctification(b, uid));
        offer(FLAGELLATION, flagellation(b, uid));
        if on_foot {
            offer(SMITE, smite(b, uid));
            offer(INSPIRATION, inspiration(b, uid));
            offer(MERCY, mercy(b, uid));
        }
    }
    if on_foot {
        offer(DEVASTATION, devastation(b, uid));
    }
    if !rites.is_empty() {
        let rest = everything_else(b, uid);
        let best = rites.iter().fold(rest, |m, r| m.max(r.0));
        rites.retain(|r| r.0 >= CUTOFF * best);
        let rest = if rest >= CUTOFF * best { rest } else { 0.0 };
        let mut draw = b.rng.next_f32() * (rest + rites.iter().map(|r| r.0).sum::<f32>());
        for (score, rite) in rites {
            draw -= score;
            if draw < 0.0 {
                if rite.perform(b, uid) {
                    return Some(1);
                }
                break;
            }
        }
    }
    keep_distance(b, uid)
}

fn everything_else(b: &FlatBattleState, uid: usize) -> f32 {
    let a = &b.actors[uid];
    let priest = a.tac_abil_mask & (TAC_CRUS_REDEMPTION | TAC_CRUS_BLESSING | TAC_CRUS_SANCTIFY) != 0;
    let near = (0..b.n_actors).filter(|&o| b.actors[o].side != a.side && b.actors[o].alive_on_map())
        .map(|o| b.map.tile_dist(a.tile, b.actors[o].tile)).min().unwrap_or(99);
    match (priest, near) {
        (true, ..=1) => CORNERED,
        (true, 3..=5) => BEHIND,
        (_, ..=2) => FIGHTING,
        _ => ON_THE_WAY,
    }
}

/// Goes before anything else a rider does as well: it costs no action points.
pub(super) fn indict(b: &mut FlatBattleState, uid: usize) -> bool {
    indictment(b, uid).is_some_and(|r| r.perform(b, uid))
}

fn best(options: impl Iterator<Item = (usize, f32)>) -> Option<(usize, f32)> {
    options.filter(|x| x.1 > 0.0).max_by(|x, y| x.1.total_cmp(&y.1))
}

/// Allies on the map within reach of a skill.
fn allies<'a>(b: &'a FlatBattleState, uid: usize, terms: &'a Terms) -> impl Iterator<Item = usize> + 'a {
    let a = &b.actors[uid];
    (0..b.n_actors).filter(move |&o| {
        let t = &b.actors[o];
        o != uid && t.side == a.side && t.alive_on_map() && !t.non_combatant() && terms.reaches(b, a.tile, t.tile)
    })
}

fn foes<'a>(b: &'a FlatBattleState, uid: usize, terms: &'a Terms) -> impl Iterator<Item = usize> + 'a {
    let a = &b.actors[uid];
    (0..b.n_actors).filter(move |&o| {
        let t = &b.actors[o];
        t.side != a.side && t.alive_on_map() && !t.non_combatant() && terms.reaches(b, a.tile, t.tile) && b.can_pinpoint(uid, a.tile, o)
    })
}

fn skill(sub: i16, target: Option<(usize, f32)>) -> Option<Rite> {
    target.map(|(o, _)| Rite::Skill(sub, o as i16))
}

fn melee_defense(b: &FlatBattleState, uid: usize) -> i32 {
    b.actors[uid].effective_mdef(adj_shieldwall_allies(b, uid))
}

/// `canFollowUpOnTarget`: 2 = he can shoot the target himself now, 1 = an ally is near enough to profit.
fn follow_up(b: &FlatBattleState, uid: usize, foe: usize) -> i32 {
    let (a, t) = (&b.actors[uid], &b.actors[foe]);
    let distance = b.map.tile_dist(a.tile, t.tile);
    if a.is_ranged() {
        let shot = AttackProfile::primary_of(a);
        let needs = if a.skills & SK_RELOAD != 0 && a.flags & FL_IS_LOADED == 0 { 6 } else { 3 };
        if a.ap >= needs && distance <= shot.max_r && distance <= i32::from(a.vision) && has_los(&b.map, a.tile, t.tile) {
            return 2;
        }
    }
    let near = (0..b.n_actors).any(|o| {
        o != uid && b.actors[o].side == a.side && b.actors[o].alive_on_map() && b.map.tile_dist(b.actors[o].tile, t.tile) <= 6
    });
    i32::from(near)
}

/// `ai_pale_crusader_indictment`: the mentor first, then necromancers, then whoever is hard to hit.
fn indictment(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    let terms = ready(b, uid, CRUS_SUB_INDICTMENT)?;
    let from = b.actors[uid].tile;
    let target = best(foes(b, uid, &terms).filter(|&o| b.actors[o].crus_indicted_turns <= 0 && b.actors[o].effects & EFF_CRUS_INDICTED == 0).map(|o| {
        let t = &b.actors[o];
        let follow = follow_up(b, uid, o);
        if follow == 0 {
            return (o, 0.0);
        }
        let worth = if t.is_pale_chief() {
            1500.0
        } else if t.soul.heretic || t.is_pale_necro_handler() {
            1000.0
        } else {
            let rank = if t.is_pale_exclusive_champion() {
                120.0
            } else if t.is_crusader_undead_target() {
                80.0
            } else {
                0.0
            };
            200.0 + rank + melee_defense(b, o).max(0) as f32 * 2.0
        };
        (o, worth + if follow == 2 { 200.0 } else { 0.0 } - b.map.tile_dist(from, t.tile) as f32 * 8.0)
    }));
    skill(CRUS_SUB_INDICTMENT, target)
}

fn redemption(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    let terms = ready(b, uid, CRUS_SUB_REDEMPTION)?;
    let target = best(allies(b, uid, &terms).filter(|&o| b.actors[o].hp_pct() < 0.65).map(|o| {
        let t = &b.actors[o];
        let sick = is_bleeding(t) || is_poisoned(t);
        (o, f32::from(t.hp_max - t.hp) * 1.5 + f32::from(t.xp_val) * 0.12 + if sick { 35.0 } else { 0.0 })
    }));
    skill(CRUS_SUB_REDEMPTION, target)
}

fn smite(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    let terms = ready(b, uid, CRUS_SUB_HOLY_SMITE)?;
    let p = AttackProfile::primary_of(&b.actors[uid]);
    let target = best(foes(b, uid, &terms).map(|o| {
        let undead = if b.actors[o].is_crusader_undead_target() { 45.0 } else { 0.0 };
        (o, target_value(b, o, &hurt(b, uid, o, &p)) * 100.0 + undead)
    }));
    skill(CRUS_SUB_HOLY_SMITE, target)
}

/// `ai_pale_crusader_devastating_blow`: the sweep as soon as it hits a second man.
fn devastation(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    let (blow, sweep) = (devastating_blow(b, uid), devastating_sweep(b, uid));
    if blow.is_none() && sweep.is_none() {
        return None;
    }
    let a = &b.actors[uid];
    let mut out: Option<(f32, Rite)> = None;
    for next in b.map.neighbors[a.tile as usize].into_iter().filter(|&t| t >= 0) {
        let o = b.occ_actor[next as usize];
        if o < 0 || (b.map.levels[next as usize] - b.map.levels[a.tile as usize]).abs() > 1 {
            continue;
        }
        let o = o as usize;
        let t = &b.actors[o];
        if t.side == a.side || !t.alive_on_map() || t.non_combatant() {
            continue;
        }
        let worth = |p: &AttackProfile| target_value(b, o, &hurt(b, uid, o, p)) * 100.0;
        let mut offer = |value: f32, rite: Rite| {
            if out.as_ref().is_none_or(|(v, _)| value > *v) {
                out = Some((value, rite));
            }
        };
        if let Some(p) = &sweep {
            let extra = swept(b, uid, next).len();
            if extra > 0 {
                offer(worth(p) + extra as f32 * 75.0, Rite::Sweep(next));
            }
        }
        if let Some(p) = &blow {
            offer(worth(p) + 25.0, Rite::Blow(o, *p));
        }
    }
    out.map(|(_, rite)| rite)
}

/// `pale_crusader_priest_agent`: `EngageRangeMin`, `EngageRangeIdeal`, `EngageRangeMax`.
const PRIEST_RANGE: (i32, i32, i32) = (4, 5, 6);

/// A priest stands behind the line and fights only when someone has reached him.
fn keep_distance(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    let a = &b.actors[uid];
    if a.tac_abil_mask & (TAC_CRUS_REDEMPTION | TAC_CRUS_BLESSING | TAC_CRUS_SANCTIFY) == 0 || a.mount.riding || a.is_rooted() {
        return None;
    }
    let foes: Vec<i16> = (0..b.n_actors).filter(|&o| {
        let t = &b.actors[o];
        t.side != a.side && t.alive_on_map() && !t.non_combatant() && t.morale != MORALE_FLEEING
    }).map(|o| b.actors[o].tile).collect();
    let gap = |tile: i16| foes.iter().map(|&f| b.map.tile_dist(tile, f)).min().unwrap_or(99);
    let (low, ideal, high) = PRIEST_RANGE;
    let here = gap(a.tile);
    if foes.is_empty() || here <= i32::from(a.pri_max_r.max(1)) || zoc_count_at(b, a.tile, a.side) > 0 {
        return None;
    }
    // `IsDoneThisTurn`: one walk a turn, and the others go first.
    if a.tiles_moved > 0 {
        return Some(0);
    }
    if !(low..=high).contains(&here) && moves::can_wait(b, uid) {
        return Some(2);
    }
    let grid = compute_reachable(b, uid, a.ap);
    let miss = |tile: i16| (gap(tile) - ideal).abs();
    let goal = grid.reachable[..grid.n_reach].iter().copied().filter(|&t| zoc_count_at(b, t, a.side) == 0 && !is_bad_tile(b, uid, t))
        .min_by_key(|&t| (miss(t), grid.best_ap[t as usize]))?;
    if miss(goal) >= miss(a.tile) {
        return Some(0);
    }
    let t = goal as usize;
    move_actor(b, uid, goal, grid.best_ap[t], grid.best_fat[t], grid.best_steps[t]).then_some(1)
}

/// Ties that a blessing and a cleansing both cut.
fn ties(t: &FlatActor) -> i32 {
    [EFF_ROOTED, EFF_NET, EFF_WEB].iter().filter(|&&e| t.effects & e != 0).count() as i32
}

/// Bleeding, poisons and daze: what every cleansing rite takes off.
fn common_debuffs(t: &FlatActor) -> i32 {
    i32::from(is_bleeding(t)) + i32::from(has_spider_poison(t)) + i32::from(is_poisoned(t)) + i32::from(is_dazed(t))
}

fn blessing(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    let terms = ready(b, uid, CRUS_SUB_BLESSING)?;
    let target = best(allies(b, uid, &terms).map(|o| {
        let t = &b.actors[o];
        let debuffs = common_debuffs(t) + ties(t) + i32::from(t.is_sleeping());
        let blessed = t.crus_blessed_turns > 0;
        let engaged = zoc_count_at(b, t.tile, t.side);
        // The script means to spare the first round, but all nine recorded priests blessed somebody in it.
        if debuffs == 0 && blessed {
            return (o, 0.0);
        }
        (o, debuffs as f32 * 60.0 + engaged as f32 * 25.0 + f32::from(t.msk) * 0.4 - if blessed { 40.0 } else { 0.0 })
    }));
    skill(CRUS_SUB_BLESSING, target.filter(|x| x.1 >= 35.0))
}

/// `countAfflictions`.
fn afflictions(t: &FlatActor) -> i32 {
    common_debuffs(t) + ties(t) + i32::from(t.effects2 & EFF2_HAS_FLY_SWARM != 0) + i32::from(t.pale.malaise)
        + i32::from(t.pale.shaken_stacks > 0) + i32::from(t.talents.daunted > 0)
}

fn cleansing(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    let terms = ready(b, uid, CRUS_SUB_CLEANSE)?;
    let own = afflictions(&b.actors[uid]);
    let target = best(allies(b, uid, &terms).map(|o| {
        let t = &b.actors[o];
        let total = own + afflictions(t);
        (o, if total > 0 { total as f32 * 55.0 + f32::from(t.xp_val) * 0.08 } else { 0.0 })
    }));
    skill(CRUS_SUB_CLEANSE, target)
}

/// `ai_pale_crusader_sanctify` aims at enemies only; a corpse is a bonus, never the target.
fn sanctification(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    let terms = ready(b, uid, CRUS_SUB_SANCTIFY)?;
    let high_priest = b.actors[uid].is_crusader_high_priest();
    let target = best(foes(b, uid, &terms).map(|o| {
        let t = &b.actors[o];
        let when = |yes: bool, worth: f32| if yes { worth } else { 0.0 };
        let around = b.map.neighbors[t.tile as usize].iter().filter(|&&n| n >= 0 && b.can_sanctify_corpse_tile(n as usize)).count();
        (o, 60.0 + (1.0 - t.hp_pct()) * 40.0 + when(t.is_crusader_undead_target(), 45.0)
            + when(t.is_pale_ghost() || t.effects & EFF_GHOST_RACIAL != 0 || melee_defense(b, o) >= 25, 35.0)
            + when(b.can_sanctify_corpse_tile(t.tile as usize), 40.0) + when(high_priest, around as f32 * 22.0))
    }));
    skill(CRUS_SUB_SANCTIFY, target)
}

/// Fatigue from which a crusader counts as tired.
fn is_tired(a: &FlatActor) -> bool {
    a.uses_fatigue() && f32::from(a.fat) >= f32::from(a.fat_max) * 0.45
}

fn inspiration(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    let terms = ready(b, uid, CRUS_SUB_INSPIRATION)?;
    let target = best(allies(b, uid, &terms).filter(|&o| b.actors[o].crus_prayer_turns <= 0).map(|o| {
        let t = &b.actors[o];
        let low = t.morale < MORALE_STEADY;
        if !low && !is_tired(t) {
            return (o, 0.0);
        }
        let used = if t.uses_fatigue() { f32::from(t.fat) / f32::from(t.fat_max.max(1)) } else { 0.0 };
        (o, used * 80.0 + if low { 45.0 } else { 0.0 } + f32::from(t.msk) * 0.3)
    }));
    skill(CRUS_SUB_INSPIRATION, target)
}

/// `ai_pale_crusader_mercy`: allies in trouble; the undead only with the last four points of a turn.
fn mercy(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    let terms = ready(b, uid, CRUS_SUB_MERCY)?;
    let ally = best(allies(b, uid, &terms).map(|o| {
        let t = &b.actors[o];
        let debuffs = common_debuffs(t) + i32::from(t.is_sleeping());
        (o, if debuffs > 0 { 80.0 + debuffs as f32 * 40.0 + (1.0 - t.hp_pct()) * 30.0 } else { 0.0 })
    }));
    let target = ally.or_else(|| {
        let undead = foes(b, uid, &terms).filter(|&o| b.actors[o].is_crusader_undead_target() && b.actors[o].crus_baptism_burn_turns <= 0);
        (b.actors[uid].ap == 4).then(|| best(undead.map(|o| (o, if b.actors[o].is_pale_ghost() { 100.0 } else { 55.0 })))).flatten()
    });
    skill(CRUS_SUB_MERCY, target)
}

/// `ai_pale_crusader_flagellate`: against what ails him, against fatigue, or for the fervor right before contact.
fn flagellation(b: &FlatBattleState, uid: usize) -> Option<Rite> {
    ready(b, uid, CRUS_SUB_FLAGELLATE)?;
    let a = &b.actors[uid];
    let near = || (0..b.n_actors).any(|o| b.actors[o].side != a.side && b.actors[o].alive_on_map() && b.map.tile_dist(a.tile, b.actors[o].tile) <= 3);
    let sick = is_bleeding(a) || has_spider_poison(a) || is_poisoned(a);
    (a.hp > 24 && (sick || is_tired(a) || a.crus_fervor_turns <= 0 && near())).then_some(Rite::Skill(CRUS_SUB_FLAGELLATE, -1))
}
