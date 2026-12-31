//! Foot charges choose an empty tile. The adjoining actor is not a guaranteed
//! victim. Preserve this distinction in the search action and on execution.
use super::{
    beast_skills, can_charge_to, land_charge, warcry_heard, CandidateAction, FOOT_CHARGE_KIND,
    WARCRY_KIND,
};
use crate::combat::{move_actor_opts, on_actor_used_active_skill, on_non_free_skill_executed};
use crate::hex::zoc_count_at;
use crate::state::*;

fn landing(b: &FlatBattleState, uid: usize, si: usize, dest: i16) -> bool {
    let a = &b.actors[uid];
    if a.is_airborne()
        || a.is_rooted()
        || a.beast.uses != 0
        || dest < 0
        || dest as usize >= b.map.n_tiles
        || !b.is_tile_free(dest)
    {
        return false;
    }
    let (min, max) = a.slot_range_by_idx(si, 1, 2);
    if !(min..=max).contains(&b.map.tile_dist(a.tile, dest)) {
        return false;
    }
    match a.skill_slots[si].ssid {
        SSID_CHARGE => can_charge_to(b, uid, dest),
        SSID_UNSTOPPABLE_CHARGE => beast_skills::is_charge_lane(b, a.side, a.tile, dest),
        _ => false,
    }
}

pub(super) fn candidates(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    out: &mut Vec<CandidateAction>,
) {
    let a = &b.actors[uid];
    if a.flags2 & FL2_HAS_WARCRY != 0 && a.effects & EFF_WARCRY_USED == 0 {
        if let Some(i) = beast_skills::affordable(a, SSID_WARCRY) {
            let rally = b.actors[..b.n_actors].iter().any(|o| {
                o.side == a.side
                    && o.faction == a.faction
                    && o.tile != a.tile
                    && o.alive_on_map()
                    && !o.is_undead()
                    && (o.morale < MORALE_STEADY || o.fat >= 20)
            });
            out.push(CandidateAction::with_slot(
                WARCRY_KIND,
                i as i8,
                a.tile,
                -1,
                if rally { 83 } else { 45 },
            ));
        }
    }
    if a.beast.uses != 0 || a.is_airborne() || a.is_rooted() || zoc_count_at(b, a.tile, a.side) > 0
    {
        return;
    }
    for sid in [SSID_CHARGE, SSID_UNSTOPPABLE_CHARGE] {
        let Some(si) = beast_skills::affordable(a, sid) else {
            continue;
        };
        let (_, max) = a.slot_range_by_idx(si, 1, 2);
        let start = out.len();
        for &fi in foes {
            let f = &b.actors[fi];
            if f.is_airborne()
                || f.morale == MORALE_FLEEING
                || b.map.tile_dist(a.tile, f.tile) > max + 1
            {
                continue;
            }
            for tile in b.map.neighbors[f.tile as usize] {
                if tile < 0
                    || (b.map.levels[tile as usize] - b.map.levels[f.tile as usize]).abs() > 1
                    || out[start..].iter().any(|c| c.dest_tile == tile)
                    || !landing(b, uid, si, tile)
                {
                    continue;
                }
                let contacts = zoc_count_at(b, tile, a.side);
                let score = if sid == SSID_UNSTOPPABLE_CHARGE {
                    87 + 3 * contacts.min(3)
                } else {
                    90 - 3 * (contacts - 1).max(0)
                };
                out.push(CandidateAction::with_slot(
                    FOOT_CHARGE_KIND,
                    si as i8,
                    tile,
                    -1,
                    score as i16,
                ));
            }
        }
    }
}

pub(super) fn execute(b: &mut FlatBattleState, uid: usize, c: &CandidateAction) -> bool {
    let a = &b.actors[uid];
    let Ok(si) = usize::try_from(c.slot_idx) else {
        return false;
    };
    if si >= a.n_skill_slots as usize
        || a.is_stunned()
        || a.is_sleeping()
        || a.is_swallowed()
        || a.is_captive()
    {
        return false;
    }
    let sid = a.skill_slots[si].ssid;
    if beast_skills::affordable(a, sid) != Some(si) {
        return false;
    }
    let (ap, fat) = a.slot_ap_fat_by_idx(si);
    if c.kind == WARCRY_KIND {
        if sid != SSID_WARCRY || a.effects & EFF_WARCRY_USED != 0 || c.dest_tile != a.tile {
            return false;
        }
        beast_skills::pay(b, uid, si);
        b.actors[uid].effects |= EFF_WARCRY_USED;
        warcry_heard(b, uid);
    } else if c.kind == FOOT_CHARGE_KIND && landing(b, uid, si, c.dest_tile) {
        if sid == SSID_UNSTOPPABLE_CHARGE {
            beast_skills::unstoppable_charge(b, uid, si, c.dest_tile);
        } else {
            let d = b.map.tile_dist(a.tile, c.dest_tile) as i8;
            if !move_actor_opts(b, uid, c.dest_tile, ap, fat, d, true) {
                return false;
            }
            b.actors[uid].used_skill = 1;
            if b.actors[uid].alive_on_map() {
                land_charge(b, uid);
            }
        }
    } else {
        return false;
    }
    if b.actors[uid].alive_on_map() {
        on_actor_used_active_skill(b, uid, false);
        on_non_free_skill_executed(b, uid, ap, false, false, false, false, false);
    }
    true
}
