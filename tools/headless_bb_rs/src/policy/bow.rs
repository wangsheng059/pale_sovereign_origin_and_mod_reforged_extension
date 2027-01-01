//! Follow the player's chooseBowShot rule without changing the search alternatives.
use super::{has_usable_ammo, CandidateAction};
use crate::{
    combat::*,
    hex::{actor_zoc_count_at, can_aim},
    state::*,
};

pub(super) fn valid(
    b: &FlatBattleState,
    uid: usize,
    ti: usize,
    slot: Option<usize>,
    p: &AttackProfile,
) -> bool {
    let a = &b.actors[uid];
    if ti >= b.n_actors
        || a.disarm_turns > 0
        || !a.alive_on_map()
        || a.is_stunned()
        || a.is_sleeping()
        || a.is_swallowed()
        || a.is_captive()
        || !a.is_ranged()
        || !has_usable_ammo(a)
        || a.ap < p.ap_cost
        || !a.can_afford_skill_fat(p.priced_fatigue(a))
        || actor_zoc_count_at(b, uid, a.tile) > 0
        || slot.is_some_and(|si| a.is_live_slot_idx_root_unusable(si))
    {
        return false;
    }
    let t = &b.actors[ti];
    if t.side == a.side
        || !t.alive_on_map()
        || t.non_combatant()
        || !b.is_root_skill_target_ok(uid, slot, SSID_AIMED_SHOT, ti)
    {
        return false;
    }
    let elevation = i32::from(b.map.levels[a.tile as usize] - b.map.levels[t.tile as usize]).max(0);
    (p.min_r..=p.max_r + elevation).contains(&b.map.tile_dist(a.tile, t.tile))
        && can_aim(b, uid, a.tile, t.tile)
}

#[derive(Clone, Copy)]
struct Outcome {
    hit: f32,
    value: f32,
    kill: f32,
}

fn outcome(
    b: &FlatBattleState,
    uid: usize,
    ti: usize,
    p: &AttackProfile,
    blocked: bool,
) -> Outcome {
    let t = &b.actors[ti];
    let chance = calc_hitchance(b, uid, ti, p) as f32;
    let blocked = if blocked {
        blocked_share(b, uid, ti)
    } else {
        0.0
    };
    let hit = chance * 0.01 * (1.0 - blocked);
    let (hp, wear, followup) = scored_damage(b, uid, ti, p);
    // As for other native attacks, approximate the distribution around mean damage.
    let kill = hit * super::enemy::kill_share(hp, f32::from(t.hp));
    Outcome {
        hit: chance,
        value: hit * (hp.min(f32::from(t.hp)) + 0.32 * wear + followup),
        kill,
    }
}

fn prefer_pair(
    b: &FlatBattleState,
    uid: usize,
    ti: usize,
    quick: &AttackProfile,
    aimed: Outcome,
    blocked: bool,
) -> bool {
    let a = &b.actors[uid];
    let t = &b.actors[ti];
    let fat = quick.priced_fatigue(a);
    let next = if a.perks2 & PERK2_HIP_SHOOTER != 0 {
        let n = f32::from(a.hip_shooter_cnt);
        (f32::from(fat) * (1.1 + 0.10 * n) / (1.0 + 0.10 * n)).floor() as i16
    } else {
        fat
    };
    if !quick.is_quick_shot
        || !quick.primary_reaches(&b.map, a, a.tile, t, b.map.tile_dist(a.tile, t.tile))
        || a.primary_attack_slot_idx()
            .is_some_and(|si| a.is_live_slot_idx_root_unusable(si))
        || a.ammo < 2
        || a.ap < 2 * quick.ap_cost
        || !a.can_afford_skill_fat(fat + next)
        || !b.is_root_skill_target_ok(uid, a.primary_attack_slot_idx(), SSID_PRIMARY_RANGED, ti)
    {
        return false;
    }
    let distance = b.map.tile_dist(a.tile, t.tile);
    if distance >= 2
        && b.map.neighbors[t.tile as usize].iter().any(|&tile| {
            tile >= 0
                && usize::try_from(b.occ_actor[tile as usize])
                    .is_ok_and(|j| b.actors[j].side == a.side && b.actors[j].alive_on_map())
        })
    {
        return false;
    }
    let fast = outcome(b, uid, ti, quick, blocked);
    if fast.hit < 38.0 || fast.value <= 0.0 {
        return false;
    }
    let two_kills = 1.0 - (1.0 - fast.kill).powi(2);
    if aimed.kill > 0.55 && two_kills < aimed.kill {
        return false;
    }
    let pair = fast.value * (1.0 + 0.92 * (1.0 - fast.kill)) + two_kills * 20.0;
    let one = aimed.value + aimed.kill * 20.0;
    pair > one * 1.15 && fast.hit + 24.0 >= aimed.hit
}

// Multipliers shared with scoreFocusTarget for a bow. Start from the
// expected result of this particular shot, not from an additive class bonus.
fn focus(b: &FlatBattleState, uid: usize, ti: usize, y: Outcome, screened: bool) -> f32 {
    let a = &b.actors[uid];
    let t = &b.actors[ti];
    let fleeing = t.morale == MORALE_FLEEING;
    let lethal = y.kill > 0.55;
    let mut score = y.value + y.kill * 20.0;
    if lethal {
        score *= 1.60 + 0.40 * ((y.hit - 35.0) / 45.0).clamp(0.0, 1.0);
        if a.perks & PERK_BERSERK != 0 {
            score *= 1.15;
        }
        if t.is_turn_done == 0 {
            score *= 1.16;
        }
    } else if !fleeing {
        if t.hp_pct() <= 0.45 {
            score *= 1.0 + (0.50 - t.hp_pct()) * 1.15;
        }
        if t.dmg_max >= 55 && !t.is_stunned() {
            score *= 1.24;
        }
    }
    if !fleeing {
        if t.body_arm_max > 50 && t.body_arm <= 55 {
            score *= 1.24;
        } else if t.body_arm_max > 30 && t.body_arm <= 10 {
            score *= 1.20;
        }
        if t.is_rooted() {
            score *= if t.is_turn_done == 0 { 1.34 } else { 1.22 };
        }
        score *= if t.skills & SK_RAISE_UNDEAD != 0 {
            3.15
        } else if t.flags & FL_HVT_CASTER != 0 {
            1.70
        } else if t.flags2 & FL2_IS_ORC_BERSERKER != 0 && !t.has_shield() {
            1.68
        } else if t.is_ranged() {
            1.58
        } else if !t.has_shield() && (t.is_2h() || t.pri_max_r >= 2) {
            1.30 * 1.38
        } else {
            1.0
        };
    } else {
        score *= 0.42;
    }
    if !lethal {
        let (mut allies, mut foes) = (0, 0);
        for &tile in &b.map.neighbors[t.tile as usize] {
            if tile < 0 {
                continue;
            }
            let Ok(o) = usize::try_from(b.occ_actor[tile as usize]) else {
                continue;
            };
            let u = &b.actors[o];
            if o != uid && u.alive_on_map() {
                if u.side == a.side {
                    allies += 1;
                } else {
                    foes += 1;
                }
            }
        }
        if actor_zoc_count_at(b, ti, t.tile) == 0 {
            score *= 1.24;
        }
        let scatter = screened && allies == 0 && foes >= 2;
        if scatter {
            score *= 1.0 + (0.14 * foes as f32).min(0.42);
        } else if allies == 0 && foes >= 2 && y.hit < 75.0 {
            score *= 1.0 + (0.07 * foes as f32).min(0.22);
        }
        if t.effects & EFF_SHIELDWALL != 0 {
            score *= if scatter { 0.72 } else { 0.46 };
        }
        if y.hit < 30.0 && !scatter {
            score *= 0.55;
        } else if y.hit < 42.0 && t.has_shield() && !scatter {
            score *= 0.70;
        } else if y.hit >= 65.0 && !fleeing {
            score *= 1.15;
        }
        if t.body_arm <= 90 {
            score *= 1.35;
        } else if t.body_arm >= 170 {
            score *= 0.66;
        }
    }
    score
}

pub(super) fn choose(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    preferred: Option<usize>,
    quick: &AttackProfile,
) -> Option<CandidateAction> {
    let a = &b.actors[uid];
    let slot = a.find_skill_slot_idx(SSID_AIMED_SHOT)?;
    let p = AttackProfile::aimed_slot(a, Some(slot))?;
    if a.ap < p.ap_cost
        || !a.can_afford_skill_fat(p.priced_fatigue(a))
        || a.is_live_slot_idx_root_unusable(slot)
    {
        return None;
    }
    // The native bow behaviour chooses a target with the aimed profile
    // before the autopilot considers replacing that shot with two quick ones.
    let mut best: Option<(usize, f32, Outcome, bool)> = None;
    let mut close_threat = false;
    for &ti in foes {
        let t = &b.actors[ti];
        if !t.is_ranged()
            && t.same_layer(a)
            && t.morale != MORALE_FLEEING
            && !t.is_stunned()
            && b.map.tile_dist(t.tile, a.tile) <= 2
            && actor_zoc_count_at(b, ti, t.tile) == 0
        {
            close_threat = true;
        }
        if !valid(b, uid, ti, Some(slot), &p) {
            continue;
        }
        let cover = find_ranged_cover_blocker(b, uid, ti);
        if cover.is_some_and(|i| b.actors[i].side == a.side) {
            continue;
        }
        let y = outcome(b, uid, ti, &p, cover.is_some());
        let score = focus(b, uid, ti, y, cover.is_some());
        if score > 0.0 && best.is_none_or(|(_, top, _, _)| score > top) {
            best = Some((ti, score, y, cover.is_some()));
        }
    }
    let (ti, _, aim, blocked) = best?;
    if close_threat && aim.kill <= 0.55 && a.ap - p.ap_cost < 4 && preferred.is_some() {
        return None;
    }
    if prefer_pair(b, uid, ti, quick, aim, blocked) {
        if preferred == Some(ti) {
            return None;
        }
        return Some(CandidateAction::with_slot(
            super::ATTACK_PRIMARY_KIND,
            a.primary_attack_slot_idx()? as i8,
            a.tile,
            ti as i16,
            85,
        ));
    }
    Some(CandidateAction::with_slot(
        13, slot as i8, a.tile, ti as i16, 85,
    ))
}
