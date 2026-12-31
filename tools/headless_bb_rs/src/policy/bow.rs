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

struct Outcome {
    hit: f32,
    value: f32,
    kill: f32,
}

fn outcome(b: &FlatBattleState, uid: usize, ti: usize, p: &AttackProfile) -> Outcome {
    let t = &b.actors[ti];
    let chance = calc_hitchance(b, uid, ti, p) as f32;
    let blocked = if find_ranged_cover_blocker(b, uid, ti).is_some() {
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
    aim: &AttackProfile,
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
    let fast = outcome(b, uid, ti, quick);
    if fast.hit < 38.0 || fast.value <= 0.0 {
        return false;
    }
    let aimed = outcome(b, uid, ti, aim);
    let two_kills = 1.0 - (1.0 - fast.kill).powi(2);
    if aimed.kill > 0.55 && two_kills < aimed.kill {
        return false;
    }
    let pair = fast.value * (1.0 + 0.92 * (1.0 - fast.kill)) + two_kills * 20.0;
    let one = aimed.value + aimed.kill * 20.0;
    pair > one * 1.15 && fast.hit + 24.0 >= aimed.hit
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
    let legal = |i: usize| valid(b, uid, i, Some(slot), &p);
    let ti = if let Some(i) = preferred {
        if !legal(i) || prefer_pair(b, uid, i, quick, &p) {
            return None;
        }
        i
    } else {
        // A target may be one tile beyond the quick shot's range.
        foes.iter()
            .copied()
            .filter(|&i| {
                legal(i)
                    && !find_ranged_cover_blocker(b, uid, i)
                        .is_some_and(|j| b.actors[j].side == a.side)
            })
            .map(|i| {
                let y = outcome(b, uid, i, &p);
                (i, y.value + y.kill * 20.0)
            })
            .filter(|x| x.1 > 0.0)
            .max_by(|a, b| a.1.total_cmp(&b.1))?
            .0
    };
    Some(CandidateAction::with_slot(
        13, slot as i8, a.tile, ti as i16, 85,
    ))
}
