// Pale Sovereign Cavalry System P3: Tactical Mount Visuals, 4-Layer Occlusion,
// Multi-Archetype Offset Anchor Table, Socket Pedestal Scaling, Warhammer 3 Hexwraith
// Spectral Knight Visuals, and Ground Wreck Decals.
// Strictly visual-only: zero edits to combat math, events, or AI logic.
// Open to all campaign origins (never gated behind ::PaleSovereign.isActive()).
local S = ::PaleSovereign;
local M = S.Mounts;
local mod = S.Mod;

local V = {
    Version = 5,

    // Tack and the optional near hand are below weapons and shield icons.
    //   [arrow, status_rooted_back, background, socket]
    //   -> [pale_mount_back, pale_mount_saddle, pale_mount_armor_back]
    //   -> [quiver, body, ..., armor, ..., head, ..., helmet, ..., dirt]
    //   -> [pale_mount_front, pale_mount_armor_front, pale_mount_injury]
    //   -> [miniboss, status_hex, status_sweat, status_stunned, shield_icon, arms_icon, status_rooted, morale]
    BackSpriteIDs = [
        "pale_mount_back",
        "pale_mount_saddle",
        "pale_mount_armor_back"
    ],
    FrontSpriteIDs = [
        "pale_mount_front",
        "pale_mount_armor_front",
        "pale_mount_injury",
        "pale_mount_tack",
        "pale_mount_hand"
    ],
    AllMountSpriteIDs = [
        "pale_mount_back",
        "pale_mount_saddle",
        "pale_mount_armor_back",
        "pale_mount_front",
        "pale_mount_armor_front",
        "pale_mount_injury",
        "pale_mount_tack",
        "pale_mount_hand"
    ],
    // Cell order in riding_tack.png after the 38 saddle cells (37 mounts + spectral_warhorse).
    ReinHands = ["leather", "mail", "bone", "iron", "leather_short", "mail_short", "bone_short", "iron_short"],
    SeatDrop = { horse = 0, camel = -1, wolf = 7, hyena = 6, boar = 5, spider = 6, hellhound = 6, serpent = 0 },
    // Base sprites that must stay strictly below pale_mount_back (bottom-to-top order).
    UnderMountSpriteIDs = [
        "arrow",
        "status_rooted_back",
        "background",
        "socket"
    ],
    // Pedestal layers symmetrically expanded to cradle legless mount bust bottom arcs.
    SocketLayers = [
        "socket",
        "background"
    ],

    // Native rider layers shifted together into the saddle seat.
    RiderBodyLayers = [
        "quiver",
        "body",
        "old_body",
        "body_detail",
        "tattoo_body",
        "scar_body",
        "injury_body",
        "body_injury",
        "armor",
        "surcoat",
        "armor_upgrade",
        "armor_upgrade_back",
        "bandage_2",
        "bandage_3",
        "shaft",
        "head",
        "old_head",
        "face",
        "eye_rings",
        "closed_eyes",
        "tattoo_head",
        "scar_head",
        "injury",
        "permanent_injury_1",
        "permanent_injury_2",
        "permanent_injury_3",
        "permanent_injury_4",
        "beard",
        "hair",
        "helmet",
        "helmet_damage",
        "rf_helmet_adornment",
        "accessory",
        "accessory_special",
        "beard_top",
        "armor_upgrade_front",
        "bandage_1",
        "body_blood",
        "body_blood_always",
        "head_blood",
        "dirt",
        "pale_reliquary",
        "rf_cape",
        "rf_surcoat_adornment",
        "rf_draugr_body",
        "rf_draugr_head",
        "rf_vampire_blood_head",
        "old_rf_vampire_blood_head",
        "status_rage",
        "body_rage",
        "head_detail",
        "fog",
        "blur_1",
        "blur_2",
        "blur_3"
    ],
    // The head, helm and handheld equipment keep their native proportions.
    SeatedTorsoLayers = [
        "body", "old_body", "body_detail", "tattoo_body", "scar_body",
        "injury_body", "body_injury", "armor", "surcoat", "armor_upgrade",
        "armor_upgrade_back", "armor_upgrade_front", "bandage_2", "bandage_3",
        "body_blood", "body_blood_always", "rf_cape", "rf_surcoat_adornment",
        "rf_draugr_body", "body_rage", "pale_reliquary"
    ],
    ShieldLayers = [
        "shield_icon"
    ],
    ArmsLayers = [
        "arms_icon"
    ],
    StatusLayers = [
        "miniboss",
        "status_hex",
        "status_sweat",
        "status_stunned",
        "morale"
    ],
    RootedLayers = [
        "status_rooted",
        "status_rooted_back"
    ],

    // Warhammer 3 Hexwraiths-inspired high-opacity spectral rendering parameters (0..255 alpha).
    SpectralColorHex = "#aef8ff",
    SpectralAlpha = 244,
    SpectralFallbackAlpha = 240,
    SpectralFallbackSaturation = 0.85,
    SpectralHorseAlpha = 246,
    SpectralRiderAlpha = 250,
    NormalColorHex = "#ffffff",
    NormalAlpha = 255,
    NormalSaturation = 1.0,
    SpectralHooksInstalled = false,

    // Phase-1 v2 sample brushes checked by diagnostic probe (19 total: 14 mount/armor/wreck + 5 Hexwraith spectral).
    SampleBrushes = [
        "pale_mount_back_warhorse",
        "pale_mount_saddle_warhorse",
        "pale_mount_front_warhorse",
        "pale_mount_inj_warhorse",
        "pale_marmor_back_mail_barding",
        "pale_marmor_front_mail_barding",
        "pale_marmor_back_mail_barding_damaged",
        "pale_marmor_front_mail_barding_damaged",
        "pale_mount_wreck_horse_living",
        "pale_mount_back_dire_mount_wolf",
        "pale_mount_saddle_dire_mount_wolf",
        "pale_mount_front_dire_mount_wolf",
        "pale_mount_inj_dire_mount_wolf",
        "pale_mount_wreck_wolf_living",
        "pale_ghost_spectral_knight_body_01",
        "pale_ghost_spectral_knight_head_01",
        "pale_mount_back_spectral_warhorse",
        "pale_mount_saddle_spectral_warhorse",
        "pale_mount_front_spectral_warhorse"
    ],

    // Complete inventory for V.probeAllBrushes() across mount/armor/tack/ghost atlases.
    AllMountIDs = [
        "nag", "warhorse", "knight_warhorse", "sanctum_warhorse", "unicorn",
        "bone_nag", "bone_warhorse", "rotten_warhorse", "hellfire_destrier", "nightmare",
        "dire_mount_wolf", "tamed_direwolf", "frenzied_direwolf", "rotten_wolf",
        "undead_direwolf", "frenzied_hellwolf", "hellwolf_king",
        "tamed_hyena", "frenzied_hyena", "rotten_hyena", "frenzied_rotten_hyena",
        "war_boar", "ironmane_boar", "rotten_boar", "ironmane_rotten_boar",
        "camel", "war_camel", "bone_camel", "bone_war_camel",
        "spider", "venomfang_spider", "rotten_spider", "undead_spider", "giant_spider", "undead_giant_spider",
        "hellhound",
        "serpent_mount", "necroserpent", "gilded_necroserpent"
    ],
    AllWreckBrushes = [
        "pale_mount_wreck_horse_living", "pale_mount_wreck_horse_undead",
        "pale_mount_wreck_wolf_living", "pale_mount_wreck_wolf_undead",
        "pale_mount_wreck_hyena_living", "pale_mount_wreck_hyena_undead",
        "pale_mount_wreck_boar_living", "pale_mount_wreck_boar_undead",
        "pale_mount_wreck_camel_living", "pale_mount_wreck_camel_undead",
        "pale_mount_wreck_spider_living", "pale_mount_wreck_spider_undead",
        "pale_mount_wreck_hellhound_undead",
        "pale_mount_wreck_serpent_living", "pale_mount_wreck_serpent_undead"
    ],
    AllArmorIDs = [
        "linen_caparison", "mail_barding", "knight_barding", "blessed_barding",
        "bone_barding", "nether_iron_barding",
        "leather_beast_armor", "spiked_beast_armor", "bone_plate_beast_armor",
        "crude_boar_armor", "ironmane_boar_armor",
        "carpet_saddle", "scale_camel_barding",
        "spider_carapace", "giant_spider_chitin_armor",
        "bone_scale_serpent_armor", "nether_gold_serpent_armor"
    ],
    CrossFamilyBeastArmors = [
        "leather_beast_armor",
        "spiked_beast_armor",
        "bone_plate_beast_armor"
    ],
    CrossFamilyBeastTargets = [
        "wolf",
        "hyena",
        "hellhound"
    ],

    // Single-pass per-mount tier scaling calibrated against each family's v4 baseline pedestal (§3.1).
    MountTierScale = {
        nag = 0.952,
        bone_nag = 0.952,
        warhorse = 1.000,
        bone_warhorse = 1.000,
        spectral_warhorse = 1.000,
        rotten_warhorse = 1.010,
        unicorn = 1.016,
        knight_warhorse = 1.032,
        sanctum_warhorse = 1.032,
        hellfire_destrier = 1.048,
        nightmare = 1.048,
        camel = 1.000,
        bone_camel = 1.000,
        war_camel = 1.032,
        bone_war_camel = 1.032,
        dire_mount_wolf = 0.983,
        rotten_wolf = 0.983,
        tamed_direwolf = 1.000,
        undead_direwolf = 1.000,
        frenzied_direwolf = 1.012,
        frenzied_hellwolf = 1.012,
        hellwolf_king = 1.017,
        tamed_hyena = 0.983,
        rotten_hyena = 0.983,
        frenzied_hyena = 1.000,
        frenzied_rotten_hyena = 1.008,
        war_boar = 1.000,
        rotten_boar = 1.000,
        ironmane_boar = 1.032,
        ironmane_rotten_boar = 1.032,
        spider = 1.000,
        rotten_spider = 1.000,
        venomfang_spider = 1.033,
        undead_spider = 1.033,
        giant_spider = 1.00,
        undead_giant_spider = 1.00,
        hellhound = 1.000,
        serpent_mount = 0.976,
        necroserpent = 1.000,
        gilded_necroserpent = 1.024,
        bone_dragon = 1.060
    },
    MountSeatDelta = {},

    // Universal 8 families x 6 rider archetypes (48 profiles) anchor table (+X right, +Y up).
    // When horizontally flipped (enemy facing left), all X deltas are automatically negated.
    // SocketScale / SocketOffset symmetrically expand bust_base_* to cradle legless v4 mount bottom ellipses.
    Profiles = {
        horse = {
            human = {
                Rider = [-2, 22], Shield = [-1, 18], Arms = [-1, 20], Status = [-1, 22],
                Rooted = [0, 4], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.26, SocketOffset = [0, 4],
                ScaleLiftY = 28.0, StatusLiftY = 38.0, MountScaleGain = 0.18, MountScaleMax = 1.12
            },
            undead_scaled = {
                Rider = [-2, 22], Shield = [-1, 18], Arms = [-1, 20], Status = [-1, 22],
                Rooted = [0, 5], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.26, SocketOffset = [0, 4],
                ScaleLiftY = 28.0, StatusLiftY = 38.0, MountScaleGain = 0.18, MountScaleMax = 1.12
            },
            lich = {
                Rider = [-2, 27], Shield = [-1, 22], Arms = [-1, 24], Status = [-1, 28],
                Rooted = [0, 5], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.02,
                SocketScale = 1.28, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.16, MountScaleMax = 1.14
            },
            goblin = {
                Rider = [-2, 24], Shield = [-1, 19], Arms = [-1, 21], Status = [-1, 22],
                Rooted = [0, 4], RootedScale = 0.68, Mount = [0, 0], MountScale = 0.98,
                SocketScale = 1.24, SocketOffset = [0, 4],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.16, MountScaleMax = 1.08
            },
            orc = {
                Rider = [-3, 28], Shield = [-1, 22], Arms = [-2, 24], Status = [-1, 28],
                Rooted = [0, 7], RootedScale = 0.80, Mount = [0, -1], MountScale = 1.04,
                SocketScale = 1.30, SocketOffset = [0, 5],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.14, MountScaleMax = 1.16
            },
            ghost = {
                Rider = [-3, 21], Shield = [-2, 18], Arms = [-2, 20], Status = [-1, 22],
                Rooted = [0, 4], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.26, SocketOffset = [0, 4],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.16, MountScaleMax = 1.10
            }
        },
        wolf = {
            human = {
                Rider = [-2, 17], Shield = [-1, 13], Arms = [-1, 15], Status = [-1, 17],
                Rooted = [0, 1], RootedScale = 0.66, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.20, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.18, MountScaleMax = 1.10
            },
            undead_scaled = {
                Rider = [-2, 17], Shield = [-1, 13], Arms = [-1, 15], Status = [-1, 17],
                Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.20, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.18, MountScaleMax = 1.10
            },
            lich = {
                Rider = [-2, 22], Shield = [-1, 17], Arms = [-1, 19], Status = [-1, 22],
                Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.02,
                SocketScale = 1.22, SocketOffset = [0, 4],
                ScaleLiftY = 22.0, StatusLiftY = 32.0, MountScaleGain = 0.16, MountScaleMax = 1.12
            },
            goblin = {
                Rider = [-2, 16], Shield = [-1, 13], Arms = [-1, 15], Status = [-1, 16],
                Rooted = [0, 0], RootedScale = 0.62, Mount = [0, 0], MountScale = 0.98,
                SocketScale = 1.18, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.06
            },
            orc = {
                Rider = [-3, 22], Shield = [-1, 17], Arms = [-2, 19], Status = [-1, 22],
                Rooted = [0, 4], RootedScale = 0.74, Mount = [0, -1], MountScale = 1.05,
                SocketScale = 1.26, SocketOffset = [0, 5],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.14
            },
            ghost = {
                Rider = [-2, 17], Shield = [-1, 13], Arms = [-1, 15], Status = [-1, 17],
                Rooted = [0, 1], RootedScale = 0.66, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.20, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.08
            }
        },
        hyena = {
            human = {
                Rider = [-2, 20], Shield = [-1, 16], Arms = [-1, 18], Status = [-1, 20],
                Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.18, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.18, MountScaleMax = 1.08
            },
            undead_scaled = {
                Rider = [-2, 20], Shield = [-1, 16], Arms = [-1, 18], Status = [-1, 20],
                Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.18, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.18, MountScaleMax = 1.08
            },
            lich = {
                Rider = [-2, 25], Shield = [-1, 20], Arms = [-1, 22], Status = [-1, 25],
                Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.02,
                SocketScale = 1.20, SocketOffset = [0, 4],
                ScaleLiftY = 22.0, StatusLiftY = 32.0, MountScaleGain = 0.16, MountScaleMax = 1.10
            },
            goblin = {
                Rider = [-2, 19], Shield = [-1, 15], Arms = [-1, 17], Status = [-1, 18],
                Rooted = [0, 1], RootedScale = 0.64, Mount = [0, 0], MountScale = 0.98,
                SocketScale = 1.16, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.05
            },
            orc = {
                Rider = [-3, 25], Shield = [-1, 20], Arms = [-2, 22], Status = [-1, 25],
                Rooted = [0, 5], RootedScale = 0.76, Mount = [0, -1], MountScale = 1.05,
                SocketScale = 1.24, SocketOffset = [0, 5],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.14
            },
            ghost = {
                Rider = [-2, 20], Shield = [-1, 16], Arms = [-1, 18], Status = [-1, 20],
                Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.18, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.08
            }
        },
        boar = {
            human = {
                Rider = [-2, 21], Shield = [-1, 17], Arms = [-1, 19], Status = [-1, 21],
                Rooted = [0, 3], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.24, SocketOffset = [0, 4],
                ScaleLiftY = 26.0, StatusLiftY = 36.0, MountScaleGain = 0.18, MountScaleMax = 1.12
            },
            undead_scaled = {
                Rider = [-2, 21], Shield = [-1, 17], Arms = [-1, 19], Status = [-1, 21],
                Rooted = [0, 4], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.24, SocketOffset = [0, 4],
                ScaleLiftY = 26.0, StatusLiftY = 36.0, MountScaleGain = 0.18, MountScaleMax = 1.12
            },
            lich = {
                Rider = [-2, 26], Shield = [-1, 21], Arms = [-1, 23], Status = [-1, 26],
                Rooted = [0, 4], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.02,
                SocketScale = 1.26, SocketOffset = [0, 4],
                ScaleLiftY = 22.0, StatusLiftY = 32.0, MountScaleGain = 0.16, MountScaleMax = 1.14
            },
            goblin = {
                Rider = [-2, 21], Shield = [-1, 17], Arms = [-1, 19], Status = [-1, 20],
                Rooted = [0, 2], RootedScale = 0.66, Mount = [0, 0], MountScale = 0.98,
                SocketScale = 1.22, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.08
            },
            orc = {
                Rider = [-3, 27], Shield = [-1, 21], Arms = [-2, 23], Status = [-1, 27],
                Rooted = [0, 6], RootedScale = 0.78, Mount = [0, -1], MountScale = 1.05,
                SocketScale = 1.29, SocketOffset = [0, 5],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.14, MountScaleMax = 1.16
            },
            ghost = {
                Rider = [-3, 20], Shield = [-2, 17], Arms = [-2, 19], Status = [-1, 21],
                Rooted = [0, 3], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.24, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.10
            }
        },
        camel = {
            human = {
                Rider = [-2, 23], Shield = [-1, 19], Arms = [-1, 21], Status = [-1, 23],
                Rooted = [0, 4], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.25, SocketOffset = [0, 4],
                ScaleLiftY = 28.0, StatusLiftY = 38.0, MountScaleGain = 0.18, MountScaleMax = 1.12
            },
            undead_scaled = {
                Rider = [-2, 23], Shield = [-1, 19], Arms = [-1, 21], Status = [-1, 23],
                Rooted = [0, 5], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.25, SocketOffset = [0, 4],
                ScaleLiftY = 28.0, StatusLiftY = 38.0, MountScaleGain = 0.18, MountScaleMax = 1.12
            },
            lich = {
                Rider = [-2, 28], Shield = [-1, 23], Arms = [-1, 25], Status = [-1, 29],
                Rooted = [0, 5], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.02,
                SocketScale = 1.27, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.16, MountScaleMax = 1.14
            },
            goblin = {
                Rider = [-2, 24], Shield = [-1, 19], Arms = [-1, 21], Status = [-1, 23],
                Rooted = [0, 3], RootedScale = 0.68, Mount = [0, 0], MountScale = 0.98,
                SocketScale = 1.23, SocketOffset = [0, 4],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.16, MountScaleMax = 1.08
            },
            orc = {
                Rider = [-3, 29], Shield = [-1, 23], Arms = [-2, 25], Status = [-1, 29],
                Rooted = [0, 7], RootedScale = 0.80, Mount = [0, -1], MountScale = 1.05,
                SocketScale = 1.30, SocketOffset = [0, 5],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.14, MountScaleMax = 1.16
            },
            ghost = {
                Rider = [-3, 22], Shield = [-2, 18], Arms = [-2, 20], Status = [-1, 23],
                Rooted = [0, 4], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.25, SocketOffset = [0, 4],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.16, MountScaleMax = 1.10
            }
        },
        spider = {
            human = {
                Rider = [-2, 20], Shield = [-1, 16], Arms = [-1, 18], Status = [-1, 20],
                Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.20, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.18, MountScaleMax = 1.10
            },
            undead_scaled = {
                Rider = [-2, 20], Shield = [-1, 16], Arms = [-1, 18], Status = [-1, 20],
                Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.20, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.18, MountScaleMax = 1.10
            },
            lich = {
                Rider = [-2, 25], Shield = [-1, 20], Arms = [-1, 22], Status = [-1, 25],
                Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.02,
                SocketScale = 1.22, SocketOffset = [0, 4],
                ScaleLiftY = 22.0, StatusLiftY = 32.0, MountScaleGain = 0.16, MountScaleMax = 1.12
            },
            goblin = {
                Rider = [-2, 19], Shield = [-1, 15], Arms = [-1, 17], Status = [-1, 18],
                Rooted = [0, 1], RootedScale = 0.64, Mount = [0, 0], MountScale = 0.98,
                SocketScale = 1.18, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.06
            },
            orc = {
                Rider = [-3, 25], Shield = [-1, 20], Arms = [-2, 22], Status = [-1, 25],
                Rooted = [0, 5], RootedScale = 0.76, Mount = [0, -1], MountScale = 1.05,
                SocketScale = 1.26, SocketOffset = [0, 5],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.14
            },
            ghost = {
                Rider = [-2, 20], Shield = [-1, 16], Arms = [-1, 18], Status = [-1, 20],
                Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.20, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.08
            }
        },
        hellhound = {
            human = {
                Rider = [-2, 20], Shield = [-1, 16], Arms = [-1, 18], Status = [-1, 20],
                Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.24, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.18, MountScaleMax = 1.10
            },
            undead_scaled = {
                Rider = [-2, 20], Shield = [-1, 16], Arms = [-1, 18], Status = [-1, 20],
                Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.24, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.18, MountScaleMax = 1.10
            },
            lich = {
                Rider = [-2, 25], Shield = [-1, 20], Arms = [-1, 22], Status = [-1, 25],
                Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.02,
                SocketScale = 1.26, SocketOffset = [0, 4],
                ScaleLiftY = 22.0, StatusLiftY = 32.0, MountScaleGain = 0.16, MountScaleMax = 1.12
            },
            goblin = {
                Rider = [-2, 19], Shield = [-1, 15], Arms = [-1, 17], Status = [-1, 18],
                Rooted = [0, 1], RootedScale = 0.64, Mount = [0, 0], MountScale = 0.98,
                SocketScale = 1.22, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.06
            },
            orc = {
                Rider = [-3, 25], Shield = [-1, 20], Arms = [-2, 22], Status = [-1, 25],
                Rooted = [0, 5], RootedScale = 0.76, Mount = [0, -1], MountScale = 1.05,
                SocketScale = 1.29, SocketOffset = [0, 5],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.14, MountScaleMax = 1.14
            },
            ghost = {
                Rider = [-2, 20], Shield = [-1, 16], Arms = [-1, 18], Status = [-1, 20],
                Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.24, SocketOffset = [0, 4],
                ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.16, MountScaleMax = 1.08
            }
        },
        serpent = {
            human = {
                Rider = [-8, 23], Shield = [-6, 19], Arms = [-6, 21], Status = [-6, 23],
                Rooted = [0, 4], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.28, SocketOffset = [0, 4],
                ScaleLiftY = 28.0, StatusLiftY = 38.0, MountScaleGain = 0.18, MountScaleMax = 1.12
            },
            undead_scaled = {
                Rider = [-8, 23], Shield = [-6, 19], Arms = [-6, 21], Status = [-6, 23],
                Rooted = [0, 5], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.28, SocketOffset = [0, 4],
                ScaleLiftY = 28.0, StatusLiftY = 38.0, MountScaleGain = 0.18, MountScaleMax = 1.12
            },
            lich = {
                Rider = [-8, 28], Shield = [-6, 23], Arms = [-6, 25], Status = [-6, 29],
                Rooted = [0, 5], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.02,
                SocketScale = 1.30, SocketOffset = [0, 4],
                ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.16, MountScaleMax = 1.14
            },
            goblin = {
                Rider = [-7, 24], Shield = [-5, 19], Arms = [-5, 21], Status = [-5, 23],
                Rooted = [0, 3], RootedScale = 0.68, Mount = [0, 0], MountScale = 0.98,
                SocketScale = 1.26, SocketOffset = [0, 4],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.16, MountScaleMax = 1.08
            },
            orc = {
                Rider = [-9, 29], Shield = [-6, 23], Arms = [-7, 25], Status = [-6, 29],
                Rooted = [0, 7], RootedScale = 0.80, Mount = [0, -1], MountScale = 1.04,
                SocketScale = 1.31, SocketOffset = [0, 5],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.14, MountScaleMax = 1.16
            },
            ghost = {
                Rider = [-9, 22], Shield = [-7, 18], Arms = [-7, 20], Status = [-6, 23],
                Rooted = [0, 4], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00,
                SocketScale = 1.28, SocketOffset = [0, 4],
                ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.16, MountScaleMax = 1.10
            }
        }
    }
};
M.Visuals <- V;

// ───────────────────────── Safe Utilities ─────────────────────────
local unwrapActor = function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return null;
    return _actor instanceof ::WeakTableRef ? _actor.get() : _actor;
};

V.getVis <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return null;
    try { return _actor.m.PaleMountVis; }
    catch (e) { return null; }
};

V.ensureVis <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return null;
    local vis = this.getVis(_actor);
    if (vis != null)
        return vis;
    vis = {
        Active = false,
        BackReady = false,
        SavedAlwaysOffset = false,
        SavedOffsets = {},
        SavedScales = {},
        SavedShakeLayers = null,
        RiderDelta = null,
        ShieldDelta = null,
        ShieldMotion = null,
        ArmsDelta = null,
        AppliedFlip = false,
        AppliedMount = "",
        AppliedVariant = 0,
        AppliedSpectralVariant = 0,
        AppliedArmor = "",
        AppliedArmorDamaged = false,
        AppliedInjured = false,
        AppliedSpectral = false,
        AppliedSpectralHorse = false,
        AppliedArchetype = "human",
        TorsoFactor = 1.0,
        AppliedBodyScale = 1.0
    };
    try { _actor.m.PaleMountVis = vis; }
    catch (e) { return null; }
    return vis;
};

// Always check brush equality before calling setBrush to avoid atlas reload hitches.
V.setBrushIfChanged <- function( _sprite, _brush )
{
    if (_sprite == null || typeof _brush != "string" || _brush == "")
        return false;
    if (_sprite.HasBrush && _sprite.getBrush().Name == _brush)
        return false;
    _sprite.setBrush(_brush);
    return true;
};

V.hasSpectralWarhorseArt <- function()
{
    return ::doesBrushExist("pale_mount_back_spectral_warhorse") && ::doesBrushExist("pale_mount_front_spectral_warhorse");
};

V.hasMountArt <- function( _mountID )
{
    if (typeof _mountID != "string" || _mountID == "")
        return false;
    return ::doesBrushExist("pale_mount_back_" + _mountID) && ::doesBrushExist("pale_mount_front_" + _mountID);
};

// Resolve per-variant mount brush with graceful fallback to canonical v0 brush.
V.resolveMountLayerBrush <- function( _mountID, _part, _variant = 0 )
{
    local baseBrush = "pale_mount_" + _part + "_" + _mountID;
    if (_variant > 0)
    {
        local varBrush = baseBrush + "_v" + _variant;
        if (::doesBrushExist(varBrush))
            return varBrush;
    }
    return baseBrush;
};

V.resolveArmorBrushes <- function( _armorID, _damaged, _familyID = "" )
{
    local out = { Back = null, Front = null };
    if (typeof _armorID != "string" || _armorID == "")
        return out;
    local fam = (typeof _familyID == "string" && _familyID != "") ? ("_" + _familyID) : "";
    local pick = function( _side )
    {
        local cands = [];
        if (fam != "")
        {
            if (_damaged)
                cands.push("pale_marmor_" + _side + "_" + _armorID + fam + "_damaged");
            cands.push("pale_marmor_" + _side + "_" + _armorID + fam);
        }
        if (_damaged)
            cands.push("pale_marmor_" + _side + "_" + _armorID + "_damaged");
        cands.push("pale_marmor_" + _side + "_" + _armorID);
        foreach (bn in cands)
        {
            if (::doesBrushExist(bn))
                return bn;
        }
        return null;
    };
    out.Back = pick("back");
    out.Front = pick("front");
    return out;
};

// ───────────────────────── Dynamic Hexwraith Spectral Knight Registration ─────────────────────────
// Hooks combat.nut ghost look tables at runtime without modifying combat.nut.
V.installSpectralKnightHooks <- function()
{
    if (this.SpectralHooksInstalled)
        return;
    this.SpectralHooksInstalled = true;

    if ("GhostVariantUnits" in S && S.GhostVariantUnits != null)
        S.GhostVariantUnits.spectral_knight <- true;
    if ("GhostBranchTints" in S && S.GhostBranchTints != null)
        S.GhostBranchTints.spectral_knight <- "#7ef2ff";

    if ("resolveGhostVariantBrushes" in S && typeof S.resolveGhostVariantBrushes == "function")
    {
        local origResolve = S.resolveGhostVariantBrushes;
        S.resolveGhostVariantBrushes = function( _flags, _branchKey )
        {
            local res = origResolve.call(this, _flags, _branchKey);
            if (_branchKey == "spectral_knight" && (res == null || !res.Bespoke))
            {
                if (::doesBrushExist("pale_ghost_spectral_knight_body_01") && ::doesBrushExist("pale_ghost_spectral_knight_head_01"))
                    return {
                        Body = "pale_ghost_spectral_knight_body_01",
                        Head = "pale_ghost_spectral_knight_head_01",
                        Bespoke = true
                    };
            }
            return res;
        };
    }

    if ("applyUndeadLook" in S && typeof S.applyUndeadLook == "function")
    {
        local origApply = S.applyUndeadLook;
        S.applyUndeadLook = function( _bro )
        {
            origApply.call(this, _bro);
            if (_bro == null || ::MSU.isNull(_bro))
                return;
            local bg = null;
            try { bg = this.getUndeadBackground(_bro); } catch (e) { bg = null; }
            if (bg == null)
                return;
            local isSpecKnight = false;
            try { isSpecKnight = bg.m.PaleGhost && bg.m.PaleBranch == "spectral_knight"; } catch (e) { isSpecKnight = false; }
            if (!isSpecKnight)
                return;
            local white = ::createColor("#ffffff");
            local changed = false;
            foreach (layer in ["body", "head"])
            {
                if (!_bro.hasSprite(layer))
                    continue;
                local sp = _bro.getSprite(layer);
                if (sp.Alpha != V.SpectralRiderAlpha)
                {
                    sp.Alpha = V.SpectralRiderAlpha;
                    changed = true;
                }
                sp.Color = white;
            }
            if (changed)
            {
                try { _bro.setDirty(true); } catch (e) {}
            }
        };
    }
};
V.installSpectralKnightHooks();

// ───────────────────────── Archetype & Anchor Math ─────────────────────────
V.getBodyScale <- function( _actor )
{
    if (_actor==null || ::MSU.isNull(_actor) || !_actor.isAlive() || _actor.isDying()) return 1.0;
    try
    {
        if (_actor.hasSprite("body"))
        {
            local s = _actor.getSprite("body").Scale;
            // Layout is based on the unmounted size. Do not feed our own
            // torso adjustment back into the mount and socket calculations.
            local vis = this.getVis(_actor);
            if (vis != null && vis.Active && vis.TorsoFactor != 1.0 && "body" in vis.SavedScales
                && ::fabs(s - vis.SavedScales.body * vis.TorsoFactor) < 0.001)
                return vis.SavedScales.body;
            if (typeof s == "float" || typeof s == "integer")
                return s.tofloat();
        }
    }
    catch (e) {}
    return 1.0;
};

V.getRiderArchetype <- function( _actor )
{
    local flags = null;
    try { flags = _actor.getFlags(); } catch (e) { flags = null; }
    if (flags != null)
    {
        if (flags.has("PaleLichArt"))
            return "lich";
        if (flags.has("goblin"))
            return "goblin";
        if (flags.has("orc"))
            return "orc";
    }
    if (M.isGhostRider(_actor))
        return "ghost";
    local bodyBrush = "";
    try
    {
        if (_actor.hasSprite("body") && _actor.getSprite("body").HasBrush)
            bodyBrush = _actor.getSprite("body").getBrush().Name;
    }
    catch (e) { bodyBrush = ""; }
    if (bodyBrush == "pale_lich_body")
        return "lich";
    if (bodyBrush.find("bust_goblin") == 0 || bodyBrush.find("bgpu_bust_goblin") == 0)
        return "goblin";
    if (bodyBrush.find("bust_orc") == 0 || bodyBrush.find("bgpu_bust_orc") == 0 || bodyBrush.find("bust_rf_zombie_orc") == 0)
        return "orc";
    if (bodyBrush.find("pale_ghost") == 0 || bodyBrush.find("bust_ghost") == 0 || bodyBrush.find("bust_rf_banshee") == 0)
        return "ghost";
    local scale = this.getBodyScale(_actor);
    if (scale > 1.03)
        return "undead_scaled";
    return "human";
};

// Left-native Orc & Goblin sprite layers (body/head/armor/helmet/injury + custom pale_orc_flight / pale_goblin_flight trim & mask).
// Never includes right-native pale_mount_* layers or right-native arms_icon / shield_icon (e.g. shield_orc_01), which actor.onFactionChanged flips via !isAlliedWithPlayer().
V.LeftNativeGreenskinLayers <- [
    "quiver",
    "body",
    "old_body",
    "body_detail",
    "tattoo_body",
    "scar_body",
    "injury_body",
    "body_injury",
    "body_blood",
    "body_blood_always",
    "dirt",
    "armor",
    "surcoat",
    "armor_upgrade",
    "armor_upgrade_back",
    "armor_upgrade_front",
    "rf_cape",
    "rf_surcoat_adornment",
    "head",
    "old_head",
    "head_detail",
    "tattoo_head",
    "scar_head",
    "injury",
    "helmet",
    "helmet_damage",
    "rf_helmet_adornment",
    "head_blood",
    "status_rage",
    "body_rage"
];

V.isLeftNativeGreenskin <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return false;
    local isPl = false;
    try { isPl = ::isKindOf(_actor, "player"); } catch (e0) { isPl = false; }
    if (isPl)
        return false;

    try
    {
        local flags = _actor.getFlags();
        if (flags != null && (flags.has("orc") || flags.has("goblin")))
            return true;
    }
    catch (e1) {}

    try
    {
        local skills = _actor.getSkills();
        if (skills != null && (skills.hasSkill("racial.rf_orc") || skills.hasSkill("racial.orc") || skills.hasSkill("racial.orc_shaman")
            || skills.hasSkill("racial.goblin") || skills.hasSkill("racial.rf_goblin") || skills.hasSkill("racial.goblin_ambusher")
            || skills.hasSkill("racial.goblin_shaman") || skills.hasSkill("racial.rf_goblin_wolfrider")))
        {
            return true;
        }
    }
    catch (e2) {}

    local bodyBrush = "";
    try
    {
        if (_actor.hasSprite("body") && _actor.getSprite("body").HasBrush)
            bodyBrush = _actor.getSprite("body").getBrush().Name;
    }
    catch (e3) { bodyBrush = ""; }
    return bodyBrush.find("bust_orc") == 0 || bodyBrush.find("bust_goblin") == 0
        || bodyBrush.find("bgpu_bust_orc") == 0 || bodyBrush.find("bgpu_bust_goblin") == 0
        || bodyBrush.find("bust_rf_zombie_orc") == 0;
};

// Human heraldic trim is not part of the engine's default faction flip list.
V.syncRiderFacing <- function( _actor )
{
    if (_actor.hasSprite("rf_surcoat_adornment"))
    {
        local trim = _actor.getSprite("rf_surcoat_adornment");
        if (trim.HasBrush && trim.getBrush().Name.find("pale_rider_noble_") == 0)
            trim.setHorizontalFlipping(!_actor.isAlliedWithPlayer());
    }
    // Recruited goblins use right-native custom portraits with the original
    // left-native body. Match the individual brush, not the human player class.
    if (_actor.getFlags().has("FH_GoblinBrother"))
    {
        local ally = _actor.isAlliedWithPlayer();
        foreach (id in ["body","injury_body","body_blood","body_blood_always","head","injury","armor","helmet","helmet_damage"])
        {
            if (!_actor.hasSprite(id)) continue;
            local part = _actor.getSprite(id);
            if (!part.HasBrush) continue;
            local name = part.getBrush().Name;
            local left = name.find("bust_goblin_")==0 || name.find("bust_fh_sapper_coat")==0;
            if (left || name.find("bust_fh_")==0) part.setHorizontalFlipping(left ? ally : !ally);
        }
        return true;
    }
    return this.syncLeftNativeGreenskinFacing(_actor);
};

V.syncLeftNativeGreenskinFacing <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (!this.isLeftNativeGreenskin(_actor))
        return false;
    local flip = false;
    try { flip = _actor.isAlliedWithPlayer(); } catch (e) { flip = false; }
    foreach (layer in this.LeftNativeGreenskinLayers)
    {
        if (_actor.hasSprite(layer))
        {
            local part = _actor.getSprite(layer);
            local nativeRight = false;
            if (part.HasBrush)
            {
                local name = part.getBrush().Name;
                if (layer=="helmet" || layer=="armor" || layer=="helmet_damage")
                {
                    nativeRight = name.find("bust_fh_goblin_cap")==0 || name.find("bust_fh_scout_coat")==0 ||
                        name.find("bust_fh_tamer_coat")==0 || name.find("bust_fh_poisoner_coat")==0;
                }
                else if (name.find("fh_unit_")==0 && name.find("fh_unit_orc_")!=0)
                {
                    // fh_unit_orc_* and fh_clan_* are left-native (mirrored at pack time);
                    // all non-orc fh_unit_* portraits/beasts are right-native.
                    nativeRight = true;
                }
            }
            part.setHorizontalFlipping(nativeRight ? !flip : flip);
        }
    }
    return true;
};

// Return an empty name for the hands-free pose. Never change the loadout
// or the native icon offsets to accommodate the decorative insert.
V.reinHand <- function( _actor )
{
    local arch = this.getRiderArchetype(_actor);
    if (arch == "ghost") return "";
    local items = _actor.getItems();
    local main = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
    local off = items.getItemAtSlot(::Const.ItemSlot.Offhand);
    local types = ::Const.Items.ItemType;
    local shield = off != null && off != -1 && off.isItemType(types.Shield);
    if (off != null && off != -1 && !shield) return "";
    if (main != null && main != -1)
    {
        if (main.isItemType(types.RangedWeapon) || main.isItemType(types.TwoHanded)
            || !main.isItemType(types.MeleeWeapon) || M.isPolearm(main) || M.isLong(main))
            return "";
        if (M.isSpear(main) && shield) return "";
    }
    local hand = "leather";
    local armor = items.getItemAtSlot(::Const.ItemSlot.Body);
    local body = "";
    if (_actor.hasSprite("body") && _actor.getSprite("body").HasBrush)
        body = _actor.getSprite("body").getBrush().Name;
    if (arch == "lich" || arch == "orc") hand = "iron";
    else if (_actor.getFlags().has("skeleton") || body.find("skeleton") != null || S.isSkeletonFamily(_actor))
        hand = "bone";
    else if (body.find("zombie") == null && !_actor.getFlags().has("zombie") && armor != null && armor != -1)
    {
        local durability = armor.getConditionMax();
        if (durability >= 220) hand = "iron";
        else if (durability >= 90) hand = "mail";
    }
    return hand + (shield || arch == "goblin" ? "_short" : "");
};

// Must match SADDLE_SHIFT in art/cavalry_lances/build_lances_art.py.
V.LanceSaddleShift <- 17;

// Keep native weapon facing and rotation. Offset only the mounted anchors.
V.fitHandhelds <- function( _actor, _layout, _familyID, _flip )
{
    local items = _actor.getItems();
    local main = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
    local off = items.getItemAtSlot(::Const.ItemSlot.Offhand);
    local types = ::Const.Items.ItemType;
    local sign = _flip ? -1 : 1;
    local shield = off != null && off != -1 && off.isItemType(types.Shield);
    // The near wing and neck cover the lower grip on airborne and folded rigs.
    // Apply these to the newly computed seat, never the animated sprite offset.
    if (_familyID in S.Flight.FlyingFamilies)
    {
        local broad = _familyID == "gryphon" || _familyID == "wyvern";
        if (shield)
        {
            _layout.Shield.X += (broad ? -4 : -2) * sign;
            _layout.Shield.Y += 1;
        }
        if (main == null || main == -1) return;
        if (main.isItemType(types.RangedWeapon))
        {
            local thrown = main.isWeaponType(::Const.Items.WeaponType.Throwing);
            _layout.Arms.X -= (thrown ? 21 : (broad ? 22 : 19)) * sign;
            _layout.Arms.Y += thrown ? 4 : -4;
            // Leave the bat's ear clear without bringing the upper bow limb across the rider's mouth.
            if (_familyID == "giant_bat" && main.isWeaponType(::Const.Items.WeaponType.Bow))
            {
                _layout.Arms.X += 3 * sign;
                _layout.Arms.Y -= 6;
            }
        }
        else if (main.isItemType(types.MeleeWeapon))
        {
            local lance = M.isLance(main), longGrip = M.isSpear(main) || M.isPolearm(main) || main.isItemType(types.TwoHanded);
            local green = _layout.Archetype == "goblin";
            local offset = lance ? this.LanceSaddleShift - 18 : (longGrip ? -7 : (shield ? -18 : -12));
            _layout.Arms.X += offset * sign;
            _layout.Arms.Y -= lance ? 3 : (longGrip || green ? 8 : 6);
        }
        return;
    }
    if (shield)
    {
        _layout.Shield.X += (_familyID == "camel" ? -3 : 2) * sign;
        _layout.Shield.Y -= (_familyID == "horse" || _familyID == "camel" || _familyID == "serpent") ? 9 : 5;
    }
    if (main == null || main == -1) return;
    if (main.isItemType(types.RangedWeapon))
    {
        _layout.Arms.X -= 14 * sign;
        _layout.Arms.Y -= 6;
    }
    else if (main.isItemType(types.MeleeWeapon))
    {
        if (main.isItemType(types.TwoHanded) || M.isPolearm(main))
        {
            _layout.Arms.X -= 9 * sign;
            _layout.Arms.Y -= 12;
        }
        else
        {
            _layout.Arms.X -= (shield ? 13 : 6) * sign;
            _layout.Arms.Y -= M.isSpear(main) ? 9 : (_layout.Archetype=="goblin" ? 9 : 5);
            // The lance art is placed for a man on foot; in the saddle it sits further forward.
            if (M.isLance(main))
                _layout.Arms.X += this.LanceSaddleShift * sign;
        }
    }
};

V.computeLayout <- function( _actor, _familyID, _flip, _mountID = "" )
{
    return this.layoutFor(this.getRiderArchetype(_actor), this.getBodyScale(_actor), _familyID, _flip, _mountID);
};

// Each art family has an authored reference seat. Measure the change in the
// saddle's support height after mount and pedestal scaling, excluding wings,
// plumes and armor silhouettes. Preserve the same pose across damage/skin swaps.
V.SeatRadius <- { horse=48, camel=47, wolf=43, hyena=41, boar=43, spider=49, hellhound=43, serpent=44,
    pegasus=43, gryphon=45, wyvern=49, raptor=38, giant_bat=34, vulture=36 };
V.seatAdjustment <- function( id, family, ratio )
{
    if (id=="" || !(family in this.SeatRadius)) return 0;
    local size = S.Flight.getMountSizeValue(id);
    local standard = family in S.Flight.GroundFamilySizes ? S.Flight.GroundFamilySizes[family] :
        (family in S.Flight.FlyingFamilies ? S.Flight.FlyingFamilies[family].Size : size);
    local rise = (ratio - 1.0) * this.SeatRadius[family] + (size-standard)*1.25;
    if (id=="giant_spider" || id=="undead_giant_spider") rise += 1;
    if (id=="knight_warhorse" || id=="hellwolf_king" || id=="ironmane_boar") rise += 1;
    return ::Math.max(-6, ::Math.min(7, ::Math.round(rise).tointeger()));
};

V.layoutFor <- function( _archetype, _scale, _familyID, _flip, _mountID = "" )
{
    local arch = _archetype, scale = _scale;
    local famTable = _familyID in this.Profiles ? this.Profiles[_familyID] : this.Profiles.horse;
    local p = arch in famTable ? famTable[arch] : famTable.human;

    local extraScale = scale > 1.0 ? (scale - 1.0) : 0.0;
    // Keep hands, equipment and status aligned with the taller seat.
    // The socket, ground effects and mount stay at their original anchors.
    local seatLift = (_familyID == "horse" || _familyID == "camel" || _familyID == "serpent") ? 5 : 0;
    local liftY = seatLift + ::Math.round(extraScale * p.ScaleLiftY).tointeger();
    local statusLiftY = seatLift + ::Math.round(extraScale * p.StatusLiftY).tointeger();
    local tierScale = (typeof _mountID == "string" && _mountID in this.MountTierScale) ? this.MountTierScale[_mountID] : 1.0;
    local mountScale = (p.MountScale + extraScale * p.MountScaleGain) * tierScale;
    local maxScale = p.MountScaleMax * (tierScale > 1.0 ? tierScale : 1.0);
    if (mountScale > maxScale)
        mountScale = maxScale;

    // Coupled SocketScale <= 1.32 cap: proportionally clamp mountScale if the pedestal hits 1.32
    // so no mount bust ever overflows its circular socket rim across any archetype or rider size.
    local socketScale = p.SocketScale * (mountScale / p.MountScale);
    if (_mountID == "giant_spider" || _mountID == "undead_giant_spider") socketScale = 1.18;
    if (socketScale > 1.32)
    {
        mountScale = mountScale * (1.32 / socketScale);
        socketScale = 1.32;
    }

    local seatDelta = (typeof _mountID == "string" && "MountSeatDelta" in this && _mountID in this.MountSeatDelta) ? this.MountSeatDelta[_mountID] : null;
    local dx = seatDelta != null ? seatDelta[0] : 0;
    local dy = (seatDelta != null ? seatDelta[1] : 0) + this.seatAdjustment(_mountID, _familyID, mountScale / p.MountScale);
    local sign = _flip ? -1 : 1;
    return {
        Archetype = arch,
        BodyScale = scale,
        MountScale = mountScale,
        SocketScale = socketScale,
        Socket = { X = p.SocketOffset[0] * sign, Y = p.SocketOffset[1] },
        SeatAdjust = dy,
        Rider = { X = (p.Rider[0] + dx) * sign, Y = p.Rider[1] + dy + liftY },
        Shield = { X = (p.Shield[0] + dx) * sign, Y = p.Shield[1] + dy + liftY },
        Arms = { X = (p.Arms[0] + dx) * sign, Y = p.Arms[1] + dy + liftY },
        Status = { X = (p.Status[0] + dx) * sign, Y = p.Status[1] + dy + statusLiftY },
        Rooted = { X = p.Rooted[0] * sign, Y = p.Rooted[1] },
        RootedScale = p.RootedScale,
        Mount = { X = p.Mount[0] * sign, Y = p.Mount[1] }
    };
};

V.getPoseKey <- function( _actor )
{
    return this.getRiderArchetype(_actor) + "_" + ::Math.round(this.getBodyScale(_actor) * 1000).tointeger();
};

// Seat of one rider build on every mount for the camp preview: [rider X, rider Y, mount scale, socket scale, hand lift].
V.getPoseTable <- function( _archetype, _scale )
{
    local ret = {}, add = function( _id, _family )
    {
        local l = M.Visuals.layoutFor(_archetype, _scale, _family, false, _id);
        ret[_id] <- [l.Rider.X - l.Mount.X, l.Rider.Y - l.Mount.Y, l.MountScale, l.SocketScale, l.SeatAdjust];
    };
    foreach (id, def in M.Mounts)
        add(id, def.Family);
    add("spectral_warhorse", "horse");
    return ret;
};

// The engine sizes a portrait from the layers' own size and ignores their offset, so a rider lifted
// into the saddle loses the top of the head. A tall blank layer (art/pale_mount_canvas) makes room.
// It counts only while OpenCanvas is set: every other portrait of the same actor leaves it out.
V.CanvasID <- "pale_mount_canvas";
V.OpenCanvas <- false;
V.getRiderFigure <- function( _actor )
{
    local layers = this.AllMountSpriteIDs.filter(@(_, id) _actor.hasSprite(id)), ret = "";
    this.OpenCanvas = true;
    try { ret = _actor.getImagePath(layers); } catch (e) { ret = ""; }
    this.OpenCanvas = false;
    return ret;
};

// ───────────────────────── 4-Layer Sprite Stack Management ─────────────────────────
V.ensureFrontSprites <- function( _actor )
{
    if (_actor == null)
        return;
    foreach (id in this.FrontSpriteIDs)
    {
        if (!_actor.hasSprite(id))
        {
            try
            {
                local spr = _actor.addSprite(id);
                if (spr != null)
                    spr.Visible = false;
            }
            catch (e) {}
        }
    }
};

V.snapshotSprite <- function( _actor, _id )
{
    if (!_actor.hasSprite(_id))
        return null;
    local spr = _actor.getSprite(_id);
    local snap = {
        ID = _id,
        Brush = "",
        Visible = false,
        Color = null,
        Saturation = 1.0,
        Scale = 1.0,
        Alpha = 255,
        Rotation = 0.0,
        Flip = false,
        Offset = null
    };
    try { if (spr.HasBrush) snap.Brush = spr.getBrush().Name; } catch (e) {}
    try { snap.Visible = spr.Visible; } catch (e) {}
    try { snap.Color = spr.Color; } catch (e) {}
    try { snap.Saturation = spr.Saturation; } catch (e) {}
    try { snap.Scale = spr.Scale; } catch (e) {}
    try { snap.Alpha = spr.Alpha; } catch (e) {}
    try { snap.Rotation = spr.Rotation; } catch (e) {}
    try { snap.Flip = spr.isFlippedHorizontally(); } catch (e) {}
    try
    {
        local off = _actor.getSpriteOffset(_id);
        if (off != null)
            snap.Offset = { X = off.X, Y = off.Y };
    }
    catch (e) {}
    return snap;
};

V.restoreSpriteSnap <- function( _actor, _spr, _snap )
{
    if (_spr == null || _snap == null)
        return;
    try
    {
        if (_snap.Brush != "")
            _spr.setBrush(_snap.Brush);
    }
    catch (e) {}
    try { _spr.Visible = _snap.Visible; } catch (e) {}
    try { if (_snap.Color != null) _spr.Color = _snap.Color; } catch (e) {}
    try { _spr.Saturation = _snap.Saturation; } catch (e) {}
    try { _spr.Scale = _snap.Scale; } catch (e) {}
    try { _spr.Alpha = _snap.Alpha; } catch (e) {}
    try { _spr.Rotation = _snap.Rotation; } catch (e) {}
    try { _spr.setHorizontalFlipping(_snap.Flip); } catch (e) {}
    try
    {
        if (_snap.Offset != null)
            _actor.setSpriteOffset(_snap.ID, ::createVec(_snap.Offset.X, _snap.Offset.Y));
    }
    catch (e) {}
    if (_snap.ID == "arrow")
    {
        try { _actor.setSpriteColorization("arrow", false); } catch (e) {}
    }
};

// Inserts back mount sprites strictly above socket/background/status_rooted_back/arrow
// and strictly below quiver/body/armor, using native insertSprite + bottom-layer hoist.
V.ensureBackSprites <- function( _actor )
{
    if (_actor == null || _actor.hasSprite("pale_mount_back"))
        return;

    local savedUnder = [];
    foreach (uid in this.UnderMountSpriteIDs)
    {
        local snap = this.snapshotSprite(_actor, uid);
        if (snap != null)
            savedUnder.push(snap);
    }

    // Insert back layers in reverse draw order so stack becomes: back, saddle, armor_back.
    for (local i = this.BackSpriteIDs.len() - 1; i >= 0; --i)
    {
        local mid = this.BackSpriteIDs[i];
        if (_actor.hasSprite(mid))
            continue;
        try
        {
            local spr = _actor.insertSprite(mid);
            if (spr != null)
                spr.Visible = false;
        }
        catch (e)
        {
            try
            {
                local fb = _actor.addSprite(mid);
                if (fb != null)
                    fb.Visible = false;
            }
            catch (e2) {}
        }
    }

    // Re-hoist under-mount sprites (socket -> background -> status_rooted_back -> arrow) back to bottom indices.
    for (local j = savedUnder.len() - 1; j >= 0; --j)
    {
        local snap = savedUnder[j];
        try
        {
            _actor.removeSprite(snap.ID);
            local re = _actor.insertSprite(snap.ID);
            this.restoreSpriteSnap(_actor, re, snap);
        }
        catch (e) {}
    }
};

V.ensureMountSprites <- function( _actor )
{
    this.ensureBackSprites(_actor);
    this.ensureFrontSprites(_actor);
    // Present before any portrait path is built, so that each path can include or omit it (player hook in mounts_hooks.nut).
    if (::isKindOf(_actor, "player"))
    {
        if (!_actor.hasSprite(this.CanvasID))
            _actor.addSprite(this.CanvasID).setBrush(this.CanvasID);
        else
            try { _actor.getSprite(this.CanvasID).Visible = true; } catch (e) {}
    }
};

// Keep the last native sample across appearance updates. Lowering starts at
// full height before the first render callback, never at the resting pose.
V.getShieldPose <- function( _actor )
{
    local out = { X = 0, Y = 0 };
    try
    {
        local items = _actor.getItems();
        if (items != null)
        {
            local app = items.getAppearance();
            if (_actor.m.IsRaisingShield || _actor.m.IsLoweringShield)
            {
                local vis = this.getVis(_actor);
                if (vis != null && vis.Active && vis.ShieldMotion != null)
                    return vis.ShieldMotion;
                if (_actor.m.IsRaisingShield) return out;
            }
            if (_actor.m.IsLoweringShield || (app != null && app.RaiseShield))
            {
                out.X = ::Const.Items.Default.RaiseShieldOffset.X;
                out.Y = ::Const.Items.Default.RaiseShieldOffset.Y;
            }
        }
    }
    catch (e) {}
    return out;
};

// ───────────────────────── Offset & Scale Snapshot / Exact Restoration ─────────────────────────
V.snapshotBaselines <- function( _actor, _vis )
{
    _vis.SavedOffsets = {};
    _vis.SavedScales = {};
    // Note: vanilla actors default to AlwaysApplySpriteOffset = false; goblin_wolfrider is excluded from PaleMount.
    _vis.SavedAlwaysOffset = false;

    local steadyShield = this.getShieldPose(_actor);
    local groups = [this.RiderBodyLayers, this.ShieldLayers, this.ArmsLayers, this.StatusLayers, this.RootedLayers, this.SocketLayers];
    foreach (group in groups)
    {
        foreach (id in group)
        {
            if (!_actor.hasSprite(id) || id in _vis.SavedOffsets)
                continue;
            try
            {
                local off = _actor.getSpriteOffset(id);
                local bx = off != null ? off.X : 0;
                local by = off != null ? off.Y : 0;
                // Strip steady raised-shield offset when snapshotting so applyMounted never double-lifts shield_icon.
                if (id == "shield_icon" && (steadyShield.X != 0 || steadyShield.Y != 0))
                {
                    bx -= steadyShield.X;
                    by -= steadyShield.Y;
                }
                _vis.SavedOffsets[id] <- { X = bx, Y = by };
            }
            catch (e)
            {
                _vis.SavedOffsets[id] <- { X = 0, Y = 0 };
            }
        }
    }

    foreach (rid in this.RootedLayers)
    {
        if (!_actor.hasSprite(rid))
            continue;
        try { _vis.SavedScales[rid] <- _actor.getSprite(rid).Scale; }
        catch (e) { _vis.SavedScales[rid] <- 0.55; }
    }
    foreach (sid in this.SocketLayers)
    {
        if (!_actor.hasSprite(sid))
            continue;
        try { _vis.SavedScales[sid] <- _actor.getSprite(sid).Scale; }
        catch (e) { _vis.SavedScales[sid] <- 1.0; }
    }

    try
    {
        if (_vis.SavedShakeLayers == null)
            _vis.SavedShakeLayers = _actor.m.ShakeLayers;
    }
    catch (e) {}
};

V.applyOffsetGroup <- function( _actor, _vis, _layerIDs, _delta )
{
    foreach (id in _layerIDs)
    {
        if (!_actor.hasSprite(id))
            continue;
        if (!(id in _vis.SavedOffsets))
        {
            try
            {
                local cur = _actor.getSpriteOffset(id);
                _vis.SavedOffsets[id] <- cur != null ? { X = cur.X, Y = cur.Y } : { X = 0, Y = 0 };
            }
            catch (e)
            {
                _vis.SavedOffsets[id] <- { X = 0, Y = 0 };
            }
        }
        local orig = _vis.SavedOffsets[id];
        try { _actor.setSpriteOffset(id, ::createVec(orig.X + _delta.X, orig.Y + _delta.Y)); }
        catch (e) {}
    }
};

V.applyMountTint <- function( _sprite, _isSpectral, _useSpectralHorse )
{
    if (_sprite == null)
        return;
    if (_useSpectralHorse)
    {
        // Bespoke Hexwraith spectral warhorse carries its own high-opacity cyan-steel art.
        _sprite.Color = ::createColor(this.NormalColorHex);
        _sprite.Alpha = this.SpectralHorseAlpha;
        _sprite.Saturation = this.NormalSaturation;
    }
    else if (_isSpectral)
    {
        // Non-horse spectral mounts use bright high-opacity ice-cyan tint (clearly legible on dark grass).
        _sprite.Color = ::createColor(this.SpectralColorHex);
        _sprite.Alpha = this.SpectralFallbackAlpha;
        _sprite.Saturation = this.SpectralFallbackSaturation;
    }
    else
    {
        _sprite.Color = ::createColor(this.NormalColorHex);
        _sprite.Alpha = this.NormalAlpha;
        _sprite.Saturation = this.NormalSaturation;
    }
};

// ───────────────────────── Core Apply / Sync / Restore ─────────────────────────
V.applyMounted <- function( _actor, _state, _setDirty = true )
{
    _actor = unwrapActor(_actor);
    if (_actor == null || _state == null || !_state.Riding || _state.Record == null)
    {
        if (_actor != null)
            this.restoreUnmounted(_actor, _setDirty);
        return false;
    }

    local mountID = _state.Record.Mount;
    local isSpectral = (_state.Rider == "spectral") || M.isGhostRider(_actor);
    local useSpectralHorse = isSpectral && _state.Family.ID == "horse" && this.hasSpectralWarhorseArt();

    // Graceful progressive degradation: only activate mount sprites & offsets when brushes exist.
    if (!useSpectralHorse && !this.hasMountArt(mountID))
    {
        this.restoreUnmounted(_actor, _setDirty);
        return false;
    }

    local vis = this.ensureVis(_actor);
    if (vis == null)
        return false;

    this.ensureMountSprites(_actor);
    if (!vis.Active)
        this.snapshotBaselines(_actor, vis);

    local flip = true;
    try { flip = !_actor.isAlliedWithPlayer(); } catch (e) { flip = false; }
    this.syncRiderFacing(_actor);

    local visualMountID = useSpectralHorse ? "spectral_warhorse" : mountID;
    local layout = this.computeLayout(_actor, _state.Family.ID, flip, visualMountID);
    this.fitHandhelds(_actor, layout, _state.Family.ID, flip);
    if (!_actor.m.IsRaisingShield && !_actor.m.IsLoweringShield)
        vis.ShieldMotion = null;
    local rec = _state.Record;
    local injured = rec.DurMax > 0 && (rec.Dur * 2 <= rec.DurMax);
    local armorID = typeof rec.Armor == "string" ? rec.Armor : "";
    local armorDef = M.getArmorDef(_state);
    // Armor renders intact when > 50%, damaged when 1..50%, and completely hidden at 0 durability (§5).
    local armorVisible = armorDef != null && rec.ArmorVal > 0;
    local armorDamaged = armorVisible && (rec.ArmorVal * 2 <= armorDef.Armor);
    // Hide physical iron barding on bespoke Hexwraith spectral warhorse and when durability reaches 0.
    local armorBrushes = (useSpectralHorse || !armorVisible) ? { Back = null, Front = null } : this.resolveArmorBrushes(armorID, armorDamaged, _state.Family.ID);

    local varIdx = useSpectralHorse ? M.spectralVariantOf(rec) : M.clampVariant(mountID, rec.Variant);
    local backBrush = this.resolveMountLayerBrush(visualMountID, "back", varIdx);
    local saddleBrush = this.resolveMountLayerBrush(visualMountID, "saddle", varIdx);
    local frontBrush = this.resolveMountLayerBrush(visualMountID, "front", varIdx);
    local injBrush = this.resolveMountLayerBrush(visualMountID, "inj", varIdx);
    local seatBrush = "pale_tack_" + visualMountID;
    if (visualMountID == "giant_spider" || visualMountID == "undead_giant_spider")
    {
        local skin = (visualMountID == "giant_spider" ? 0 : 4) + varIdx;
        local shell = armorVisible && armorID == "giant_spider_chitin_armor";
        local phase = shell ? (injured ? 4 : (armorDamaged ? 2 : 1)) : (injured ? 3 : 0);
        if (phase > 0)
        {
            local prefix = "fh_sp_" + skin + "_" + phase + "_";
            backBrush = prefix + "back";
            saddleBrush = prefix + "saddle";
            frontBrush = prefix + "front";
        }
        if (shell) armorBrushes = { Back = null, Front = null };
        injured = false;
        seatBrush = "";
    }
    local grip = isSpectral ? "" : this.reinHand(_actor);
    local handBrush = "pale_rein_" + grip;
    local seatDrop = this.SeatDrop[_state.Family.ID];

    local mountSlots = [
        { ID = "pale_mount_back", Brush = backBrush, Show = true },
        { ID = "pale_mount_saddle", Brush = saddleBrush, Show = ::doesBrushExist(saddleBrush) },
        { ID = "pale_mount_armor_back", Brush = armorBrushes.Back, Show = armorBrushes.Back != null },
        { ID = "pale_mount_front", Brush = frontBrush, Show = true },
        { ID = "pale_mount_armor_front", Brush = armorBrushes.Front, Show = armorBrushes.Front != null },
        { ID = "pale_mount_injury", Brush = injBrush, Show = injured && ::doesBrushExist(injBrush) },
        { ID = "pale_mount_tack", Brush = seatBrush, Show = seatBrush != "" && ::doesBrushExist(seatBrush) },
        { ID = "pale_mount_hand", Brush = handBrush, Show = grip != "" && ::doesBrushExist(handBrush) }
    ];

    local mountVec = ::createVec(layout.Mount.X, layout.Mount.Y);
    foreach (slot in mountSlots)
    {
        if (!_actor.hasSprite(slot.ID))
            continue;
        local spr = _actor.getSprite(slot.ID);
        if (slot.Show && slot.Brush != null)
        {
            this.setBrushIfChanged(spr, slot.Brush);
            spr.setHorizontalFlipping(flip);
            spr.Scale = layout.MountScale;
            this.applyMountTint(spr, isSpectral, useSpectralHorse);
            spr.Visible = true;
            local offset = slot.ID == "pale_mount_hand" ? ::createVec(layout.Mount.X, layout.Mount.Y + layout.SeatAdjust - ::Math.round(seatDrop * layout.MountScale).tointeger()) : mountVec;
            try { _actor.setSpriteOffset(slot.ID, offset); } catch (e) {}
        }
        else
        {
            spr.Visible = false;
        }
    }

    // Ensure Hexwraith Spectral Knight rider body/head retain crisp high opacity (250) even on loaded saves.
    if (isSpectral)
    {
        local isSpecKnight = false;
        try
        {
            local bg = S.getUndeadBackground(_actor);
            isSpecKnight = bg != null && bg.m.PaleGhost && bg.m.PaleBranch == "spectral_knight";
        }
        catch (e) { isSpecKnight = false; }
        if (isSpecKnight)
        {
            local white = ::createColor(this.NormalColorHex);
            foreach (rl in ["body", "head"])
            {
                if (_actor.hasSprite(rl))
                {
                    local rsp = _actor.getSprite(rl);
                    rsp.Alpha = this.SpectralRiderAlpha;
                    rsp.Color = white;
                }
            }
        }
    }

    // Symmetrically expand circular socket pedestal to cradle the legless mount convex bottom arc.
    this.applyOffsetGroup(_actor, vis, this.SocketLayers, layout.Socket);
    foreach (sid in this.SocketLayers)
    {
        if (!_actor.hasSprite(sid))
            continue;
        if (!(sid in vis.SavedScales))
        {
            try { vis.SavedScales[sid] <- _actor.getSprite(sid).Scale; }
            catch (e) { vis.SavedScales[sid] <- 1.0; }
        }
        try { _actor.getSprite(sid).Scale = vis.SavedScales[sid] * layout.SocketScale; } catch (e) {}
    }

    try { _actor.setAlwaysApplySpriteOffset(true); } catch (e) {}

    local shieldExtra = this.getShieldPose(_actor);

    this.applyOffsetGroup(_actor, vis, this.RiderBodyLayers, layout.Rider);
    // Frontier fh_unit_* portraits split head and body along a zero-overlap seam,
    // so shrinking body relative to head opens a visible neck gap. Keep 1:1 scale on fh_unit_*.
    local bodyBrush = _actor.hasSprite("body") && _actor.getSprite("body").HasBrush ? _actor.getSprite("body").getBrush().Name : "";
    local torsoFactor = bodyBrush.find("fh_unit_") == 0 ? 1.0 : (layout.Archetype == "orc" ? 0.90 : (layout.Archetype == "human" ? 0.94 : 1.0));
    if (torsoFactor != 1.0 || vis.TorsoFactor != 1.0)
    {
        foreach (id in this.SeatedTorsoLayers)
        {
            if (!_actor.hasSprite(id)) continue;
            local layer = _actor.getSprite(id);
            if (!(id in vis.SavedScales))
                vis.SavedScales[id] <- layer.Scale;
            else if (::fabs(layer.Scale - vis.SavedScales[id] * vis.TorsoFactor) > 0.001)
                vis.SavedScales[id] = layer.Scale;
            layer.Scale = vis.SavedScales[id] * torsoFactor;
        }
    }
    vis.TorsoFactor = torsoFactor;
    this.applyOffsetGroup(_actor, vis, this.ShieldLayers, { X = layout.Shield.X + shieldExtra.X, Y = layout.Shield.Y + shieldExtra.Y });
    this.applyOffsetGroup(_actor, vis, this.ArmsLayers, layout.Arms);
    this.applyOffsetGroup(_actor, vis, this.StatusLayers, layout.Status);
    this.applyOffsetGroup(_actor, vis, this.RootedLayers, layout.Rooted);

    foreach (rid in this.RootedLayers)
    {
        if (!_actor.hasSprite(rid))
            continue;
        try { _actor.getSprite(rid).Scale = layout.RootedScale; } catch (e) {}
    }

    // Merge mount sprites into BodyPart.Body (0) and BodyPart.All (2) shake lists so hit-shake moves rider & mount cohesively.
    try
    {
        if (vis.SavedShakeLayers != null && typeof vis.SavedShakeLayers == "array")
        {
            local combined = [];
            foreach (idx, layerList in vis.SavedShakeLayers)
            {
                if (typeof layerList == "array")
                {
                    local entry = clone layerList;
                    if (idx != ::Const.BodyPart.Head)
                        entry.extend(this.AllMountSpriteIDs);
                    combined.push(entry);
                }
                else
                {
                    combined.push(layerList);
                }
            }
            _actor.m.ShakeLayers = combined;
        }
    }
    catch (e) {}

    vis.Active = true;
    vis.RiderDelta = layout.Rider;
    vis.ShieldDelta = layout.Shield;
    vis.ArmsDelta = layout.Arms;
    vis.AppliedFlip = flip;
    vis.AppliedMount = mountID;
    vis.AppliedVariant = M.clampVariant(mountID, rec.Variant);
    vis.AppliedSpectralVariant = M.spectralVariantOf(rec);
    vis.AppliedArmor = armorID;
    vis.AppliedArmorDamaged = armorDamaged;
    vis.AppliedInjured = injured;
    vis.AppliedSpectral = isSpectral;
    vis.AppliedSpectralHorse = useSpectralHorse;
    vis.AppliedArchetype = layout.Archetype;
    vis.AppliedBodyScale = layout.BodyScale;

    if (_setDirty)
    {
        try { _actor.setDirty(true); } catch (e) {}
    }
    return true;
};

V.restoreUnmounted <- function( _actor, _setDirty = true )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return false;

    foreach (id in this.AllMountSpriteIDs)
    {
        if (_actor.hasSprite(id))
        {
            try { _actor.getSprite(id).Visible = false; } catch (e) {}
        }
    }

    local vis = this.getVis(_actor);
    if (vis == null || !vis.Active)
        return false;

    local steadyShield = this.getShieldPose(_actor);
    foreach (id, orig in vis.SavedOffsets)
    {
        if (_actor.hasSprite(id))
        {
            local rx = orig.X;
            local ry = orig.Y;
            if (id == "shield_icon" && (steadyShield.X != 0 || steadyShield.Y != 0))
            {
                rx += steadyShield.X;
                ry += steadyShield.Y;
            }
            try { _actor.setSpriteOffset(id, ::createVec(rx, ry)); } catch (e) {}
        }
    }
    foreach (sid, origScale in vis.SavedScales)
    {
        if (_actor.hasSprite(sid))
        {
            try { _actor.getSprite(sid).Scale = origScale; } catch (e) {}
        }
    }
    try { _actor.setAlwaysApplySpriteOffset(vis.SavedAlwaysOffset); } catch (e) {}
    try
    {
        if (vis.SavedShakeLayers != null)
            _actor.m.ShakeLayers = vis.SavedShakeLayers;
    }
    catch (e) {}

    vis.Active = false;
    vis.TorsoFactor = 1.0;
    vis.RiderDelta = null;
    vis.ShieldMotion = null;
    vis.ShieldDelta = null;
    vis.ArmsDelta = null;
    vis.AppliedMount = "";
    vis.AppliedVariant = 0;
    vis.AppliedSpectralVariant = 0;
    vis.AppliedArmor = "";
    vis.AppliedArmorDamaged = false;
    vis.AppliedInjured = false;
    vis.AppliedSpectral = false;
    vis.AppliedSpectralHorse = false;

    if (_setDirty)
    {
        try { _actor.setDirty(true); } catch (e) {}
    }
    return true;
};

// Heal sprite offsets/scales persisted by pre-fix saves before M.syncRider re-snapshots baselines.
// Engine entity.onSerialize writes every sprite's Offset and Scale into .sav; without stripping prior
// mount deltas on load, repeated save/load cycles accumulate N*Rider.Y lift, SocketScale^N, and 0.94^N torso shrink.
V.sanitizeDeserializedActor <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null || !_actor.hasSprite("pale_mount_back"))
        return false;

    local hadVisibleMount = false;
    foreach (id in this.AllMountSpriteIDs)
    {
        if (_actor.hasSprite(id))
        {
            try
            {
                local spr = _actor.getSprite(id);
                if (spr.Visible)
                {
                    hadVisibleMount = true;
                    spr.Visible = false;
                }
            }
            catch (e) {}
        }
    }

    local isHumanoid = false;
    try
    {
        isHumanoid = ::isKindOf(_actor, "human") || ::isKindOf(_actor, "player")
            || ::isKindOf(_actor, "skeleton") || ::isKindOf(_actor, "vampire");
    }
    catch (e) { isHumanoid = false; }
    if (!isHumanoid)
        return hadVisibleMount;

    local nativeScale = 1.0;
    if (_actor.hasSprite("head"))
    {
        try
        {
            local hs = _actor.getSprite("head").Scale;
            if ((typeof hs == "float" || typeof hs == "integer") && hs > 0.2 && hs < 3.0)
                nativeScale = hs.tofloat();
        }
        catch (e) {}
    }

    local corrupted = hadVisibleMount;
    if (!corrupted)
    {
        foreach (id in ["body", "head", "armor", "helmet", "socket", "background", "arms_icon"])
        {
            if (!_actor.hasSprite(id))
                continue;
            try
            {
                local off = _actor.getSpriteOffset(id);
                if (off != null && (::fabs(off.X) > 0.01 || ::fabs(off.Y) > 0.01))
                {
                    corrupted = true;
                    break;
                }
            }
            catch (e) {}
        }
    }
    if (!corrupted)
    {
        foreach (sid in this.SocketLayers)
        {
            if (!_actor.hasSprite(sid))
                continue;
            try
            {
                if (::fabs(_actor.getSprite(sid).Scale - 1.0) > 0.005)
                {
                    corrupted = true;
                    break;
                }
            }
            catch (e) {}
        }
    }
    if (!corrupted && _actor.hasSprite("body"))
    {
        try
        {
            if (::fabs(_actor.getSprite("body").Scale - nativeScale) > 0.005)
                corrupted = true;
        }
        catch (e) {}
    }
    if (!corrupted)
        return false;

    try { _actor.setAlwaysApplySpriteOffset(false); } catch (e) {}
    local zero = ::createVec(0, 0);
    foreach (group in [this.RiderBodyLayers, this.ArmsLayers, this.StatusLayers, this.SocketLayers])
    {
        foreach (id in group)
        {
            if (_actor.hasSprite(id))
            {
                try { _actor.setSpriteOffset(id, zero); } catch (e) {}
            }
        }
    }
    if ((::isKindOf(_actor, "skeleton") || ::isKindOf(_actor, "vampire")) && _actor.hasSprite("hair"))
    {
        try { _actor.setSpriteOffset("hair", ::createVec(0, -3)); } catch (e) {}
    }
    local shieldPose = this.getShieldPose(_actor);
    if (_actor.hasSprite("shield_icon"))
    {
        try { _actor.setSpriteOffset("shield_icon", ::createVec(shieldPose.X, shieldPose.Y)); } catch (e) {}
    }
    local rootOff = ::createVec(0, 5);
    foreach (rid in this.RootedLayers)
    {
        if (_actor.hasSprite(rid))
        {
            try { _actor.setSpriteOffset(rid, rootOff); } catch (e) {}
            try { _actor.getSprite(rid).Scale = 0.55; } catch (e) {}
        }
    }
    foreach (sid in this.SocketLayers)
    {
        if (_actor.hasSprite(sid))
        {
            try { _actor.getSprite(sid).Scale = 1.0; } catch (e) {}
        }
    }
    foreach (tid in this.SeatedTorsoLayers)
    {
        if (_actor.hasSprite(tid))
        {
            try { _actor.getSprite(tid).Scale = nativeScale; } catch (e) {}
        }
    }
    try { _actor.m.PaleMountVis = null; } catch (e) {}
    return true;
};

// Re-entrant world-save suspension: C++ serializes entity sprite tables (including Scale & Offset)
// BEFORE invoking Squirrel player.onSerialize, so mounted visuals must be stripped around
// world_state.saveCampaign / autosave / onSerialize and immediately restored afterwards.
V.SerializeDepth <- 0;

V.collectMountedActors <- function()
{
    local out = [];
    local seen = {};
    local addRoster = function( _roster )
    {
        if (_roster == null)
            return;
        local list = null;
        try { list = _roster.getAll(); } catch (e) { list = null; }
        if (list == null)
            return;
        foreach (bro in list)
        {
            if (bro == null || ::MSU.isNull(bro))
                continue;
            local id = 0;
            try { id = bro.getID(); } catch (e) { id = 0; }
            if (id != 0 && id in seen)
                continue;
            if (id != 0)
                seen[id] <- true;
            out.push(bro);
        }
    };
    if ("World" in ::getroottable() && ::World != null)
    {
        try { addRoster(::World.getPlayerRoster()); } catch (e) {}
        try
        {
            if ("EntityManager" in ::World && ::World.EntityManager != null)
            {
                foreach (s in ::World.EntityManager.getSettlements())
                {
                    if (s == null || ::MSU.isNull(s))
                        continue;
                    local flags = null;
                    try { flags = s.getFlags(); } catch (eF) { flags = null; }
                    if (flags != null && flags.has("RosterSeed"))
                    {
                        try { addRoster(::World.getRoster(flags.get("RosterSeed"))); } catch (eR1) {}
                        try { addRoster(::World.getRoster(s.getID())); } catch (eR2) {}
                    }
                }
            }
        }
        catch (e) {}
    }
    return out;
};

V.suspendMountedRoster <- function()
{
    local saved = [];
    foreach (bro in this.collectMountedActors())
    {
        local vis = this.getVis(bro);
        local state = M.getState(bro);
        if (vis != null && vis.Active)
        {
            saved.push({
                Actor = bro,
                State = state,
                ShieldMotion = vis.ShieldMotion
            });
            this.restoreUnmounted(bro, false);
        }
    }
    return saved;
};

V.resumeMountedRoster <- function( _saved )
{
    if (_saved == null)
        return;
    foreach (entry in _saved)
    {
        if (entry == null || entry.Actor == null || ::MSU.isNull(entry.Actor))
            continue;
        local st = entry.State != null ? entry.State : M.getState(entry.Actor);
        if (st != null && st.Riding)
        {
            this.applyMounted(entry.Actor, st, false);
            if (entry.ShieldMotion != null)
            {
                local vis = this.getVis(entry.Actor);
                if (vis != null)
                    vis.ShieldMotion = entry.ShieldMotion;
            }
        }
    }
};

V.refreshActor <- function( _actor, _setDirty = true )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return;
    local state = M.getState(_actor);
    if (state != null && state.Riding)
        this.applyMounted(_actor, state, _setDirty);
    else
        this.restoreUnmounted(_actor, _setDirty);
};

V.refreshFlipAndOffsets <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return;
    local state = M.getState(_actor);
    if (state != null && state.Riding)
        this.applyMounted(_actor, state);
    else
    {
        local vis = this.getVis(_actor);
        if (vis != null && vis.Active)
            this.restoreUnmounted(_actor);
    }
};

V.refreshInjuryAndArmor <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return;
    local state = M.getState(_actor);
    if (state != null && state.Riding)
        this.applyMounted(_actor, state);
    else
    {
        local vis = this.getVis(_actor);
        if (vis != null && vis.Active)
            this.restoreUnmounted(_actor);
    }
};

// ───────────────────────── Ground Wreck Decal on Mount Destroyed ─────────────────────────
V.spawnWreckDecal <- function( _actor, _state )
{
    _actor = unwrapActor(_actor);
    if (_actor == null || _state == null || _state.Mount == null || _state.Family == null)
        return false;
    // Unicorn and spectral/dissipated mounts never leave ground wreck decals (§11.1 / §3.3).
    if (_state.Mount.ID == "unicorn" || _state.Rider == "spectral" || _state.DismountReason == "spectral_dissipated")
        return false;
    if ("WreckDecalSpawned" in _state && _state.WreckDecalSpawned)
        return false;
    local placed = false;
    try { placed = _actor.isPlacedOnMap(); } catch (e) { placed = false; }
    if (!placed)
        return false;
    local tile = null;
    try { tile = _actor.getTile(); } catch (e) { tile = null; }
    if (tile == null)
        return false;

    local kind = _state.Mount.Undead ? "undead" : "living";
    local varIdx = (_state.Record != null) ? M.clampVariant(_state.Mount.ID, _state.Record.Variant) : 0;
    local brush = "pale_mount_wreck_" + _state.Mount.ID + "_v" + varIdx;
    if (!::doesBrushExist(brush))
        brush = "pale_mount_wreck_" + _state.Family.ID + "_" + kind;
    if (!::doesBrushExist(brush))
        return false;

    local flip = false;
    try { flip = !_actor.isAlliedWithPlayer(); } catch (e) { flip = false; }
    try
    {
        local decal = tile.spawnDetail(brush, ::Const.Tactical.DetailFlag.Corpse, flip);
        if (decal != null)
        {
            decal.setBrightness(0.9);
            decal.Scale = 0.92;
        }
        _state.WreckDecalSpawned <- true;
        return true;
    }
    catch (e)
    {
        ::logError("[PaleSovereign.Mounts.Visuals] spawnWreckDecal failed: " + e);
    }
    return false;
};

// ───────────────────────── Event Bus Listeners ─────────────────────────
M.on("rider.attached", function( _context )
{
    if (_context != null && "Actor" in _context && "State" in _context)
        V.applyMounted(_context.Actor, _context.State);
});

M.on("rider.detached", function( _context )
{
    if (_context != null && "Actor" in _context)
        V.restoreUnmounted(_context.Actor);
});

M.on("rider.dismounted", function( _context )
{
    if (_context == null || !("Actor" in _context))
        return;
    local state = "State" in _context ? _context.State : null;
    local reason = "Reason" in _context ? _context.Reason : "";
    if (reason == "destroyed" && state != null)
        V.spawnWreckDecal(_context.Actor, state);
    V.restoreUnmounted(_context.Actor);
});

M.on("rider.killed", function( _context )
{
    if (_context == null || !("Actor" in _context))
        return;
    local state = "State" in _context ? _context.State : null;
    if (state != null && state.Destroyed)
        V.spawnWreckDecal(_context.Actor, state);
});

M.on("mount.damaged", function( _context )
{
    if (_context != null && "Actor" in _context)
        V.refreshInjuryAndArmor(_context.Actor);
});

// ───────────────────────── Actor Visual Hooks ─────────────────────────
mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.m.PaleMountVis <- null;

    q.addDefaultStatusSprites = @(__original) function()
    {
        V.ensureFrontSprites(this);
        __original();
    };

    q.onInit = @(__original) function()
    {
        this.m.PaleMountVis = null;
        __original();
    };

    // Strip temporary mount visual deltas before engine entity.onSerialize writes sprite offsets/scales,
    // then immediately re-apply in memory so saves never persist mounted drift.
    q.onSerialize = @(__original) function( ... )
    {
        local vis = V.getVis(this);
        local state = M.getState(this);
        local wasActive = vis != null && vis.Active;
        local savedShieldMotion = wasActive ? vis.ShieldMotion : null;
        if (wasActive)
            V.restoreUnmounted(this, false);
        local args = [this];
        args.extend(vargv);
        local ret = null;
        try
        {
            ret = __original.acall(args);
        }
        catch (e)
        {
            if (wasActive && state != null && state.Riding)
            {
                V.applyMounted(this, state, false);
                if (savedShieldMotion != null && V.getVis(this) != null)
                    V.getVis(this).ShieldMotion = savedShieldMotion;
            }
            throw e;
        }
        if (wasActive && state != null && state.Riding)
        {
            V.applyMounted(this, state, false);
            if (savedShieldMotion != null && V.getVis(this) != null)
                V.getVis(this).ShieldMotion = savedShieldMotion;
        }
        return ret;
    };

    q.onDeserialize = @(__original) function( ... )
    {
        local args = [this];
        args.extend(vargv);
        local ret = __original.acall(args);
        V.sanitizeDeserializedActor(this);
        return ret;
    };

    q.onAppearanceChanged = @(__original) function( _appearance, _setDirty = true )
    {
        local vis = V.getVis(this);
        local strippedShield = false;
        if (vis != null && vis.Active && vis.ShieldDelta != null && this.hasSprite("shield_icon"))
        {
            try
            {
                local cur = this.getSpriteOffset("shield_icon");
                this.setSpriteOffset("shield_icon", ::createVec(cur.X - vis.ShieldDelta.X, cur.Y - vis.ShieldDelta.Y));
                strippedShield = true;
            }
            catch (e) {}
        }
        __original(_appearance, _setDirty);
        V.syncRiderFacing(this);
        local state = M.getState(this);
        vis = V.getVis(this);
        if ((state != null && state.Riding) || (vis != null && vis.Active))
            V.refreshActor(this, _setDirty);
        else if (strippedShield && this.hasSprite("shield_icon"))
        {
            try { this.setSpriteOffset("shield_icon", ::createVec(0, 0)); } catch (e) {}
        }
    };

    q.onFactionChanged = @(__original) function()
    {
        __original();
        V.syncRiderFacing(this);
        local state = M.getState(this);
        local vis = V.getVis(this);
        if ((state != null && state.Riding) || (vis != null && vis.Active))
            V.refreshFlipAndOffsets(this);
    };

    q.onUpdateInjuryLayer = @(__original) function()
    {
        __original();
        local state = M.getState(this);
        local vis = V.getVis(this);
        if ((state != null && state.Riding) || (vis != null && vis.Active))
            V.refreshInjuryAndArmor(this);
    };

    q.resetRenderEffects = @(__original) function()
    {
        __original();
        local vis = V.getVis(this);
        if (vis != null && vis.Active)
        {
            if (vis.ShieldDelta != null)
            {
                vis.ShieldMotion = null;
                local pose = V.getShieldPose(this);
                V.applyOffsetGroup(this, vis, V.ShieldLayers, { X = vis.ShieldDelta.X + pose.X, Y = vis.ShieldDelta.Y + pose.Y });
            }
            if (vis.ArmsDelta != null)
                V.applyOffsetGroup(this, vis, V.ArmsLayers, vis.ArmsDelta);
        }
    };

    q.onRender = @(__original) function()
    {
        local vis = V.getVis(this);
        if (vis == null || !vis.Active)
            return __original();
        local raising = false;
        local lowering = false;
        try
        {
            raising = this.m.IsRaisingShield;
            lowering = this.m.IsLoweringShield;
        }
        catch (e) {}
        __original();
        if ((raising || lowering) && vis.ShieldDelta != null && this.hasSprite("shield_icon"))
        {
            try
            {
                local cur = this.getSpriteOffset("shield_icon");
                vis.ShieldMotion = (this.m.IsRaisingShield || this.m.IsLoweringShield) ? { X = cur.X, Y = cur.Y } : null;
                this.setSpriteOffset("shield_icon", ::createVec(cur.X + vis.ShieldDelta.X, cur.Y + vis.ShieldDelta.Y));
            }
            catch (e) {}
        }
    };

    q.setDirty = @(__original) function( _value )
    {
        local vis = V.getVis(this);
        if (vis != null && vis.Active)
        {
            // Reforged can finish the original skill after a reaction has
            // killed and removed this rider. Its native sprites no longer
            // exist even if the mount record and the skill container do.
            if (!this.isAlive()) return;
            if (this.isDying() || (::Tactical.isActive() && !S.Flight.ownsMapTile(this)))
                return __original(_value);
            if (!M.isMounted(this))
                V.restoreUnmounted(this, false);
            else
            {
                local st = M.getState(this);
                local curSpectral = st != null && ((st.Rider == "spectral") || M.isGhostRider(this));
                local curVar = (st != null && st.Record != null) ? M.clampVariant(st.Record.Mount, st.Record.Variant) : 0;
                local curSpecVar = (st != null && st.Record != null) ? M.spectralVariantOf(st.Record) : 0;
                if (::fabs(V.getBodyScale(this) - vis.AppliedBodyScale) > 0.005 || V.getRiderArchetype(this) != vis.AppliedArchetype
                    || curSpectral != vis.AppliedSpectral || curVar != vis.AppliedVariant || curSpecVar != vis.AppliedSpectralVariant)
                    V.applyMounted(this, st, false);
            }
        }
        __original(_value);
    };
});

// Strip temporary mount visuals from all roster brothers before C++ World save serializes entity sprites,
// then restore them immediately afterwards so saves stay zero-drift without flickering.
mod.hook("scripts/states/world_state", function(q)
{
    foreach (fnName in ["saveCampaign", "autosave", "onSerialize"])
    {
        q[fnName] = @(__original) function( ... )
        {
            local saved = null;
            if (V.SerializeDepth == 0)
                saved = V.suspendMountedRoster();
            V.SerializeDepth += 1;
            local args = [this];
            args.extend(vargv);
            local ret = null;
            try
            {
                ret = __original.acall(args);
            }
            catch (e)
            {
                V.SerializeDepth -= 1;
                if (V.SerializeDepth == 0)
                    V.resumeMountedRoster(saved);
                throw e;
            }
            V.SerializeDepth -= 1;
            if (V.SerializeDepth == 0)
                V.resumeMountedRoster(saved);
            return ret;
        };
    }
});

// Preserve saddle lift over per-frame moveSpriteOffset floating animations on ghosts and banshees.
foreach (floatScript in ["scripts/entity/tactical/enemies/ghost", "scripts/entity/tactical/enemies/rf_banshee"])
{
    mod.hook(floatScript, function(q)
    {
        q.onRender = @(__original) function()
        {
            __original();
            local vis = V.getVis(this);
            if (vis == null || !vis.Active || vis.RiderDelta == null)
                return;
            foreach (layer in ["body", "head", "blur_1", "blur_2"])
            {
                if (!this.hasSprite(layer))
                    continue;
                try
                {
                    local cur = this.getSpriteOffset(layer);
                    if (cur != null)
                        this.setSpriteOffset(layer, ::createVec(cur.X + vis.RiderDelta.X, cur.Y + vis.RiderDelta.Y));
                }
                catch (e) {}
            }
        };
    });
}

// ───────────────────────── Public Diagnostics API ─────────────────────────
V.getRequiredSampleBrushes <- function()
{
    return clone this.SampleBrushes;
};

V.getAllRequiredBrushes <- function()
{
    local out = [];
    foreach (mid in this.AllMountIDs)
    {
        for (local vi = 0; vi < 4; ++vi)
        {
            local suf = vi == 0 ? "" : ("_v" + vi);
            out.push("pale_mount_back_" + mid + suf);
            out.push("pale_mount_saddle_" + mid + suf);
            out.push("pale_mount_front_" + mid + suf);
            out.push("pale_mount_inj_" + mid + suf);
            if (mid != "unicorn")
                out.push("pale_mount_wreck_" + mid + "_v" + vi);
        }
        out.push("pale_tack_" + mid);
    }
    out.push("pale_tack_spectral_warhorse");
    foreach (hand in this.ReinHands) out.push("pale_rein_" + hand);
    for (local svi = 0; svi < 3; ++svi)
    {
        local ssuf = svi == 0 ? "" : ("_v" + svi);
        out.push("pale_mount_back_spectral_warhorse" + ssuf);
        out.push("pale_mount_saddle_spectral_warhorse" + ssuf);
        out.push("pale_mount_front_spectral_warhorse" + ssuf);
    }
    foreach (wb in this.AllWreckBrushes)
        out.push(wb);
    foreach (aid in this.AllArmorIDs)
    {
        out.push("pale_marmor_back_" + aid);
        out.push("pale_marmor_front_" + aid);
        out.push("pale_marmor_back_" + aid + "_damaged");
        out.push("pale_marmor_front_" + aid + "_damaged");
    }
    foreach (baid in this.CrossFamilyBeastArmors)
    {
        foreach (fam in this.CrossFamilyBeastTargets)
        {
            out.push("pale_marmor_back_" + baid + "_" + fam);
            out.push("pale_marmor_front_" + baid + "_" + fam);
            out.push("pale_marmor_back_" + baid + "_" + fam + "_damaged");
            out.push("pale_marmor_front_" + baid + "_" + fam + "_damaged");
        }
    }
    for (local bi = 1; bi <= 5; ++bi)
        out.push(format("pale_ghost_spectral_knight_body_%02d", bi));
    for (local hi = 1; hi <= 10; ++hi)
        out.push(format("pale_ghost_spectral_knight_head_%02d", hi));
    return out;
};

V.probeAllBrushes <- function()
{
    local req = this.getAllRequiredBrushes();
    local present = [];
    local missing = [];
    foreach (name in req)
    {
        if (::doesBrushExist(name))
            present.push(name);
        else
            missing.push(name);
    }
    return {
        Total = req.len(),
        PresentCount = present.len(),
        MissingCount = missing.len(),
        OK = (missing.len() == 0),
        Missing = missing
    };
};

V.probeBrushes <- function()
{
    local present = [];
    local missing = [];
    local details = {};
    foreach (name in this.SampleBrushes)
    {
        local ok = ::doesBrushExist(name);
        details[name] <- ok;
        if (ok)
            present.push(name);
        else
            missing.push(name);
    }
    return {
        Total = this.SampleBrushes.len(),
        PresentCount = present.len(),
        MissingCount = missing.len(),
        Present = present,
        Missing = missing,
        Details = details
    };
};

V.probeActorOffsets <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return null;
    local vis = this.getVis(_actor);
    local offsets = {};
    local scales = {};
    local visibleMounts = {};
    foreach (id in ["socket", "background", "body", "armor", "head", "helmet", "shield_icon", "arms_icon", "status_rooted", "miniboss"])
    {
        if (!_actor.hasSprite(id))
            continue;
        try
        {
            local off = _actor.getSpriteOffset(id);
            offsets[id] <- off != null ? [off.X, off.Y] : [0, 0];
        }
        catch (e) {}
        try { scales[id] <- _actor.getSprite(id).Scale; }
        catch (e) {}
    }
    foreach (mid in this.AllMountSpriteIDs)
    {
        if (_actor.hasSprite(mid))
        {
            local spr = _actor.getSprite(mid);
            visibleMounts[mid] <- {
                Visible = spr.Visible,
                Brush = spr.HasBrush ? spr.getBrush().Name : "",
                Alpha = spr.Alpha,
                Scale = spr.Scale
            };
        }
    }
    return {
        Active = vis != null ? vis.Active : false,
        Archetype = vis != null ? vis.AppliedArchetype : this.getRiderArchetype(_actor),
        BodyScale = this.getBodyScale(_actor),
        Mount = vis != null ? vis.AppliedMount : "",
        Variant = vis != null ? vis.AppliedVariant : 0,
        SpectralVariant = vis != null ? vis.AppliedSpectralVariant : 0,
        Armor = vis != null ? vis.AppliedArmor : "",
        ArmorDamaged = vis != null ? vis.AppliedArmorDamaged : false,
        Injured = vis != null ? vis.AppliedInjured : false,
        Spectral = vis != null ? vis.AppliedSpectral : false,
        SpectralHorse = vis != null ? vis.AppliedSpectralHorse : false,
        Flip = vis != null ? vis.AppliedFlip : false,
        Offsets = offsets,
        Scales = scales,
        MountSprites = visibleMounts
    };
};

V.verifyRoundTrip <- function( _actor, _mountID = "warhorse", _armorID = "mail_barding" )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return { OK = false, Error = "null actor" };

    local before = {};
    local beforeScales = {};
    foreach (id in ["socket", "background", "body", "armor", "head", "helmet", "shield_icon", "arms_icon", "status_rooted"])
    {
        if (_actor.hasSprite(id))
        {
            local off = _actor.getSpriteOffset(id);
            before[id] <- off != null ? [off.X, off.Y] : [0, 0];
            try { beforeScales[id] <- _actor.getSprite(id).Scale; } catch (e) {}
        }
    }

    local rec = M.newRecord(_mountID, { SkipTraits=true, Armor = _armorID, ArmorVal = (_armorID in M.Armors) ? M.Armors[_armorID].Armor : 0 });
    M.attach(_actor, rec);
    local mountedSnap = this.probeActorOffsets(_actor);
    M.detach(_actor);
    local afterSnap = this.probeActorOffsets(_actor);

    local drift = {};
    local scaleDrift = {};
    local maxDrift = 0;
    local maxScaleDrift = 0.0;
    foreach (id, orig in before)
    {
        if (id in afterSnap.Offsets)
        {
            local dx = ::Math.abs(afterSnap.Offsets[id][0] - orig[0]);
            local dy = ::Math.abs(afterSnap.Offsets[id][1] - orig[1]);
            if (dx > maxDrift) maxDrift = dx;
            if (dy > maxDrift) maxDrift = dy;
            if (dx != 0 || dy != 0)
                drift[id] <- [dx, dy];
        }
    }
    foreach (id, origS in beforeScales)
    {
        if (id in afterSnap.Scales)
        {
            local ds = ::fabs(afterSnap.Scales[id] - origS);
            if (ds > maxScaleDrift) maxScaleDrift = ds;
            if (ds > 0.001)
                scaleDrift[id] <- ds;
        }
    }

    return {
        OK = (maxDrift == 0 && maxScaleDrift <= 0.001 && !afterSnap.Active),
        MaxDrift = maxDrift,
        MaxScaleDrift = maxScaleDrift,
        Drift = drift,
        ScaleDrift = scaleDrift,
        Mounted = mountedSnap,
        Restored = afterSnap
    };
};
