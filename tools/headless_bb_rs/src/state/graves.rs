//! What the dead share in a battle: the chant of the draugr shamans, their barrows, and those who will rise.

use super::{FlatBattleState, Talent, MORALE_CONFIDENT, MORALE_STEADY};

#[cfg_attr(feature = "decision-trace", derive(PartialEq))]
#[derive(Clone, Debug, Default)]
pub struct Graves {
    /// Sides under `effects.rf_barrow_chant_debuff`, which any living shaman of the other side keeps up.
    pub chanted: [bool; 2],
    /// Root FoW latch when `effects.rf_barrow_chant_debuff` is publicly present on `side` while the enemy shaman is still unseen.
    pub unseen_chant: [bool; 2],
    /// Barrows seen on the field that still hold a draugr; `None` when the client says nothing about them.
    pub barrows: Option<Vec<i16>>,
    /// Men killed by zombies: the round they rise in, their tile, and the killer whose side they join.
    pub infected: Vec<(u16, i16, i16)>,
}

impl Graves {
    pub(super) fn reset_from(&mut self, source: &Self) {
        let Self { chanted, unseen_chant, barrows, infected } = source;
        self.chanted = *chanted;
        self.unseen_chant = *unseen_chant;
        self.barrows.clone_from(barrows);
        self.infected.clone_from(infected);
    }
}

impl FlatBattleState {
    /// Settle who hears a shaman. Nobody who does stays Confident.
    pub fn hear_chants(&mut self) {
        let n = self.n_actors;
        for side in 0..2 {
            self.graves.chanted[side] = self.graves.unseen_chant[side]
                || self.actors[..n].iter()
                    .any(|a| a.alive() && usize::from(a.side & 1) != side && a.talents.has(Talent::ShamanChant));
        }
        let chanted = self.graves.chanted;
        for a in &mut self.actors[..n] {
            if chanted[usize::from(a.side & 1)] && a.morale == MORALE_CONFIDENT {
                a.morale = MORALE_STEADY;
            }
        }
    }

    #[inline]
    pub fn is_chanted(&self, side: u8) -> bool {
        self.graves.chanted[usize::from(side & 1)]
    }

    /// Best morale `side` can have.
    pub fn top_morale(&self, side: u8) -> i8 {
        if self.is_chanted(side) { MORALE_STEADY } else { MORALE_CONFIDENT }
    }
}
