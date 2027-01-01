//! Preserve a ranged unit's follow-up when it can step clear. Like
//! findBacklineSafeTile, keep charge lanes distinct from ordinary contact.
use super::*;
use crate::hex::{actor_zoc_count_at, ReachGrid};
use crate::policy::{has_usable_ammo, is_ranged_ammo_depleted, RangedPinThreatMap};

#[derive(Copy, Clone)]
struct Threat {
    tile: i16,
    direct: bool,
    reach: i32,
    air: bool,
}

impl Threat {
    fn danger(self, b: &FlatBattleState, tile: i16) -> bool {
        let distance = b.map.tile_dist(tile, self.tile);
        if distance > self.reach {
            return false;
        }
        if self.air {
            return true;
        }
        if !self.direct {
            return (b.map.levels[self.tile as usize] - b.map.levels[tile as usize]).abs() <= 1;
        }
        // A screened ground line is less dangerous than an unobstructed
        // lane. This is only a threat estimate, never charge legality.
        distance >= 2
            && (0..6).any(|dir| {
                let first = b.map.neighbors[self.tile as usize][dir];
                first >= 0
                    && b.map.tile_dist(first, tile) < distance
                    && b.map.static_blocked[first as usize] == 0
                    && b.occ_actor[first as usize] < 0
            })
    }
}

fn shot_from(
    b: &FlatBattleState,
    ctx: &StepContext<'_>,
    attack: &AttackProfile,
    tile: i16,
    ap: i16,
    fat: i16,
) -> bool {
    let a = &ctx.a;
    ap >= attack.ap_cost
        && a.can_afford_skill_fat(fat + attack.priced_fatigue(a))
        && has_usable_ammo(a)
        && a.disarm_turns == 0
        && ctx.foes.iter().any(|&i| {
            let f = &b.actors[i];
            f.morale != MORALE_FLEEING
                && attack.primary_reaches(&b.map, a, tile, f, b.map.tile_dist(tile, f.tile))
                && can_aim(b, ctx.uid, tile, f.tile)
                && (f.is_airborne() || b.is_root_step_ranged_los_ok(ctx.uid, tile, i))
                && !find_ranged_cover_blocker_from(b, ctx.uid, tile, i)
                    .is_some_and(|j| b.actors[j].side == a.side)
        })
}

fn safest(
    b: &FlatBattleState,
    ctx: &StepContext<'_>,
    threats: &[Threat],
    grid: &ReachGrid,
    pins: &RangedPinThreatMap,
    shot: Option<&AttackProfile>,
) -> Option<i16> {
    let a = &ctx.a;
    let mut best = None;
    let mut top = 0.0;
    let focus = |tile| {
        threats
            .iter()
            .map(|f| b.map.tile_dist(f.tile, tile))
            .min()
            .unwrap_or(99)
    };
    let gap = focus(a.tile);
    let initial = threats.iter().filter(|f| f.danger(b, a.tile)).count();
    let pressure = pins.weighted_penalty(a.tile);
    let direct = threats.iter().any(|f| f.direct);
    for &t in &grid.reachable[..grid.n_reach] {
        let n = t as usize;
        if actor_zoc_count_at(b, ctx.uid, t) != 0
            || b.is_root_turn_prev_tile(ctx.uid, t)
            || crate::policy::frontier_skills::exposure::harmful_ground(b, a, t)
            || b.field.muddy(t, b.round) && !a.front.has(crate::state::frontier::BOG)
            || crate::policy::adj_hostile_spearwall_count(b, t, a.side) > 0
        {
            continue;
        }
        let count = threats.iter().filter(|f| f.danger(b, t)).count();
        let dist = focus(t) - gap;
        let pin_delta = pressure - pins.weighted_penalty(t);
        if count > initial || pin_delta < 0.0 || (count == initial && dist <= 0 && pin_delta <= 0.0)
        {
            continue;
        }
        let paid = grid.best_ap[n];
        let reserve = shot.is_some_and(|p| shot_from(b, ctx, p, t, a.ap - paid, grid.best_fat[n]));
        // If a safe shot is currently available, do not trade it away just
        // to gain distance. Breaking an imminent charge may take priority.
        if shot.is_some() && !reserve && !(direct && count == 0) {
            continue;
        }
        let mut allies = 0;
        let mut guards = 0;
        let mut open = 0;
        for &next in &b.map.neighbors[n] {
            if next < 0 || b.map.static_blocked[next as usize] != 0 {
                continue;
            }
            let o = b.occ_actor[next as usize];
            if o < 0 || o as usize == ctx.uid {
                open += 1;
            } else {
                let u = &b.actors[o as usize];
                if u.side == a.side && u.alive_on_map() && !u.is_airborne() {
                    allies += 1;
                    guards += i32::from(u.has_shield() && u.morale != MORALE_FLEEING);
                }
            }
        }
        if open == 0 {
            continue;
        }
        let gain = if count == 0 && initial > 0 {
            32.0
        } else {
            (initial - count) as f32 * 18.0
        };
        let score = gain
            + dist.min(4) as f32 * 12.0
            + pin_delta.min(48.0) * 0.5
            + allies.min(2) as f32 * 3.5
            + guards.min(2) as f32 * 8.0
            + open.min(3) as f32 * 1.2
            + (if reserve { 18.0 } else { 0.0 })
            - f32::from(paid)
            + f32::from(b.map.levels[n] - b.map.levels[a.tile as usize]) * 6.0;
        if score > top {
            top = score;
            best = Some(t);
        }
    }
    best
}

pub(super) fn reposition(b: &mut FlatBattleState, ctx: &StepContext<'_>) -> bool {
    let a = &ctx.a;
    let uid = ctx.uid;
    if !a.is_ranged()
        || ctx.regime != REGIME_DEFAULT
        || ctx.my_zoc > 0
        || a.ap < 2
        || a.tiles_moved > 0
        || a.mount.riding
        || a.is_airborne()
        || a.is_chief()
        || a.is_rooted()
        || b.is_mirror
        || b.has_own_ai(uid)
        || a.enemy_reply
        || is_ranged_ammo_depleted(a)
        || a.flags2 & FL2_HAS_FIREARM != 0
        || a.flags & FL_IS_THROW != 0
    {
        return false;
    }
    let mut risks = Vec::new();
    let mut urgent = false;
    for &i in ctx.foes {
        let t = &b.actors[i];
        if t.morale == MORALE_FLEEING
            || t.is_stunned()
            || t.is_sleeping()
            || t.is_captive()
            || t.is_ranged()
        {
            continue;
        }
        let d = b.map.tile_dist(a.tile, t.tile);
        if d > 7 {
            continue;
        }
        let mut reach = 2;
        let mut direct = false;
        if (t.mount.riding || t.is_solo_flyer())
            && t.is_turn_done == 0
            && t.mount.cooldown == 0
            && !t.mount.charged
            && !t.mount.wheeled
            && !t.is_rooted()
        {
            let max = i32::from(charge_range(t)) + 1;
            if d <= max && can_charge(b, i, false) {
                direct = best_charge(b, i, uid, false).is_some_and(|p| !p.brace && p.hazard == 0);
                if direct {
                    reach = max;
                }
            }
        }
        if !direct
            && (t.is_airborne()
                || d > 2
                || (t.pri_max_r < 2
                    && (t.is_rooted()
                        || actor_zoc_count_at(b, i, t.tile) > 0 && t.skills & SK_FOOTWORK == 0)))
        {
            continue;
        }
        urgent |= direct || t.is_2h() || t.pri_max_r >= 2 || t.dmg_max >= 55;
        risks.push(Threat {
            tile: t.tile,
            direct,
            reach,
            air: t.is_airborne(),
        });
    }
    if risks.is_empty() {
        return false;
    }
    let direct = risks.iter().any(|f| f.direct);
    let attack = AttackProfile::primary_of(a);
    let shot = shot_from(b, ctx, &attack, a.tile, a.ap, 0).then_some(&attack);
    let step = a
        .step_ap_fat(b.map.movement_key(a.tile as usize), 0)
        .0
        .max(2);
    let budget = step
        * if direct {
            3
        } else if urgent {
            2
        } else {
            1
        };
    if !direct && shot.is_some() && a.ap - attack.ap_cost >= budget {
        return false;
    }
    let grid = compute_reachable(b, uid, budget.min(a.ap));
    if grid.n_reach == 0 {
        return false;
    }
    let Some(tile) = safest(b, ctx, &risks, &grid, ctx.pins(b), shot) else {
        return false;
    };
    record_regime_probe(CandidateAction::new(MOVE_RETREAT_KIND, tile, -1, 88));
    walk_along(b, uid, tile, &grid)
}
