//! Undead ascension talents, undead traits, soulbound perks and the saints' perks.
//! The packet lists them by key (`tal`); flat attribute changes are already part of the live properties.

use serde_json::Value;

macro_rules! talents {
    ($($name:ident = $key:literal),+ $(,)?) => {
        #[allow(non_camel_case_types, clippy::upper_case_acronyms)]
        #[repr(u8)]
        #[derive(Copy, Clone, Debug, PartialEq, Eq)]
        pub enum Talent { $($name),+ }

        const KEYS: &[(&str, Talent)] = &[$(($key, Talent::$name)),+];
    };
}

talents! {
    // `pale_tier_attack_effect`, `pale_tier_aura`; the packet checks the weapon of BoneBreak.
    GraveBlade = "grave_blade", BoneBreak = "bone_break", ChainSlash = "chain_slash", Stench = "stench_aura",
    DeadCommand = "dead_command",
    // `pale_ranged_talent`; the packet checks the weapon type.
    BonePiercing = "bone_piercing_arrow", FixedShot = "fixed_shot", ArmorShattering = "armor_shattering_bolt",
    SoulfireLock = "soulfire_lock",
    // `pale_undead_trait`, damage taken.
    HollowSkull = "hollow_skull", ThickHide = "thick_hide", FrailBone = "frail_bone", LooseSkull = "loose_skull",
    CrackedRibs = "cracked_ribs", CharredCrust = "zombie_charred_crust", SeepingIchor = "zombie_seeping_ichor",
    BeaconMist = "ghost_beacon_mist", ImperialAegis = "sb_imperial_aegis",
    // `pale_undead_trait`, attacks.
    Grudge = "grudge", ColdEdge = "ghost_cold_edge", IronSinew = "zombie_iron_sinew",
    SlaughterInstinct = "zombie_slaughter_instinct", ArmorBreaker = "skel_armor_breaker", SlitAim = "archer_slit_aim",
    HollowWatch = "archer_hollow_watch", VenomBodkin = "archer_venom_bodkin", FlawGaze = "ghost_flaw_gaze",
    CrimsonAristocrat = "sb_crimson_aristocrat",
    // `pale_undead_trait`, after a hit, a miss or a kill.
    ToxicFlesh = "toxic_flesh", Gnawing = "gnawing", FrostMarrow = "skel_frost_marrow", DreadFlute = "ghost_dread_flute",
    IceShroud = "ghost_ice_shroud", BarrowFrostbite = "sb_barrow_frostbite",
    // `pale_sb_perk`.
    BloodFeast = "blood_feast", BarrowLord = "barrow_lord", EternalLegion = "eternal_legion", HexDomain = "hex_domain",
    BarrowChant = "barrow_chant", BlindingHex = "blinding_hex", BloodThirst = "blood_thirst",
    // `perk_bgp_arena_veteran`, `perk_bgp_undying_saint`, `perk_pale_crusader_undying_saint`.
    ArenaVeteran = "arena_veteran", UndyingSaint = "undying_saint", CrusaderSaint = "crusader_saint",
}

#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct TalentState {
    known: u64,
    /// Round in which `chain_slash` last paid out.
    pub slash_round: u16,
    /// Kills counted by `blood_feast`.
    pub feast: u8,
    /// The saint's one escape from death is used up.
    pub saint_spent: bool,
    /// Rounds `effects.bgp_undying_frenzy` still holds; its end is checked when the holder's turn ends.
    pub frenzy_until: u16,
    /// `effects.pale_*_status`, `effects.pale_hex_domain`, `effects.pale_chant`: turns left.
    pub grave_blade: u8,
    pub bone_break: u8,
    pub stench: u8,
    pub hex_domain: u8,
    pub chant: u8,
}

impl TalentState {
    pub(super) fn from_json(v: &Value) -> Self {
        let n = |name: &str| v[name].as_u64().unwrap_or(0);
        let known = v["tal"].as_array().into_iter().flatten().filter_map(|key| {
            KEYS.iter().find(|(name, _)| key.as_str() == Some(name))
        }).fold(0, |mask, (_, talent)| mask | 1 << *talent as u8);
        let turns = |i: usize| v["talT"][i].as_u64().unwrap_or(0).min(9) as u8;
        Self {
            known,
            slash_round: n("slashR").min(u16::MAX.into()) as u16,
            feast: n("feast").min(99) as u8,
            saint_spent: n("saintU") != 0,
            frenzy_until: n("frenzyR").min(u16::MAX.into()) as u16,
            grave_blade: turns(0),
            bone_break: turns(1),
            stench: turns(2),
            hex_domain: turns(3),
            chant: turns(4),
        }
    }

    #[inline]
    pub fn has(&self, talent: Talent) -> bool {
        self.known & 1 << talent as u8 != 0
    }

    #[inline]
    pub fn any(&self) -> bool {
        self.known != 0
    }

    pub fn learn(&mut self, talent: Talent) {
        self.known |= 1 << talent as u8;
    }

    /// `DamageTotalMult` of the soulbound perks and of `effects.pale_chant`, which the live properties contain.
    pub fn standing_damage_mult(&self, hp: i16, hp_max: i16, morale_below_steady: u8) -> f32 {
        let mut mult = 1.0 + 0.05 * f32::from(self.feast);
        if self.has(Talent::BarrowLord) {
            let lost = 1.0 - f32::from(hp) / f32::from(hp_max.max(1));
            mult *= 1.0 + 0.1 * (lost.max(0.0) * 10.0 + 1e-4).floor();
        }
        if self.chant > 0 {
            mult *= (1.0 - 0.1 * f32::from(morale_below_steady)).max(0.0);
        }
        mult
    }

    /// Flat change of melee and ranged skill from the timed effects.
    pub fn skill_penalty(&self) -> f32 {
        if self.hex_domain > 0 { 10.0 } else { 0.0 }
    }
}
