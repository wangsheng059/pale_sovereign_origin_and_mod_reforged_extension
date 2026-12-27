//! In contact: a blow, one that stuns, a breather or the shield up (`ai_attack_*`, `ai_recover`, `ai_defend_shieldwall`),
//! drawn by score.

use super::{blows, steps, wins_draw, CUTOFF};
use crate::combat::{can_use_recover, execute_attack, execute_recover};
use crate::hex::zoc_count_at_layer;
use crate::policy::enemy::moves;
use crate::policy::{execute_candidate_rs, shieldwall_costs, CandidateAction, REGIME_NO_FALLBACK, SHIELDWALL_KIND};
use crate::state::*;

/// `Const.AI.Behavior.Score.Recover` by the share of fatigue, dearer the later in the round.
const RECOVER: f32 = 100.0;
/// `Const.AI.Behavior.Score.Shieldwall`.
const SHIELDWALL: f32 = 50.0;
/// Men this set on defending (`OverallDefensivenessMult` of militia and caravan guards) raise the shield before they walk.
const GUARDS: u16 = 300;

/// Whether somebody is in reach of a man on foot, so that the draw here decides over recovering and the shield and the model must not.
pub(crate) fn rules_stances(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    b.has_own_ai(uid) && !b.is_mirror && !a.is_airborne() && a.uses_fatigue() && !a.is_ranged() && !a.mount.riding && b.actors[..b.n_actors].iter().any(|o| {
        o.side != a.side && o.alive_on_map() && a.same_layer(o) && b.map.tile_dist(a.tile, o.tile) <= i32::from(a.pri_max_r).max(1)
    })
}

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> Option<u8> {
    // Check capabilities before scanning the board. A guard may still walk
    // under an existing shieldwall without being able to raise another one.
    let a = &b.actors[uid];
    if !a.has_shield() && a.effects & EFF_SHIELDWALL == 0
        && a.skills & SK_RECOVER == 0 && !a.has_skill_slot(SSID_STUN)
    {
        return None;
    }
    if !rules_stances(b, uid) {
        if shields_after_walk(b, uid) || shields_first(b, uid) {
            return Some(raise_shield(b, uid));
        }
        // Behind his shield a guard goes to meet them all the same.
        let a = &b.actors[uid];
        let covered = a.taste.wall >= GUARDS && a.effects & EFF_SHIELDWALL != 0 && a.tiles_moved == 0 && b.has_own_ai(uid) && !b.is_mirror;
        return (covered && !a.is_rooted() && moves::walk(b, uid)).then_some(1);
    }
    let recover = recover_score(b, uid);
    let wall = wall_score(b, uid);
    let stun = blows::stun(b, uid);
    let daze = stun.map_or(0.0, |s| s.0);
    if recover <= 0.0 && wall <= 0.0 && daze <= 0.0 {
        return None;
    }
    let (attack, blow) = blows::attack_scores(b, uid).unwrap_or((0.0, 0.0));
    let step = steps::pending(b, uid);
    if crate::policy::enemy::footmen::own_blow(b, uid).is_some_and(|own| own >= recover.max(wall).max(step)) {
        return None;
    }
    let best = blow.max(recover).max(wall).max(daze).max(step);
    let considered = |score: f32| if score >= best * CUTOFF { score } else { 0.0 };
    let (attack, recover, wall) = (if blow >= best * CUTOFF { attack } else { 0.0 } + considered(step), considered(recover), considered(wall));
    let drawn = b.rng.next_f32() * (attack + recover + wall + considered(daze));
    if drawn < attack {
        return None;
    }
    if drawn < attack + recover {
        return execute_recover(&mut b.actors[uid]).then_some(1);
    }
    match stun {
        Some((_, target, blow)) if drawn >= attack + recover + wall => execute_attack(b, uid, target, &blow).then_some(1),
        _ => Some(raise_shield(b, uid)),
    }
}

/// Guards wait for the enemy behind their shields.
fn shields_first(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.taste.wall < GUARDS || !b.has_own_ai(uid) || b.is_mirror || a.mount.riding || a.tiles_moved > 0 || !can_shield(b, uid) {
        return false;
    }
    let set = f32::from(a.taste.wall) * 0.01;
    let engage = (if b.round <= 1 { 80.0 } else { 300.0 } / set).max(10.0);
    wins_draw(b, SHIELDWALL * set * 0.75 * 0.5, engage)
}

/// Having walked, with nobody in reach: the shield goes up, unless the battle is as good as won. With an enemy two tiles away
/// hardly anyone thinks of it (1 of 12).
fn shields_after_walk(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let standing = |mine: bool| b.actors[..b.n_actors].iter().filter(|o| (o.side == a.side) == mine && o.alive_on_map()).count();
    let close = || b.actors[..b.n_actors].iter().any(|o| o.side != a.side && o.alive_on_map() && b.map.tile_dist(a.tile, o.tile) <= 2);
    b.has_own_ai(uid) && !b.is_mirror && !a.mount.riding && a.tiles_moved > 0 && can_shield(b, uid) && a.taste.wall > 0 && !close() && 2 * standing(false) >= standing(true)
}

pub(super) fn raise_shield(b: &mut FlatBattleState, uid: usize) -> u8 {
    let up = CandidateAction::new(SHIELDWALL_KIND, b.actors[uid].tile, -1, 0);
    execute_candidate_rs(b, uid, &up, REGIME_NO_FALLBACK)
}

pub(super) fn can_shield(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    let (ap, fat) = shieldwall_costs(b, uid);
    let knows = a.has_skill_slot(SSID_SHIELDWALL) || a.flags2 & FL2_LIVE_SKILLS == 0 && a.skills & SK_SHIELDWALL != 0;
    !a.is_airborne() && a.has_shield() && knows && a.effects & (EFF_SHIELDWALL | EFF_ADRENALINE) == 0 && a.ap >= ap
        && a.can_afford_skill_fat(fat) && !a.is_live_slot_root_unusable(SSID_SHIELDWALL)
}

fn recover_score(b: &FlatBattleState, uid: usize) -> f32 {
    let a = &b.actors[uid];
    let tired = f32::from(a.fat) / f32::from(a.fat_max.max(1));
    if tired < 0.5 || !can_use_recover(a) || zoc_count_at_layer(b, a.tile, a.side, a.is_airborne()) > 0 {
        return 0.0;
    }
    let standing = || b.actors[..b.n_actors].iter().filter(|o| o.alive_on_map());
    let done = standing().filter(|o| o.is_turn_done != 0).count() as f32 / standing().count().max(1) as f32;
    RECOVER * tired * (0.75 + 0.75 * done) * f32::from(a.taste.recover) * 0.01
}

fn wall_score(b: &FlatBattleState, uid: usize) -> f32 {
    let a = &b.actors[uid];
    if !can_shield(b, uid) {
        return 0.0;
    }
    let foes = || b.actors[..b.n_actors].iter().filter(|o| o.side != a.side && o.alive_on_map());
    let fighters = foes().filter(|o| !o.is_ranged() && o.morale > MORALE_FLEEING && b.map.tile_dist(a.tile, o.tile) == 1).count();
    let archers = foes().filter(|o| o.is_ranged() && b.map.tile_dist(a.tile, o.tile) <= 7).count();
    if fighters + archers == 0 {
        return 0.0;
    }
    let contact = foes().any(|o| b.map.tile_dist(a.tile, o.tile) == 1);
    // Measured in the live game: at full strength in the first clash, later only for the wounded.
    let need = match (b.round <= 2, f32::from(a.hp) < 0.75 * f32::from(a.hp_max)) {
        (true, _) => if fighters > 1 { 0.7 } else { 0.5 },
        (false, true) => 0.75,
        (false, false) => if fighters > 1 { 0.2 } else { 0.4 },
    };
    let score = SHIELDWALL * f32::from(a.taste.wall) * 0.01 * (if contact { 1.2 } else { 0.75 }) * need;
    (score * 1.1f32.powi((fighters + archers) as i32)).max(10.0)
}
