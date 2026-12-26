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
    DeadCommand = "dead_command", BarrowDread = "barrow_dread",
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
    // Perks that grow with the fight (`combat/veterans.rs`), most of them of Reforged's veterans.
    ThroughTheGaps = "through_the_gaps", KingOfSpears = "king_of_all_weapons", FormidableApproach = "formidable_approach",
    PatternRecognition = "pattern_recognition", RushOfBattle = "rush_of_battle", VengefulSpite = "vengeful_spite",
    FeralRage = "feral_rage", NailedIt = "nailed_it", SwiftStabs = "swift_stabs", Dismemberment = "dismemberment",
    Entrenched = "entrenched", TerrifyingVisage = "terrifying_visage", SoulLink = "soul_link", Vanquisher = "vanquisher",
    CrowdFavorite = "crowd_favorite", GracefulEvasion = "graceful_evasion", BloodSacrifice = "blood_sacrifice",
    RewardPunish = "reward_punish", Vanish = "vanish", NecroHunger = "necro_hunger",
    Draugr = "draugr", Brute = "brute", OathWrath = "oath_wrath",
    // `perk_rf_bulwark`, `perk_rf_family_pride` (`combat/morale.rs`), `perk_rf_trip_artist`.
    Bulwark = "bulwark", FamilyPride = "family_pride", TripArtist = "trip_artist",
    // `trait.pale_crusader_heretic_bane`.
    HereticBane = "heretic_bane",
    // `effects.pale_embalm_rite`, `effects.pale_battle_boons` once the sanctum is avenged, `effects.pale_lich_ward`,
    // `effects.pale_crusader_seal_inquisitor`, `effects.pale_chain_hold`.
    RiteArmor = "rite_armor", RitePoison = "rite_poison", RiteInfusion = "rite_infuse",
    SanctumAvenger = "sanctum_avenger", LichWard = "lich_ward", InquisitorSeal = "seal_inquisitor", ChainHold = "chain_hold",
    // `effects.pale_inscription`.
    InscribedDread = "insc_dread", InscribedResonance = "insc_resonance", InscribedEdge = "insc_edge",
    // Reforged's undead: `racial.vampire`, `effects.rf_frostbound` and what keeps it off (`effects.rf_warmth_potion`),
    // `effects.rf_unnerving_presence`, `effects.rf_barrow_chant`, `effects.rf_whimpering_veil`.
    Vampire = "vampire", Frostbound = "frostbound", Warmth = "warmth", Unnerving = "unnerving",
    ShamanChant = "shaman_chant", WhimperingVeil = "whimpering_veil",
    // `effects.drums_of_war`, gone at the end of the turn: no second drum reaches him until then.
    Drummed = "drummed",
    // Lesser and greater flesh golems, told by their attacks.
    FleshGolem = "flesh_golem",
    // `actives.slash_lightning`, told by the skill.
    Lightning = "lightning",
    // `actives.sling_heavy_stone`, the only other shot of a cultist's sling.
    HeavyStone = "heavy_stone",
    // `perk.rf_decanus`, `perk.rf_centurion`, `perk.rf_legatus`: commanders of the ancient dead (`state/posture.rs`).
    Decanus = "decanus", Centurion = "centurion", Legatus = "legatus",
    // BP Augmenteds and Hammer and Rage (`combat/doubles.rs`): `perk.bp_aug.two_weapon_fighter`, `.florentine_stance`, `.monk_training`,
    // `.qi_energy`, `.spiritual_armor`, `.close_combat_archer`, `perk.hr.woe_of_iron`; the packet checks the monk's bare hands.
    Twin = "twin", Florentine = "florentine", Monk = "monk", Qi = "qi", Spirit = "spirit", CloseArcher = "close_archer", Woe = "woe",
    // Pandora's champions: the ghost, told by its skills, and the spider with `actives.ph_champ_venom`.
    GhostChampion = "ghost_champion", ChampionVenom = "champion_venom",
    // `effects.mummy_miasma_aura` of the black pyramid's mummy.
    MummyMiasma = "mummy_miasma",
    // FoW `effects.rf_barrow_chant_debuff`, Druid Beast Aura (`perk.druid.beast_aura` / `effects.druid_beast_aura`), `effects.direwolf_resolve`, and `perk.rf_kingfisher`.
    BarrowChanted = "barrow_chanted", DruidAura = "druid_aura", DruidBeast = "druid_beast", WolfResolve = "wolf_resolve",
    Kingfisher = "kingfisher",
}

const _: () = assert!((Talent::Kingfisher as usize) < 256);

/// Talents the snapshots list by the id of the skill.
pub(super) fn undead_talent(skill_id: &str) -> Option<Talent> {
    Some(match skill_id {
        "racial.vampire" => Talent::Vampire,
        "racial.rf_draugr" => Talent::Draugr,
        "effects.rf_frostbound" => Talent::Frostbound,
        "effects.rf_unnerving_presence" => Talent::Unnerving,
        "effects.rf_barrow_chant" => Talent::ShamanChant,
        "effects.rf_barrow_chant_debuff" => Talent::BarrowChanted,
        "effects.rf_whimpering_veil" => Talent::WhimperingVeil,
        "effects.pale_barrow_dread" => Talent::BarrowDread,
        "perk.druid.beast_aura" => Talent::DruidAura,
        "effects.druid_beast_aura" => Talent::DruidBeast,
        "effects.direwolf_resolve" => Talent::WolfResolve,
        "perk.rf_kingfisher" => Talent::Kingfisher,
        _ => return None,
    })
}

/// What a veteran has built up in this battle, and the blows already counted for it.
#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct Drive {
    /// `perk.rf_formidable_approach`: enemies held at bay, and those adjacent when that was last settled, by index.
    pub at_bay: u64,
    pub near: u64,
    /// `perk.rf_pattern_recognition`: opponents (index + 1) and the exchanges with each.
    pub patterns: [[u8; 2]; 6],
    /// `perk.rf_the_rush_of_battle`: new and old stacks.
    pub rush: [u8; 2],
    pub spite: u8,
    pub feral: u8,
    /// `perk.rf_entrenched`, at most 5.
    pub dug_in: u8,
    pub crowd: u8,
    pub evasion: u8,
    pub sacrifice: u8,
    /// `perk.rf_swift_stabs` is in effect.
    pub stabbing: bool,
    /// `perk.rf_vanquisher`: used up this turn, in effect for the next skill.
    pub vanquished: bool,
    pub vanquishing: bool,
    /// `perk.bgp_graceful_evasion` acts before `perk.shield_expert`, which then finds no fatigue left to take back.
    pub evades_first: bool,
    /// Charges of the rite of infusion and what each of them does.
    pub infusion: [u8; 2],
    /// Round in which `effects.pale_lich_ward` last took the edge off a blow.
    pub warded: u16,
    /// `effects.pale_crusader_recoil_daze`: blows it still outlasts, the one that caused it included.
    pub numb: u8,
    /// Round in which `trait.pale_crusader_heretic_bane` last wound the crossbow.
    pub rewound: u16,
    /// `perk.rf_trip_artist` has not tripped anyone this turn.
    pub tripping: bool,
    /// `effects.bgp_vanish`: harder to hit until the next turn, and past every zone of control until the next walk.
    pub hidden: [bool; 2],
    /// Rounds in which `effects.bgp_iron_orders` and `effects.bgp_hunting_hour` were given, plus one.
    pub orders: u16,
    pub hunt: u16,
    /// Last skill use counted as attacker, as attacker who hit, as target, and as target who was hurt:
    /// its number and the opponent.
    pub swung: [u16; 2],
    pub landed: [u16; 2],
    pub struck: [u16; 2],
    pub bruised: [u16; 2],
}

impl Drive {
    fn from_json(v: &Value) -> Self {
        let small = |v: &Value, most: u64| v.as_u64().unwrap_or(0).min(most) as u8;
        let round = |v: &Value| v.as_u64().unwrap_or(0).min(u16::MAX.into()) as u16;
        let v = &v["drv"];
        Self {
            rush: [small(&v["rush"][0], 5), small(&v["rush"][1], 5)],
            spite: small(&v["spite"], 99),
            feral: small(&v["feral"], 99),
            dug_in: small(&v["dugin"], 5),
            crowd: small(&v["crowd"], 5),
            evasion: small(&v["evade"], 99),
            evades_first: v["evF"].as_i64() == Some(1),
            sacrifice: small(&v["sacr"], 99),
            stabbing: small(&v["stab"], 1) != 0,
            vanquished: small(&v["vanq"][0], 1) != 0,
            vanquishing: small(&v["vanq"][1], 1) != 0,
            tripping: small(&v["trip"], 1) != 0,
            rewound: round(&v["rewR"]),
            infusion: [small(&v["riteI"][0], 9), small(&v["riteI"][1], 99)],
            warded: round(&v["wardR"]),
            numb: small(&v["numb"], 1),
            hidden: [small(&v["van"][0], 1) != 0, small(&v["van"][1], 1) != 0],
            orders: round(&v["orders"]),
            hunt: round(&v["hunt"]),
            ..Self::default()
        }
    }

    pub fn rush_stacks(&self) -> u8 {
        (self.rush[0] + self.rush[1]).min(5)
    }

    /// `FatigueCostMult` of all active skills in the rush of battle.
    pub fn rush_mult(&self) -> f32 {
        1.0 - 0.05 * f32::from(self.rush_stacks())
    }

    /// What `perk.rf_entrenched` gives while friends hold the line.
    pub fn trench(&self) -> i16 {
        if self.dug_in == 0 { 0 } else { 5 + 2 * i16::from(self.dug_in) }
    }

    /// Skill and defense against an opponent whose moves are known: 3 per exchange up to 15, then 1.
    pub fn insight(&self, opponent: usize) -> f32 {
        let known = self.patterns.iter().find(|p| usize::from(p[0]) == opponent + 1).map_or(0, |p| p[1]);
        f32::from(if known <= 5 { 3 * known } else { known.saturating_add(10) })
    }

    pub fn study(&mut self, opponent: usize) {
        let id = opponent as u8 + 1;
        let slot = match self.patterns.iter().position(|p| p[0] == id) {
            Some(i) => i,
            // The least known one gives way.
            None => (0..self.patterns.len()).min_by_key(|&i| self.patterns[i][1]).unwrap_or(0),
        };
        let count = if self.patterns[slot][0] == id { self.patterns[slot][1] } else { 0 };
        self.patterns[slot] = [id, count.saturating_add(1)];
    }
}

/// `RF_isNewSkillUseOrEntity`: false when the last blow counted here was of the same skill use and opponent.
pub fn is_new_blow(last: &mut [u16; 2], skill_use: u32, opponent: usize) -> bool {
    let this = [skill_use as u16, opponent as u16 + 1];
    std::mem::replace(last, this) != this
}

#[derive(Copy, Clone, Debug, Default, PartialEq)]
pub struct TalentState {
    known: [u128; 2],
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
    pub drive: Drive,
}

impl TalentState {
    pub(super) fn from_json(v: &Value) -> Self {
        let n = |name: &str| v[name].as_u64().unwrap_or(0);
        let mut known = [0u128; 2];
        for key in v["tal"].as_array().into_iter().flatten() {
            if let Some((_, talent)) = KEYS.iter().find(|(name, _)| key.as_str() == Some(name)) {
                let idx = *talent as usize;
                known[idx >> 7] |= 1u128 << (idx & 127);
            }
        }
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
            drive: Drive::from_json(v),
            ..Self::default()
        }
    }

    #[inline]
    pub fn has(&self, talent: Talent) -> bool {
        let idx = talent as usize;
        (self.known[idx >> 7] & (1u128 << (idx & 127))) != 0
    }

    #[inline]
    pub fn has_any(&self, talents: &[Talent]) -> bool {
        talents.iter().any(|&talent| self.has(talent))
    }

    #[inline]
    pub fn any(&self) -> bool {
        (self.known[0] | self.known[1]) != 0
    }

    /// A new main hand item: `perk.rf_ghostlike` ends, and without a weapon for a moment nobody is held at bay.
    pub fn empty_hands(&mut self) {
        self.haunted = 0;
        self.drive.at_bay = 0;
    }

    pub fn learn(&mut self, talent: Talent) {
        let idx = talent as usize;
        self.known[idx >> 7] |= 1u128 << (idx & 127);
    }

    pub fn forget(&mut self, talent: Talent) {
        let idx = talent as usize;
        self.known[idx >> 7] &= !(1u128 << (idx & 127));
    }

    /// `DamageTotalMult` of stacks and conditions that change in battle, which the live properties contain.
    pub fn standing_damage_mult(&self, hp: i16, hp_max: i16, morale_below_steady: u8) -> f32 {
        let gain = |stacks: u8, each: f32| 1.0 + each * f32::from(stacks);
        let mut mult = gain(self.feast, 0.05) * gain(self.hatred, 0.08) * gain(self.fever, 0.05) * gain(self.rage, 0.10)
            * gain(self.drive.spite, 0.05) * gain(self.drive.sacrifice, 0.15);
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

    /// `DamageReceivedTotalMult` of the penitent's stacks and of feral rage.
    pub fn stacks_received(&self) -> f32 {
        (1.0 - 0.03 * f32::from(self.penance)) * (1.0 - 0.02 * f32::from(self.drive.feral)).max(0.3)
    }

    /// Flat change of melee and ranged skill from the timed effects.
    pub fn skill_penalty(&self) -> f32 {
        if self.hex_domain > 0 { 10.0 } else { 0.0 }
    }
}
