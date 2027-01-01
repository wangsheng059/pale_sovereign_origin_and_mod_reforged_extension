//! Explicit actions for stock casters. Preserve the level, layer and target
//! requirements on re-execution. Aimed curses and clouds have an area.
use super::{CandidateAction, INCANTATION_KIND};
use crate::combat::*;
use crate::hex::actor_zoc_count_at;
use crate::state::*;

pub(super) const DRUM_HEARING: i32 = 8;

fn audience(a: &FlatActor, o: &FlatActor) -> bool {
    a.side == o.side && a.faction == o.faction && o.alive_on_map()
        && o.uses_fatigue() && !o.talents.has(Talent::Drummed)
}

fn drum_worthwhile(b: &FlatBattleState, uid: usize) -> bool {
    let a = &b.actors[uid];
    b.actors[..b.n_actors].iter().enumerate().any(|(i, o)| {
        i != uid && o.fat > 20 && o.morale != MORALE_FLEEING && audience(a, o)
            && b.map.tile_dist(a.tile, o.tile) <= DRUM_HEARING
    })
}

pub(super) fn try_drum(b: &mut FlatBattleState, uid: usize) -> bool {
    b.actors[uid].has_skill_slot(SSID_DRUMS_OF_WAR)
        && drum_worthwhile(b, uid) && cast_at(b, uid, SSID_DRUMS_OF_WAR, uid)
}

fn in_range(b: &FlatBattleState, uid: usize, si: usize, tile: i16) -> bool {
    let a = &b.actors[uid];
    let sid = a.skill_slots[si].ssid;
    let (lo, hi) = a.slot_range_by_idx(si, 1, if sid == SSID_SHAMAN_ROOT { 8 } else { 7 });
    (lo..=hi).contains(&b.map.tile_dist(a.tile, tile))
}

/// Root is aimed at a tile. An immune or already rooted occupant is not rooted
/// again, but a visible, vulnerable neighbor can still justify that center.
pub(crate) fn root_reaches_foe(b: &FlatBattleState, uid: usize, center: usize) -> bool {
    let (a, c) = (&b.actors[uid], &b.actors[center]);
    if a.is_airborne()
        || c.is_airborne()
        || a.side == c.side
        || !c.alive_on_map()
        || c.non_combatant()
    {
        return false;
    }
    let eligible = |i: usize| {
        let t = &b.actors[i];
        t.side != a.side
            && t.alive_on_map()
            && !t.non_combatant()
            && !t.is_airborne()
            && !t.is_rooted()
            && t.flags & FL_IMM_ROOT == 0
            && b.tracks_foe(uid, i)
    };
    eligible(center)
        || b.map.neighbors[c.tile as usize]
            .iter()
            .any(|&t| t >= 0 && usize::try_from(b.occ_actor[t as usize]).is_ok_and(eligible))
}

fn valid(b: &FlatBattleState, uid: usize, si: usize, t: usize) -> bool {
    let a = &b.actors[uid];
    if t >= b.n_actors
        || si >= a.n_skill_slots as usize
        || a.is_live_slot_idx_root_unusable(si)
        || a.is_sleeping()
        || a.is_stunned()
        || a.is_swallowed()
        || a.is_captive()
    {
        return false;
    }
    let actor = &b.actors[t];
    let sid = a.skill_slots[si].ssid;
    if sid == SSID_DRUMS_OF_WAR {
        return t == uid && a.alive_on_map();
    }
    if t == uid || !actor.alive_on_map()
        || actor.non_combatant()
        || !in_range(b, uid, si, actor.tile)
        || !b.is_root_skill_target_ok(uid, Some(si), sid, t)
    {
        return false;
    }
    if sid == SSID_GOBLIN_WHIP {
        return a.side == actor.side
            && a.faction == actor.faction
            && actor.morale < MORALE_CONFIDENT
            && actor_zoc_count_at(b, uid, a.tile) == 0;
    }
    if a.side == actor.side || !b.tracks_foe(uid, t) || !b.can_pinpoint(uid, a.tile, t) {
        return false;
    }
    match sid {
        SSID_SHAMAN_ROOT => {
            !a.is_airborne()
                && !actor.is_airborne()
                && actor_zoc_count_at(b, uid, a.tile) == 0
                && root_reaches_foe(b,uid,t)
        }
        SSID_INSECTS => actor.insects_turns == 0 && actor_zoc_count_at(b, uid, a.tile) == 0,
        SSID_HORROR => can_be_scared(actor),
        SSID_MIASMA => !a.is_airborne() && !actor.is_airborne() && !actor.is_undead(),
        _ => false,
    }
}

pub(super) fn candidates(b: &FlatBattleState, uid: usize, out: &mut Vec<CandidateAction>) {
    let a = &b.actors[uid];
    for si in 0..usize::from(a.n_skill_slots) {
        let sid = a.skill_slots[si].ssid;
        if !matches!(
            sid,
            SSID_SHAMAN_ROOT
                | SSID_INSECTS
                | SSID_GOBLIN_WHIP
                | SSID_HORROR
                | SSID_MIASMA
                | SSID_RAISE_UNDEAD
                | SSID_DRUMS_OF_WAR
        ) {
            continue;
        }
        if a.is_live_slot_idx_root_unusable(si) {
            continue;
        }
        let (ap, fat) = a.slot_ap_fat_by_idx(si);
        if a.ap < ap || !a.can_afford_skill_fat(fat) {
            continue;
        }
        if sid == SSID_DRUMS_OF_WAR {
            if valid(b, uid, si, uid) && drum_worthwhile(b, uid) {
                out.push(CandidateAction::with_slot(INCANTATION_KIND, si as i8, a.tile, uid as i16, 84));
            }
            continue;
        }
        if sid == SSID_RAISE_UNDEAD {
            if !a.is_pale_mentor()
                && !a.is_chief()
                && a.skills & SK_BGP_RAISE == 0
                && b.n_actors < MAX_ACTORS
            {
                for t in 0..b.map.n_tiles {
                    if b.corpse_tile[t] & (CORPSE_PRESENT | CORPSE_GUARD) == CORPSE_PRESENT
                        && b.occ_actor[t] < 0
                        && can_raise_corpse(b.corpse_raise_info(t).0,false)
                        && in_range(b, uid, si, t as i16)
                        && b.is_root_skill_tile_ok(uid, sid, t as i16)
                    {
                        out.push(CandidateAction::with_slot(25, si as i8, t as i16, -1, 90));
                    }
                }
            }
            continue;
        }
        for i in 0..b.n_actors {
            if !valid(b, uid, si, i) {
                continue;
            }
            let other = &b.actors[i];
            let weight = match sid {
                SSID_GOBLIN_WHIP => {
                    if other.morale < MORALE_STEADY {
                        96
                    } else {
                        72
                    }
                }
                SSID_INSECTS => {
                    if other.is_ranged() {
                        91
                    } else {
                        76
                    }
                }
                _ => {
                    let useful = b.map.neighbors[other.tile as usize]
                        .iter()
                        .filter(|&&t| {
                            if t < 0 || b.occ_actor[t as usize] < 0 {
                                return false;
                            }
                            let u = &b.actors[b.occ_actor[t as usize] as usize];
                            u.side != a.side
                                && u.alive_on_map()
                                && match sid {
                                    SSID_SHAMAN_ROOT => {
                                        !u.is_airborne()
                                            && !u.is_rooted()
                                            && u.flags & FL_IMM_ROOT == 0
                                    }
                                    SSID_HORROR => can_be_scared(u),
                                    _ => !u.is_airborne() && !u.is_undead(),
                                }
                        })
                        .count();
                    79 + 6 * useful.min(4) as i16
                }
            };
            out.push(CandidateAction::with_slot(
                INCANTATION_KIND,
                si as i8,
                other.tile,
                i as i16,
                weight,
            ));
        }
    }
}

pub(super) fn execute(b: &mut FlatBattleState, uid: usize, c: &CandidateAction) -> bool {
    let (Ok(si), Ok(t)) = (usize::try_from(c.slot_idx), usize::try_from(c.target_uid)) else {
        return false;
    };
    if !valid(b, uid, si, t) || b.actors[t].tile != c.dest_tile {
        return false;
    }
    let a = &b.actors[uid];
    let sid = a.skill_slots[si].ssid;
    if sid == SSID_HORROR {
        return horrify(b, uid, c.dest_tile);
    }
    if sid == SSID_MIASMA {
        return raise_miasma(b, uid, c.dest_tile);
    }
    let (ap, fat) = if sid == SSID_DRUMS_OF_WAR {
        a.slot_ap_fat_by_idx(si)
    } else {
        a.blow_cost(si)
    };
    if a.ap < ap || !a.can_afford_skill_fat(fat) {
        return false;
    }
    #[cfg(feature = "decision-trace")]
    super::observation::by_slot(b, uid, si, c.dest_tile);
    b.actors[uid].ap -= ap;
    b.actors[uid].pay_action_fatigue(fat);
    b.actors[uid].used_skill = 1;
    match sid {
        // The eight-hex radius decides whether to play. The effect itself
        // reaches the entire faction, including the drummer after payment.
        SSID_DRUMS_OF_WAR => {
            for i in 0..b.n_actors {
                if (i == uid || b.actors[i].fat > 0) && audience(&b.actors[uid], &b.actors[i]) {
                    b.actors[i].shed_fatigue(15);
                    b.actors[i].talents.learn(Talent::Drummed);
                }
            }
        }
        SSID_SHAMAN_ROOT => super::take_root(b, uid, t),
        SSID_GOBLIN_WHIP => super::whipped(&mut b.actors[t]),
        SSID_INSECTS => b.swarm(t),
        _ => unreachable!(),
    }
    true
}

pub(super) fn cast_at(b: &mut FlatBattleState, uid: usize, sid: u8, t: usize) -> bool {
    let Some(si) = b.actors[uid].find_skill_slot_idx(sid) else {
        return false;
    };
    let cmd =
        CandidateAction::with_slot(INCANTATION_KIND, si as i8, b.actors[t].tile, t as i16, 85);
    execute(b, uid, &cmd)
}
