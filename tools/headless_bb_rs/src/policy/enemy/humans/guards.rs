//! Standing one's ground: `actives.riposte` and `actives.rf_bearded_blade` (both `ai_defend_riposte`), and heart for the
//! others (`ai_rally`). The numbers are fitted to 43 recorded chances of the first and 40 of the second.

use super::slips::freshness;
use super::{blows, payable, wins_draw};
use crate::policy::{execute_candidate_rs, execute_tactical_buff_targeted_rs, CandidateAction, BUFF_SUB_BEARDED_BLADE, RALLY_KIND, REGIME_NO_FALLBACK, RIPOSTE_KIND};
use crate::state::*;

/// Two who would strike at him, and who can fight.
const OPPONENTS: usize = 2;
const SKILLED: i16 = 60;
const RIPOSTE: f32 = 45.0;
/// What each more of them adds.
const PRESSED: f32 = 0.2;

/// Each friend within so many tiles who has lost heart is worth `HEART`, the more so if he is about to break.
const VOICE: i32 = 4;
const HEART: f32 = 25.0;
const BREAKING: f32 = 1.3;
/// The least that closing in scores for somebody who has yet to move.
const ENGAGE: f32 = 150.0;

pub(super) fn act(b: &mut FlatBattleState, uid: usize) -> bool {
    parry(b, uid) || rally(b, uid)
}

fn parry(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if a.is_airborne() {
        return false;
    }
    let blade = payable(a, SSID_RF_BEARDED_BLADE).is_some() && a.effects2 & EFF2_BEARDED_BLADE == 0;
    let riposte = payable(a, SSID_RIPOSTE).is_some() && a.effects & EFF_RIPOSTE == 0 && a.perks2 & PERK2_EN_GARDE == 0;
    if !(blade || riposte) || a.disarm_turns > 0 || a.effects & EFF_ADRENALINE != 0 {
        return false;
    }
    let around = b.map.neighbors[a.tile as usize].into_iter().filter(|&t| t >= 0 && b.occ_actor[t as usize] >= 0);
    let opponents = around.map(|t| &b.actors[b.occ_actor[t as usize] as usize])
        .filter(|o| o.side != a.side && a.same_layer(o) && !o.is_ranged() && !o.is_stunned() && o.morale != MORALE_FLEEING && o.msk >= SKILLED).count();
    if opponents < OPPONENTS || a.struck_at == 0 {
        return false;
    }
    let score = RIPOSTE * (1.0 + PRESSED * (opponents - OPPONENTS) as f32);
    let other = blows::attack_scores(b, uid).map_or(1.0, |(all, _)| all);
    if !wins_draw(b, score, other) {
        return false;
    }
    if blade {
        return execute_tactical_buff_targeted_rs(b, uid, BUFF_SUB_BEARDED_BLADE, -1);
    }
    let up = CandidateAction::new(RIPOSTE_KIND, b.actors[uid].tile, -1, 0);
    execute_candidate_rs(b, uid, &up, REGIME_NO_FALLBACK) == 1
}

fn rally(b: &mut FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    if payable(a, SSID_RALLY).is_none() || a.rallied_round == b.round {
        return false;
    }
    let lost = |o: &FlatActor| match o.morale {
        MORALE_WAVERING => HEART,
        m if m >= MORALE_STEADY => 0.0,
        _ => HEART * BREAKING,
    };
    let friends = b.actors[..b.n_actors].iter().enumerate()
        .filter(|&(i, o)| i != uid && o.side == a.side && o.alive_on_map() && !o.is_undead() && b.map.tile_dist(a.tile, o.tile) <= VOICE);
    let score = friends.map(|(_, o)| lost(o)).sum::<f32>() * freshness(a);
    if score <= 0.0 {
        return false;
    }
    let idle = if a.tiles_moved == 0 && !a.is_rooted() { ENGAGE } else { 1.0 };
    let other = blows::attack_scores(b, uid).map_or(idle, |(all, _)| all);
    if !wins_draw(b, score, other) {
        return false;
    }
    b.actors[uid].rallied_round = b.round;
    let call = CandidateAction::new(RALLY_KIND, b.actors[uid].tile, -1, 0);
    execute_candidate_rs(b, uid, &call, REGIME_NO_FALLBACK) == 1
}
