//! Undead ascension talents, undead traits, soulbound perks and the saints' perks.
//! The packet lists them by key (`tal`); flat attribute changes are already part of the live properties.

use super::posture::Posture;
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
    // Bonuses of place and company (`state/posture.rs`).
    LegionDiscipline = "legion_discipline", FormerComrade = "former_comrade", StormRift = "ghost_storm_rift",
    ChainResonator = "sb_chain_resonator", ShieldLock = "skel_shield_lock", OathRighteous = "oath_righteousness",
    Sanctuary = "sanctuary", Pillar = "pillar", PackLeader = "pack_leader", Beast = "beast",
    GravePact = "grave_pact", SharedHatred = "shared_hatred",
    // `pale_undead_trait` without a shield; crusader oaths, monks and exemplars.
    DuelistWrist = "skel_duelist_wrist", OathFortified = "oath_fortification", OathValor = "oath_valor",
    Penitent = "penitent", Vengeance = "vengeance", Stoic = "stoic", EternalHelm = "eternal_helm",
    // `perk_bgp_one_strike`, `perk_bgp_sword_saint`, `perk_bgp_armor_breaker`, `perk_bgp_hunting_fever`, `perk_rf_ghostlike`;
    // the packet checks the weapon of PlateBreaker and the armor of Ghostlike.
    OneStrike = "one_strike", SwordSaint = "sword_saint", PlateBreaker = "armor_breaker", HuntingFever = "hunting_fever",
    Ghostlike = "ghostlike",
    // `effects.pale_inscription`.
    InscribedDread = "insc_dread", InscribedResonance = "insc_resonance", InscribedEdge = "insc_edge",
}

#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct TalentState {
    known: u128,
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
    /// `effects.pale_daunted`: turns of halved damage left.
    pub daunted: u8,
    /// `effects.pale_crusader_penitent_stack`, at most 4.
    pub penance: u8,
    /// `effects.pale_crusader_vengeance` and its limit.
    pub vengeance: u8,
    pub vengeance_max: u8,
    /// `effects.bgp_shared_hatred` and `effects.bgp_hunting_fever`, at most 3 each.
    pub hatred: u8,
    pub fever: u8,
    /// `effects.pale_inscription`: anger, at most 3, and the round in which the resonance was spent.
    pub rage: u8,
    pub resonance_round: u16,
    /// Targets `perk.bgp_one_strike` has already fought, by index.
    pub met: u64,
    /// Targets `perk.rf_ghostlike` strikes harder until the next blow.
    pub haunted: u64,
    /// Master of a pet, champion of the grave pact.
    pub master: Option<u16>,
    pub champion: Option<u16>,
    /// What the unit currently gets from its place (`FlatBattleState::refresh_postures`).
    pub posture: Posture,
}

impl TalentState {
    pub(super) fn from_json(v: &Value) -> Self {
        let n = |name: &str| v[name].as_u64().unwrap_or(0);
        let known = v["tal"].as_array().into_iter().flatten().filter_map(|key| {
            KEYS.iter().find(|(name, _)| key.as_str() == Some(name))
        }).fold(0u128, |mask, (_, talent)| mask | 1 << *talent as u8);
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
            daunted: turns(5),
            penance: n("penS").min(4) as u8,
            vengeance: v["veng"][0].as_u64().unwrap_or(0).min(20) as u8,
            vengeance_max: v["veng"][1].as_u64().unwrap_or(6).min(20) as u8,
            hatred: n("hateS").min(3) as u8,
            fever: n("fevrS").min(3) as u8,
            rage: v["insc"][0].as_u64().unwrap_or(0).min(3) as u8,
            resonance_round: v["insc"][1].as_u64().unwrap_or(0).min(u16::MAX.into()) as u16,
            ..Self::default()
        }
    }

    #[inline]
    pub fn has(&self, talent: Talent) -> bool {
        self.known & 1 << talent as u8 != 0
    }

    #[inline]
    pub fn has_any(&self, talents: &[Talent]) -> bool {
        talents.iter().any(|&talent| self.has(talent))
    }

    #[inline]
    pub fn any(&self) -> bool {
        self.known != 0
    }

    pub fn learn(&mut self, talent: Talent) {
        self.known |= 1 << talent as u8;
    }

    pub fn forget(&mut self, talent: Talent) {
        self.known &= !(1 << talent as u8);
    }

    /// `DamageTotalMult` of stacks and conditions that change in battle, which the live properties contain.
    pub fn standing_damage_mult(&self, hp: i16, hp_max: i16, morale_below_steady: u8) -> f32 {
        let gain = |stacks: u8, each: f32| 1.0 + each * f32::from(stacks);
        let mut mult = gain(self.feast, 0.05) * gain(self.hatred, 0.08) * gain(self.fever, 0.05) * gain(self.rage, 0.10);
        if self.daunted > 0 {
            mult *= 0.5;
        }
        if self.has(Talent::BarrowLord) {
            let lost = 1.0 - f32::from(hp) / f32::from(hp_max.max(1));
            mult *= 1.0 + 0.1 * (lost.max(0.0) * 10.0 + 1e-4).floor();
        }
        if self.chant > 0 {
            mult *= (1.0 - 0.1 * f32::from(morale_below_steady)).max(0.0);
        }
        mult
    }

    /// `DamageReceivedTotalMult` of the penitent's stacks.
    pub fn penance_received(&self) -> f32 {
        1.0 - 0.03 * f32::from(self.penance)
    }

    /// Flat change of melee and ranged skill from the timed effects.
    pub fn skill_penalty(&self) -> f32 {
        if self.hex_domain > 0 { 10.0 } else { 0.0 }
    }
}
