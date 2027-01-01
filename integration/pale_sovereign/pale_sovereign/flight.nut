// Pale Sovereign V4.0 Flight Engine Core (Normal Queue).
// Single source of truth for flight settings, SizeClass, HoverFatigue, TakeOffFatigue,
// airborne movement cost tables, grid & fly-over/pass-under planning, crash-fall damage,
// §2.2 skill layer classification table, UI queries, and flight lifecycle events.
local S = ::PaleSovereign;
local M = S.Mounts;

local unwrap = function( _actor )
{
    if (_actor == null)
        return null;
    try
    {
        if (::MSU.isNull(_actor))
            return null;
    }
    catch (e) {}
    try
    {
        if (_actor instanceof ::WeakTableRef)
            return _actor.get();
    }
    catch (e) {}
    try
    {
        if (typeof _actor == "weakref")
            return _actor.ref();
    }
    catch (e) {}
    return _actor;
};

local F = {
    // 1. Active & Effect Skill IDs (aligned with UI & Art contracts)
    TakeOffID = "actives.pale_take_off",
    LandID = "actives.pale_land",
    WingBuffetID = "actives.pale_wing_buffet_takeoff",
    FlyOverID = "actives.pale_fly_over",
    PassUnderID = "actives.pale_pass_under",
    BeastChargeID = "actives.pale_beast_charge",
    EagleMarkID = "actives.pale_eagle_mark",
    ScavengeID = "actives.pale_vulture_scavenge",

    AirborneID = "effects.pale_airborne",
    StanceLockIcon = "skills/pale_stance_lock.png",
    WingInjuryID = "effects.pale_wing_injury",
    ForcedLandingID = "effects.pale_forced_landing",
    RiderStunnedAloftID = "effects.pale_rider_stunned_aloft",
    EagleMarkedID = "effects.pale_eagle_marked",

    // Optional test override (null = read MSU setting PaleFlight_Enabled, which defaults to false in P1-P2)
    ForceEnabled = null,

    // Runtime per-battle state & scoped flags
    Aloft = {},                         // actorID -> true for every living airborne actor currently placed on map
    BushTiles = {},                     // tileID -> original IsHidingEntity bool while an airborne actor hovers over it
    FlyPath = null,                     // { ActorID, Tiles } consumed by actor.onMovementStart for teleport step backfilling
    LastHitBodyPart = {},               // actorID -> ::Const.BodyPart.* for head vs body stun routing
    ActiveHitSkill = null,             // Keep the hit location through post-hit stun callbacks
    ActiveLayerGate = null,
    AllowWhitelistedStunSkill = false,  // Scoped bypass flag for MountInnateSkills + pale_land during rider head-stun aloft
    InStunSwap = false,                 // Re-entrancy guard when swapping stunned <-> pale_rider_stunned_aloft
    InDivertAttack = false,             // Scoped flag during skill.divertAttack
    DivertTargetAirborne = false,       // Layer of the primary target during skill.divertAttack
    InKingfisherNet = false,            // Scoped flag when perk_rf_kingfisher applies a melee net hit air-to-air
    InVisibilityRefresh = false,        // Re-entrancy guard for post-updateVisibility airborne LOS refresh
    HiddenOccupiedTiles = {},           // tileID -> true while cross-layer neighbors are temporarily hidden from IsOccupiedByActor
    CurrentSoloDiveReaction = null,     // { Beast, Kind } scoped during solo flyer dive spearwall / brace counter-hits
    LoggedUnregisteredSkills = {},      // skillID -> true (once-per-skill log fallback for §2.2)
    Listeners = {},                     // eventName -> [fn, ...]

    // 2. Unified SizeClass & Fatigue Growth Tables (§2.4 & §2.9.3)
    SizeClass = {
        small = 3,
        medium = 5,
        large = 7,
        giant = 9,
        colossal = 11
    },
    SizeLabels = {
        [3] = "小型",
        [5] = "中型",
        [7] = "大型",
        [9] = "巨型",
        [11] = "超巨型"
    },
    GiantNetImmuneReach = 9,
    FlightFatTierGrowth = [0, 0, 26, 61, 91, 115],

    // Fixed airborne movement costs: 2 AP / 3 Fatigue across all terrain types (16 slots covering Impassable & DLC types), up to 3 elevation levels.
    AirborneAPCosts = [2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2],
    AirborneFatigueCosts = [3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3, 3],
    AirborneMaxLevels = 3,

    // 6 canonical flying families + P1 test family defaults (§2.4, §2.5, §4.1)
    FlyingFamilies = {
        giant_bat = {
            ID = "giant_bat",
            Size = 5,
            MountFatMax = 76,
            MountFatRec = 14,
            GroundedRamMult = 0.65,
            DiveRamMult = 1.00,
            AirRamMult = 1.00,
            NightHoverDiscount = 3
        },
        vulture = {
            ID = "vulture",
            Size = 5,
            MountFatMax = 82,
            MountFatRec = 14,
            GroundedRamMult = 0.65,
            DiveRamMult = 1.20,
            AirRamMult = 1.00,
            NightHoverDiscount = 0
        },
        raptor = {
            ID = "raptor",
            Size = 7,
            MountFatMax = 86,
            MountFatRec = 16,
            GroundedRamMult = 0.65,
            DiveRamMult = 1.20,
            AirRamMult = 1.00,
            NightHoverDiscount = 0
        },
        pegasus = {
            ID = "pegasus",
            Size = 7,
            MountFatMax = 96,
            MountFatRec = 15,
            GroundedRamMult = 0.65,
            DiveRamMult = 1.20,
            AirRamMult = 1.00,
            NightHoverDiscount = 0
        },
        wyvern = {
            ID = "wyvern",
            Size = 9,
            MountFatMax = 96,
            MountFatRec = 13,
            GroundedRamMult = 0.65,
            DiveRamMult = 1.20,
            AirRamMult = 1.00,
            NightHoverDiscount = 0
        },
        gryphon = {
            ID = "gryphon",
            Size = 9,
            MountFatMax = 108,
            MountFatRec = 12,
            GroundedRamMult = 0.65,
            DiveRamMult = 1.20,
            AirRamMult = 1.00,
            NightHoverDiscount = 0
        }
    },

    // All 8 ground mount families SizeClass (§2.4 / Addendum 2: spider=3, wolf/hyena/hellhound=5, horse/camel/boar/serpent=7)
    GroundFamilySizes = {
        spider = 3,
        wolf = 5,
        hyena = 5,
        hellhound = 5,
        horse = 7,
        camel = 7,
        boar = 7,
        serpent = 7
    },

    // Canonical flying mount ID -> flying family map (all 26 flying mounts + P1 test flying mounts).
    // Kept separate from ground overrides like hellwolf_king so F.isFlyingMount & F.getRamMult resolve canonical mount IDs cleanly.
    FlyingMountFamilies = {
        cave_bat = "giant_bat",
        sky_hunter_bat = "giant_bat",
        vampiric_bat_mount = "giant_bat",
        carrion_vulture = "vulture",
        ash_vulture = "vulture",
        desert_eagle = "raptor",
        tamed_eagle = "raptor",
        frost_eagle_mount = "raptor",
        golden_eagle = "raptor",
        undead_eagle = "raptor",
        bone_eagle = "raptor",
        pegasus = "pegasus",
        royal_pegasus = "pegasus",
        sanctum_pegasus = "pegasus",
        undead_pegasus = "pegasus",
        bone_pegasus = "pegasus",
        wyvern_young = "wyvern",
        wyvern_tamed = "wyvern",
        undead_wyvern_young = "wyvern",
        undead_wyvern = "wyvern",
        nether_bone_wyvern = "wyvern",
        bone_dragon = "wyvern",
        tamed_young_wyvern = "wyvern",
        undead_young_wyvern = "wyvern",
        tamed_wyvern = "wyvern",
        nether_iron_wyvern = "wyvern",
        tamed_gryphon = "gryphon",
        royal_gryphon = "gryphon",
        sanctum_gryphon = "gryphon",
        undead_gryphon = "gryphon",
        dread_gryphon = "gryphon",
        test_fly_light = "giant_bat",
        test_fly_medium = "raptor",
        test_fly_heavy = "wyvern"
    },

    // Per-mount SizeClass table & overrides (T4 hellwolf_king = 7, all 26 canonical flying mounts, young wyverns = 7)
    MountSizeOverrides = {
        giant_spider = 7,
        undead_giant_spider = 7,
        hellwolf_king = 7,
        cave_bat = 5,
        sky_hunter_bat = 5,
        vampiric_bat_mount = 5,
        carrion_vulture = 5,
        ash_vulture = 5,
        desert_eagle = 7,
        tamed_eagle = 7,
        frost_eagle_mount = 7,
        golden_eagle = 7,
        undead_eagle = 7,
        bone_eagle = 7,
        pegasus = 7,
        royal_pegasus = 7,
        sanctum_pegasus = 7,
        undead_pegasus = 7,
        bone_pegasus = 7,
        wyvern_young = 7,
        undead_wyvern_young = 7,
        wyvern_tamed = 9,
        undead_wyvern = 9,
        nether_bone_wyvern = 9,
        bone_dragon = 11,
        tamed_young_wyvern = 7,
        undead_young_wyvern = 7,
        tamed_wyvern = 9,
        nether_iron_wyvern = 9,
        tamed_gryphon = 9,
        royal_gryphon = 9,
        sanctum_gryphon = 9,
        undead_gryphon = 9,
        dread_gryphon = 9,
        test_fly_light = 3,
        test_fly_medium = 7,
        test_fly_heavy = 9
    },

    // Solo flyer specs (§2.4 & §6.3, including P1 g11 placeholder solo flyers; wild_eagle & frost_eagle upgraded to Large 7 per Addendum 2)
    SoloFlyerSpecs = {
        rf_draugr_frost_raven = { Size = 3, SelfWeight = 0, Family = "raven", GroundedRamMult = 0.65, DiveRamMult = 1.00, WingBuffet = false, NoMount = true },
        pale_barrow_crows = { Size = 3, SelfWeight = 0, Family = "crows", GroundedRamMult = 0.65, DiveRamMult = 1.00, WingBuffet = false, NoMount = true },
        vampiric_bat = { Size = 5, SelfWeight = 0, Family = "giant_bat", GroundedRamMult = 0.65, DiveRamMult = 1.00, WingBuffet = false, NoMount = false },
        wild_eagle = { Size = 7, SelfWeight = 0, Family = "raptor", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = false, NoMount = false },
        frost_eagle = { Size = 7, SelfWeight = 0, Family = "raptor", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = false, NoMount = false },
        bp_ash_vulture = { Size = 5, SelfWeight = 0, Family = "vulture", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = false, NoMount = false },
        bp_gargoyle = { Size = 5, SelfWeight = 14, Family = "gargoyle", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = false, NoMount = true },
        wild_wyvern_young = { Size = 7, SelfWeight = 0, Family = "wyvern", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = false, NoMount = false },
        wild_wyvern = { Size = 9, SelfWeight = 0, Family = "wyvern", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = true, NoMount = false },
        wild_gryphon = { Size = 9, SelfWeight = 0, Family = "gryphon", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = true, NoMount = false },
        bp_flamewing_wyvern_boss = { Size = 11, SelfWeight = 0, Family = "wyvern", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = true, NoMount = true },
        pale_test_flyer_small = { Size = 3, SelfWeight = 0, Family = "giant_bat", GroundedRamMult = 0.65, DiveRamMult = 1.00, WingBuffet = false, NoMount = false },
        pale_test_flyer_medium = { Size = 5, SelfWeight = 0, Family = "raptor", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = false, NoMount = false },
        pale_test_flyer_large = { Size = 9, SelfWeight = 0, Family = "wyvern", GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = true, NoMount = false }
    },

    // Whitelist of mount innate skills usable while rider is head-stunned aloft (§2.6)
    MountInnateSkills = {
        ["actives.pale_land"] = true,
        ["actives.pale_eagle_mark"] = true,
        ["actives.pale_mount_wyvern_spit"] = true,
        ["actives.pale_mount_bone_dragon_breath"] = true,
        ["actives.pale_wyvern_spit"] = true,
        ["actives.pale_mount_vulture_ember"] = true,
        ["actives.pale_vulture_ember"] = true,
        ["actives.pale_mount_bat_shriek"] = true,
        ["actives.pale_bat_shriek"] = true,
        ["actives.pale_bat_blood_shriek"] = true
    },

    // Ground-footwork / displacement skills strictly disabled while airborne (§2.9.4 #4)
    AirborneBlockedSkills = {
        ["actives.footwork"] = true,
        ["actives.lunge"] = true,
        ["actives.rf_gain_ground"] = true,
        ["actives.rf_passing_step"] = true,
        ["actives.rf_line_breaker"] = true,
        ["actives.rf_pummel"] = true,
        ["actives.rf_move_under_cover"] = true,
        ["actives.rf_blitz"] = true,
        ["actives.rf_dynamic_duo_shuffle"] = true,
        ["actives.rf_shuffle"] = true,
        ["actives.charge"] = true,
        ["actives.unstoppable_charge"] = true,
        ["actives.line_breaker"] = true,
        ["actives.knock_over"] = true,
        ["actives.dig_down"] = true,
        ["actives.darkflight"] = true,
        ["actives.pale_nether_step"] = true,
        ["actives.pale_rending_pounce"] = true,
        ["actives.pale_heavy_stomp"] = true,
        ["actives.pale_vulture_scavenge"] = true,
        ["actives.pale_mount_devour"] = true,
        ["actives.pale_pass_under"] = true,
        ["actives.bandage_ally"] = true,
        ["actives.rf_bandage_ally"] = true,
        ["actives.wake_ally"] = true,
        ["actives.break_ally_free"] = true,
        ["actives.recover_item"] = true
    },

    // Innate abilities, magic and nets do not use the airborne projectile modifier.
    NoHighAngleShotBonusSkills = {
        ["actives.pale_mount_wyvern_spit"] = true,
        ["actives.pale_mount_bone_dragon_breath"] = true,
        ["actives.pale_wyvern_spit"] = true,
        ["actives.pale_mount_vulture_ember"] = true,
        ["actives.pale_vulture_ember"] = true,
        ["actives.orc_shaman_totem_gaze"] = true,
        ["actives.orc_shaman_skull_crack"] = true,
        ["actives.pale_orc_totem_gaze"] = true,
        ["actives.pale_orc_skull_crush"] = true,
        ["actives.pale_flamewing_breath"] = true,
        ["actives.throw_net"] = true,
        ["actives.pale_mount_web"] = true
    },

    // Non-spell physical check bypass table for All-Origin Ghost Physical Ward (`effects.pale_ghost_ward`, #119 Rule C).
    // Any skill listed here (or classified as spell_cross_layer / flask_single_air / cross_layer_daze, or in M.NonPhysicalSkills)
    // passes straight through `pale_ghost_ward` with 0 charge consumption.
    GhostWardBypassSkills = {
        // These spells and pure fire skills can enter attackEntity with ordinary attack metadata.
        ["actives.sb_drainblood_skill"] = true,
        ["actives.sb_electric_skill"] = true,
        ["actives.sb_fireball_skill"] = true,
        ["actives.sb_flamewave_skill"] = true,
        ["actives.sb_fonature_skill"] = true,
        ["actives.sb_frostblast_skill"] = true,
        ["actives.sb_gale_skill"] = true,
        ["actives.sb_holyspear_skill"] = true,
        ["actives.sb_puri_skill"] = true,
        ["actives.ph_champ_ghastly_touch"] = true,
        ["actives.ignite_firelance"] = true,
        ["actives.pale_vulture_ember"] = true,
        ["actives.pale_mount_vulture_ember"] = true,
        ["actives.pale_soul_strike"] = true,
        ["actives.pale_mount_bone_dragon_breath"] = true,
        ["actives.pale_flamewing_breath"] = true,
        ["actives.orc_shaman_skull_crack"] = true,
        ["actives.orc_shaman_totem_gaze"] = true,
        ["actives.orc_shaman_ere_we_go"] = true,
        ["actives.pale_orc_skull_crush"] = true,
        ["actives.pale_orc_totem_gaze"] = true,
        ["actives.corpse_explosion"] = true,
        ["actives.bgp_corpse_explosion"] = true,
        ["actives.pale_corpse_shot"] = true,
        ["actives.pale_corpse_hurl"] = true,
        ["actives.throw_holy_water"] = true,
        ["actives.sling_holy_water"] = true,
        ["actives.throw_acid_flask"] = true,
        ["actives.sling_acid_flask"] = true,
        ["actives.throw_fire_bomb"] = true,
        ["actives.sling_fire_bomb"] = true,
        ["actives.throw_daze_bomb"] = true,
        ["actives.sling_daze_bomb"] = true,
        ["actives.throw_smoke_bomb"] = true,
        ["actives.sling_smoke_bomb"] = true,
        ["actives.rf_throw_grave_chill_bomb"] = true,
        ["actives.rf_throw_grave_chill_bomb_skill"] = true,
        ["actives.rf_sling_grave_chill_bomb"] = true,
        ["actives.rf_sling_grave_chill_bomb_skill"] = true,
        ["actives.miasma"] = true,
        ["actives.miasma_skill"] = true,
        ["actives.lightning_storm"] = true,
        ["actives.rf_lightning_storm"] = true,
        ["actives.chain_lightning"] = true,
        ["actives.pale_crusader_holy_smite"] = true,
        ["actives.pale_crusader_holy_smite_skill"] = true,
        ["actives.pale_crusader_sanctify"] = true,
        ["actives.pale_crusader_sanctify_skill"] = true,
        ["actives.pale_crusader_indictment"] = true,
        ["actives.pale_crusader_indictment_skill"] = true,
        ["actives.pale_crusader_redemption"] = true,
        ["actives.pale_crusader_redemption_skill"] = true,
        ["actives.pale_crusader_holy_seal"] = true,
        ["actives.pale_crusader_holy_seal_skill"] = true,
        ["actives.pale_ghost_touch"] = true,
        ["actives.ghastly_touch"] = true,
        ["actives.horrific_scream"] = true,
        ["actives.banshee_scream"] = true,
        ["actives.rf_banshee_scream"] = true,
        ["actives.pale_horrific_wail"] = true,
        ["actives.pale_banshee_wail"] = true,
        ["actives.pale_bat_shriek"] = true,
        ["actives.pale_bat_blood_shriek"] = true,
        ["actives.pale_mount_bat_shriek"] = true,
        ["actives.pale_frost_raven_cry"] = true,
        ["actives.pale_crow_blind"] = true,
        ["actives.pale_barrow_crows_blind"] = true,
        ["actives.pale_weaken"] = true,
        ["actives.pale_soul_chain"] = true,
        ["actives.bgp_necro_possess"] = true,
        ["actives.bgp_necro_infusion"] = true,
        ["actives.possess_undead"] = true,
        ["actives.sleep"] = true,
        ["actives.nightmare"] = true,
        ["actives.hex"] = true,
        ["actives.charm"] = true,
        ["actives.insects"] = true,
        ["actives.wither"] = true
    },

    InLiveDamageReceivedDepth = 0,
    SkillUseSeq = 0,

    // Air charge distance potential table: 2/3/4/5 steps -> 6/11/16/20 (§2.5)
    AirChargeDistDamage = [0, 0, 6, 11, 16, 20],
    GroundedFlyerChargeDistDamage = [0, 0, 2, 5],
    DiveSpearwallMult = 2.00,
    DiveBraceMult = 1.60,

    // §2.2 Complete Active Skill Layer Classification Table
    // Categories:
    //   "ranged_single"      : air<->ground & air<->air single-target projectile
    //   "ranged_cone_line"   : target-layer-filtered cone/line ranged AoE (handgonne, firelance)
    //   "net_air_roll"       : ground 100% hit, air ranged-roll + crash fall (throw_net, pale_mount_web)
    //   "kraken_grab"        : grabs airborne units ignoring Size>=9, pulls down with full fall damage
    //   "flask_single_air"   : single-tile direct hit on airborne without ground splash (holy water, acid, chill bomb)
    //   "cross_layer_daze"   : flashpot cross-layer Dazed without forced landing
    //   "cross_layer_both"   : sky column AoE hitting both ground and airborne (arrow rain, lightning storm, sanctify)
    //   "spell_cross_layer"  : mental/curse/divine/necro skills allowed across layers
    //   "charge_unified"     : handled by unified 4-quadrant flight_charge.nut
    //   "flight_navigation"  : flight stance & fly-over/pass-under/wheel skills
    //   "ground_only"        : strictly ground-to-ground only (cannot be used aloft or target airborne)
    //   "same_layer"         : strictly same-layer only (ground<->ground or air<->air)
    SkillLayerRules = {
        // --- Ranged Single-Target Projectiles ---
        ["actives.quick_shot"] = "ranged_single",
        ["actives.aimed_shot"] = "ranged_single",
        ["actives.rf_flaming_arrows"] = "ranged_single",
        ["actives.shoot_bolt"] = "ranged_single",
        ["actives.shoot_stake"] = "ranged_single",
        ["actives.throw_javelin"] = "ranged_single",
        ["actives.throw_axe"] = "ranged_single",
        ["actives.throw_balls"] = "ranged_single",
        ["actives.throw_spear"] = "ranged_single",
        ["actives.throw_golem"] = "ranged_single",
        ["actives.sling_stone"] = "ranged_single",
        ["actives.rf_sling_heavy_stone"] = "ranged_single",
        ["actives.rf_sling_heavy_stone_skill"] = "ranged_single",
        ["actives.pale_corpse_shot"] = "ranged_single",
        ["actives.pale_mount_wyvern_spit"] = "ranged_single",
        ["actives.pale_wyvern_spit"] = "ranged_single",
        ["actives.pale_mount_vulture_ember"] = "ranged_single",
        ["actives.pale_vulture_ember"] = "ranged_single",
        ["actives.orc_shaman_totem_gaze"] = "ranged_single",
        ["actives.pale_orc_totem_gaze"] = "ranged_single",

        // --- Ranged Cone / Line (Target-Layer Filtered) ---
        ["actives.fire_handgonne"] = "ranged_cone_line",
        ["actives.fire_handgonne_skill"] = "ranged_cone_line",
        ["actives.ignite_firelance"] = "ranged_cone_line",
        ["actives.ignite_firelance_skill"] = "ranged_cone_line",
        ["actives.pale_flamewing_breath"] = "ranged_cone_line",

        // --- Nets, Webs & Kraken Tentacle ---
        ["actives.throw_net"] = "net_air_roll",
        ["actives.pale_mount_web"] = "net_air_roll",
        ["actives.pale_giant_spider_web"] = "net_air_roll",
        ["actives.pale_dark_swarm"] = "spell_cross_layer",
        ["actives.pale_bat_tide"] = "spell_cross_layer",
        ["actives.pale_court_mist"] = "spell_cross_layer",
        ["actives.kraken_ensnare"] = "kraken_grab",
        ["actives.kraken_ensnare_skill"] = "kraken_grab",

        // --- Flasks & Flashpot ---
        ["actives.throw_holy_water"] = "flask_single_air",
        ["actives.sling_holy_water"] = "flask_single_air",
        ["actives.throw_acid_flask"] = "flask_single_air",
        ["actives.sling_acid_flask"] = "flask_single_air",
        ["actives.rf_throw_grave_chill_bomb"] = "flask_single_air",
        ["actives.rf_throw_grave_chill_bomb_skill"] = "flask_single_air",
        ["actives.rf_sling_grave_chill_bomb"] = "flask_single_air",
        ["actives.rf_sling_grave_chill_bomb_skill"] = "flask_single_air",
        ["actives.throw_daze_bomb"] = "cross_layer_daze",
        ["actives.sling_daze_bomb"] = "cross_layer_daze",

        // --- Sky / Column AoE Hitting Both Layers ---
        ["actives.pale_arrow_rain"] = "cross_layer_both",
        ["actives.lightning_storm"] = "cross_layer_both",
        ["actives.rf_lightning_storm"] = "cross_layer_both",
        ["actives.pale_crusader_sanctify"] = "cross_layer_both",
        ["actives.pale_crusader_sanctify_skill"] = "cross_layer_both",

        // --- Unified Charge & Flight Navigation ---
        ["actives.pale_mounted_charge"] = "charge_unified",
        ["actives.pale_spectral_charge"] = "charge_unified",
        ["actives.pale_beast_charge"] = "charge_unified",
        ["actives.pale_take_off"] = "flight_navigation",
        ["actives.pale_land"] = "flight_navigation",
        ["actives.pale_wing_buffet_takeoff"] = "flight_navigation",
        ["actives.pale_fly_over"] = "flight_navigation",
        ["actives.pale_pass_under"] = "flight_navigation",
        ["actives.pale_wheel_about"] = "flight_navigation",

        // --- Spells, Mental, Curses, Commands & Divine Skills (Cross-Layer) ---
        ["actives.pale_eagle_mark"] = "spell_cross_layer",
        ["actives.pale_crow_blind"] = "spell_cross_layer",
        ["actives.pale_barrow_crows_blind"] = "spell_cross_layer",
        ["actives.pale_bat_shriek"] = "spell_cross_layer",
        ["actives.pale_bat_blood_shriek"] = "spell_cross_layer",
        ["actives.pale_mount_bat_shriek"] = "spell_cross_layer",
        ["actives.pale_frost_raven_cry"] = "spell_cross_layer",
        ["actives.orc_shaman_skull_crack"] = "spell_cross_layer",
        ["actives.orc_shaman_ere_we_go"] = "spell_cross_layer",
        ["actives.pale_orc_skull_crush"] = "spell_cross_layer",
        ["actives.horrific_scream"] = "spell_cross_layer",
        ["actives.banshee_scream"] = "spell_cross_layer",
        ["actives.pale_horrific_wail"] = "spell_cross_layer",
        ["actives.pale_banshee_wail"] = "spell_cross_layer",
        ["actives.charm"] = "spell_cross_layer",
        ["actives.hex"] = "spell_cross_layer",
        ["actives.sleep"] = "spell_cross_layer",
        ["actives.nightmare"] = "spell_cross_layer",
        ["actives.insects"] = "spell_cross_layer",
        ["actives.wither"] = "spell_cross_layer",
        ["actives.mirrors_image"] = "spell_cross_layer",
        ["actives.possess_undead"] = "spell_cross_layer",
        ["actives.raise_undead"] = "spell_cross_layer",
        ["actives.bgp_raise_undead"] = "spell_cross_layer",
        ["actives.bgp_command_undead"] = "spell_cross_layer",
        ["actives.pale_summon_skeleton"] = "spell_cross_layer",
        ["actives.pale_summon_zombie"] = "spell_cross_layer",
        ["actives.pale_soul_chain"] = "spell_cross_layer",
        ["actives.pale_soul_strike"] = "spell_cross_layer",
        ["actives.pale_weaken"] = "spell_cross_layer",
        ["actives.pale_crusader_blessing"] = "spell_cross_layer",
        ["actives.pale_crusader_blessing_skill"] = "spell_cross_layer",
        ["actives.pale_crusader_cleanse_ally"] = "spell_cross_layer",
        ["actives.pale_crusader_cleanse_ally_skill"] = "spell_cross_layer",
        ["actives.pale_crusader_holy_seal"] = "spell_cross_layer",
        ["actives.pale_crusader_holy_seal_skill"] = "spell_cross_layer",
        ["actives.pale_crusader_indictment"] = "spell_cross_layer",
        ["actives.pale_crusader_indictment_skill"] = "spell_cross_layer",
        ["actives.pale_crusader_inspiration"] = "spell_cross_layer",
        ["actives.pale_crusader_inspiration_skill"] = "spell_cross_layer",
        ["actives.pale_crusader_redemption"] = "spell_cross_layer",
        ["actives.pale_crusader_redemption_skill"] = "spell_cross_layer",
        ["actives.rally_the_troops"] = "spell_cross_layer",
        ["actives.captain_rally"] = "spell_cross_layer",
        ["actives.rf_command"] = "spell_cross_layer",
        ["actives.rf_encouragement"] = "spell_cross_layer",
        ["actives.rf_hold_steady"] = "spell_cross_layer",
        ["actives.companions_tame"] = "ground_only",
        ["actives.bgp_necro_bind"] = "spell_cross_layer",
        ["actives.leash_companion"] = "spell_cross_layer",
        ["actives.unleash_companion"] = "spell_cross_layer",
        ["actives.companions_leash"] = "spell_cross_layer",
        ["actives.companions_unleash"] = "spell_cross_layer",

        // --- Strictly Ground-Only Skills (Bombs, Terrain, Footwork, Bandages, Ground Traps) ---
        ["actives.rf_net_pull"] = "ground_only",
        ["actives.web"] = "ground_only",
        ["actives.web_skill"] = "ground_only",
        ["actives.throw_fire_bomb"] = "ground_only",
        ["actives.sling_fire_bomb"] = "ground_only",
        ["actives.throw_smoke_bomb"] = "ground_only",
        ["actives.sling_smoke_bomb"] = "ground_only",
        ["actives.fire_mortar"] = "ground_only",
        ["actives.fire_mortar_skill"] = "ground_only",
        ["actives.mortar"] = "ground_only",
        ["actives.root"] = "ground_only",
        ["actives.root_skill"] = "ground_only",
        ["actives.uproot"] = "ground_only",
        ["actives.uproot_small"] = "ground_only",
        ["actives.miasma"] = "ground_only",
        ["actives.miasma_skill"] = "ground_only",
        ["actives.throw_dirt"] = "ground_only",
        ["actives.rf_pocket_sand"] = "ground_only",
        ["actives.rf_pocket_sand_skill"] = "ground_only",
        ["actives.pale_corpse_hurl"] = "ground_only",
        ["actives.corpse_explosion"] = "ground_only",
        ["actives.bgp_corpse_explosion"] = "ground_only",
        ["actives.pale_vulture_scavenge"] = "ground_only",
        ["actives.pale_mount_devour"] = "ground_only",
        ["actives.gruesome_feast"] = "ground_only",
        ["actives.swallow_whole"] = "ground_only",
        ["actives.merge_golem"] = "ground_only",
        ["actives.darkflight"] = "ground_only",
        ["actives.dig_down"] = "ground_only",
        ["actives.footwork"] = "ground_only",
        ["actives.lunge"] = "ground_only",
        ["actives.rf_gain_ground"] = "ground_only",
        ["actives.rf_passing_step"] = "ground_only",
        ["actives.rf_line_breaker"] = "ground_only",
        ["actives.rf_pummel"] = "ground_only",
        ["actives.rf_cover_ally"] = "same_layer",
        ["actives.rf_move_under_cover"] = "ground_only",
        ["actives.rf_blitz"] = "ground_only",
        ["actives.rf_dynamic_duo_shuffle"] = "ground_only",
        ["actives.rf_shuffle"] = "ground_only",
        ["actives.charge"] = "ground_only",
        ["actives.unstoppable_charge"] = "ground_only",
        ["actives.line_breaker"] = "ground_only",
        ["actives.knock_over"] = "ground_only",
        ["actives.pale_nether_step"] = "ground_only",
        ["actives.pale_rending_pounce"] = "ground_only",
        ["actives.pale_heavy_stomp"] = "ground_only",
        ["actives.bandage_ally"] = "ground_only",
        ["actives.rf_bandage_ally"] = "ground_only",
        ["actives.wake_ally"] = "ground_only",
        ["actives.break_ally_free"] = "ground_only",
        ["actives.pale_marrow_paste"] = "ground_only",
        ["actives.pale_marrow_paste_skill"] = "ground_only",
        ["actives.pale_gargoyle_petrify"] = "ground_only",
        ["actives.coat_with_wyvern_venom"] = "same_layer",

        // --- Strictly Same-Layer Skills (Melee, Whip, Lance, Melee AoE, Taunt, Rotation, Hook/Push) ---
        ["actives.pale_wyvern_bite"] = "same_layer",
        ["actives.pale_gryphon_claw"] = "same_layer",
        ["actives.pale_eagle_peck"] = "same_layer",
        ["actives.pale_gargoyle_smash"] = "same_layer",
        ["actives.pale_bat_bite"] = "same_layer",
        ["actives.pale_crow_peck"] = "same_layer",
        ["actives.pale_flamewing_bite"] = "same_layer",
        ["actives.pale_flamewing_tail"] = "same_layer",
        ["actives.whip"] = "same_layer",
        ["actives.whip_skill"] = "same_layer",
        ["actives.disarm"] = "same_layer",
        ["actives.pale_lance_thrust"] = "same_layer",
        ["actives.pale_lance_poke"] = "same_layer",
        ["actives.pale_slay_mount"] = "same_layer",
        ["actives.pale_mount_bite"] = "same_layer",
        ["actives.pale_mount_serpent_bite"] = "same_layer",
        ["actives.pale_tier_attack"] = "same_layer",
        ["actives.pale_ghost_touch"] = "same_layer",
        ["actives.pale_crusader_holy_smite"] = "same_layer",
        ["actives.pale_crusader_holy_smite_skill"] = "same_layer",
        ["actives.pale_crusader_mercy"] = "same_layer",
        ["actives.pale_crusader_mercy_skill"] = "same_layer",
        ["actives.rotation"] = "same_layer",
        ["actives.taunt"] = "same_layer",
        ["actives.knock_back"] = "same_layer",
        ["actives.repel"] = "same_layer",
        ["actives.hook"] = "same_layer",
        ["actives.serpent_hook"] = "same_layer",
        ["actives.rf_hook_shield"] = "same_layer",
        ["actives.rf_kick"] = "same_layer",
        ["actives.rf_kata_step"] = "same_layer",
        ["actives.rf_offhand_strike"] = "same_layer",
        ["actives.rf_pommel_strike"] = "same_layer",
        ["actives.rf_flourish"] = "same_layer",
        ["actives.rf_cheap_shot"] = "same_layer",
        ["actives.rf_sweeping_strikes"] = "same_layer",
        ["actives.swing"] = "same_layer",
        ["actives.round_swing"] = "same_layer",
        ["actives.thresh"] = "same_layer",
        ["actives.reap"] = "same_layer",
        ["actives.gash"] = "same_layer",
        ["actives.cleave"] = "same_layer",
        ["actives.chop"] = "same_layer",
        ["actives.slash"] = "same_layer",
        ["actives.stab"] = "same_layer",
        ["actives.impale"] = "same_layer",
        ["actives.strike"] = "same_layer",
        ["actives.rupture"] = "same_layer",
        ["actives.split"] = "same_layer",
        ["actives.split_man"] = "same_layer",
        ["actives.split_shield"] = "same_layer",
        ["actives.smite"] = "same_layer",
        ["actives.overhead_strike"] = "same_layer",
        ["actives.shatter"] = "same_layer",
        ["actives.crush_armor"] = "same_layer",
        ["actives.demolish_armor"] = "same_layer",
        ["actives.puncture"] = "same_layer",
        ["actives.deathblow"] = "same_layer",
        ["actives.decapitate"] = "same_layer",
        ["actives.flail"] = "same_layer",
        ["actives.lash"] = "same_layer",
        ["actives.hail"] = "same_layer",
        ["actives.cascade"] = "same_layer",
        ["actives.pound"] = "same_layer",
        ["actives.bash"] = "same_layer",
        ["actives.knock_out"] = "same_layer",
        ["actives.stun"] = "same_layer",
        ["actives.primal_fury"] = "same_layer",
        ["actives.hand_to_hand"] = "same_layer",
        ["actives.bite"] = "same_layer",
        ["actives.claws"] = "same_layer",
        ["actives.ghoul_claws"] = "same_layer",
        ["actives.zombie_bite"] = "same_layer",
        ["actives.hyena_bite"] = "same_layer",
        ["actives.wolf_bite"] = "same_layer",
        ["actives.serpent_bite"] = "same_layer",
        ["actives.spider_bite"] = "same_layer",
        ["actives.gore"] = "same_layer",
        ["actives.sweep"] = "same_layer",
        ["actives.sweep_zoc"] = "same_layer",
        ["actives.tail_slam"] = "same_layer",
        ["actives.tail_slam_big"] = "same_layer",
        ["actives.tail_slam_split"] = "same_layer",
        ["actives.tail_slam_zoc"] = "same_layer",
        ["actives.break_free"] = "same_layer"
    }
};
S.Flight <- F;

// ───────────────────────── Events & Formatting ─────────────────────────
F.on <- function( _event, _fn )
{
    if (!(_event in this.Listeners))
        this.Listeners[_event] <- [];
    this.Listeners[_event].push(_fn);
};

F.fire <- function( _event, _context )
{
    if (_event in this.Listeners)
        foreach (fn in this.Listeners[_event])
            fn(_context);
    if ("emit" in M)
        M.emit("flight." + _event, _context);
};

F.findRiderOfMountState <- function( _state )
{
    if (_state == null)
        return null;
    if (M.Battle != null && "Riders" in M.Battle)
    {
        foreach (r in M.Battle.Riders)
        {
            local rw = unwrap(r);
            if (rw != null && M.getState(rw) == _state)
                return rw;
        }
    }
    try
    {
        if ("Tactical" in ::getroottable() && ::Tactical != null && ::Tactical.isActive())
        {
            foreach (e in ::Tactical.Entities.getAllInstancesAsArray())
            {
                if (e != null && !::MSU.isNull(e) && M.getState(e) == _state)
                    return e;
            }
        }
    }
    catch (e0) {}
    return null;
};

F.formatMult <- function( _mult )
{
    local hundredths = ::Math.round(_mult * 100).tointeger();
    local whole = hundredths / 100;
    local frac = hundredths % 100;
    return format("%d.%02dx", whole, frac);
};

// ───────────────────────── Settings (Idempotent) ─────────────────────────
F.registerSettings <- function()
{
    if (!("MSU" in S) || S.MSU == null)
        return;
    local page = null;
    try { page = S.MSU.ModSettings.getPage("Mounts"); } catch (e) { page = null; }
    if (page == null)
        page = S.MSU.ModSettings.addPage("Mounts", "骑兵系统");

    local has = function( _id )
    {
        try { return page.getSetting(_id) != null; }
        catch (e) { return false; }
    };

    if (!has("PaleFlight_Enabled"))
    {
        page.addBooleanSetting("PaleFlight_Enabled", true,
            "飞行系统",
            "关闭后不再刷新飞行单位；已有的飞行坐骑保留，按落地姿态作战");
    }
    if (!has("PaleFlight_Bob"))
    {
        page.addBooleanSetting("PaleFlight_Bob", true,
            "空中浮沉动画",
            "关闭后腾空单位停在固定高度，适合容易头晕或电脑较慢的玩家");
    }
    if (!has("PaleFlight_FX"))
    {
        page.addBooleanSetting("PaleFlight_FX", true,
            "飞行特效",
            "关闭羽毛、余烬、霜屑和俯冲拖影；投影和姿态图标不受影响");
    }
};

// Keep the setting objects, never their values. UI changes remain immediate.
local flightSettings = {};
F.getSettingBool <- function( _id, _default )
{
    try
    {
        if (_id in flightSettings)
            return flightSettings[_id].getValue();
        if ("MSU" in S && S.MSU != null)
        {
            local setting = S.MSU.ModSettings.getSetting(_id);
            if (setting != null)
            {
                flightSettings[_id] <- setting;
                return setting.getValue();
            }
        }
    }
    catch (e) { if (_id in flightSettings) delete flightSettings[_id]; }
    return _default;
};

F.isEnabled <- function()
{
    if (this.ForceEnabled != null)
        return this.ForceEnabled;
    return this.getSettingBool("PaleFlight_Enabled", true);
};

F.isBobEnabled <- function()
{
    return this.getSettingBool("PaleFlight_Bob", true);
};

F.isFXEnabled <- function()
{
    return this.getSettingBool("PaleFlight_FX", true);
};

// Normalize first argument that may be a tactical/roster actor, an integer loadWeight (0 / coffin), or a UI _riderInfo table.
F.parseActorOrPreviewArg <- function( _arg )
{
    if (_arg == null)
    {
        return {
            Actor = null,
            LoadWeight = 0,
            ArmorWeight = 0,
            Initiative = 100,
            IsLight = null,
            HasHooves = false,
            IsSpectral = false,
            RiderSelfWeight = 4
        };
    }
    if (typeof _arg == "integer" || typeof _arg == "float")
    {
        local w = ::Math.max(0, _arg.tointeger());
        return {
            Actor = null,
            LoadWeight = w,
            ArmorWeight = w,
            Initiative = 100,
            IsLight = null,
            HasHooves = false,
            IsSpectral = false,
            RiderSelfWeight = 4
        };
    }
    local raw = unwrap(_arg);
    if (raw == null)
    {
        return {
            Actor = null,
            LoadWeight = 0,
            ArmorWeight = 0,
            Initiative = 100,
            IsLight = null,
            HasHooves = false,
            IsSpectral = false,
            RiderSelfWeight = 4
        };
    }
    local isRealActor = false;
    try { isRealActor = raw.getSkills() != null; } catch (eAct) { isRealActor = false; }
    local isPreviewTable = !isRealActor && (typeof raw == "table") && (("loadWeight" in raw) || ("riderSelfWeight" in raw) || ("actor" in raw) || ("coffinItem" in raw) || ("coffinProto" in raw) || ("isLight" in raw && !("m" in raw)));
    if (isPreviewTable)
    {
        local lw = ("loadWeight" in raw && raw.loadWeight != null) ? raw.loadWeight.tointeger()
            : (("weight" in raw && raw.weight != null) ? raw.weight.tointeger() : 0);
        local aw = ("weight" in raw && raw.weight != null) ? raw.weight.tointeger() : lw;
        local innerActor = ("actor" in raw && raw.actor != null) ? unwrap(raw.actor) : null;
        local isSpec = ("isSpectral" in raw && raw.isSpectral == true) || (innerActor != null && M.isGhostRider(innerActor));
        local rsw = this.getRiderSelfWeight(raw);
        return {
            Actor = innerActor,
            LoadWeight = ::Math.max(0, lw),
            ArmorWeight = ::Math.max(0, aw),
            Initiative = ("initiative" in raw && raw.initiative != null) ? ::Math.max(0, raw.initiative.tointeger()) : 100,
            IsLight = ("isLight" in raw) ? raw.isLight : null,
            HasHooves = ("hasHooves" in raw) && raw.hasHooves == true,
            IsSpectral = isSpec || rsw == 0,
            RiderSelfWeight = rsw
        };
    }
    local hasItems = false;
    try { hasItems = raw.getItems() != null; } catch (eIt) { hasItems = false; }
    if (hasItems)
    {
        local ini = 100;
        try { ini = ::Math.max(0, raw.getInitiative()); } catch (e0) { ini = 100; }
        local rsw = this.getRiderSelfWeight(raw);
        return {
            Actor = raw,
            LoadWeight = M.getLoadWeight(raw),
            ArmorWeight = M.getWeight(raw),
            Initiative = ini,
            IsLight = M.isMounted(raw) ? M.isLight(raw) : null,
            HasHooves = M.hasPerk(raw, "Hooves"),
            IsSpectral = M.isGhostRider(raw) || rsw == 0,
            RiderSelfWeight = rsw
        };
    }
    return {
        Actor = null,
        LoadWeight = 0,
        ArmorWeight = 0,
        Initiative = 100,
        IsLight = null,
        HasHooves = false,
        IsSpectral = false,
        RiderSelfWeight = this.getRiderSelfWeight(raw)
    };
};

// ───────────────────────── Registration & Mount Fatigue Max Extension ─────────────────────────
F.registerFlyingFamily <- function( _familyID, _spec )
{
    local merged = {
        ID = _familyID,
        Size = 7,
        MountFatMax = 96,
        MountFatRec = 14,
        GroundedRamMult = 0.65,
        DiveRamMult = 1.20,
        AirRamMult = 1.00,
        NightHoverDiscount = 0
    };
    if (_familyID in this.FlyingFamilies)
        foreach (k, v in this.FlyingFamilies[_familyID])
            merged[k] <- v;
    if (_spec != null)
        foreach (k, v in _spec)
            merged[k] <- v;
    this.FlyingFamilies[_familyID] <- merged;
    return merged;
};

F.registerSoloFlyerSpec <- function( _key, _spec )
{
    local merged = {
        Size = 5,
        SelfWeight = 0,
        Family = "raptor",
        GroundedRamMult = 0.65,
        DiveRamMult = 1.20,
        WingBuffet = false,
        NoMount = false
    };
    if (_key in this.SoloFlyerSpecs)
        foreach (k, v in this.SoloFlyerSpecs[_key])
            merged[k] <- v;
    if (_spec != null)
        foreach (k, v in _spec)
            merged[k] <- v;
    this.SoloFlyerSpecs[_key] <- merged;
    return merged;
};

F.registerSkillLayerRule <- function( _skillID, _rule )
{
    this.SkillLayerRules[_skillID] <- _rule;
};

// Wrap M.calcMountFatigueMax & M.calcMountFatigueRec externally to apply FlightFatTierGrowth, MountFatBonus & 12-16 base ground recovery (§2.4 & #152).
local origCalcMountFatigueMax = M.calcMountFatigueMax;
M.calcMountFatigueMax = function( _mountID, _armorID = "", _riderWeight = 0, _isSpectral = false, _isChamp = false, rec=null )
{
    local baseVal = origCalcMountFatigueMax.call(this, _mountID, _armorID, _riderWeight, _isSpectral, _isChamp,rec);
    if (!(_mountID in this.Mounts) || !F.isFlyingMount(_mountID))
        return baseVal;

    local def = this.Mounts[_mountID];
    local fam = this.Families[def.Family];
    local tierIdx = ::Math.max(1, ::Math.min(5, def.Tier));
    local isUndead = def.Undead || _isSpectral;
    local bonus = ("MountFatBonus" in def && def.MountFatBonus != null)
        ? def.MountFatBonus
        : (_mountID == "bone_dragon" ? 14 : (_mountID == "sanctum_gryphon" ? 10 : ((_mountID == "nether_bone_wyvern" || _mountID == "nether_iron_wyvern") ? 12 : 0)));
    local champBonus = _isChamp ? this.ChampFatMaxBonus : 0;
    local baseMax = fam.MountFatMax + F.FlightFatTierGrowth[tierIdx] + (isUndead ? this.MountFatUndeadMaxBonus : 0) + bonus + champBonus;
    local armorPen = (_armorID != null && _armorID in this.Armors) ? this.ArmorClasses[this.Armors[_armorID].Class].MountFatPenalty : 0;
    local coeff = this.Traits.weightCoeff(rec,isUndead);
    armorPen-=this.Traits.armorRelief(rec,_armorID,armorPen);
    baseMax+=this.Traits.sumStat(rec,"Max");
    local weightPen = this.floor(::Math.max(0, _riderWeight) * coeff).tointeger();
    return ::Math.max(this.MountFatMinMax, baseMax - armorPen - weightPen);
};

local origCalcMountFatigueRec = M.calcMountFatigueRec;
M.calcMountFatigueRec = function( _mountID, _isSpectral = false, _isChamp = false, rec=null, actor=null )
{
    local baseRec = origCalcMountFatigueRec.call(this, _mountID, _isSpectral, _isChamp,rec,actor);
    if (!(_mountID in this.Mounts) || !F.isFlyingMount(_mountID))
        return baseRec;
    local def = this.Mounts[_mountID];
    local fam = this.Families[def.Family];
    local isUndead = def.Undead || _isSpectral;
    return fam.MountFatRec + (isUndead ? this.MountFatUndeadRecBonus : 0) + (_isChamp ? this.ChampFatRecBonus : 0) + this.Traits.recovery(rec,actor);
};

// ───────────────────────── Identity & Actor Flight State ─────────────────────────
F.isFlyingFamily <- function( _familyID )
{
    if (_familyID == null || _familyID == "")
        return false;
    if (_familyID in this.FlyingFamilies)
        return true;
    if (_familyID in M.Families)
    {
        local fam = M.Families[_familyID];
        if ("IsFlying" in fam && fam.IsFlying)
            return true;
    }
    return false;
};

F.isFlyingMount <- function( _mountID )
{
    if (_mountID == null || _mountID == "")
        return false;
    if (_mountID in M.Mounts)
    {
        local def = M.Mounts[_mountID];
        if ("IsFlying" in def && def.IsFlying)
            return true;
        return this.isFlyingFamily(def.Family);
    }
    if (_mountID in this.FlyingMountFamilies)
        return true;
    return false;
};

F.newState <- function( _options = null )
{
    local st = {
        Stance = "grounded",
        IsSoloFlyer = false,
        ExplicitSolo = false,
        SoloKey = "",
        FamilyID = "",
        TakeOffRound = null,
        StanceCooldownUntil = 0,
        LastUpkeepRound = -1,
        SizeClass = 5,
        SelfWeight = 0,
        WingInjured = false,
        WingBuffet = false,
        EtherealWingImmune = false,
        PermanentGrounded = false,
        ForcedLandingTurns = 0,
        MarkedTargetID = null,
        ScavengeUses = 0,
        NoMeleeTurns = 0,
        BeastChargeRound = null,
        BaseImmuneToZoC = false,
        SuppressDismountFall = false,
        SuppressSleepWake = false,
        SavedGroundMovement = null
    };
    if (_options != null)
        foreach (k, v in _options)
            st[k] <- v;
    return st;
};

F.getState <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return null;
    try { return _actor.m.PaleFlightState; }
    catch (e) { return null; }
};

// A removed actor can be held by a turn callback after the engine has
// disposed its sprites. A script reference and isPlacedOnMap alone are
// insufficient during this window. Never probe native graphics to test it.
F.ownsMapTile <- function(a)
{
    if (a==null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap()) return false;
    local t=a.getTile();
    return t!=null && t.IsOccupiedByActor && ::MSU.isEqual(t.getEntity(),a);
};

F.detectSoloFlyerSpec <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return null;
    try
    {
        local skey = _actor.m.PaleSoloFlyerKey;
        if (skey != null && (skey in this.SoloFlyerSpecs))
            return { Key = skey, Spec = this.SoloFlyerSpecs[skey] };
    }
    catch (e) {}
    try
    {
        local fbrush = _actor.m.PaleFlightBrush;
        if (fbrush != null && (fbrush in this.SoloFlyerSpecs))
            return { Key = fbrush, Spec = this.SoloFlyerSpecs[fbrush] };
    }
    catch (e) {}
    local flags = null;
    try { flags = _actor.getFlags(); } catch (e) { flags = null; }
    if (flags != null && flags.has("pale_solo_flyer_key"))
    {
        local key = flags.get("pale_solo_flyer_key");
        if (key in this.SoloFlyerSpecs)
            return { Key = key, Spec = this.SoloFlyerSpecs[key] };
    }
    if (_actor.ClassName!="player" && this.ownsMapTile(_actor) && _actor.hasSprite("body"))
    {
        local brushName = "";
        try { brushName = _actor.getSprite("body").getBrush().Name; } catch (e) { brushName = ""; }
        if (brushName != "")
        {
            foreach (key, spec in this.SoloFlyerSpecs)
                if (brushName == key || brushName.find(key) == 0)
                    return { Key = key, Spec = spec };
        }
    }
    if (flags != null && flags.has("pale_solo_flyer"))
    {
        local sz = flags.has("pale_size_class") ? flags.get("pale_size_class") : 5;
        local sw = flags.has("pale_self_weight") ? flags.get("pale_self_weight") : 0;
        local fam = flags.has("pale_flyer_family") ? flags.get("pale_flyer_family") : "raptor";
        return {
            Key = "custom_solo_flyer",
            Spec = { Size = sz, SelfWeight = sw, Family = fam, GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = sz >= 9, NoMount = false }
        };
    }
    try
    {
        if (_actor.m.PaleIsSoloFlyer == true)
        {
            local sz = 5, sw = 0, fam = "raptor";
            try { sz = _actor.m.PaleSizeClass; } catch (eSz) { sz = 5; }
            try { sw = _actor.m.PaleSelfWeight; } catch (eSw) { sw = 0; }
            try { fam = _actor.m.PaleFlyerFamily; } catch (eFm) { fam = "raptor"; }
            return {
                Key = "custom_solo_flyer",
                Spec = { Size = sz, SelfWeight = sw, Family = fam, GroundedRamMult = 0.65, DiveRamMult = 1.20, WingBuffet = sz >= 9, NoMount = false }
            };
        }
    }
    catch (e) {}
    return null;
};

F.ensureState <- function( _actor, _options = null )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return null;
    local st = this.getState(_actor);
    if (st == null)
    {
        st = this.newState(_options);
        _actor.m.PaleFlightState <- st;
    }
    else if (_options != null)
    {
        foreach (k, v in _options)
            st[k] <- v;
    }

    if (st.ExplicitSolo && !M.isMounted(_actor))
    {
        st.IsSoloFlyer = true;
    }
    else
    {
        local solo = this.detectSoloFlyerSpec(_actor);
        if (solo != null && !M.isMounted(_actor))
        {
            st.IsSoloFlyer = true;
            st.SoloKey = solo.Key;
            st.SizeClass = solo.Spec.Size;
            st.SelfWeight = solo.Spec.SelfWeight;
            st.FamilyID = solo.Spec.Family;
            st.WingBuffet = solo.Spec.WingBuffet;
        }
        else if (M.isMounted(_actor))
        {
            local mState = M.getState(_actor);
            if (mState != null && mState.Riding && this.isFlyingMount(mState.Mount.ID))
            {
                st.IsSoloFlyer = false;
                st.SizeClass = this.getMountSizeValue(mState.Mount.ID);
                st.SelfWeight = 0;
                st.FamilyID = mState.Family.ID;
                st.EtherealWingImmune = mState.Rider == "spectral";
            }
        }
    }
    return st;
};

// Convenience helper for g11 tests & P3/P4 solo flyer entity scripts.
F.setupSoloFlyer <- function( _actor, _options = null )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return null;
    local opts = { IsSoloFlyer = true, ExplicitSolo = true };
    if (_options != null && ("SoloKey" in _options) && (_options.SoloKey in this.SoloFlyerSpecs))
    {
        local spec = this.SoloFlyerSpecs[_options.SoloKey];
        opts.SoloKey <- _options.SoloKey;
        opts.SizeClass <- spec.Size;
        opts.SelfWeight <- spec.SelfWeight;
        opts.FamilyID <- spec.Family;
        opts.WingBuffet <- spec.WingBuffet;
    }
    if (_options != null)
        foreach (k, v in _options)
            opts[k] <- v;
    local st = this.getState(_actor);
    if (st == null)
    {
        st = this.newState(opts);
        _actor.m.PaleFlightState <- st;
    }
    else
    {
        foreach (k, v in opts)
            st[k] <- v;
    }
    st.ExplicitSolo = true;
    if (st.SoloKey != "")
        _actor.m.PaleSoloFlyerKey <- st.SoloKey;
    _actor.getFlags().set("pale_solo_flyer", true);
    _actor.getFlags().set("pale_size_class", st.SizeClass);
    _actor.getFlags().set("pale_self_weight", st.SelfWeight);
    if (st.FamilyID != "")
        _actor.getFlags().set("pale_flyer_family", st.FamilyID);

    // Sync Reforged BaseProperties.Reach to SizeClass (§2.9.3: Reach >= 9 grants native giant net immunity).
    try { _actor.m.BaseProperties.Reach = st.SizeClass; } catch (e) {}
    try { _actor.m.CurrentProperties.Reach = st.SizeClass; } catch (e) {}

    this.grantFlightSkills(_actor);
    return st;
};

F.isSoloFlyer <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || M.isMounted(_actor))
        return false;
    local st = this.getState(_actor);
    if (st != null && st.IsSoloFlyer)
        return true;
    return this.detectSoloFlyerSpec(_actor) != null;
};

F.isFlyingRider <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !M.isMounted(_actor))
        return false;
    local mState = M.getState(_actor);
    return mState != null && mState.Riding && this.isFlyingMount(mState.Mount.ID);
};

F.isFlyer <- function( _actor )
{
    return this.isFlyingRider(_actor) || this.isSoloFlyer(_actor);
};

F.highAngleHit <- function( actor, target, skill )
{
    if (!this.isEnabled() || target==null || actor==null || skill==null || !skill.isAttack() || !skill.isRanged() ||
        !this.isAirborne(actor) || this.isAirborne(target) || skill.getID() in this.NoHighAngleShotBonusSkills) return 0;
    if (!this.isFlyingRider(actor)) return 5;
    return (this.getFlyerFamilyID(actor)=="raptor"?-5:-10)+M.Traits.costDelta(actor,"Angle");
};

F.getFlyerFamilyID <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return "";
    if (this.isFlyingRider(_actor))
    {
        local mState = M.getState(_actor);
        return mState != null && mState.Family != null ? mState.Family.ID : "";
    }
    local st = this.getState(_actor);
    if (st != null && st.FamilyID != "")
        return st.FamilyID;
    local solo = this.detectSoloFlyerSpec(_actor);
    return solo != null ? solo.Spec.Family : "";
};

F.isAirborne <- function( _actor )
{
    // Most actors have no flight state. Check it before consulting MSU or
    // resolving a flyer definition. Preview stances are valid without a tile.
    local st = this.getState(_actor);
    return st != null && st.Stance == "airborne" && this.isEnabled() && this.isFlyer(_actor);
};
F.isFlying <- F.isAirborne;

F.sameLayer <- function( _a, _b )
{
    return this.isAirborne(_a) == this.isAirborne(_b);
};

F.anyAirborne <- function()
{
    return this.Aloft.len() > 0 && this.isEnabled();
};

F.getMountSizeValue <- function( _mountID )
{
    if (_mountID == null || typeof _mountID != "string" || _mountID == "")
        return 7;
    if (_mountID in this.MountSizeOverrides)
        return this.MountSizeOverrides[_mountID];
    if (_mountID in M.Mounts && "SizeClass" in M.Mounts[_mountID] && M.Mounts[_mountID].SizeClass != null)
        return M.Mounts[_mountID].SizeClass;
    if (_mountID in M.Mounts)
    {
        local famID = M.Mounts[_mountID].Family;
        if (famID in M.Families && "SizeClass" in M.Families[famID] && M.Families[famID].SizeClass != null)
            return M.Families[famID].SizeClass;
        if (famID in this.FlyingFamilies)
            return this.FlyingFamilies[famID].Size;
        if (famID in this.GroundFamilySizes)
            return this.GroundFamilySizes[famID];
    }
    if (_mountID in this.FlyingMountFamilies)
    {
        local fID = this.FlyingMountFamilies[_mountID];
        if (fID in this.FlyingFamilies)
            return this.FlyingFamilies[fID].Size;
    }
    if (_mountID in this.GroundFamilySizes)
        return this.GroundFamilySizes[_mountID];
    return 7;
};

F.getMountSizeLabel <- function( _mountID )
{
    local sz = this.getMountSizeValue(_mountID);
    return (sz in this.SizeLabels) ? this.SizeLabels[sz] : "大型";
};

// Stamp SizeClass onto all 8 ground mount families registered in mounts.nut (does NOT alter Family.Reach or pullRule).
foreach (gfID, gfSize in F.GroundFamilySizes)
{
    if (gfID in M.Families)
        M.Families[gfID].SizeClass <- gfSize;
}
foreach (gmID, gmDef in M.Mounts)
{
    if (!("SizeClass" in gmDef) || gmDef.SizeClass == null || (gmID in F.MountSizeOverrides))
        gmDef.SizeClass <- F.getMountSizeValue(gmID);
}

F.getSizeValue <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return 5;
    if (M.isMounted(_actor))
    {
        local mState = M.getState(_actor);
        return (mState != null && mState.Mount != null) ? this.getMountSizeValue(mState.Mount.ID) : 7;
    }
    local st = this.getState(_actor);
    if (st != null && st.IsSoloFlyer)
        return st.SizeClass;
    local solo = this.detectSoloFlyerSpec(_actor);
    if (solo != null)
        return solo.Spec.Size;
    try { return _actor.getBaseProperties().Reach; } catch (e) { return 5; }
};

F.getSelfWeight <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || this.isFlyingRider(_actor))
        return 0;
    local st = this.getState(_actor);
    if (st != null && st.IsSoloFlyer)
        return st.SelfWeight;
    local solo = this.detectSoloFlyerSpec(_actor);
    return solo != null ? solo.Spec.SelfWeight : 0;
};

F.getBodyPlusSelfWeight <- function( _actor )
{
    return this.getSizeValue(_actor) + this.getSelfWeight(_actor);
};

// Convenience aliases for test suite & peer callers.
F.getSizeClass <- function( _actor )
{
    return this.getSizeValue(_actor);
};

F.isGiantNetImmune <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return false;
    // #119 Rule B + #128 Addendum 2: Any rider mounted on a Size >= 9 giant mount (uniform across all 14 ground & flying families)
    // is immune to throw_net, pale_mount_web, and perk_rf_kingfisher in BOTH Airborne and Grounded stances!
    if (M.isMounted(_actor))
    {
        local mState = M.getState(_actor);
        if (mState != null && mState.Riding && mState.Mount != null)
        {
            if (this.getMountSizeValue(mState.Mount.ID) >= this.GiantNetImmuneReach)
                return true;
        }
    }
    if (_actor.getFlags().getAsInt("FH_Size")>=9 || _actor.getSkills().hasSkill("racial.tundra_mammoth") || _actor.getSkills().hasSkill("racial.rock_unhold")) return true;
    if (this.isSoloFlyer(_actor) && this.getSizeValue(_actor) >= this.GiantNetImmuneReach)
        return true;
    local baseReach = 0;
    try { baseReach = _actor.getBaseProperties().Reach; } catch (e) { baseReach = 0; }
    return baseReach >= this.GiantNetImmuneReach;
};

F.isRecordWingInjured <- function( _record )
{
    if (_record == null || !("Dur" in _record) || !("DurMax" in _record) || _record.DurMax <= 0)
        return false;
    if ("Mount" in _record && !this.isFlyingMount(_record.Mount))
        return false;
    return _record.Dur > 0 && (_record.Dur * 100 <= _record.DurMax * M.Traits.wingPct(_record));
};

F.getWingInjuryThreshold <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return 0;
    if (this.isFlyingRider(_actor))
    {
        local mState = M.getState(_actor);
        return mState != null ? mState.Record.DurMax * M.Traits.wingPct(mState.Record) / 100 : 0;
    }
    if (this.isSoloFlyer(_actor))
        return ::Math.floor(_actor.getHitpointsMax() * 0.30).tointeger();
    return 0;
};

F.calcShouldHaveWingInjury <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !this.isFlyer(_actor))
        return false;
    local st = this.getState(_actor);
    if (st != null && (st.EtherealWingImmune || st.PermanentGrounded))
        return false;
    if (this.isFlyingRider(_actor))
    {
        local mState = M.getState(_actor);
        if (mState == null || mState.Rider == "spectral" || M.isGhostRider(_actor))
            return false;
        return this.isRecordWingInjured(mState.Record);
    }
    if (this.isSoloFlyer(_actor))
    {
        if (_actor.getSkills().hasSkill("racial.ghost") || _actor.getSkills().hasSkill("racial.pale_ghost"))
            return false;
        local hpMax = _actor.getHitpointsMax();
        return hpMax > 0 && _actor.getHitpoints() > 0 && (_actor.getHitpoints() * 100 <= hpMax * 30);
    }
    return false;
};

F.hasWingInjury <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return false;
    local st = this.getState(_actor);
    if (st != null && st.PermanentGrounded)
        return false;
    if (st != null && st.WingInjured)
        return true;
    return this.calcShouldHaveWingInjury(_actor);
};

F.refreshWingInjury <- function( _actor, _silent = false )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isAlive())
        return false;
    if (!this.isFlyer(_actor))
    {
        local stOld = this.getState(_actor);
        if (stOld != null)
            stOld.WingInjured = false;
        if (_actor.getSkills().hasSkill(this.WingInjuryID))
            _actor.getSkills().removeByID(this.WingInjuryID);
        return false;
    }

    local st = this.ensureState(_actor);
    local should = this.isEnabled() && this.calcShouldHaveWingInjury(_actor);
    local prev = st.WingInjured;
    st.WingInjured = should;

    local skills = _actor.getSkills();
    if (should && !skills.hasSkill(this.WingInjuryID))
        skills.add(::new("scripts/skills/effects/pale_wing_injury_effect"));
    else if (!should && skills.hasSkill(this.WingInjuryID))
        skills.removeByID(this.WingInjuryID);

    if (should != prev && !_silent)
    {
        local ctx = { Actor = _actor, State = st, Injured = should, Logged = false };
        this.fire("wing_injury", ctx);
        if (!ctx.Logged && _actor.isPlacedOnMap() && !_actor.isHiddenToPlayer())
        {
            if (should)
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 陷入「翼伤」（滞空费 +5，空中冲锋距离 −1，落地后无法再次起飞）");
            else
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 的「翼伤」已解除");
        }
    }
    return should;
};

F.syncWingInjury <- function( _actor, _silent = false )
{
    return this.refreshWingInjury(_actor, _silent);
};

F.isNightBattle <- function()
{
    // The origin records the start time. Other scenarios can provide an
    // explicit override or use the same world clock as the entity manager.
    if ("Battle" in S && S.Battle != null && "Night" in S.Battle)
        return S.Battle.Night;
    if (::Tactical != null && ::Tactical.isActive() && "State" in ::Tactical && ::Tactical.State != null)
    {
        local props = ::Tactical.State.getStrategicProperties();
        if (props != null)
        {
            if ("PaleNight" in props) return props.PaleNight;
            if ("IsNighttime" in props) return props.IsNighttime;
            if ("IsNight" in props) return props.IsNight;
        }
    }
    if ("World" in ::getroottable() && ::World != null && "getTime" in ::World)
    {
        local clock = ::World.getTime();
        return clock != null && !clock.IsDaytime;
    }
    return false;
};

F.getSaddleWeight <- function( _armorID )
{
    if (_armorID == null || _armorID == "" || !(_armorID in M.Armors))
        return 0;
    local cls = M.Armors[_armorID].Class;
    return (cls in M.ArmorClasses) ? M.ArmorClasses[cls].MountFatPenalty : 0;
};

// Resolve rider self-weight for an unspawned camp coffin item or prototype short name (0 / 3 / 4 / 5 / 6).
F.getCoffinRiderSelfWeight <- function( _petItemOrProto, _origin = "" )
{
    if (_petItemOrProto == null)
        return 4;
    local shortName = "";
    local orig = _origin != null ? ("" + _origin) : "";
    if (typeof _petItemOrProto == "string")
    {
        shortName = _petItemOrProto;
    }
    else
    {
        local item = unwrap(_petItemOrProto);
        if (item == null)
            return 4;
        try { if ("isCoffin" in S && S.isCoffin(item)) return 3; } catch (e0) {}
        try
        {
            if ("Coffins" in M && M.Coffins != null)
            {
                if ("getCoffinShortName" in M.Coffins)
                    shortName = M.Coffins.getCoffinShortName(item);
                if (orig == "" && "getCoffinOrigin" in M.Coffins)
                    orig = M.Coffins.getCoffinOrigin(item);
            }
        }
        catch (e1) {}
    }
    if (shortName == "" && orig == "")
        return 4;
    if (shortName.find("ghost") != null || shortName.find("banshee") != null || shortName == "rf_hollenhund")
        return 0;
    if (shortName.find("flesh_golem") != null || shortName == "corpse_colossus")
        return 6;
    if (shortName.find("orc") != null || shortName.find("rf_draugr") != null || shortName.find("draugr") != null)
        return 5;
    if (shortName.find("goblin") != null)
        return 3;
    if (shortName.find("skeleton") != null || shortName.find("mummy") != null || shortName == "lich"
        || orig == "black_pyramid_mummy" || orig == "bp_mummy_champion")
        return 3;
    if (shortName.find("vampire") != null || shortName.find("zombie") != null)
        return 4;
    return 4;
};

// Spec Addendum 3 (#139) — Per-Race Rider Self-Weight (0 / 3 / 4 / 5 / 6) in strict priority order 1 -> 6:
//   Null / scalar / empty camp preview defaults to 4.
//   1. Pure Spectral = 0
//   2. Colossal Zombie (corpse_colossus) & Flesh Golem = 6
//   3. Orc, Zombie Orc, Northern Draugr & Heavy Bloated Zombie (bloated_corpse / bloated_zombie / dread_corpse_lord / barrow) = 5
//   4. Goblin (incl. Undead Goblin) = 3
//   5. Pure Skeleton, Mummy, Lich King & Ascended Lich King Mentor = 3 (unascended living Mentor stays 4)
//   6. Human, Regular Flesh Zombie, Vampire & Default = 4 (unmatched 3rd-party fallback clamp(BaseProperties.Reach + 2, 3, 6))
F.getRiderSelfWeight <- function( _actor, _identifyBeast = false )
{
    if (_actor == null || typeof _actor == "integer" || typeof _actor == "float" || typeof _actor == "string" || typeof _actor == "bool")
        return 4;

    local raw = unwrap(_actor);
    if (raw == null || typeof raw == "integer" || typeof raw == "float" || typeof raw == "string" || typeof raw == "bool")
        return 4;

    // UI _riderInfo preview table without actor methods.
    local hasGetSkills = false;
    local skills = null;
    try { skills = raw.getSkills(); hasGetSkills = (skills != null); } catch (eSk) { hasGetSkills = false; skills = null; }

    local hasGetFlags = false;
    local flags = null;
    try { flags = raw.getFlags(); hasGetFlags = (flags != null); } catch (eFl) { hasGetFlags = false; flags = null; }

    if (!hasGetSkills && !hasGetFlags)
    {
        if (typeof raw == "table")
        {
            if ("riderSelfWeight" in raw && raw.riderSelfWeight != null)
                return raw.riderSelfWeight.tointeger();
            if ("actor" in raw && raw.actor != null)
                return this.getRiderSelfWeight(raw.actor);
            if ("coffinItem" in raw && raw.coffinItem != null)
                return this.getCoffinRiderSelfWeight(raw.coffinItem);
            if ("coffinProto" in raw && raw.coffinProto != null && raw.coffinProto != "")
                return this.getCoffinRiderSelfWeight(raw.coffinProto, ("coffinOrigin" in raw && raw.coffinOrigin != null) ? raw.coffinOrigin : "");
            if ("isSpectral" in raw && raw.isSpectral == true)
                return 0;
        }
        try
        {
            if (("isCoffin" in S && S.isCoffin(raw)) || ("Coffins" in M && M.Coffins != null && M.Coffins.isMountableCoffinItem(raw)))
                return this.getCoffinRiderSelfWeight(raw);
        }
        catch (eCof) {}
        return 4;
    }

    local bg = null;
    try { bg = raw.getBackground(); } catch (eBg) { bg = null; }
    local bgID = "";
    local paleBranch = "";
    local bgIsSkeleton = false;
    local bgIsGhost = false;
    local bgSoulClass = "";
    if (bg != null)
    {
        try { if (bg.getID() != null) bgID = "" + bg.getID(); } catch (eB0) {}
        try { if (bg.m.PaleBranch != null) paleBranch = "" + bg.m.PaleBranch; } catch (eB1) {}
        try { if (bg.m.PaleSkeleton == true) bgIsSkeleton = true; } catch (eB2) {}
        try { if (bg.m.PaleGhost == true) bgIsGhost = true; } catch (eB3) {}
        try { if (bg.m.PaleSoulClass != null) bgSoulClass = "" + bg.m.PaleSoulClass; } catch (eB4) {}
    }

    local paleUnit = "";
    local paleSoulbound = bgSoulClass;
    local paleUndeadKind = "";
    if (flags != null)
    {
        try { if (flags.has("PaleUnit") && flags.get("PaleUnit") != null) paleUnit = "" + flags.get("PaleUnit"); } catch (eF0) {}
        try
        {
            if (flags.has("PaleSoulbound") && flags.get("PaleSoulbound") != null && typeof flags.get("PaleSoulbound") == "string")
                paleSoulbound = "" + flags.get("PaleSoulbound");
        }
        catch (eF1) {}
        try { if (flags.has("PaleUndeadKind") && flags.get("PaleUndeadKind") != null) paleUndeadKind = "" + flags.get("PaleUndeadKind"); } catch (eF2) {}
    }

    local clsName = "";
    try { if (raw.ClassName != null) clsName = "" + raw.ClassName; } catch (eCls) { clsName = ""; }

    // 1. Pure Spectral = 0
    local isGhost = false;
    try { if (skills != null && M.isGhostRider(raw)) isGhost = true; } catch (eGh) {}
    if (isGhost || bgIsGhost || paleUndeadKind == "ghost" || paleUnit == "ghost" || paleBranch == "spectral_knight"
        || (skills != null && (skills.hasSkill("racial.pale_ghost") || skills.hasSkill("racial.ghost")))
        || (flags != null && (flags.has("ghost") || flags.has("PaleGhost")))
        || clsName == "ghost" || clsName == "ghost_knight" || clsName == "rf_banshee" || clsName == "rf_hollenhund"
        || clsName.find("bgp_undead_ghost") == 0 || clsName.find("bgp_pet_ghost") == 0
        || clsName.find("bgp_undead_rf_banshee") == 0 || clsName.find("bgp_pet_rf_banshee") == 0)
    {
        return 0;
    }

    // 2. Colossal Zombie (corpse_colossus) & Flesh Golem = 6
    if (paleUnit == "corpse_colossus" || paleBranch == "corpse_colossus" || bgID == "background.pale_corpse_colossus"
        || (skills != null && skills.hasSkill("racial.flesh_golem"))
        || (flags != null && flags.has("flesh_golem"))
        || clsName.find("flesh_golem") != null || paleUnit.find("flesh_golem") != null)
    {
        return 6;
    }

    // 3. Orc, Zombie Orc, Northern Draugr & Heavy Bloated Zombie = 5
    if ((flags != null && (flags.has("orc") || flags.has("rf_draugr") || flags.has("draugr")))
        || (skills != null && (skills.hasSkill("racial.rf_orc") || skills.hasSkill("racial.orc") || skills.hasSkill("racial.orc_shaman") || skills.hasSkill("racial.rf_draugr")))
        || paleSoulbound == "barrow" || bgID == "background.pale_sb_barrow"
        || paleUnit == "bloated_zombie" || paleUnit == "bloated_corpse" || paleUnit == "dread_corpse_lord"
        || paleBranch == "bloated_corpse" || paleBranch == "bloated_zombie" || paleBranch == "dread_corpse_lord"
        || bgID == "background.pale_bloated_corpse" || bgID == "background.pale_dread_corpse_lord"
        || clsName.find("orc_") == 0 || clsName.find("_orc") != null || clsName.find("rf_draugr") != null)
    {
        return 5;
    }

    // 4. Goblin (incl. Undead Goblin) = 3
    if ((flags != null && flags.has("goblin"))
        || (skills != null && (skills.hasSkill("racial.goblin") || skills.hasSkill("racial.rf_goblin") || skills.hasSkill("racial.goblin_ambusher")
            || skills.hasSkill("racial.goblin_shaman") || skills.hasSkill("racial.rf_goblin_wolfrider")))
        || clsName.find("goblin_") == 0 || clsName.find("_goblin") != null || paleUnit.find("goblin") != null)
    {
        return 3;
    }

    // 5. Pure Skeleton, Mummy, Lich King & Ascended Lich King Mentor = 3 (unascended living Mentor stays human 4!)
    local isMentorActor = (bgID == "background.pale_necromancer");
    try
    {
        if (!isMentorActor && ((skills != null && M.isMentor(raw)) || ("isChief" in S && S.isChief(raw))))
            isMentorActor = true;
    }
    catch (eMt) {}
    if (isMentorActor)
    {
        local asc = ("isAscended" in S && S.isAscended())
            || (flags != null && flags.has("PaleAscended") && flags.get("PaleAscended") != false && flags.get("PaleAscended") != 0);
        return asc ? 3 : 4;
    }

    local isMainGuardOrLich = false;
    try
    {
        if ("mainPet" in S && S.mainPet() != null && "isDeployed" in S && S.isDeployed(S.mainPet(), raw))
            isMainGuardOrLich = true;
        else if (skills != null && skills.hasSkill("effects.pale_dead_command") && !raw.isPlayerControlled())
            isMainGuardOrLich = true;
    }
    catch (eMp) {}

    if (isMainGuardOrLich || bgIsSkeleton
        || (skills != null && skills.hasSkill("racial.skeleton"))
        || (flags != null && (flags.has("skeleton") || flags.has("isChampionMummy") || flags.has("isChampionMummy_confirmed")
            || flags.has("PaleMummyOrigin") || flags.has("PaleLich") || flags.has("PaleLichArt") || flags.has("PaleIsLich") || flags.has("BGP_Guard")))
        || paleUndeadKind == "skeleton" || paleUndeadKind == "archer"
        || paleSoulbound == "legion" || paleSoulbound == "hex" || bgID == "background.pale_sb_legion" || bgID == "background.pale_sb_hex"
        || paleUnit == "skeleton" || paleUnit == "skeleton_archer" || paleUnit == "archer" || paleUnit == "lich" || paleUnit == "lich_king"
        || paleUnit == "skeleton_king" || paleUnit == "grave_guard" || paleUnit.find("mummy") != null
        || (paleUnit != "" && "TierBranches" in S && (paleUnit in S.TierBranches) && S.TierBranches[paleUnit].Skeleton == true)
        || clsName.find("skeleton") != null || clsName.find("mummy") != null)
    {
        return 3;
    }

    // 6. Human, Regular Flesh Zombie, Vampire & Default = 4 (3rd-party fallback clamp(BaseProperties.Reach + 2, 3, 6))
    if ((flags != null && (flags.has("human") || flags.has("zombie_minion") || flags.has("vampire") || flags.has("PalePermanentUndead")))
        || (skills != null && (skills.hasSkill("racial.vampire") || skills.hasSkill("racial.zombie")))
        || paleUndeadKind == "zombie" || paleSoulbound == "knight" || paleSoulbound == "blood"
        || (!_identifyBeast && bg != null) || clsName == "player" || clsName.find("zombie") != null || clsName.find("vampire") != null)
    {
        return 4;
    }

    if (_identifyBeast) return -1;
    local reach = null;
    try { reach = raw.getBaseProperties().Reach; } catch (eRc) { reach = null; }
    if (reach == null || reach <= 0)
        return 4;
    return ::Math.max(3, ::Math.min(6, (reach + 2).tointeger()));
};

// Base Hover Weight W (#119 Rule A + #139 Addendum 3 — single source of truth shared with crash-fall Full = 24 + W * 2 and Plan B):
//   Excludes wing-injury +5 and giant_bat night -3!
//   Solo flyer:  W = SizeValue + SelfWeight (3, 5, 7, 9, Flamewing Boss 11, Gargoyle 5 + 14 = 19)
//   Flying rider: W = MountSizeValue + MountSelfWeight + F.getRiderSelfWeight(actor) + floor((M.getLoadWeight(actor) + SaddleWeight) * 0.15)
F.getBaseHoverWeight <- function( _actor, _mountID = null, _armorID = null )
{
    local info = this.parseActorOrPreviewArg(_actor);
    local actor = info.Actor;
    if (_mountID != null || (actor != null && this.isFlyingRider(actor)))
    {
        local mState = actor != null ? M.getState(actor) : null;
        local mid = _mountID != null ? _mountID : (mState != null ? mState.Mount.ID : "");
        local aid = _armorID != null ? _armorID : (mState != null && mState.Record.ArmorVal > 0 ? mState.Record.Armor : "");
        local sizeVal = this.getMountSizeValue(mid);
        local mountSelfW = (mid in M.Mounts && "SelfWeight" in M.Mounts[mid]) ? M.Mounts[mid].SelfWeight : 0;
        local riderSelfW = ("RiderSelfWeight" in info && info.RiderSelfWeight != null) ? info.RiderSelfWeight : this.getRiderSelfWeight(_actor);
        local load = info.LoadWeight;
        local saddle = this.getSaddleWeight(aid);
        return ::Math.max(0, sizeVal + mountSelfW + riderSelfW + M.floor((load + saddle) * 0.15).tointeger());
    }
    local sizeVal = actor != null ? this.getSizeValue(actor) : 5;
    local selfW = actor != null ? this.getSelfWeight(actor) : 0;
    return ::Math.max(0, sizeVal + selfW);
};

// V4.0 HoverFatigue (§2.4):
//   W + (wingInjured ? 5 : 0) [-3 at night for giant_bat, min 0]
F.getHoverFatigue <- function( _actor, _mountID = null, _armorID = null, _wingInjured = null, _isNight = null )
{
    local info = this.parseActorOrPreviewArg(_actor);
    local actor = info.Actor;
    local wingPen = (_wingInjured != null ? _wingInjured : (actor != null && this.hasWingInjury(actor))) ? 5 : 0;
    local baseW = this.getBaseHoverWeight(_actor, _mountID, _armorID);

    local famID = "";
    if (_mountID != null || (actor != null && this.isFlyingRider(actor)))
    {
        local mState = actor != null ? M.getState(actor) : null;
        local mid = _mountID != null ? _mountID : (mState != null ? mState.Mount.ID : "");
        famID = (mid in M.Mounts) ? M.Mounts[mid].Family : "";
    }
    else
    {
        famID = actor != null ? this.getFlyerFamilyID(actor) : "";
    }

    local cost = baseW + wingPen;
    if (famID!="" && actor!=null && actor.getSkills().hasSkill("trait.pale_vertigo")
        && (this.isFlyingRider(actor) || (_mountID!=null && this.isFlyingMount(_mountID)))) ++cost;
    local night = _isNight != null ? _isNight : this.isNightBattle();
    if (famID == "giant_bat" && night) cost -= 3;
    if (night && actor != null && (this.isFlyingRider(actor) || _mountID != null && this.isFlyingMount(_mountID))
        && "FH" in S && "hasAdvisor" in S.FH && S.FH.hasAdvisor() && actor.getFaction() == ::Const.Faction.Player)
        cost -= 1;
    local rec=M.Traits.previewRecord(_actor,actor,_mountID);
    if (rec!=null)
    {
        local delta=M.Traits.hoverDelta(rec,night);
        if (delta!=0) return ::Math.max(night?1:2,cost+delta);
    }
    return ::Math.max(0, cost);
};

F.calcHoverFatigue <- function( _actor, _mountID = null, _armorID = null, _wingInjured = null, _isNight = null )
{
    return this.getHoverFatigue(_actor, _mountID, _armorID, _wingInjured, _isNight);
};

// TakeOffFatigue (§2.3):
//   Rider (mount fatigue): 10 + floor((LoadWeight + SaddleWeight) * 0.10)
//   Solo flyer (self fat): Small(3)=12, Medium/Large(5/7)=14, Giant/Colossal/Stone(>=9 or SelfWeight>0)=16
F.getTakeOffFatigue <- function( _actor, _mountID = null, _armorID = null )
{
    local info = this.parseActorOrPreviewArg(_actor);
    local actor = info.Actor;
    if (_mountID != null || (actor != null && this.isFlyingRider(actor)))
    {
        local mState = actor != null ? M.getState(actor) : null;
        local aid = _armorID != null ? _armorID : (mState != null && mState.Record.ArmorVal > 0 ? mState.Record.Armor : "");
        local load = info.LoadWeight;
        local saddle = this.getSaddleWeight(aid);
        return 10 + M.floor((load + saddle) * 0.10).tointeger() + M.Traits.sumStat(M.Traits.previewRecord(_actor,actor,_mountID),"Lift");
    }
    local sz = actor != null ? this.getSizeValue(actor) : 5;
    local sw = actor != null ? this.getSelfWeight(actor) : 0;
    if (sz >= 9 || sw > 0)
        return 16;
    if (sz <= 3)
        return 12;
    return 14;
};

// Remaining full hover turns for a flying rider (`null` for solo flyers since they never exhaust).
F.getHoverTurnsLeft <- function( _actor, _afterMountFatigue = null )
{
    _actor = unwrap(_actor);
    if (_actor == null || this.isSoloFlyer(_actor) || !this.isFlyingRider(_actor))
        return null;
    local mState = M.getState(_actor);
    if (mState == null)
        return 0;
    local curFat = _afterMountFatigue != null ? _afterMountFatigue : mState.MountFat;
    local rem = ::Math.max(0, mState.MountFatMax - curFat);
    local hover = this.getHoverFatigue(_actor);
    if (hover <= 0)
        return 99;
    return M.floor(rem / (hover * 1.0)).tointeger();
};

F.getPostTakeOffHoverTurns <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !this.isFlyingRider(_actor))
        return 0;
    local mState = M.getState(_actor);
    if (mState == null)
        return 0;
    local afterTakeOff = mState.MountFat + this.getTakeOffFatigue(_actor);
    if (afterTakeOff > mState.MountFatMax)
        return 0;
    local turns = this.getHoverTurnsLeft(_actor, afterTakeOff);
    return turns == null ? 0 : turns;
};

// Camp preparation & item tooltip preview: battle-start airborne hover turns from 0 mount fatigue (§7.7.3 ④).
F.getOpenBattleHoverTurns <- function( _actor, _mountID = null, _armorID = null, _isSpectral = false, _isChamp = null )
{
    local info = this.parseActorOrPreviewArg(_actor);
    local actor = info.Actor;
    local record = M.Traits.previewRecord(_actor,actor,_mountID);
    local mid = _mountID != null ? _mountID : (record != null ? record.Mount : "");
    if (mid == "" || !this.isFlyingMount(mid))
        return 0;
    local aid = _armorID != null ? _armorID : (record != null && record.ArmorVal > 0 ? record.Armor : "");
    local load = info.LoadWeight;
    local isChamp = _isChamp != null ? (_isChamp == true) : (record != null ? M.isChampRecord(record) : false);
    local fatMax = M.calcMountFatigueMax(mid, aid, load, _isSpectral || info.IsSpectral, isChamp,record);
    local wingInj = record != null ? this.isRecordWingInjured(record) : false;
    local hoverArg = (_isSpectral && actor == null && typeof _actor != "table")
        ? { loadWeight = load, isSpectral = true, riderSelfWeight = 0 }
        : _actor;
    local hover = this.getHoverFatigue(hoverArg, mid, aid, wingInj, false);
    if (hover <= 0)
        return 99;
    return M.floor(fatMax / (hover * 1.0)).tointeger();
};

// ───────────────────────── Stance Locks & Block Reasons ─────────────────────────
F.getRound <- function()
{
    return ("Time" in ::getroottable() && ::Time != null) ? ::Time.getRound() : 1;
};

F.getStanceCooldownLeft <- function( _actor )
{
    local st = this.getState(_actor);
    if (st == null)
        return 0;
    return ::Math.max(0, st.StanceCooldownUntil - this.getRound());
};

F.getLandLockTurnsLeft <- function( _actor )
{
    local st = this.getState(_actor);
    if (st == null || st.TakeOffRound == null)
        return 0;
    return ::Math.max(0, (st.TakeOffRound + 2) - this.getRound());
};

F.canDiveChargeThisTurn <- function( _actor )
{
    if (!this.isAirborne(_actor))
        return false;
    if ("isArenaChargeLocked" in M && M.isArenaChargeLocked())
        return false;
    local st = this.getState(_actor);
    if (st == null)
        return false;
    return st.TakeOffRound == null || st.TakeOffRound < this.getRound();
};

F.countGroundAdjacentEnemies <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isPlacedOnMap())
        return 0;
    local myTile = _actor.getTile();
    local cnt = 0;
    for (local dir = 0; dir < 6; ++dir)
    {
        if (!myTile.hasNextTile(dir))
            continue;
        local t = myTile.getNextTile(dir);
        if (!t.IsOccupiedByActor || ::Math.abs(t.Level - myTile.Level) > 1)
            continue;
        local e = t.getEntity();
        if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isAlliedWith(_actor) || this.isAirborne(e))
            continue;
        ++cnt;
    }
    return cnt;
};

F.countGroundAdjacentZoCEnemies <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isPlacedOnMap())
        return 0;
    local myTile = _actor.getTile();
    local cnt = 0;
    for (local dir = 0; dir < 6; ++dir)
    {
        if (!myTile.hasNextTile(dir))
            continue;
        local t = myTile.getNextTile(dir);
        if (!t.IsOccupiedByActor || ::Math.abs(t.Level - myTile.Level) > 1)
            continue;
        local e = t.getEntity();
        if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || e.isAlliedWith(_actor) || this.isAirborne(e))
            continue;
        if (e.hasZoneOfControl() && e.getMoraleState() != ::Const.MoraleState.Fleeing && !e.getCurrentProperties().IsStunned)
            ++cnt;
    }
    return cnt;
};

F.countAirAdjacentEnemies <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isPlacedOnMap())
        return 0;
    local myTile = _actor.getTile();
    local cnt = 0;
    for (local dir = 0; dir < 6; ++dir)
    {
        if (!myTile.hasNextTile(dir))
            continue;
        local t = myTile.getNextTile(dir);
        if (!t.IsOccupiedByActor)
            continue;
        local e = t.getEntity();
        if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isAlliedWith(_actor) || !this.isAirborne(e))
            continue;
        ++cnt;
    }
    return cnt;
};

F.getTakeOffBlock <- function( _actor )
{
    if (_actor!=null && !::MSU.isNull(_actor) && _actor.getFlags().has("FH_FirstRoundGround") && this.getRound()<=1) return "锁链困住了飞龙，首回合无法起飞。";
    _actor = unwrap(_actor);
    if (!this.isEnabled())
        return "飞行系统未启用";
    if (_actor == null || !this.isFlyer(_actor))
        return "并非飞行单位";
    if (this.isAirborne(_actor))
        return "已在空中";
    local st = this.getState(_actor);
    if (st != null && st.PermanentGrounded)
        return "双翼折断，本场战斗无法再次起飞";
    if (this.hasWingInjury(_actor))
        return "翼伤恢复前无法再次起飞";
    local p = _actor.getCurrentProperties();
    if (p.IsRooted)
        return "被定身或套网时无法起飞";
    if (p.IsStunned)
        return "击晕时无法起飞";
    local cd = this.getStanceCooldownLeft(_actor);
    if (cd > 0)
        return "姿态切换冷却中（还剩 " + cd + " 回合）";
    if (this.countGroundAdjacentZoCEnemies(_actor) >= 3)
        return "被 3 名以上地面敌军围堵，无法起飞";
    if (this.isFlyingRider(_actor))
    {
        local mState = M.getState(_actor);
        if (mState == null || ("Overweight" in mState && mState.Overweight))
            return "护甲超重，无法起飞";
        local cost = this.getTakeOffFatigue(_actor);
        if (mState.MountFat + cost > mState.MountFatMax)
            return "坐骑疲劳不足，无法起飞";
    }
    else
    {
        local cost = this.getTakeOffFatigue(_actor);
        if (_actor.getFatigue() + cost > _actor.getFatigueMax())
            return "疲劳不足，无法起飞";
    }
    if (_actor.isPlacedOnMap() && !this.canHoverAt(_actor.getTile(), _actor))
        return "当前位置无法升空";
    return null;
};

F.getLandBlock <- function( _actor )
{
    _actor = unwrap(_actor);
    if (!this.isEnabled() || _actor == null || !this.isAirborne(_actor))
        return "当前不在空中";
    local landLock = this.getLandLockTurnsLeft(_actor);
    if (landLock > 0)
        return "刚起飞，还需 " + landLock + " 回合才能主动落地";
    local cd = this.getStanceCooldownLeft(_actor);
    if (cd > 0)
        return "姿态切换冷却中（还剩 " + cd + " 回合）";
    return null;
};

F.getStanceLockState <- function( _actor )
{
    _actor = unwrap(_actor);
    local aloft = this.isAirborne(_actor);
    local wingInj = this.hasWingInjury(_actor);
    local cdLeft = this.getStanceCooldownLeft(_actor);
    local landLeft = aloft ? this.getLandLockTurnsLeft(_actor) : 0;
    local block = aloft ? this.getLandBlock(_actor) : this.getTakeOffBlock(_actor);
    local lockText = "";
    if (aloft && landLeft > 0)
        lockText = "刚起飞，还需 " + landLeft + " 回合才能主动落地";
    else if (!aloft && wingInj)
        lockText = "翼伤恢复前无法再次起飞";
    else if (cdLeft > 0)
        lockText = "姿态切换冷却中（还剩 " + cdLeft + " 回合）";

    return {
        Stance = aloft ? "airborne" : "grounded",
        WingInjured = wingInj,
        CooldownLeft = cdLeft,
        LandLockLeft = landLeft,
        CanTakeOff = !aloft && block == null,
        CanLand = aloft && block == null,
        CanDive = aloft && this.canDiveChargeThisTurn(_actor),
        BlockReason = block,
        LockText = lockText
    };
};

// ───────────────────────── Grid, Movement, Fly-Over & Pass-Under ─────────────────────────
F.isOuterMapBorderImpassable <- function( _tile )
{
    if (_tile == null || _tile.Type != ::Const.Tactical.TerrainType.Impassable)
        return false;
    try
    {
        local mapSize = ::Tactical.getMapSize();
        local sc = _tile.SquareCoords;
        if (sc.X <= 0 || sc.Y <= 0 || sc.X >= mapSize.X - 1 || sc.Y >= mapSize.Y - 1)
            return true;
    }
    catch (e) {}
    return false;
};

// Destination hover rule (§2.1.1): must be a real walkable ground tile (`!Impassable`) and unoccupied
// (or occupied by `_ignoreActor` when checking current tile for takeoff/hover).
F.canHoverAt <- function( _tile, _ignoreActor = null )
{
    if (_tile == null || _tile.Type == ::Const.Tactical.TerrainType.Impassable)
        return false;
    if (_tile.IsEmpty)
        return true;
    if (_ignoreActor != null && _tile.IsOccupiedByActor)
    {
        local occ = _tile.getEntity();
        local ign = unwrap(_ignoreActor);
        if (occ != null && ign != null && occ.getID() == ign.getID())
            return true;
    }
    return false;
};

// Midpoint fly-through rule (§2.1.1): can cross trees, rocks, fences, walls, water, and ground/allied units;
// CANNOT cross outer map border impassable ring, and physical air transit cannot cross hostile airborne units.
F.canFlyThrough <- function( _tile, _actor = null, _allowHostileAirborne = false )
{
    if (_tile == null || this.isOuterMapBorderImpassable(_tile))
        return false;
    if (!_allowHostileAirborne && _actor != null && _tile.IsOccupiedByActor)
    {
        local occ = _tile.getEntity();
        local me = unwrap(_actor);
        if (occ != null && !::MSU.isNull(occ) && occ.isAlive() && me != null && !occ.isAlliedWith(me) && this.isAirborne(occ))
            return false;
    }
    return true;
};

F.traceFlyOverPath <- function( _originTile, _destTile, _actor = null )
{
    if (_originTile == null || _destTile == null || _originTile.ID == _destTile.ID)
        return null;
    local dist = _originTile.getDistanceTo(_destTile);
    if (dist < 1 || dist > 4 || !this.canHoverAt(_destTile))
        return null;

    // Must lie along one of the 6 straight hex directions.
    for (local dir = 0; dir < 6; ++dir)
    {
        local cur = _originTile;
        local path = [];
        local ok = true;
        for (local step = 1; step <= dist; ++step)
        {
            if (!cur.hasNextTile(dir))
            {
                ok = false;
                break;
            }
            cur = cur.getNextTile(dir);
            if (step < dist && !this.canFlyThrough(cur, _actor, false))
            {
                ok = false;
                break;
            }
            path.push(cur);
        }
        if (ok && cur.ID == _destTile.ID)
            return path;
    }
    return null;
};

// Exact airborne step cost for `dist` tiles (2 AP/tile with light-cavalry first 2 steps -1 AP refund; 3 Fat/tile).
F.LightRefundStepCap <- 2;
F.getFlyOverCost <- function( _actor, _dist )
{
    _actor = unwrap(_actor);
    local d = ::Math.max(1, _dist);
    local ap = d * 2;
    if (_actor != null && this.isFlyingRider(_actor) && M.isLight(_actor))
    {
        local mState = M.getState(_actor);
        local moved = (mState != null && mState.Turn != null && typeof mState.Turn.Steps == "array") ? mState.Turn.Steps.len() : 0;
        local refundSteps = ::Math.max(0, ::Math.min(d, this.LightRefundStepCap - moved));
        ap = ::Math.max(d, ap - refundSteps);
    }
    local fatTotal = d * 3;
    local isRider = _actor != null && this.isFlyingRider(_actor);
    return {
        AP = ap,
        RiderFatigue = isRider ? 0 : fatTotal,
        MountFatigue = isRider ? fatTotal : 0
    };
};

// Trigger air-to-air disengagement AoOs when an airborne actor leaves `_fromTile` (respects BaseImmuneToZoC).
F.triggerAirborneLeaveAoO <- function( _actor, _fromTile )
{
    _actor = unwrap(_actor);
    if (_actor == null || _fromTile == null || !_actor.isAlive() || !this.isAirborne(_actor))
        return true;
    local st = this.getState(_actor);
    if (st != null && st.BaseImmuneToZoC)
        return true;
    if (_actor.getSkills().hasSkill("perk.rf_ghostlike"))
    {
        // Let Reforged ghostlike only bypass if actor naturally qualifies; otherwise check adjacent airborne hostiles.
    }
    for (local dir = 0; dir < 6; ++dir)
    {
        if (!_fromTile.hasNextTile(dir))
            continue;
        local t = _fromTile.getNextTile(dir);
        if (!t.IsOccupiedByActor)
            continue;
        local e = t.getEntity();
        if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isAlliedWith(_actor) || !this.isAirborne(e))
            continue;
        if (!e.hasZoneOfControl() || e.getSkills().hasSkill(this.RiderStunnedAloftID))
            continue;
        local aoo = e.getSkills().getAttackOfOpportunity();
        if (aoo != null)
        {
            aoo.useForFree(_fromTile);
            if (!_actor.isAlive() || !_actor.isPlacedOnMap() || !this.isAirborne(_actor)
                || _actor.getCurrentProperties().IsRooted || _actor.getCurrentProperties().IsStunned)
                return false;
        }
    }
    return true;
};

// Trigger ground-to-ground disengagement AoOs (at most `_maxHits`, or all if `_maxHits <= 0`).
F.triggerGroundLeaveAoO <- function( _actor, _fromTile, _maxHits = 0 )
{
    _actor = unwrap(_actor);
    if (_actor == null || _fromTile == null || !_actor.isAlive())
        return true;
    if (_actor.getCurrentProperties().IsImmuneToZoneOfControl)
        return true;

    local hits = 0;
    for (local dir = 0; dir < 6; ++dir)
    {
        if (_maxHits > 0 && hits >= _maxHits)
            break;
        if (!_fromTile.hasNextTile(dir))
            continue;
        local t = _fromTile.getNextTile(dir);
        if (!t.IsOccupiedByActor || ::Math.abs(t.Level - _fromTile.Level) > 1)
            continue;
        local e = t.getEntity();
        if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isAlliedWith(_actor) || this.isAirborne(e))
            continue;
        if (!e.hasZoneOfControl())
            continue;
        local aoo = e.getSkills().getAttackOfOpportunity();
        if (aoo != null)
        {
            ++hits;
            aoo.useForFree(_fromTile);
            if (!_actor.isAlive() || !_actor.isPlacedOnMap() || !this.isFlyer(_actor) && _maxHits == 1
                || _actor.getCurrentProperties().IsRooted || _actor.getCurrentProperties().IsStunned)
                return false;
        }
    }
    return _actor.isAlive() && _actor.isPlacedOnMap() && !_actor.getCurrentProperties().IsRooted && !_actor.getCurrentProperties().IsStunned;
};

// Unified airborne obstacle-traversal executor (§2.1.1 & §2.9.5 ②).
F.executeFlyOver <- function( _actor, _destTile, _payCost = true )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isAlive() || !_actor.isPlacedOnMap() || !this.isAirborne(_actor))
        return false;
    local p = _actor.getCurrentProperties();
    if (p.IsRooted || p.IsStunned)
        return false;

    local origin = _actor.getTile();
    local path = this.traceFlyOverPath(origin, _destTile, _actor);
    if (path == null)
        return false;

    local cost = this.getFlyOverCost(_actor, path.len());
    if (_payCost)
    {
        if (_actor.getActionPoints() < cost.AP)
            return false;
        if (cost.RiderFatigue > 0 && _actor.getFatigue() + cost.RiderFatigue > _actor.getFatigueMax())
            return false;
        if (cost.MountFatigue > 0)
        {
            local mState = M.getState(_actor);
            if (mState == null || mState.MountFat + cost.MountFatigue > mState.MountFatMax)
                return false;
        }
        _actor.setActionPoints(::Math.max(0, _actor.getActionPoints() - cost.AP));
        if (cost.RiderFatigue > 0)
            _actor.setFatigue(::Math.min(_actor.getFatigueMax(), _actor.getFatigue() + cost.RiderFatigue));
        if (cost.MountFatigue > 0)
            M.addMountFatigue(_actor, cost.MountFatigue);
    }

    // Air-to-air ZoC disengagement check on leaving origin tile.
    if (!this.triggerAirborneLeaveAoO(_actor, origin))
        return false;

    // Record steps in mState.Turn.Steps array and sync Counted/Refunded/Moved so M.onMoved will not double-refund AP.
    if (this.isFlyingRider(_actor))
    {
        local mState = M.getState(_actor);
        if (mState != null && mState.Turn != null)
        {
            for (local s = 0; s < path.len(); ++s)
                mState.Turn.Steps.push({ AP = 2, MountFat = 3 });
            mState.Turn.Counted = mState.Turn.Steps.len();
            if (M.isLight(_actor))
                mState.Turn.Refunded = ::Math.min(this.LightRefundStepCap, mState.Turn.Steps.len());
            mState.Turn.Moved = true;
            mState.Turn.OwnTile = _destTile;
        }
    }

    // Backfill movement steps inside actor.onMovementFinish / onMovementStart during teleport (§2.9.5 ②).
    this.restoreBushTile(origin);
    this.FlyPath = { ActorID = _actor.getID(), OriginTile = origin, Tiles = path, SkipMountStepFatigue = true };
    ::Tactical.getNavigator().teleport(_actor, _destTile, function( _entity, _tag ) {
        if ("Flight" in ::PaleSovereign)
        {
            ::PaleSovereign.Flight.syncTileOccupationAndBush(_entity);
            ::PaleSovereign.Flight.refreshAirborneVisibilityFor(_entity);
        }
    }, null, false, 2.5);

    this.fire("fly_over", { Actor = _actor, FromTile = origin, ToTile = _destTile, Path = path });
    return true;
};

F.hasAdjacentAirborneUnit <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isPlacedOnMap() || !this.anyAirborne())
        return false;
    local origin = _actor.getTile();
    for (local dir = 0; dir < 6; ++dir)
    {
        if (!origin.hasNextTile(dir))
            continue;
        local t = origin.getNextTile(dir);
        if (t.IsOccupiedByActor && this.isAirborne(t.getEntity()))
            return true;
    }
    return false;
};

// Plan ground unit passing beneath 1–2 consecutive airborne units in a straight hex line (§2.1.2).
F.getPassUnderPlan <- function( _actor, _targetTile )
{
    local invalid = function( _reason ) {
        return { Valid = false, DestTile = null, PassedActors = [], Path = [], AP = 0, Fatigue = 0, MountFatigue = 0, BlockReason = _reason };
    };
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isPlacedOnMap() || _targetTile == null || this.isAirborne(_actor))
        return invalid("不可使用");
    local p = _actor.getCurrentProperties();
    if (p.IsRooted || p.IsStunned)
        return invalid("定身或击晕时不可穿行");

    local origin = _actor.getTile();
    local chosenDir = -1;
    local explicitDest = null;

    // Determine straight hex direction toward _targetTile (distance 1 airborne tile OR distance 2-3 empty landing tile).
    for (local dir = 0; dir < 6; ++dir)
    {
        local cur = origin;
        for (local step = 1; step <= 3; ++step)
        {
            if (!cur.hasNextTile(dir))
                break;
            cur = cur.getNextTile(dir);
            if (cur.ID == _targetTile.ID)
            {
                chosenDir = dir;
                if (step >= 2 && !_targetTile.IsOccupiedByActor)
                    explicitDest = _targetTile;
                break;
            }
        }
        if (chosenDir != -1)
            break;
    }
    if (chosenDir == -1)
        return invalid("须沿直线方向穿行");

    local maxLevels = 1;
    try { maxLevels = _actor.m.MaxTraversibleLevels; } catch (e) { maxLevels = 1; }

    local cur = origin;
    local prev = origin;
    local path = [];
    local stepCosts = [];
    local passed = [];
    local totalAP = 0;
    local totalFat = 0;
    local totalMountFat = 0;
    local destTile = null;
    local isMountedGround = M.isMounted(_actor);
    local mState = isMountedGround ? M.getState(_actor) : null;
    local simSteps = (mState != null && mState.Turn != null && typeof mState.Turn.Steps == "array") ? mState.Turn.Steps.len() : 0;

    for (local step = 1; step <= 3; ++step)
    {
        if (!cur.hasNextTile(chosenDir))
            break;
        cur = cur.getNextTile(chosenDir);
        if (cur.Type == ::Const.Tactical.TerrainType.Impassable)
            return invalid("对侧地形不可通行");
        if (::Math.abs(cur.Level - prev.Level) > maxLevels)
            return invalid("地形高差过大");

        local rawStepAP = ::Math.max(1, ::Math.round((_actor.m.ActionPointCosts[cur.Type] + p.MovementAPCostAdditional) * p.MovementAPCostMult
            + (cur.Level != prev.Level ? _actor.m.LevelActionPointCost : 0)).tointeger());
        local stepAP = rawStepAP;
        if (isMountedGround && M.isLight(_actor) && simSteps < this.LightRefundStepCap)
            stepAP = ::Math.max(1, stepAP - 1);
        ++simSteps;

        local stepFat = 0;
        local stepMountFat = 0;
        if (isMountedGround && mState != null && "calcStepMountFatigue" in M)
        {
            stepMountFat = M.calcStepMountFatigue(_actor, cur, cur.Level - prev.Level);
        }
        else
        {
            stepFat = ::Math.max(0, ::Math.round((_actor.m.FatigueCosts[cur.Type] + p.MovementFatigueCostAdditional) * p.MovementFatigueCostMult
                + (cur.Level != prev.Level ? _actor.m.LevelFatigueCost : 0)).tointeger());
        }

        totalAP += stepAP;
        totalFat += stepFat;
        totalMountFat += stepMountFat;
        path.push(cur);
        stepCosts.push({ AP = rawStepAP, MountFat = stepMountFat });
        prev = cur;

        if (cur.IsOccupiedByActor)
        {
            local occ = cur.getEntity();
            if (!this.isAirborne(occ) || step >= 3 || (explicitDest != null && cur.ID == explicitDest.ID))
                return invalid("途经格被地面单位占据");
            passed.push(occ);
            continue;
        }

        if (cur.IsEmpty)
        {
            if (passed.len() == 0)
                return invalid("须穿过相邻空中单位下方");
            if (explicitDest != null && cur.ID != explicitDest.ID)
                return invalid("目标格不是穿行后的首个地面空格");
            destTile = cur;
            break;
        }
        return invalid("对侧目标格被阻挡");
    }

    if (destTile == null || passed.len() < 1 || passed.len() > 2)
        return invalid("空中单位后方无可达空格");

    return {
        Valid = true,
        DestTile = destTile,
        PassedActors = passed,
        Path = path,
        StepCosts = stepCosts,
        AP = totalAP,
        Fatigue = totalFat,
        MountFatigue = totalMountFat,
        BlockReason = null
    };
};

F.executePassUnder <- function( _actor, _plan, _payCost = true )
{
    _actor = unwrap(_actor);
    if (_actor == null || _plan == null || !_plan.Valid || !_actor.isAlive() || !_actor.isPlacedOnMap() || this.isAirborne(_actor))
        return false;

    if (_payCost)
    {
        if (_actor.getActionPoints() < _plan.AP || _actor.getFatigue() + _plan.Fatigue > _actor.getFatigueMax())
            return false;
        if (_plan.MountFatigue > 0)
        {
            local mState = M.getState(_actor);
            if (mState == null || mState.MountFat + _plan.MountFatigue > mState.MountFatMax)
                return false;
        }
        _actor.setActionPoints(::Math.max(0, _actor.getActionPoints() - _plan.AP));
        if (_plan.Fatigue > 0)
            _actor.setFatigue(::Math.min(_actor.getFatigueMax(), _actor.getFatigue() + _plan.Fatigue));
        if (_plan.MountFatigue > 0)
            M.addMountFatigue(_actor, _plan.MountFatigue);
    }

    local origin = _actor.getTile();
    if (!this.triggerGroundLeaveAoO(_actor, origin, 0))
        return false;

    if (M.isMounted(_actor))
    {
        local mState = M.getState(_actor);
        if (mState != null && mState.Turn != null)
        {
            if ("StepCosts" in _plan && _plan.StepCosts != null)
            {
                foreach (sc in _plan.StepCosts)
                    mState.Turn.Steps.push({ AP = sc.AP, MountFat = sc.MountFat });
            }
            else
            {
                for (local s = 0; s < _plan.Path.len(); ++s)
                    mState.Turn.Steps.push({ AP = 2, MountFat = 2 });
            }
            mState.Turn.Counted = mState.Turn.Steps.len();
            if (M.isLight(_actor))
                mState.Turn.Refunded = ::Math.min(this.LightRefundStepCap, mState.Turn.Steps.len());
            mState.Turn.Moved = true;
            mState.Turn.OwnTile = _plan.DestTile;
        }
    }

    this.FlyPath = { ActorID = _actor.getID(), OriginTile = origin, Tiles = _plan.Path, SkipMountStepFatigue = true };
    ::Tactical.getNavigator().teleport(_actor, _plan.DestTile, null, null, false, 2.5);
    return true;
};

// ───────────────────────── Movement Table & Tile/Bush/ZoC Sync ─────────────────────────
F.saveGroundMovementCosts <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return;
    local st = this.ensureState(_actor);
    if (st.SavedGroundMovement == null)
    {
        st.SavedGroundMovement = {
            AP = clone _actor.m.ActionPointCosts,
            Fat = clone _actor.m.FatigueCosts,
            LevelAP = _actor.m.LevelActionPointCost,
            LevelFat = _actor.m.LevelFatigueCost,
            MaxLevels = _actor.m.MaxTraversibleLevels
        };
    }
};

F.applyAirborneMovementCosts <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return;
    this.saveGroundMovementCosts(_actor);
    _actor.m.ActionPointCosts = this.AirborneAPCosts;
    _actor.m.FatigueCosts = this.AirborneFatigueCosts;
    _actor.m.LevelActionPointCost = 0;
    _actor.m.LevelFatigueCost = 0;
    _actor.m.MaxTraversibleLevels = this.AirborneMaxLevels;
};

F.restoreGroundMovementCosts <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return;
    local st = this.getState(_actor);
    if (st != null && st.SavedGroundMovement != null)
    {
        _actor.m.ActionPointCosts = clone st.SavedGroundMovement.AP;
        _actor.m.FatigueCosts = clone st.SavedGroundMovement.Fat;
        _actor.m.LevelActionPointCost = st.SavedGroundMovement.LevelAP;
        _actor.m.LevelFatigueCost = st.SavedGroundMovement.LevelFat;
        _actor.m.MaxTraversibleLevels = st.SavedGroundMovement.MaxLevels;
    }
    if (M.isMounted(_actor))
    {
        local mState = M.getState(_actor);
        if (mState != null && mState.Riding && "applyMovement" in M)
            M.applyMovement(_actor, mState);
    }
};

F.suppressBushOnTile <- function( _tile )
{
    if (_tile == null)
        return;
    if (!(_tile.ID in this.BushTiles))
    {
        if (_tile.IsHidingEntity)
        {
            this.BushTiles[_tile.ID] <- true;
            _tile.IsHidingEntity = false;
        }
    }
    else
    {
        _tile.IsHidingEntity = false;
    }
};

F.restoreBushTile <- function( _tile )
{
    if (_tile == null || !(_tile.ID in this.BushTiles))
        return;
    // Do not restore yet if an airborne unit is still occupying this tile.
    if (_tile.IsOccupiedByActor && this.isAirborne(_tile.getEntity()))
        return;
    local orig = this.BushTiles[_tile.ID];
    delete this.BushTiles[_tile.ID];
    _tile.IsHidingEntity = orig;
};

F.restoreAllBushTiles <- function()
{
    if ("Tactical" in ::getroottable() && ::Tactical != null && ::Tactical.isActive())
    {
        local mapSize = ::Tactical.getMapSize();
        for (local x = 0; x < mapSize.X; ++x)
        {
            for (local y = 0; y < mapSize.Y; ++y)
            {
                local tile = ::Tactical.getTileSquare(x, y);
                if (tile != null && tile.ID in this.BushTiles)
                    tile.IsHidingEntity = this.BushTiles[tile.ID];
            }
        }
    }
    this.BushTiles = {};
};

F.stripGroundTerrainEffects <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return;
    local skills = _actor.getSkills();
    foreach (effID in [
        "terrain.swamp",
        "effects.swamp",
        "effects.smoke",
        "terrain.smoke",
        "effects.miasma",
        "terrain.miasma"
    ])
    {
        if (skills.hasSkill(effID))
            skills.removeByID(effID);
    }
};

// Synchronize Aloft registry, ground ZoC/ZoO isolation (§2.9.5 ①), and bush IsHidingEntity suppression (§2.1.2).
F.syncTileOccupationAndBush <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return;
    local id = _actor.getID();
    local aloft = _actor.isAlive() && _actor.isPlacedOnMap() && this.isAirborne(_actor);
    if (aloft)
        this.Aloft[id] <- true;
    else if (id in this.Aloft)
        delete this.Aloft[id];

    if (!_actor.isPlacedOnMap())
        return;

    local tile = _actor.getTile();
    local faction = _actor.getFaction();
    if (aloft)
    {
        _actor.setZoneOfControl(tile, false);
        try { tile.removeZoneOfOccupation(faction); } catch (e) {}
        this.suppressBushOnTile(tile);
        this.stripGroundTerrainEffects(_actor);
    }
    else
    {
        this.restoreBushTile(tile);
        try { tile.addZoneOfOccupation(faction); } catch (e) {}
        _actor.setZoneOfControl(tile, _actor.hasZoneOfControl());
    }
};

// Refresh cross-obstacle visibility of airborne units for observers within vision radius (§2.1.2 & Probe A).
F.refreshAirborneVisibilityFor <- function( _observerOrFlyer = null )
{
    if (this.InVisibilityRefresh || !this.anyAirborne() || !("Tactical" in ::getroottable()) || ::Tactical == null || !::Tactical.isActive())
        return;
    this.InVisibilityRefresh = true;
    try
    {
        local all = ::Tactical.Entities.getAllInstancesAsArray();
        local activeEntity = null;
        try { activeEntity = ::Tactical.TurnSequenceBar.getActiveEntity(); } catch (e) { activeEntity = null; }

        foreach (flyer in all)
        {
            if (flyer == null || ::MSU.isNull(flyer) || !flyer.isAlive() || !flyer.isPlacedOnMap() || !this.isAirborne(flyer))
                continue;
            local fTile = flyer.getTile();
            this.suppressBushOnTile(fTile);

            foreach (obs in all)
            {
                if (obs == null || ::MSU.isNull(obs) || !obs.isAlive() || !obs.isPlacedOnMap())
                    continue;
                if (_observerOrFlyer != null && obs.getID() != _observerOrFlyer.getID() && flyer.getID() != _observerOrFlyer.getID())
                    continue;
                local vis = obs.getCurrentProperties().getVision();
                if (obs.getTile().getDistanceTo(fTile) <= vis)
                {
                    try { fTile.addVisibilityForFaction(obs.getFaction()); } catch (e) {}
                    if (activeEntity != null && obs.getID() == activeEntity.getID())
                    {
                        try { fTile.addVisibilityForCurrentEntity(); } catch (e) {}
                    }
                    if (!obs.isAlliedWith(flyer) && obs.getAIAgent() != null)
                    {
                        try { obs.getAIAgent().onOpponentSighted(flyer); } catch (e) {}
                    }
                }
            }
        }
    }
    catch (eVis) {}
    this.InVisibilityRefresh = false;
};

// ───────────────────────── Eagle Mark Lifecycle ─────────────────────────
F.clearEagleMarkOfCaster <- function( _caster, _reason = "land" )
{
    _caster = unwrap(_caster);
    if (_caster == null)
        return;
    local st = this.getState(_caster);
    if (st == null || st.MarkedTargetID == null)
        return;

    local oldTargetID = st.MarkedTargetID;
    st.MarkedTargetID = null;

    local target = null;
    try { target = ::Tactical.getEntityByID(oldTargetID); } catch (e) { target = null; }
    if (target != null && !::MSU.isNull(target) && target.isAlive())
    {
        local eff = target.getSkills().getSkillByID(this.EagleMarkedID);
        if (eff != null)
            eff.removeCaster(_caster.getID());
        target.getSkills().update();
        local ctx = { Actor = _caster, Target = target, Removed = true, Reason = _reason, Logged = false };
        this.fire("eagle_mark", ctx);
    }
};

F.applyEagleMark <- function( _caster, _target )
{
    _caster = unwrap(_caster);
    _target = unwrap(_target);
    if (_caster == null || _target == null || !this.isAirborne(_caster) || !_target.isAlive())
        return false;

    this.clearEagleMarkOfCaster(_caster, "retarget");
    local st = this.ensureState(_caster);
    st.MarkedTargetID = _target.getID();

    local eff = _target.getSkills().getSkillByID(this.EagleMarkedID);
    if (eff == null)
    {
        eff = ::new("scripts/skills/effects/pale_eagle_marked_effect");
        eff.addCaster(_caster.getID());
        _target.getSkills().add(eff);
    }
    else
    {
        eff.addCaster(_caster.getID());
    }
    _target.getSkills().update();

    local ctx = { Actor = _caster, Target = _target, Removed = false, Reason = "cast", Logged = false };
    this.fire("eagle_mark", ctx);
    if (!ctx.Logged && !_caster.isHiddenToPlayer() && !_target.isHiddenToPlayer())
        ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_caster) + " 锁定了 " + ::Const.UI.getColorizedEntityName(_target) + "（「巨鹰标记」：远程防御 −10）");
    return true;
};

// ───────────────────────── Skill Provisioning ─────────────────────────
F.grantFlightSkills <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return;
    local skills = _actor.getSkills();
    if (this.isFlyer(_actor))
    {
        foreach (pair in [
            [this.TakeOffID, "scripts/skills/actives/pale_take_off"],
            [this.LandID, "scripts/skills/actives/pale_land"],
            [this.FlyOverID, "scripts/skills/actives/pale_fly_over"]
        ])
        {
            if (!skills.hasSkill(pair[0]))
                skills.add(::new(pair[1]));
        }

        local famID = this.getFlyerFamilyID(_actor);
        if (famID == "raptor" && !skills.hasSkill(this.EagleMarkID))
            skills.add(::new("scripts/skills/actives/pale_eagle_mark"));
        if (famID == "vulture" && !skills.hasSkill(this.ScavengeID))
            skills.add(::new("scripts/skills/actives/pale_vulture_scavenge"));

        if (this.isFlyingRider(_actor))
        {
            local mState = M.getState(_actor);
            local mountID = (mState != null && mState.Mount != null) ? mState.Mount.ID : "";
            if (mountID == "bone_dragon")
            {
                skills.removeByID("actives.pale_mount_wyvern_spit");
                if (!skills.hasSkill("actives.pale_mount_bone_dragon_breath"))
                {
                    try { skills.add(::new("scripts/skills/actives/pale_mount_bone_dragon_breath")); } catch (eBreath) {}
                }
                if (!skills.hasSkill(this.WingBuffetID))
                {
                    try { skills.add(::new("scripts/skills/actives/pale_wing_buffet_takeoff")); } catch (eWB) {}
                }
            }
            else
            {
                skills.removeByID("actives.pale_mount_bone_dragon_breath");
                if (!this.isSoloFlyer(_actor))
                    skills.removeByID(this.WingBuffetID);
                if (famID == "wyvern")
                {
                    if (!skills.hasSkill("actives.pale_mount_wyvern_spit"))
                    {
                        try { skills.add(::new("scripts/skills/actives/pale_mount_wyvern_spit")); } catch (eSpit) {}
                    }
                }
                else
                    skills.removeByID("actives.pale_mount_wyvern_spit");
            }

            if (mountID == "ash_vulture")
            {
                if (!skills.hasSkill("actives.pale_mount_vulture_ember"))
                {
                    try { skills.add(::new("scripts/skills/actives/pale_mount_vulture_ember")); } catch (eEmber) {}
                }
            }
            else
                skills.removeByID("actives.pale_mount_vulture_ember");

            if (mountID == "vampiric_bat_mount")
            {
                if (!skills.hasSkill("actives.pale_mount_bat_shriek"))
                {
                    try { skills.add(::new("scripts/skills/actives/pale_mount_bat_shriek")); } catch (eShriek) {}
                }
            }
            else
                skills.removeByID("actives.pale_mount_bat_shriek");
        }

        if (this.isSoloFlyer(_actor))
        {
            local st = this.ensureState(_actor);
            if (st.SoloKey != "pale_barrow_crows" && !skills.hasSkill(this.BeastChargeID))
                skills.add(::new("scripts/skills/actives/pale_beast_charge"));
            if ((st.WingBuffet || st.SizeClass >= 9) && !skills.hasSkill(this.WingBuffetID))
                skills.add(::new("scripts/skills/actives/pale_wing_buffet_takeoff"));
        }
    }

    // Pass-under is available on all tactical units (auto-hidden unless grounded & adjacent to an airborne unit).
    if (!skills.hasSkill(this.PassUnderID))
        skills.add(::new("scripts/skills/actives/pale_pass_under"));
};

// ───────────────────────── Stance Transitions & Crash-Fall Damage (§2.3, §2.6) ─────────────────────────
F.hasObsidianFallPlate <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return false;
    try
    {
        local body = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Body);
        if (body == null || body == -1)
            return false;
        for (local i = 0; i < 4; ++i)
        {
            local upg = null;
            try { upg = body.getUpgrade(i); } catch (e) { upg = null; }
            if (upg != null && upg.getID() == "armor_upgrade.gargoyle_obsidian_plate")
                return true;
        }
        if (_actor.getSkills().hasSkill("armor_upgrade.gargoyle_obsidian_plate") || _actor.getSkills().hasSkill("effects.gargoyle_obsidian_plate"))
            return true;
    }
    catch (e) {}
    return false;
};

// Unified 100% Full fall damage (§2.6 / #119 Rule A):
//   Both Solo Flyers and Flying Riders use Full = 24 + W * 2 (Half = 12 + W),
//   where W = F.getBaseHoverWeight(_actor) (excluding wing-injury +5 and bat night -3).
F.calcFullFallDamage <- function( _actor, _mountID = null, _armorID = null )
{
    if (_actor == null && _mountID == null)
        return 30;
    local raw=24+this.getBaseHoverWeight(_actor,_mountID,_armorID)*2;
    local rec=M.Traits.previewRecord(_actor,this.parseActorOrPreviewArg(_actor).Actor,_mountID);
    return raw*(100+M.Traits.sumStat(rec,"Fall"))/100;
};

// ───────────────────────── All-Origin Ghost Physical Ward Helpers (#119 Rule C) ─────────────────────────
F.getGhostWardCharges <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return 0;
    try
    {
        local sk = _actor.getSkills().getSkillByID("effects.pale_ghost_ward");
        if (sk == null || sk.isGarbage())
            return 0;
        return ::Math.max(0, sk.m.Charges.tointeger());
    }
    catch (e) {}
    return 0;
};

F.bypassesGhostResistance <- function( _attacker, _id, _hitInfo = null )
{
    if (_id in this.GhostWardBypassSkills || ("NonPhysicalSkills" in M && _id in M.NonPhysicalSkills)) return true;
    return "Elemental" in ::getroottable() && "skillElement" in ::Elemental
        && ::Elemental.skillElement(_attacker, _id, _hitInfo) != null;
};

F.isGhostWardPhysicalHit <- function( _attacker, _skill, _hitInfo )
{
    if (_hitInfo!=null && "FHHit" in _hitInfo) return _hitInfo.FHHit.Physical;
    // A scripted ram can be explicitly physical without a weapon skill.
    // Prefer the rolled type over the weapon's list of possible damage types.
    if (_hitInfo != null)
    {
        if (("PaleNonPhysical" in _hitInfo) && _hitInfo.PaleNonPhysical == true) return false;
        if (("DamageType" in _hitInfo) && _hitInfo.DamageType == ::Const.Damage.DamageType.Burning) return false;
        if ("PaleMountPhysical" in _hitInfo && _hitInfo.PaleMountPhysical == false) return false;
    }
    if (_skill == null)
        return _hitInfo != null && "PaleMountPhysical" in _hitInfo && _hitInfo.PaleMountPhysical == true;
    local isAtk = false;
    try { isAtk = _skill.isAttack() == true; } catch (e0) { isAtk = false; }
    if (!isAtk)
        return false;

    try { if (_skill.m.IsSpell == true) return false; } catch (e1) {}
    try { if (_skill.m.IsMental == true) return false; } catch (e2) {}
    try { if (_skill.m.PaleNonPhysical == true) return false; } catch (e3) {}
    try { if (_skill.m.IsPaleNonPhysical == true) return false; } catch (e5) {}
    try { if (_skill.m.IsMagic == true) return false; } catch (e6) {}
    try { if (_skill.isSpell()) return false; } catch (e7) {}

    local id = "";
    try { id = _skill.getID(); } catch (e4) { id = ""; }
    if (id != "" && this.bypassesGhostResistance(_attacker, id, _hitInfo)) return false;

    local layerRule = this.classifySkill(_skill);
    if (layerRule == "spell_cross_layer" || layerRule == "flask_single_air" || layerRule == "cross_layer_daze")
        return false;

    return true;
};

// Resistance and ward charges are independent. A companion can have only the former.
F.hasGhostResistance <- function( actor, skills )
{
    if (skills.hasSkill("effects.pale_ghost_ward") || skills.hasSkill("racial.pale_ghost")) return true;
    if (!skills.hasSkill("racial.ghost") || skills.hasSkill("racial.alp")) return false;
    local et = actor.getType();
    return !("Alp" in ::Const.EntityType && et == ::Const.EntityType.Alp)
        && !("SkeletonLichMirrorImage" in ::Const.EntityType && et == ::Const.EntityType.SkeletonLichMirrorImage)
        && actor.ClassName != "skeleton_lich_mirror_image";
};

F.isEligibleEnemyGhostForWard <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isAlive())
        return false;
    local isPlayer = false;
    try { isPlayer = _actor.isPlayerControlled() || ::isKindOf(_actor, "player"); } catch (e0) { isPlayer = false; }
    if (isPlayer)
        return false;

    // Exclude AC / NecroPet player-owned companion items (e.g. tamed Hollenhund); wild/enemy Hollenhund has Item == null.
    try
    {
        local petItem = _actor.m.Item;
        if (petItem != null && !::MSU.isNull(petItem))
            return false;
    }
    catch (ePet) {}

    local skills = null;
    try { skills = _actor.getSkills(); } catch (e1) { skills = null; }
    if (skills == null || skills.hasSkill("racial.alp"))
        return false;

    local et = -1;
    try { et = _actor.getType(); } catch (e2) { et = -1; }
    if (("Alp" in ::Const.EntityType) && et == ::Const.EntityType.Alp)
        return false;
    if (("SkeletonLichMirrorImage" in ::Const.EntityType) && et == ::Const.EntityType.SkeletonLichMirrorImage)
        return false;

    local sc = "";
    try { sc = ::IO.scriptFilenameByHash(_actor.ClassNameHash); } catch (e3) { sc = ""; }
    local low = (typeof sc == "string" && sc != "") ? sc.tolower() : "";
    if (low != "" && (low.find("/alp") != null || low == "alp" || low.find("mirror_image") != null))
        return false;

    local cls = "";
    try { if (_actor.ClassName != null) cls = ("" + _actor.ClassName).tolower(); } catch (e4) { cls = ""; }
    local isGhostKnight = (("GhostKnight" in ::Const.EntityType) && et == ::Const.EntityType.GhostKnight)
        || cls == "ghost_knight"
        || (low != "" && (low == "ghost_knight" || low.find("/ghost_knight") != null));

    if (!skills.hasSkill("racial.ghost") && !isGhostKnight)
        return false;
    return true;
};

F.ensureEnemyGhostWard <- function( _actor )
{
    _actor = unwrap(_actor);
    if (!this.isEligibleEnemyGhostForWard(_actor))
        return false;
    local skills = _actor.getSkills();
    if (!skills.hasSkill("effects.pale_ghost_ward"))
    {
        local ward = ::new("scripts/skills/effects/pale_ghost_ward_effect");
        skills.add(ward);
        ward.m.Charges = 1;
        ward.m.MaxCharges = 1;
        return true;
    }
    return false;
};

F.applyDirectFallHitToActor <- function( _actor, _damage, _attacker = null )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isAlive() || _damage <= 0)
        return 0;

    local dmg = _damage;
    if (this.hasObsidianFallPlate(_actor))
        dmg = ::Math.max(1, M.floor(dmg * 0.80).tointeger());

    local hpBefore = _actor.getHitpoints();
    local hitInfo = clone ::Const.Tactical.HitInfo;
    hitInfo.DamageRegular = dmg;
    hitInfo.DamageDirect = 1.0;
    hitInfo.DamageArmor = 0;
    hitInfo.DamageFatigue = 5;
    hitInfo.BodyPart = ::Const.BodyPart.Body;
    hitInfo.BodyDamageMult = 1.0;
    hitInfo.FatalityChanceMult = 0.0;
    hitInfo.Injuries = ::Const.Injury.BluntBody;

    // Prevent M.applySplit from intercepting rider fall share into mount durability a second time.
    local st = this.ensureState(_actor);
    local prevSuppress = st.SuppressDismountFall;
    st.SuppressDismountFall = true;
    try { _actor.onDamageReceived(_attacker != null ? _attacker : _actor, null, hitInfo); }
    catch (e) { st.SuppressDismountFall = prevSuppress; throw e; }
    st.SuppressDismountFall = prevSuppress;

    local hpAfter = _actor.isAlive() ? _actor.getHitpoints() : 0;
    return ::Math.max(0, hpBefore - hpAfter);
};

F.convertRiderStunOnLanding <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isAlive())
        return;
    local skills = _actor.getSkills();
    local aloftStun = skills.getSkillByID(this.RiderStunnedAloftID);
    if (aloftStun == null)
        return;
    local turns = 1;
    try { turns = aloftStun.getTurns(); } catch (e0) { turns = 1; }
    skills.removeByID(this.RiderStunnedAloftID);

    local prevSwap = this.InStunSwap;
    this.InStunSwap = true;
    local stun = ::new("scripts/skills/effects/stunned_effect");
    try { stun.setTurns(turns); } catch (e1) { try { stun.m.TurnsLeft = turns; } catch (e2) {} }
    skills.add(stun);
    this.InStunSwap = prevSwap;

    _actor.setActionPoints(0);
};

F.triggerLandingTileEffects <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isAlive() || !_actor.isPlacedOnMap())
        return;
    local tile = _actor.getTile();
    if (tile == null)
        return;
    // Re-evaluate swamp / ground fire / miasma / camel startle upon touching down.
    try
    {
        local effect = tile.Properties != null ? tile.Properties.Effect : null;
        if (effect != null && effect.Timeout > this.getRound() && "Callback" in effect && effect.Callback != null
            && (!("Applicable" in effect) || effect.Applicable == null || effect.Applicable(_actor)))
            effect.Callback(tile, _actor);
    }
    catch (e) {}
    try
    {
        local TS = ::Const.Tactical.TerrainSubtype;
        if ((("Swamp" in TS) && tile.Subtype == TS.Swamp) || tile.Type == ::Const.Tactical.TerrainType.Swamp)
        {
            if (!_actor.getSkills().hasSkill("terrain.swamp"))
                _actor.getSkills().add(::new("scripts/skills/terrain/swamp_effect"));
        }
    }
    catch (e) {}
};

F.forceSkillsUpdate <- function( _actor )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return;
    local skills = _actor.getSkills();
    if (skills == null || ::MSU.isNull(skills))
        return;
    local wasBusy = false;
    try { wasBusy = skills.isBusy(); } catch (eB) { wasBusy = false; }
    if (wasBusy)
        skills.setBusy(false);
    try
    {
        skills.update();
    }
    catch (eUpd)
    {
        if (wasBusy)
            skills.setBusy(true);
        throw eUpd;
    }
    if (wasBusy)
        skills.setBusy(true);
};

// Enter Airborne stance cleanly (battle start, unleash, active takeoff, or wing-buffet takeoff).
F.enterAirborne <- function( _actor, _opts = null )
{
    if (_actor!=null && _actor.getFlags().has("FH_FootDuel")) return false;
    _actor = unwrap(_actor);
    if (_actor!=null && _actor.getFlags().has("FH_FirstRoundGround") && this.getRound()<=1) return false;
    if (_actor == null || !this.isEnabled() || !this.isFlyer(_actor) || !_actor.isAlive())
        return false;

    local instant = _opts != null && ("Instant" in _opts) ? _opts.Instant : false;
    local isTakeOff = _opts != null && ("IsTakeOff" in _opts) ? _opts.IsTakeOff : !instant;
    local cdTurns = _opts != null && ("CooldownTurns" in _opts) ? _opts.CooldownTurns : (isTakeOff ? 2 : 0);
    local reason = _opts != null && ("Reason" in _opts) ? _opts.Reason : (isTakeOff ? "takeoff" : "battle_start");

    local st = this.ensureState(_actor);
    local oldStance = st.Stance;
    st.Stance = "airborne";
    local round = this.getRound();
    st.TakeOffRound = isTakeOff ? round : null;
    if (cdTurns > 0)
        st.StanceCooldownUntil = ::Math.max(st.StanceCooldownUntil, round + cdTurns);

    local skills = _actor.getSkills();
    if (!skills.hasSkill(this.AirborneID))
        skills.add(::new("scripts/skills/effects/pale_airborne_effect"));

    this.applyAirborneMovementCosts(_actor);
    this.refreshWingInjury(_actor, instant);
    this.forceSkillsUpdate(_actor);
    this.syncTileOccupationAndBush(_actor);
    this.refreshAirborneVisibilityFor(_actor);

    local ctx = {
        Actor = _actor,
        State = st,
        OldStance = oldStance,
        NewStance = "airborne",
        Reason = reason,
        Instant = instant,
        Logged = instant
    };
    this.fire("stance", ctx);
    if (!ctx.Logged && _actor.isPlacedOnMap() && !_actor.isHiddenToPlayer())
        ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 振翼升空，进入「高空飞行」姿态");
    return true;
};

F.performTakeOff <- function( _actor, _opts = null )
{
    if (_actor!=null && _actor.getFlags().has("FH_FootDuel")) return false;
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isAlive())
        return false;
    local ignoreGroundBlock = _opts != null && ("IgnoreGroundBlock" in _opts) && _opts.IgnoreGroundBlock;
    local skipAoO = _opts != null && ("SkipGroundAoO" in _opts) && _opts.SkipGroundAoO;
    local payMountFat = _opts == null || !("PayMountFatigue" in _opts) || _opts.PayMountFatigue;
    local cdTurns = _opts != null && ("CooldownTurns" in _opts) ? _opts.CooldownTurns : 2;

    if (!ignoreGroundBlock && this.getTakeOffBlock(_actor) != null)
        return false;

    if (payMountFat && this.isFlyingRider(_actor))
    {
        local mCost = this.getTakeOffFatigue(_actor);
        local mState = M.getState(_actor);
        if (mState == null || mState.MountFat + mCost > mState.MountFatMax)
            return false;
        M.addMountFatigue(_actor, mCost);
    }

    // Leaving 1-2 ground enemy ZoC tiles triggers at most 1 ground AoO (§2.3).
    if (!skipAoO && _actor.isPlacedOnMap() && this.countGroundAdjacentZoCEnemies(_actor) > 0)
    {
        local survivedFree = this.triggerGroundLeaveAoO(_actor, _actor.getTile(), 1);
        if (!survivedFree || !this.isFlyer(_actor) || this.hasWingInjury(_actor))
            return false;
    }

    return this.enterAirborne(_actor, {
        Instant = false,
        IsTakeOff = true,
        CooldownTurns = cdTurns,
        Reason = ignoreGroundBlock ? "wing_buffet" : "takeoff"
    });
};

// A resurrected unit enters on the ground. Its initial placement is not a
// descent through a terrain hazard. Recheck wing damage after HP is restored.
F.initializeRevivedFlyer <- function( _actor )
{
    if (_actor == null || !this.isFlyer(_actor)) return;
    local st = this.ensureState(_actor);
    st.Stance = "grounded";
    st.TakeOffRound = null;
    st.StanceCooldownUntil = 0;
    this.grantFlightSkills(_actor);
    this.refreshWingInjury(_actor, true);
    this.landActor(_actor, "resurrect", null, 0);
};

// Atomic landing transition (active landing, dive completion, exhaustion forced landing, or crash).
F.landActor <- function( _actor, _reason = "active", _attacker = null, _cooldownTurns = 2 )
{
    _actor = unwrap(_actor);
    if (_actor == null)
        return false;

    local st = this.ensureState(_actor);
    local oldStance = st.Stance;
    st.Stance = "grounded";
    st.TakeOffRound = null;
    local round = this.getRound();
    if (_cooldownTurns > 0)
        st.StanceCooldownUntil = ::Math.max(st.StanceCooldownUntil, round + _cooldownTurns);

    // Clear any active Eagle Mark maintained by this flyer immediately upon leaving Airborne stance.
    this.clearEagleMarkOfCaster(_actor, _reason);

    local skills = _actor.getSkills();
    if (skills.hasSkill(this.AirborneID))
        skills.removeByID(this.AirborneID);

    this.restoreGroundMovementCosts(_actor);

    if (_reason == "forced" && _actor.isAlive())
    {
        local fl = skills.getSkillByID(this.ForcedLandingID);
        if (fl != null)
        {
            try { fl.onRefresh(); } catch (e) {}
        }
        else
            skills.add(::new("scripts/skills/effects/pale_forced_landing_effect"));
    }

    // If rider was head-stunned aloft, convert back to normal stunned_effect & zero remaining AP (§2.6).
    this.convertRiderStunOnLanding(_actor);

    this.forceSkillsUpdate(_actor);
    this.syncTileOccupationAndBush(_actor);
    if (oldStance == "airborne")
        this.triggerLandingTileEffects(_actor);

    local ctx = {
        Actor = _actor,
        State = st,
        OldStance = oldStance,
        NewStance = "grounded",
        Reason = _reason,
        Instant = (_reason == "reset" || _reason == "resurrect"),
        Logged = (_reason == "reset" || _reason == "resurrect" || _reason == "net" || _reason == "stun" || _reason == "sleep" || _reason == "destroyed")
    };
    this.fire("stance", ctx);
    if (!ctx.Logged && oldStance == "airborne" && _actor.isAlive() && _actor.isPlacedOnMap() && !_actor.isHiddenToPlayer())
    {
        if (_reason == "forced")
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 坐骑疲劳值耗尽，触发「失力迫降」（本回合与下回合行动点 −2）");
        else if (_reason == "dive")
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 俯冲落地（2 回合内不可再次起飞）");
        else
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 降落回地面");
    }
    return true;
};

// Crash-landing & 6-scenario fall damage resolver (§2.6, with anti-double-dismount guard).
// _reason: "destroyed" | "net" | "stun" | "sleep" | "forced"
F.crashLand <- function( _actor, _reason, _attacker = null, _precalcFull = null )
{
    _actor = unwrap(_actor);
    if (_actor == null || !_actor.isAlive())
        return { RiderLoss = 0, MountLoss = 0, SoloLoss = 0 };

    local st = this.ensureState(_actor);
    if (_reason == "forced")
    {
        this.landActor(_actor, "forced", _attacker, 2);
        return { RiderLoss = 0, MountLoss = 0, SoloLoss = 0 };
    }

    local isSolo = this.isSoloFlyer(_actor) && !M.isMounted(_actor);
    local full = _precalcFull != null ? _precalcFull.tointeger() : this.calcFullFallDamage(_actor);
    local basePool = (_reason == "stun" || _reason == "sleep") ? M.floor(full * 0.50).tointeger() : full;

    // Switch to grounded before damaging the mount. Restore both guards even
    // if a landing tile callback, damage hook or dismount listener fails.
    local previousFall = st.SuppressDismountFall, previousSleep = st.SuppressSleepWake;
    local riderLoss = 0, mountLoss = 0, soloLoss = 0, error = null;
    st.SuppressDismountFall = true;
    try
    {
        this.landActor(_actor, _reason, _attacker, 2);
        if (_reason == "sleep")
            st.SuppressSleepWake = true;

        if (isSolo)
        {
            soloLoss = this.applyDirectFallHitToActor(_actor, basePool, _attacker);
            if (_actor.isAlive())
                this.refreshWingInjury(_actor);
        }
        else if (_reason == "destroyed")
        {
            // Mount already died aloft -> rider takes 100% Full with zero mount cushion.
            riderLoss = this.applyDirectFallHitToActor(_actor, full, _attacker);
        }
        else
        {
            // 50% / 50% split bypassing both rider armor and mount barding (§2.6).
            local riderShare = M.floor(basePool * 0.50).tointeger();
            local mountShare = basePool - riderShare;

            local mState = M.getState(_actor);
            if (mState != null && mState.Riding && mState.Rider != "spectral")
            {
                local durBefore = mState.Record.Dur;
                mState.Record.Dur = ::Math.max(0, durBefore - mountShare);
                mountLoss = durBefore - mState.Record.Dur;
                if (mState.Record.Dur <= 0)
                {
                    // Anti-double-dismount rule: actor is already grounded, so dismount runs normal grounded daze without extra fall damage.
                    M.dismount(_actor, "destroyed");
                }
                else
                {
                    this.refreshWingInjury(_actor);
                }
            }
            if (_actor.isAlive())
                riderLoss = this.applyDirectFallHitToActor(_actor, riderShare, _attacker);
        }
    }
    catch (e) { error = e; }
    st.SuppressSleepWake = previousSleep;
    st.SuppressDismountFall = previousFall;
    if (error != null) throw error;

    local ctx = {
        Actor = _actor,
        State = st,
        Reason = _reason,
        RiderLoss = riderLoss,
        MountLoss = mountLoss,
        SoloLoss = soloLoss,
        Logged = false
    };
    this.fire("crash", ctx);
    if (!ctx.Logged && _actor.isPlacedOnMap() && !_actor.isHiddenToPlayer())
    {
        local label = _reason == "net" ? "被网拽落高空" : (_reason == "sleep" ? "在空中沉睡坠落" : (_reason == "stun" ? "失速坠地" : "坐骑损毁坠落高空"));
        local detail = isSolo
            ? ("承受 [b]" + soloLoss + "[/b] 点坠落伤")
            : ("骑手承受 [b]" + riderLoss + "[/b] 点、坐骑承受 [b]" + mountLoss + "[/b] 点坠落伤");
        ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " " + label + "，" + detail);
    }
    return { RiderLoss = riderLoss, MountLoss = mountLoss, SoloLoss = soloLoss };
};

// ───────────────────────── Charge Multipliers, Net Hitchance & §2.2 Skill Classifier ─────────────────────────
// Giant bats keep their light dive even at size five.
F.diveImpactPct <- @(family, size) family == "giant_bat" || family == "bat" || size <= 3 ? 100 : 120;
F.ramStancePct <- function(key, mode)
{
    if (mode == "air") return 100;
    if (mode != "dive") return 65;
    local size = key in this.SoloFlyerSpecs ? this.SoloFlyerSpecs[key].Size
        : (key in this.FlyingFamilies ? this.FlyingFamilies[key].Size : this.getMountSizeValue(key));
    local family = key in this.SoloFlyerSpecs ? this.SoloFlyerSpecs[key].Family
        : (key in M.Mounts ? M.Mounts[key].Family : (key in this.FlyingMountFamilies ? this.FlyingMountFamilies[key] : key));
    return this.diveImpactPct(family, size);
};
F.getRamMult <- @(key, mode) this.ramStancePct(key, mode) * 0.01;

// Camp / tooltip preview of max dive ram damage for a rider + flying mount (§7.7.3 ④).
F.getMaxDivePreviewDamage <- function( _actor, _mountID, _armorID = "" )
{
    if (_mountID == null || !(_mountID in M.Mounts))
        return 0;
    local info = this.parseActorOrPreviewArg(_actor);
    local def = M.Mounts[_mountID];
    local fam = M.Families[def.Family];
    if (fam.Charge == null)
        return 0;
    local armorDef = (_armorID != null && _armorID in M.Armors) ? M.Armors[_armorID] : null;
    local isHeavyBarding = armorDef != null && (armorDef.ChargeRange < 0 || M.ArmorClasses[armorDef.Class].ChargeRange < 0);
    local baseRange = (_mountID == "royal_pegasus" || _mountID == "sanctum_pegasus" || _mountID == "bone_pegasus") ? 5 : 4;
    local maxSteps = ::Math.max(2, baseRange - (isHeavyBarding ? 1 : 0));
    local distIdx = ::Math.min(maxSteps, this.AirChargeDistDamage.len() - 1);
    local distBase = this.AirChargeDistDamage[distIdx];
    local tierBonus = M.Tiers[def.Tier];
    local load = info.LoadWeight;
    local saddle = this.getSaddleWeight(_armorID);
    local rec=M.Traits.previewRecord(_actor,info.Actor,_mountID);
    local mass = M.previewMountedMass(info.Actor, _actor, _mountID, load, saddle,rec)+M.Traits.sumStat(rec,"DiveMass");
    local weightBonus = mass.tointeger() * M.RamMassPct[info.HasHooves ? 1 : 0] / 100;
    local ini = info.Initiative;
    local speedBonus = M.floor(ini * M.RamInitPct * 0.01).tointeger();
    local raw = distBase + tierBonus + weightBonus + speedBonus;
    return ::Math.max(1, raw.tointeger() * this.ramStancePct(_mountID, "dive") / 100 * M.Traits.ramPct(rec,"dive",false) / 100);
};

// Shared ranged hitchance check for nets / spider web thrown at an Airborne target (§2.8 & flight-ui #9).
F.getNetHitchance <- function( _attacker, _target, _skill = null )
{
    _attacker = unwrap(_attacker);
    _target = unwrap(_target);
    if (_attacker == null || _target == null || !_target.isAlive())
        return 0;
    if (M.getNetBlock(_target) != null || this.isGiantNetImmune(_target))
        return 0;
    if (!this.isAirborne(_target))
        return 100;

    local ap = _attacker.getCurrentProperties();
    local tp = _target.getCurrentProperties();
    local dist = (_attacker.isPlacedOnMap() && _target.isPlacedOnMap())
        ? _attacker.getTile().getDistanceTo(_target.getTile())
        : 1;
    // Standard BB throwing/net ranged accuracy: RangedSkill - RangedDefense - max(0, dist - 1) * 10, plus anti-air trophy (+5).
    local rSkill = ::Math.round(ap.RangedSkill * ap.RangedSkillMult).tointeger();
    local rDef = tp.getRangedDefense(); // Already includes -20 airborne stance RDef and -10 Eagle Mark!
    local distPen = ::Math.max(0, dist - 1) * 10;
    local bonus = 0;
    if (_attacker.getSkills().hasSkill("accessory.gryphon_talon_trophy") || _attacker.getSkills().hasSkill("effects.gryphon_talon_trophy"))
        bonus += 5;
    if (this.isAirborne(_attacker) && !this.isAirborne(_target))
        bonus += 5;
    return ::Math.max(5, ::Math.min(95, rSkill - rDef - distPen + bonus));
};

// Classify any active skill into its §2.2 layer interaction rule, logging unregistered cross-tile skills once.
F.classifySkill <- function( _skill )
{
    if (_skill == null)
        return "same_layer";
    local id = _skill.getID();
    // Any Reforged Swordmaster stance movement skill (`actives.rf_swordmaster_*`) is ground-only (§2.9.4 #4).
    if (id.find("actives.rf_swordmaster_") == 0)
        return "ground_only";
    if (id in this.SkillLayerRules)
        return this.SkillLayerRules[id];

    // Self-only skills (MaxRange == 0) act on the caster's own layer.
    local maxRange = 0;
    try { maxRange = _skill.getMaxRange(); } catch (e) { try { maxRange = _skill.m.MaxRange; } catch (e2) { maxRange = 0; } }
    if (maxRange <= 0)
        return "self";

    try
    {
        if (_skill.m.CanTargetAirborne == true)
            return "spell_cross_layer";
    }
    catch (e) {}

    // Standard physical ranged projectile weapon skills (`isAttack() && isRanged()`).
    if (_skill.isAttack() && _skill.isRanged())
        return "ranged_single";

    // Pure melee range-1 weapon attacks default to same_layer without spamming the unregistered cross-tile audit log;
    // any cross-tile (maxRange >= 1 non-weapon or maxRange >= 2) unregistered skill logs once per ID (§2.2).
    local isWepMelee = false;
    try { isWepMelee = _skill.isAttack() && !_skill.isRanged() && _skill.m.IsWeaponSkill; } catch (e) { isWepMelee = false; }
    if (isWepMelee)
        return "same_layer";

    if (!(id in this.LoggedUnregisteredSkills))
    {
        this.LoggedUnregisteredSkills[id] <- true;
        ::logInfo("[PaleFlight] Unregistered cross-tile skill defaulted to same_layer: " + id);
    }
    return "same_layer";
};

F.canSkillTargetCrossLayer <- function( _skill )
{
    if (_skill == null)
        return false;
    local rule = this.classifySkill(_skill);
    return rule != "same_layer" && rule != "ground_only";
};

F.isSkillBlockedAloft <- function( _skill, _actor = null )
{
    if (_skill == null || !this.isEnabled())
        return false;
    local actor = unwrap(_actor);
    if (actor == null)
    {
        try
        {
            local c = _skill.getContainer();
            if (c != null && !::MSU.isNull(c))
                actor = unwrap(c.getActor());
        }
        catch (e) { actor = null; }
    }
    if (actor == null)
        return false;
    local id = _skill.getID();
    if (actor.getSkills().hasSkill(this.RiderStunnedAloftID))
        return !(id in this.MountInnateSkills);
    if (!this.isAirborne(actor))
        return false;
    if (id == "actives.recover" && this.isSoloFlyer(actor))
        return true;
    if (id == "actives.spearwall" || (id in this.AirborneBlockedSkills))
        return true;
    if (_skill.isActive() && this.classifySkill(_skill) == "ground_only")
        return true;
    return false;
};

F.getSkillBlock <- function( _skill )
{
    if (_skill == null || !this.isEnabled())
        return null;
    local actor = null;
    try
    {
        local c = _skill.getContainer();
        if (c != null && !::MSU.isNull(c))
            actor = unwrap(c.getActor());
    }
    catch (e) { actor = null; }
    if (actor == null)
        return null;
    if (actor.getSkills().hasSkill(this.RiderStunnedAloftID) && !(_skill.getID() in this.MountInnateSkills))
        return "骑手眩晕，仅可用坐骑技能或落地";
    if (this.isSkillBlockedAloft(_skill, actor))
        return "在空中不能用";
    return null;
};

F.isFlyingEntityScript <- function( _script )
{
    if (typeof _script != "string" || _script == "")
        return false;
    foreach (key, spec in this.SoloFlyerSpecs)
        if (_script == key || _script.find("/" + key) != null || _script.find(key) != null)
            return true;
    return false;
};

// Resolve the companion actually deployed. Bound beasts are solo flyers even
// though their accessories use the coffin library. Spare mounts never count.
F.getCompanionFlightState <- function( _item )
{
    local it = unwrap(_item);
    if (it == null || !this.isEnabled()) return "none";
    local script = null;
    try { script = it.getScript(); } catch (e) {}
    local solo = this.isFlyingEntityScript(script);
    if (!solo)
    {
        try { solo = it.m.IsFlyingPet == true; } catch (e) {}
    }
    if (!solo && (script == null || script == ""))
    {
        try { solo = this.isFlyingEntityScript(it.getID()); } catch (e) {}
    }
    local prior = null;
    if (solo)
    {
        if (this.PetBattleStates.len() != 0)
        {
            local key = this.getPetBattleKey(it, false);
            if (key in this.PetBattleStates) prior = this.PetBattleStates[key];
        }
        local wounded = false;
        try { wounded = it.m.Wounds >= 70; } catch (e) {}
        if (prior != null ? prior.WingInjured : wounded) return "grounded";
    }
    else
    {
        if (!("Coffins" in M) || M.Coffins == null || !M.Coffins.isMountableCoffinItem(it))
            return "none";
        local C = M.Coffins, data = C.readData(it);
        if (data == null || !data.Rides || data.BrokenLock) return "none";
        local rec = C.getActiveRecord(data);
        if (rec == null || rec.Wreck || rec.Dur <= 0 || !this.isFlyingMount(rec.Mount))
            return "none";
        if (C.BattleStates.len() != 0)
        {
            local key = C.getCoffinKey(it);
            if (key in C.BattleStates)
            {
                local state = C.BattleStates[key];
                if (state.Dismounted || state.Destroyed || state.Dur <= 0) return "none";
                if ("FlightState" in state) prior = state.FlightState;
            }
        }
        if (prior != null ? prior.WingInjured : this.isRecordWingInjured(C.getScaledDurability(rec)))
            return "grounded";
    }
    if (prior != null && prior.Stance == "grounded" && this.getRound() < prior.StanceCooldownUntil)
        return "grounded";
    return "airborne";
};

F.isFlyingCompanionItem <- function( _item )
{
    return this.getCompanionFlightState(_item) != "none";
};

F.resetBattleState <- function()
{
    if ("reset" in ::Elemental) ::Elemental.reset();
    this.restoreAllBushTiles();
    this.Aloft = {};
    this.PetBattleStates = {};
    this.FlyPath = null;
    this.LastHitBodyPart = {};
    this.ActiveHitSkill = null;
    this.ActiveLayerGate = null;
    this.InLiveDamageReceivedDepth = 0;
    this.SkillUseSeq = 0;
    this.AllowWhitelistedStunSkill = false;
    this.InStunSwap = false;
    this.InDivertAttack = false;
    this.DivertTargetAirborne = false;
    this.InKingfisherNet = false;
    this.InVisibilityRefresh = false;
    this.HiddenOccupiedTiles = {};
    this.CurrentSoloDiveReaction = null;
};
