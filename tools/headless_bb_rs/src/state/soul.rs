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
pub const SOUL_WYVERN: u8 = 26;
pub const SOUL_GRYPHON: u8 = 27;
pub const SOUL_TOTEM: u8 = 28;
pub const SOUL_SKY_HUNTER: u8 = 29;
pub const SOUL_EAGLE: u8 = 30;
pub const SOUL_COURT: u8 = 31;
pub const SOUL_ARCH_SHAMAN: u8 = 32;
pub const SOUL_ROYAL_GRYPHON: u8 = 33;
pub const SOUL_ROYAL_PEGASUS: u8 = 34;
pub const SOUL_SOUTHERN_GOLD: u8 = 35;


#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct SoulState {
    /// Bit zero is unused. IDs 32..35 cannot be represented by a Squirrel integer mask.
    pub soul_mask: u64,
    pub swarm_spent: bool,
    pub first_kill_ap_spent: bool,
    pub strides: u8,
    pub stride_round: u16,
    pub paralysis: u8,
    pub swarm: u8,
    pub totem_hex: u8,
    pub talon: u8,
    pub venom: u8,
    pub venom_round: u16,
    pub venom_damage: u8,
    pub totem_on: bool,
    pub burning: bool,
    pub eagle_mark: bool,
    pub injured: bool,
    pub mist_turns: u8,
    pub bats_left: u8,
    pub bat_cooldown: u8,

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
    #[inline]
    pub fn has(&self, id: u8) -> bool {
        (1..=35).contains(&id) && self.soul_mask & (1u64 << id) != 0
    }

    #[inline]
    pub fn step(&mut self, steps: u8, round: u16) {
        if !self.has(SOUL_ROYAL_PEGASUS) { return; }
        if self.stride_round != round { self.strides = 0; self.stride_round = round; }
        self.strides = self.strides.saturating_add(steps).min(4);
    }

    #[inline]
    pub fn attack_fatigue(&self, raw: i16) -> i16 {
        if self.steps_bonus() > 0.0 { (raw as f32 * 0.8).round() as i16 } else { raw }
    }

    #[inline]
    pub fn steps_bonus(&self) -> f32 {
        if self.has(SOUL_ROYAL_PEGASUS) { 0.10 * f32::from((self.strides / 2).min(2)) } else { 0.0 }
    }

    pub(super) fn from_json(v: &Value) -> Self {
        let n = |name: &str| v[name].as_i64().unwrap_or(0);
        let on = |name: &str| v[name].as_bool().unwrap_or(false) || n(name) != 0;
        Self {
            soul_mask: v["soulIDs"].as_array().into_iter().flatten().chain(std::iter::once(&v["soulN"]))
                .filter_map(Value::as_u64).filter(|id| (1..=35).contains(id))
                .fold(0u64, |bits, id| bits | (1u64 << id)),
            swarm_spent: on("soulSwarmUsed"),
            first_kill_ap_spent: on("soulKillAPUsed"),
            strides: n("soulStride").clamp(0,4) as u8,
            stride_round: n("soulStrideRound").clamp(0,65535) as u16,
            paralysis: n("courtP").clamp(0,2) as u8,
            swarm: n("courtSwarm").clamp(0,1) as u8,
            totem_hex: n("soulHex").clamp(0,1) as u8,
            talon: n("soulTalon").clamp(0,1) as u8,
            venom: n("soulVenom").clamp(0,9) as u8,
            venom_round: n("venomRound").clamp(0,65535) as u16,
            venom_damage: n("soulVenomDmg").clamp(0,255) as u8,
            totem_on: on("soulTotem"),
            burning: on("soulBurning"),
            eagle_mark: on("soulMarked"),
            injured: on("soulInjured"),
            mist_turns: n("mistTurns").clamp(0,2) as u8,
            bats_left: n("batsLeft").clamp(0,2) as u8,
            bat_cooldown: n("batCD").clamp(0,3) as u8,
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
        1.0 + 0.08 * f32::from(if self.has(SOUL_DAVKUL) { self.kills } else { 0 })
    }

    /// Chosen soul: +25% melee damage below half health.
    #[inline]
    pub fn chosen_mult(&self, hp: i16, hp_max: i16) -> f32 {
        if self.has(SOUL_CHOSEN) && i32::from(hp) * 2 < i32::from(hp_max) { 1.25 } else { 1.0 }
    }

    /// Melee and ranged skill lost to `effects.pale_blind`.
    #[inline]
    pub fn blind_penalty(&self) -> f32 {
        if self.blind_turns > 0 { 15.0 } else { 0.0 }
    }
}
