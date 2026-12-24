//! Racial resistances by damage type (`onBeforeDamageReceived` of Reforged's racial skills).

use super::skills::{SDMG_BLUNT, SDMG_CUTTING, SDMG_PIERCING};

#[derive(Copy, Clone, Debug, Default, PartialEq, Eq)]
pub enum Hide {
    #[default]
    None,
    Skeleton,
    Alp,
    Golem,
    Schrat,
    Serpent,
}

#[derive(Copy, Clone, Debug, PartialEq, Eq)]
pub enum DamageKind {
    Cutting,
    Blunt,
    Piercing,
    Burning,
}

impl Hide {
    /// Order of `F.RacialHides` in the client.
    pub fn from_code(code: u64) -> Self {
        [Self::None, Self::Skeleton, Self::Alp, Self::Golem, Self::Schrat, Self::Serpent]
            .get(code as usize).copied().unwrap_or_default()
    }

    /// Factor on the hitpoint damage of one hit.
    pub fn factor(self, kind: DamageKind, ranged: bool) -> f32 {
        use DamageKind::*;
        match (self, kind, ranged) {
            (Self::Skeleton, Burning, _) => 0.25,
            (Self::Golem, Burning, _) => 0.1,
            (Self::Schrat, Burning, _) => 2.0,
            (Self::Serpent, Burning, _) => 0.66,
            (Self::Alp | Self::Golem, Blunt, true) => 0.33,
            (Self::Skeleton | Self::Alp | Self::Golem, Piercing, true) => 0.33,
            (Self::Schrat, Piercing, true) => 0.25,
            (Self::Skeleton | Self::Alp | Self::Golem | Self::Schrat, Piercing, false) => 0.5,
            _ => 1.0,
        }
    }

    /// The same for a skill with these `SDMG_*` types, which the game rolls evenly.
    /// `bite`: the jaws of a dog or wolf, to which alps are resistant.
    pub fn factor_of(self, types: u8, burning: bool, ranged: bool, bite: bool) -> f32 {
        let kinds = [
            (types & SDMG_CUTTING != 0, DamageKind::Cutting),
            (types & SDMG_BLUNT != 0, DamageKind::Blunt),
            (types & SDMG_PIERCING != 0, DamageKind::Piercing),
            (burning, DamageKind::Burning),
        ];
        let (mut sum, mut n) = (0.0, 0.0);
        for (_, kind) in kinds.into_iter().filter(|(on, _)| *on) {
            sum += if bite && self == Self::Alp && kind == DamageKind::Cutting { 0.33 } else { self.factor(kind, ranged) };
            n += 1.0;
        }
        if n > 0.0 { sum / n } else { 1.0 }
    }
}
