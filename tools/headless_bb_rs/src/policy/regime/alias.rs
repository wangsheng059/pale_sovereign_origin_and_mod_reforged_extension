//! A root alias needs a common transition, not just the same displayed action.
use super::*;
use std::cell::Cell;

thread_local! {
    static CHECK: Cell<bool> = const { Cell::new(false) };
    static BLOW: Cell<Option<(usize, usize, AttackProfile)>> = const { Cell::new(None) };
}

struct Reset;
impl Drop for Reset {
    fn drop(&mut self) {
        CHECK.set(false);
        BLOW.set(None);
    }
}

/// Stop at the identical attack implementation, before the first random roll.
#[inline]
pub(in crate::policy) fn capture_primary(uid: usize, target: usize, p: &AttackProfile) -> bool {
    if !CHECK.get() { return false; }
    BLOW.set(Some((uid, target, *p)));
    true
}

pub(crate) fn root_alias(b: &FlatBattleState, uid: usize, rg: u8, cands: &[CandidateAction]) -> Option<usize> {
    if cands.len() < 2 || uid >= b.n_actors || b.is_mirror
        || b.actors[uid].side != 0 || cands[0].kind != 0 { return None; }
    let p = probe_regime_base_action(b, uid, rg)?;
    if cands.len() == 2 && p.kind != 1 { return None; }
    if b.has_own_ai(uid) && p.kind != 1 { return None; }
    // The client has a separate explicit tiebreak for a fleeing roadblock.
    if p.kind == ATTACK_PRIMARY_KIND && b.actors[p.target_uid as usize].morale == MORALE_FLEEING {
        return None;
    }
    if !matches!(p.kind, 1 | 35 | RELOAD_KIND | ATTACK_PRIMARY_KIND) { return None; }
    let i = cands.iter().position(|c| {
        (c.kind, c.slot_idx, c.target_uid) == (p.kind, p.slot_idx, p.target_uid)
            && (p.dest_tile == c.dest_tile || (p.kind == ATTACK_PRIMARY_KIND
                && c.dest_tile == b.actors[uid].tile && p.target_uid >= 0
                && (p.target_uid as usize) < b.n_actors && p.dest_tile == b.actors[p.target_uid as usize].tile))
    })?;
    let mut left = b.clone();
    let mut right = b.clone();
    let _reset = Reset;
    CHECK.set(p.kind == ATTACK_PRIMARY_KIND);
    let l = step_actor_regime(&mut left, uid, rg);
    let l_hit = BLOW.take();
    let r = crate::policy::execute_candidate_rs(&mut right, uid, &cands[i], REGIME_NO_FALLBACK);
    let r_hit = BLOW.take();
    // No random choice may have preceded the common call. For Wait the
    // shared queue/status transition is invoked by the caller on return 2.
    if l == 0 || l != r || left.rng.state != b.rng.state || left != right { return None; }
    if p.kind == ATTACK_PRIMARY_KIND && (l_hit.is_none() || l_hit != r_hit
        || l_hit.map(|(a,t,_)| (a,t)) != Some((uid,p.target_uid as usize))) { return None; }
    Some(i)
}
