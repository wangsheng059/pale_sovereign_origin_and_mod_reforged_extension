//! Enemy riders who shoot.

use super::survey::Survey;
use crate::state::*;

pub(super) fn step(_b: &mut FlatBattleState, _uid: usize, _field: &Survey) -> Option<u8> {
    None
}
