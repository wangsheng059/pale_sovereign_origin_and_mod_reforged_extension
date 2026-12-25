//! What the draugr share in a battle: the chant of their shamans.

use super::{FlatBattleState, Talent, MORALE_CONFIDENT, MORALE_STEADY};

#[derive(Clone, Debug, Default)]
pub struct BarrowGround {
    /// Sides under `effects.rf_barrow_chant_debuff`, which any living shaman of the other side keeps up.
    pub chanted: [bool; 2],
}

impl FlatBattleState {
    /// Settle who hears a shaman. Nobody who does stays Confident.
    pub fn hear_chants(&mut self) {
        let n = self.n_actors;
        for side in 0..2 {
            self.barrow_ground.chanted[side] = self.actors[..n].iter()
                .any(|a| a.alive() && usize::from(a.side) != side && a.talents.has(Talent::ShamanChant));
        }
        let chanted = self.barrow_ground.chanted;
        for a in &mut self.actors[..n] {
            if chanted[usize::from(a.side & 1)] && a.morale == MORALE_CONFIDENT {
                a.morale = MORALE_STEADY;
            }
        }
    }

    #[inline]
    pub fn is_chanted(&self, side: u8) -> bool {
        self.barrow_ground.chanted[usize::from(side & 1)]
    }

    /// Best morale `side` can have.
    pub fn top_morale(&self, side: u8) -> i8 {
        if self.is_chanted(side) { MORALE_STEADY } else { MORALE_CONFIDENT }
    }
}
