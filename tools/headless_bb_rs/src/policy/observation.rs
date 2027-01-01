//! Opt-in observation of one *executed* policy step, excluding simulation
//! branches, reactions and secondary hits. No labels enter policy state.
use super::step_actor_regime;
use crate::state::*;
use std::cell::Cell;

#[derive(Clone, Copy, Debug)]
pub struct Receipt {
    pub slot: Option<usize>,
    pub sid: &'static str,
    pub target: i16,
    pub aim: i16,
}

thread_local! {
    static CAPTURE: Cell<Option<(*const FlatBattleState, usize, Option<Receipt>)>> = const { Cell::new(None) };
}

pub(crate) fn mark(
    b: &FlatBattleState,
    uid: usize,
    slot: Option<usize>,
    sid: &'static str,
    target: i16,
    aim: i16,
) {
    CAPTURE.with(|c| {
        if let Some((root, actor, None)) = c.get() {
            if std::ptr::eq(b, root) && uid == actor && (slot.is_some() || !sid.is_empty()) {
                c.set(Some((
                    root,
                    actor,
                    Some(Receipt {
                        slot,
                        sid,
                        target,
                        aim,
                    }),
                )));
            }
        }
    });
}

pub(crate) fn by_slot(b: &FlatBattleState, uid: usize, slot: usize, aim: i16) {
    let target = if aim >= 0 && (aim as usize) < b.map.n_tiles {
        b.occ_actor[aim as usize]
    } else {
        -1
    };
    mark(b, uid, Some(slot), "", target, aim);
}

pub fn trace_step(b: &mut FlatBattleState, uid: usize, regime: u8) -> (u8, Option<Receipt>) {
    trace_decision(b, uid, |state| step_actor_regime(state, uid, regime))
}

/// Observe the action that was actually executed, including a model-driven
/// turn. The callback must run on this board, not on a guessed second state.
pub fn trace_decision(
    b: &mut FlatBattleState,
    uid: usize,
    decide: impl FnOnce(&mut FlatBattleState) -> u8,
) -> (u8, Option<Receipt>) {
    struct Reset;
    impl Drop for Reset {
        fn drop(&mut self) {
            CAPTURE.with(|c| c.set(None));
        }
    }
    let _guard = Reset;
    CAPTURE.with(|c| c.set(Some((b as *const _, uid, None))));
    let code = decide(b);
    let paid = CAPTURE.with(|c| c.take().and_then(|(_, _, info)| info));
    (code, paid)
}
