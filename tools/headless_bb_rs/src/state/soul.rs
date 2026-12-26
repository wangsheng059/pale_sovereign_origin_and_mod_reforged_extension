//! Champion soul traits (`trait.pale_soul_N`, `pale_pet_trait.nut`) and their receiver effects.
//! Flat attribute traits are already part of the live properties; only behaviour that changes
//! during a battle is tracked here.

use serde_json::Value;

pub const SOUL_BLOODTHIRST: u8 = 3;
pub const SOUL_GUARD: u8 = 4;
pub const SOUL_PRIEST: u8 = 6;
pub const SOUL_WARLORD: u8 = 7;
pub const SOUL_CHOSEN: u8 = 8;
pub const SOUL_UNHOLD: u8 = 10;
pub const SOUL_GHOUL: u8 = 13;
pub const SOUL_PALADIN: u8 = 18;
pub const SOUL_CLERIC: u8 = 19;
pub const SOUL_HUNTER: u8 = 20;
pub const SOUL_DAVKUL: u8 = 21;
pub const SOUL_BANSHEE: u8 = 22;
pub const SOUL_DARK_PRIOR: u8 = 23;
pub const SOUL_IRONBREAKER: u8 = 24;
pub const SOUL_EXECUTIONER: u8 = 25;

#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct SoulState {
    /// `trait.pale_soul_<species>`; 0 means none.
    pub species: u8,
    /// Guard soul: the once-per-battle halved hit was used.
    pub intercepted: bool,
    /// Paladin soul: round of the last hit taken (0 = none yet).
    pub first_hit_round: u16,
    /// Davkul soul: kills this battle, 0..=4.
    pub kills: u8,
    /// `effects.pale_blind`: -15 melee and ranged skill until the end of the holder's turn.
    pub blind_turns: u8,
    /// Receiver effects handed out by the aura holders. They only act within 3 tiles.
    pub cleric_rx: bool,
    pub banshee_rx: bool,
    /// Aura currently in force (maintained by `refresh_dynamic_auras`).
    pub cleric_on: bool,
    pub banshee_on: bool,
    /// `perk.pale_ud_soul_siphon` works once per round, `quirk.bgp_soul_siphon` of the undead pets on every kill.
    pub siphon_round: u16,
    pub endless_siphon: bool,
    /// Someone `trait.pale_crusader_heretic_bane` was made for: the chief, necromancers.
    pub heretic: bool,
    /// `PaleHeadless`: hits to the head do nothing at all.
    pub headless: bool,
    /// Main hand is a desecrated weapon: +20% damage against the Crusade.
    pub desecrated_weapon: bool,
    /// Main hand is a consecrated weapon: +25% damage to undead mounts.
    pub consecrated_weapon: bool,
}

impl SoulState {
    pub(super) fn from_json(v: &Value) -> Self {
        let n = |name: &str| v[name].as_i64().unwrap_or(0);
        let on = |name: &str| v[name].as_bool().unwrap_or(false) || n(name) != 0;
        Self {
            species: n("soulN").clamp(0, 25) as u8,
            intercepted: on("soulUsed"),
            first_hit_round: n("soulHitR").clamp(0, i64::from(u16::MAX)) as u16,
            kills: n("soulKills").clamp(0, 4) as u8,
            blind_turns: n("blindT").clamp(0, 9) as u8,
            cleric_rx: v["clericA"].is_number() || on("clericA"),
            banshee_rx: v["bansheeA"].is_number() || on("bansheeA"),
            cleric_on: on("clericA"),
            banshee_on: on("bansheeA"),
            endless_siphon: on("sipQ"),
            heretic: on("heret"),
            siphon_round: n("siphonR").clamp(0, i64::from(u16::MAX)) as u16,
            headless: on("headless"),
            desecrated_weapon: on("desecW"),
            consecrated_weapon: on("consW"),
        }
    }

    /// Davkul soul: +8% damage per kill.
    #[inline]
    pub fn kills_mult(&self) -> f32 {
        1.0 + 0.08 * f32::from(if self.species == SOUL_DAVKUL { self.kills } else { 0 })
    }

    /// Chosen soul: +25% melee damage below half health.
    #[inline]
    pub fn chosen_mult(&self, hp: i16, hp_max: i16) -> f32 {
        if self.species == SOUL_CHOSEN && i32::from(hp) * 2 < i32::from(hp_max) { 1.25 } else { 1.0 }
    }

    /// Melee and ranged skill lost to `effects.pale_blind`.
    #[inline]
    pub fn blind_penalty(&self) -> f32 {
        if self.blind_turns > 0 { 15.0 } else { 0.0 }
    }
}
