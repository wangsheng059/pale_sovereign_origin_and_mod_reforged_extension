//! Public focus targets and side-specific scoring.

use super::threat::enemy_threat_score;
use crate::state::{FlatBattleState, MORALE_BREAKING, MORALE_FLEEING, MORALE_WAVERING};

/// Compute up to 2 highest-priority focus-fire targets on `1 - atk_side` strictly from public state `b`.
/// Symmetric across `atk_side in {0, 1}`: when `b` has already been masked via `clone_public_belief`,
/// zero fog-hidden units exist and `flip_perspective` swaps Side-0 / Side-1 focus blackboards identically!
pub fn compute_public_focus_targets_for_side(b: &FlatBattleState, atk_side: u8) -> [i16; 2] {
    let tgt_side = 1 - atk_side.min(1);
    let mut scored: Vec<(f32, usize)> = Vec::with_capacity(16);
    for i in 0..b.n_actors {
        let e = &b.actors[i];
        if !e.alive() || e.non_combatant() || e.is_immobile_mortar() || e.side != tgt_side || e.tile < 0 || e.morale == MORALE_FLEEING {
            continue;
        }
        let mut near_atk = 0i32;
        let mut min_d = 20i32;
        for j in 0..b.n_actors {
            let al = &b.actors[j];
            if al.alive() && !al.non_combatant() && al.side == atk_side && al.tile >= 0 {
                let d = b.map.tile_dist(al.tile, e.tile);
                if d < min_d {
                    min_d = d;
                }
                if !al.is_chief() && d <= 3 {
                    near_atk += 1;
                }
            }
        }
        let threat = enemy_threat_score(e);
        let miss_hp = (1.0 - e.hp_pct().clamp(0.0, 1.0)) * 75.0;
        let ba_frac = if e.body_arm_max > 0 { (e.body_arm as f32) / (e.body_arm_max as f32) } else { 1.0 };
        let ha_frac = if e.head_arm_max > 0 { (e.head_arm as f32) / (e.head_arm_max as f32) } else { 1.0 };
        let cracked = (1.0 - ba_frac.clamp(0.0, 1.0)) * 38.0 + (1.0 - ha_frac.clamp(0.0, 1.0)) * 18.0;
        let shaken = if !e.is_undead() && (e.morale == MORALE_WAVERING || e.morale == MORALE_BREAKING) {
            26.0
        } else {
            0.0
        };
        let prox = (near_atk.min(4) as f32) * 14.0 - (min_d.min(12) as f32) * 3.5;
        let sc = threat + miss_hp + cracked + shaken + prox;
        scored.push((sc, i));
    }
    let pos_key = |u: usize| -> (i16, i16) {
        let t = b.actors[u].tile;
        if t >= 0 && (t as usize) < b.map.n_tiles {
            (b.map.pos_x[t as usize], b.map.pos_y[t as usize])
        } else {
            (i16::MAX, i16::MAX)
        }
    };
    scored.sort_by(|x, y| {
        y.0.partial_cmp(&x.0)
            .unwrap_or(std::cmp::Ordering::Equal)
            .then_with(|| pos_key(x.1).cmp(&pos_key(y.1)))
            .then(x.1.cmp(&y.1))
    });
    let t0 = scored.first().map(|x| x.1 as i16).unwrap_or(-1);
    let t1 = scored.get(1).map(|x| x.1 as i16).unwrap_or(-1);
    [t0, t1]
}

#[inline]
pub fn refresh_public_focus_blackboard(b: &mut FlatBattleState) {
    let mut ft0 = compute_public_focus_targets_for_side(b, 0);
    if !b.is_mirror && b.squad_focus_uid >= 0 {
        let sf = b.squad_focus_uid as usize;
        if sf < b.n_actors && b.actors[sf].alive() && !b.actors[sf].non_combatant() && b.actors[sf].side == 1 && b.actors[sf].morale != MORALE_FLEEING {
            let sfi = sf as i16;
            if ft0[0] != sfi {
                ft0[1] = ft0[0];
                ft0[0] = sfi;
            }
        }
    }
    b.focus_targets[0] = ft0;
    b.focus_targets[1] = compute_public_focus_targets_for_side(b, 1);
}

#[inline]
pub fn is_side_focus_target(b: &FlatBattleState, atk_side: u8, foe_uid: usize) -> bool {
    let ft = b.focus_targets[(atk_side.min(1)) as usize];
    let fu = foe_uid as i16;
    ft[0] == fu || ft[1] == fu
}
