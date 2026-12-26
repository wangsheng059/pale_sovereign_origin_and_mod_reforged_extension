//! Changing places with a friend (`ai_defend_rotation`), by `actives.rotation` or `actives.barbarian_fury`.
//!
//! The live AI weighs twenty things here and hardly ever does it: 33 times in 1,900 recorded chances. Three patterns are
//! clear enough to copy.

use super::{blows, payable, wins_draw};
use crate::hex::zoc_count_at_layer;
use crate::policy::{execute_candidate_rs, CandidateAction, REGIME_NO_FALLBACK};
use crate::state::*;

const ROTATION_KIND: u8 = 14;
/// What the recorded offers scored, half of them within a fifth of it.
const SCORE: f32 = 300.0;
/// `actives.barbarian_fury` costs hardly any fatigue.
const FURY_FATIGUE: i16 = 12;
/// Fighters with less than this of their hitpoints and armor are to be relieved, by one with more than that.
const SPENT: f32 = 0.5;
const FRESH: f32 = 0.9;
/// In the grip of so many he needs help.
const PRESSED: i32 = 2;

pub(super) fn change(b: &mut FlatBattleState, uid: usize) -> bool {
    let Some(friend) = friend(b, uid) else { return false };
    let other = blows::attack_scores(b, uid).map_or(1.0, |(all, _)| all);
    let swap = CandidateAction::new(ROTATION_KIND, b.actors[friend].tile, friend as i16, 0);
    wins_draw(b, SCORE, other) && execute_candidate_rs(b, uid, &swap, REGIME_NO_FALLBACK) == 1
}

fn friend(b: &FlatBattleState, uid: usize) -> Option<usize> {
    let a = &b.actors[uid];
    let air = a.is_airborne();
    let (_, fatigue) = payable(a, SSID_ROTATION).filter(|_| !a.is_rooted() && !a.is_ranged() && a.last_rot_partner_uid < 0)?;
    let mine = zoc_count_at_layer(b, a.tile, a.side, air);
    let helps = |o: &FlatActor| {
        let his = zoc_count_at_layer(b, o.tile, o.side, air);
        // Barbarians from the second rank go to the front.
        fatigue <= FURY_FATIGUE && mine == 0 && his >= PRESSED
            || his >= mine + PRESSED && left(o) < SPENT && left(a) >= FRESH
            || mine >= PRESSED && his == 0 && left(a) < SPENT && left(o) >= FRESH
    };
    b.map.neighbors[a.tile as usize].into_iter()
        .filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0)
        .map(|t| b.occ_actor[t as usize] as usize)
        .filter(|&i| {
            let o = &b.actors[i];
            o.side == a.side && o.alive_on_map() && a.same_layer(o)
                && (air || (b.map.levels[a.tile as usize] - b.map.levels[o.tile as usize]).abs() <= 1)
                && !o.is_ranged() && !o.is_rooted() && !o.is_stunned() && helps(o)
        })
        .min_by(|&x, &y| left(&b.actors[x]).total_cmp(&left(&b.actors[y])))
}

/// What is left of hitpoints and armor together.
fn left(a: &FlatActor) -> f32 {
    let now = f32::from(a.hp) + f32::from(a.body_arm) + f32::from(a.head_arm);
    now / (f32::from(a.hp_max) + f32::from(a.body_arm_max) + f32::from(a.head_arm_max)).max(1.0)
}
