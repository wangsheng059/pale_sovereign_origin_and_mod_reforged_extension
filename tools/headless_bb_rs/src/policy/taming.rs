//! Only the tactical consequences of taming are simulated. No strategic
//! inventory, rewards, kill hooks or corpses are created by a capture.
use super::{CandidateAction, TAME_KIND};
use crate::{combat::*, state::*};

pub(super) fn candidates(
    b: &FlatBattleState,
    uid: usize,
    foes: &[usize],
    out: &mut Vec<CandidateAction>,
    audit: bool,
) {
    let Some(offer) = b.live_tame else {
        return;
    };
    for &ti in foes {
        let Some(odds) = offer.chance(b, uid, ti) else {
            continue;
        };
        // Full-health attempts are legal, but never recommend a certain failure.
        if odds > 0 || audit {
            out.push(CandidateAction::new(
                TAME_KIND,
                b.actors[ti].tile,
                ti as i16,
                15 + (odds / 15) as i16,
            ));
        }
    }
}

fn withdraw(b: &mut FlatBattleState, uid: usize) {
    clear_eagle_mark_owned_by(b, uid);
    let actor = &mut b.actors[uid];
    if actor.tile >= 0 && b.occ_actor[actor.tile as usize] == uid as i16 {
        b.occ_actor[actor.tile as usize] = -1;
    }
    actor.flags &= !FL_ALIVE;
    actor.tile = -1;
    actor.is_turn_done = 1;
    actor.ap = 0;
    actor.beast.other_half = -1;
    validate_cover_ally_links(b, uid);
}

pub(super) fn execute(b: &mut FlatBattleState, uid: usize, c: &CandidateAction) -> bool {
    let Some(offer) = b.live_tame else {
        return false;
    };
    let Ok(ti) = usize::try_from(c.target_uid) else {
        return false;
    };
    let Some(odds) = offer.chance(b, uid, ti) else {
        return false;
    };
    if c.dest_tile != b.actors[ti].tile || c.slot_idx >= 0 {
        return false;
    }
    #[cfg(feature = "decision-trace")]
    super::observation::mark(
        b,
        uid,
        None,
        "actives.companions_tame",
        ti as i16,
        c.dest_tile,
    );
    b.actors[uid].ap -= offer.ap;
    b.actors[uid].spend_skill_fat(offer.fat);
    b.actors[uid].used_skill = 1;
    let hit = if b.expected_afterstate_mode {
        odds >= 500
    } else {
        b.rng.randint(1, 1000) <= odds
    };
    if hit {
        b.live_tame = None;
        if b.actors[ti].beast.kind == BeastKind::LindwurmHead {
            if let Ok(tail) = usize::try_from(b.actors[ti].beast.other_half) {
                if tail < b.n_actors
                    && b.actors[tail].is_lindwurm_tail()
                    && b.actors[tail].beast.other_half == ti as i8
                {
                    withdraw(b, tail);
                }
            }
        }
        withdraw(b, ti);
        validate_kingfisher_links(b);
        b.refresh_dynamic_auras();
    }
    on_non_free_skill_executed(b, uid, offer.ap, false, false, false, false, false);
    true
}
