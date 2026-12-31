// Pale Sovereign Flight System P1: Tactical 4-State Hover Visuals, Ground Shadows,
// Layered Sprite Offset Lift (§7.3.1), Smooth Takeoff/Landing Transition, Sine Bobbing,
// Blank Wingtip Portrait Canvases, and Event-Driven Flight Sound Dispatcher (§8.1.3).
// Open to all campaign origins (never gated behind ::PaleSovereign.isActive()).
local S = ::PaleSovereign;
local M = S.Mounts;
local F = S.Flight;
local mod = S.Mod;

local unwrapActor = function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return null;
    return _actor instanceof ::WeakTableRef ? _actor.get() : _actor;
};

local wyvernPain = [
    "sounds/pale/flight/wyvern_hurt_01.wav",
    "sounds/pale/flight/wyvern_hurt_02.wav",
    "sounds/pale/flight/wyvern_hurt_03.wav"
];

local FV = {
    Version = 1,

    // §7.3.1 Layered Hover Offset & Bobbing Constants (aligned with P1 sprite-offset probe).
    ShadowSpriteID = "pale_fly_shadow",
    CanvasSpriteID = "pale_fly_canvas",
    ShadowOffsetY = -8,
    RiderShadowScale = 0.80,
    SoloShadowScale = 0.85,
    DayShadowAlpha = 180,
    NightShadowAlpha = 108,

    MountHoverLiftY = 30,
    MinRiderLiftY = 6,
    SoloHoverLiftY = 34,
    RiderHoverLiftY = 30,
    RiderHoverCapY = 88,

    TransitionDuration = 0.25,
    RiderBobAmp = 2.8,
    SoloBobAmp = 3.4,
    BobAngularSpeed = 2.2,

    // Sprite layers lifted together on solo flyers (excluding ground socket/shadow/rooted/arrow).
    SoloLiftLayers = [
        "body",
        "old_body",
        "body_detail",
        "injury_body",
        "body_injury",
        "injury",
        "armor",
        "head",
        "old_head",
        "head_detail",
        "helmet",
        "helmet_damage",
        "extra_layer_1",
        "extra_layer_2",
        "extra_layer_3",
        "body_blood",
        "body_blood_always",
        "head_blood",
        "dirt",
        "fog",
        "blur_1",
        "blur_2",
        "miniboss",
        "status_hex",
        "status_sweat",
        "status_stunned",
        "morale"
    ],
    UnderShadowLayers = [
        "arrow",
        "status_rooted_back",
        "background",
        "socket"
    ],

    // Flying mount family grounded seat profiles (exact 0-gap saddle seats synced with repacked brushes, SocketScale <= 1.32).
    FlyingSeatDrops = {
        pegasus = 0,
        gryphon = 0,
        wyvern = 0,
        raptor = 0,
        vulture = 1,
        giant_bat = 1
    },
    FlyingMountSeatDeltas = {
        wyvern_young = [4, -1],
        undead_wyvern_young = [3, -2],
        bone_dragon = [1, -1],
        undead_pegasus = [-9, -2],
        bone_pegasus = [-11, -1]
    },
    // Per-mount tier scale multipliers (including T5 bone_dragon guarded strictly under SocketScale <= 1.32).
    FlyingMountTierScales = {
        wyvern_young = 1.000,
        undead_wyvern_young = 1.000,
        wyvern_tamed = 1.000,
        undead_wyvern = 1.000,
        nether_bone_wyvern = 1.024,
        bone_dragon = 1.031,
        pegasus = 0.988,
        undead_pegasus = 0.988,
        royal_pegasus = 1.016,
        sanctum_pegasus = 1.016,
        bone_pegasus = 1.008,
        tamed_gryphon = 1.000,
        undead_gryphon = 1.000,
        royal_gryphon = 1.024,
        sanctum_gryphon = 1.024,
        dread_gryphon = 1.024,
        desert_eagle = 1.000,
        tamed_eagle = 1.000,
        undead_eagle = 1.000,
        frost_eagle_mount = 1.016,
        golden_eagle = 1.024,
        bone_eagle = 1.012,
        carrion_vulture = 1.000,
        ash_vulture = 1.012,
        cave_bat = 1.000,
        sky_hunter_bat = 1.020,
        vampiric_bat_mount = 1.024
    },
    FlyingProfiles = {
        pegasus = {
            human = { Rider = [-2, 24], Shield = [-1, 20], Arms = [-1, 22], Status = [-1, 24], Rooted = [0, 4], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.26, SocketOffset = [0, 4], ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.16, MountScaleMax = 1.12 },
            undead_scaled = { Rider = [-2, 24], Shield = [-1, 20], Arms = [-1, 22], Status = [-1, 24], Rooted = [0, 5], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.26, SocketOffset = [0, 4], ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.16, MountScaleMax = 1.12 },
            lich = { Rider = [-2, 27], Shield = [-1, 22], Arms = [-1, 24], Status = [-1, 27], Rooted = [0, 5], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.02, SocketScale = 1.28, SocketOffset = [0, 4], ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.15, MountScaleMax = 1.14 },
            goblin = { Rider = [-2, 22], Shield = [-1, 18], Arms = [-1, 20], Status = [-1, 21], Rooted = [0, 4], RootedScale = 0.68, Mount = [0, 0], MountScale = 0.98, SocketScale = 1.24, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.08 },
            orc = { Rider = [-3, 27], Shield = [-1, 22], Arms = [-2, 24], Status = [-1, 27], Rooted = [0, 6], RootedScale = 0.78, Mount = [0, -1], MountScale = 1.04, SocketScale = 1.30, SocketOffset = [0, 5], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.14, MountScaleMax = 1.16 },
            ghost = { Rider = [-3, 23], Shield = [-2, 19], Arms = [-2, 21], Status = [-1, 23], Rooted = [0, 4], RootedScale = 0.72, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.26, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.10 }
        },
        gryphon = {
            human = { Rider = [-7, 23], Shield = [-6, 19], Arms = [-6, 21], Status = [-6, 23], Rooted = [0, 4], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.20, SocketOffset = [0, 4], ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.16, MountScaleMax = 1.12 },
            undead_scaled = { Rider = [-7, 23], Shield = [-6, 19], Arms = [-6, 21], Status = [-6, 23], Rooted = [0, 5], RootedScale = 0.76, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.20, SocketOffset = [0, 4], ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.16, MountScaleMax = 1.12 },
            lich = { Rider = [-7, 26], Shield = [-6, 21], Arms = [-6, 23], Status = [-6, 26], Rooted = [0, 5], RootedScale = 0.76, Mount = [0, 0], MountScale = 1.02, SocketScale = 1.21, SocketOffset = [0, 4], ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.15, MountScaleMax = 1.14 },
            goblin = { Rider = [-6, 21], Shield = [-5, 17], Arms = [-5, 19], Status = [-5, 20], Rooted = [0, 4], RootedScale = 0.70, Mount = [0, 0], MountScale = 0.98, SocketScale = 1.19, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.08 },
            orc = { Rider = [-7, 26], Shield = [-5, 21], Arms = [-6, 23], Status = [-6, 26], Rooted = [0, 6], RootedScale = 0.80, Mount = [0, -1], MountScale = 1.04, SocketScale = 1.22, SocketOffset = [0, 5], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.14, MountScaleMax = 1.16 },
            ghost = { Rider = [-7, 22], Shield = [-6, 18], Arms = [-6, 20], Status = [-6, 22], Rooted = [0, 4], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.20, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.10 }
        },
        wyvern = {
            human = { Rider = [-10, 24], Shield = [-9, 20], Arms = [-9, 22], Status = [-9, 24], Rooted = [0, 4], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.24, SocketOffset = [0, 4], ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.16, MountScaleMax = 1.12 },
            undead_scaled = { Rider = [-10, 24], Shield = [-9, 20], Arms = [-9, 22], Status = [-9, 24], Rooted = [0, 5], RootedScale = 0.76, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.24, SocketOffset = [0, 4], ScaleLiftY = 24.0, StatusLiftY = 34.0, MountScaleGain = 0.16, MountScaleMax = 1.12 },
            lich = { Rider = [-10, 27], Shield = [-9, 22], Arms = [-9, 24], Status = [-9, 27], Rooted = [0, 5], RootedScale = 0.76, Mount = [0, 0], MountScale = 1.02, SocketScale = 1.26, SocketOffset = [0, 4], ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.15, MountScaleMax = 1.14 },
            goblin = { Rider = [-9, 22], Shield = [-8, 18], Arms = [-8, 20], Status = [-8, 21], Rooted = [0, 4], RootedScale = 0.70, Mount = [0, 0], MountScale = 0.98, SocketScale = 1.22, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.08 },
            orc = { Rider = [-10, 27], Shield = [-8, 22], Arms = [-9, 24], Status = [-9, 27], Rooted = [0, 6], RootedScale = 0.80, Mount = [0, -1], MountScale = 1.04, SocketScale = 1.26, SocketOffset = [0, 5], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.14, MountScaleMax = 1.16 },
            ghost = { Rider = [-10, 23], Shield = [-9, 19], Arms = [-9, 21], Status = [-9, 23], Rooted = [0, 4], RootedScale = 0.74, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.24, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.10 }
        },
        raptor = {
            human = { Rider = [-6, 19], Shield = [-5, 15], Arms = [-5, 17], Status = [-5, 19], Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.14, SocketOffset = [0, 4], ScaleLiftY = 22.0, StatusLiftY = 32.0, MountScaleGain = 0.16, MountScaleMax = 1.10 },
            undead_scaled = { Rider = [-6, 19], Shield = [-5, 15], Arms = [-5, 17], Status = [-5, 19], Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.14, SocketOffset = [0, 4], ScaleLiftY = 22.0, StatusLiftY = 32.0, MountScaleGain = 0.16, MountScaleMax = 1.10 },
            lich = { Rider = [-6, 23], Shield = [-5, 18], Arms = [-5, 20], Status = [-5, 23], Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.02, SocketScale = 1.15, SocketOffset = [0, 4], ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.15, MountScaleMax = 1.12 },
            goblin = { Rider = [-6, 17], Shield = [-5, 13], Arms = [-5, 15], Status = [-5, 17], Rooted = [0, 1], RootedScale = 0.64, Mount = [0, 0], MountScale = 0.98, SocketScale = 1.13, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.06 },
            orc = { Rider = [-6, 23], Shield = [-5, 18], Arms = [-5, 20], Status = [-5, 23], Rooted = [0, 4], RootedScale = 0.74, Mount = [0, -1], MountScale = 1.04, SocketScale = 1.16, SocketOffset = [0, 5], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.14, MountScaleMax = 1.14 },
            ghost = { Rider = [-6, 19], Shield = [-5, 15], Arms = [-5, 17], Status = [-5, 19], Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.14, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.08 }
        },
        vulture = {
            human = { Rider = [-5, 18], Shield = [-4, 14], Arms = [-4, 16], Status = [-4, 18], Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.10, SocketOffset = [0, 4], ScaleLiftY = 22.0, StatusLiftY = 32.0, MountScaleGain = 0.16, MountScaleMax = 1.10 },
            undead_scaled = { Rider = [-5, 18], Shield = [-4, 14], Arms = [-4, 16], Status = [-4, 18], Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.10, SocketOffset = [0, 4], ScaleLiftY = 22.0, StatusLiftY = 32.0, MountScaleGain = 0.16, MountScaleMax = 1.10 },
            lich = { Rider = [-5, 22], Shield = [-4, 17], Arms = [-4, 19], Status = [-4, 22], Rooted = [0, 3], RootedScale = 0.70, Mount = [0, 0], MountScale = 1.02, SocketScale = 1.11, SocketOffset = [0, 4], ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.15, MountScaleMax = 1.12 },
            goblin = { Rider = [-5, 16], Shield = [-4, 12], Arms = [-4, 14], Status = [-4, 16], Rooted = [0, 1], RootedScale = 0.64, Mount = [0, 0], MountScale = 0.98, SocketScale = 1.10, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.06 },
            orc = { Rider = [-5, 22], Shield = [-4, 17], Arms = [-4, 19], Status = [-4, 22], Rooted = [0, 4], RootedScale = 0.74, Mount = [0, -1], MountScale = 1.04, SocketScale = 1.12, SocketOffset = [0, 5], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.14, MountScaleMax = 1.14 },
            ghost = { Rider = [-5, 18], Shield = [-4, 14], Arms = [-4, 16], Status = [-4, 18], Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 1.00, SocketScale = 1.10, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.15, MountScaleMax = 1.08 }
        },
        // Compact mount and harness together before tier scaling. Keep rider scale native.
        // Wider goblin ears need more rear clearance; neither pose changes flight height.
        giant_bat = {
            human = { Rider = [-16, 27], Shield = [-15, 23], Arms = [-15, 25], Status = [-16, 27], Rooted = [0, 1], RootedScale = 0.66, Mount = [0, 0], MountScale = 0.82, SocketScale = 1.0, SocketOffset = [0, 4], ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.1312, MountScaleMax = 0.8856 },
            undead_scaled = { Rider = [-16, 27], Shield = [-15, 23], Arms = [-15, 25], Status = [-16, 27], Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 0.82, SocketScale = 1.0, SocketOffset = [0, 4], ScaleLiftY = 20.0, StatusLiftY = 30.0, MountScaleGain = 0.1312, MountScaleMax = 0.8856 },
            lich = { Rider = [-16, 30], Shield = [-15, 25], Arms = [-15, 27], Status = [-16, 30], Rooted = [0, 2], RootedScale = 0.68, Mount = [0, 0], MountScale = 0.8364, SocketScale = 1.01, SocketOffset = [0, 4], ScaleLiftY = 18.0, StatusLiftY = 28.0, MountScaleGain = 0.123, MountScaleMax = 0.902 },
            goblin = { Rider = [-18, 25], Shield = [-17, 22], Arms = [-17, 24], Status = [-17, 25], Rooted = [0, 0], RootedScale = 0.62, Mount = [0, 0], MountScale = 0.8036, SocketScale = 0.99, SocketOffset = [0, 4], ScaleLiftY = 16.0, StatusLiftY = 26.0, MountScaleGain = 0.123, MountScaleMax = 0.861 },
            orc = { Rider = [-16, 30], Shield = [-15, 25], Arms = [-15, 27], Status = [-16, 30], Rooted = [0, 3], RootedScale = 0.72, Mount = [0, -1], MountScale = 0.8528, SocketScale = 1.02, SocketOffset = [0, 5], ScaleLiftY = 16.0, StatusLiftY = 26.0, MountScaleGain = 0.1148, MountScaleMax = 0.9184 },
            ghost = { Rider = [-16, 27], Shield = [-15, 23], Arms = [-15, 25], Status = [-16, 27], Rooted = [0, 1], RootedScale = 0.66, Mount = [0, 0], MountScale = 0.82, SocketScale = 1.0, SocketOffset = [0, 4], ScaleLiftY = 16.0, StatusLiftY = 26.0, MountScaleGain = 0.123, MountScaleMax = 0.8856 }
        }
    },

    // §8.1.3 Event-Driven Flight Sound Table (91 Custom 16-bit 44.1 kHz Mono WAVs + Vanilla Wyvern/Fire/Stone).
    SoundTable = {
        wyvern_hurt = { Files = wyvernPain, Volume = 0.83, Pitch = 1.08 },
        takeoff = {
            Files = [
                "sounds/pale/flight/takeoff_light_01.wav",
                "sounds/pale/flight/takeoff_light_02.wav",
                "sounds/pale/flight/takeoff_light_03.wav",
                "sounds/pale/flight/takeoff_heavy_01.wav",
                "sounds/pale/flight/takeoff_heavy_02.wav",
                "sounds/pale/flight/takeoff_heavy_03.wav"
            ],
            LightFiles = [
                "sounds/pale/flight/takeoff_light_01.wav",
                "sounds/pale/flight/takeoff_light_02.wav",
                "sounds/pale/flight/takeoff_light_03.wav"
            ],
            HeavyFiles = [
                "sounds/pale/flight/takeoff_heavy_01.wav",
                "sounds/pale/flight/takeoff_heavy_02.wav",
                "sounds/pale/flight/takeoff_heavy_03.wav"
            ],
            Volume = 1.0,
            Pitch = 1.0
        },
        takeoff_light = {
            Files = [
                "sounds/pale/flight/takeoff_light_01.wav",
                "sounds/pale/flight/takeoff_light_02.wav",
                "sounds/pale/flight/takeoff_light_03.wav"
            ],
            Volume = 0.95,
            Pitch = 1.0
        },
        takeoff_heavy = {
            Files = [
                "sounds/pale/flight/takeoff_heavy_01.wav",
                "sounds/pale/flight/takeoff_heavy_02.wav",
                "sounds/pale/flight/takeoff_heavy_03.wav"
            ],
            Volume = 1.05,
            Pitch = 1.0
        },
        wing_buffet = {
            Files = [
                "sounds/pale/flight/wing_buffet_01.wav",
                "sounds/pale/flight/wing_buffet_02.wav",
                "sounds/pale/flight/takeoff_heavy_01.wav"
            ],
            Volume = 1.15,
            Pitch = 0.92
        },
        land = {
            Files = [
                "sounds/pale/flight/land_light_01.wav",
                "sounds/pale/flight/land_light_02.wav",
                "sounds/pale/flight/land_light_03.wav",
                "sounds/pale/flight/land_heavy_01.wav",
                "sounds/pale/flight/land_heavy_02.wav",
                "sounds/pale/flight/land_heavy_03.wav"
            ],
            LightFiles = [
                "sounds/pale/flight/land_light_01.wav",
                "sounds/pale/flight/land_light_02.wav",
                "sounds/pale/flight/land_light_03.wav"
            ],
            HeavyFiles = [
                "sounds/pale/flight/land_heavy_01.wav",
                "sounds/pale/flight/land_heavy_02.wav",
                "sounds/pale/flight/land_heavy_03.wav"
            ],
            Volume = 1.0,
            Pitch = 1.0
        },
        land_light = {
            Files = [
                "sounds/pale/flight/land_light_01.wav",
                "sounds/pale/flight/land_light_02.wav",
                "sounds/pale/flight/land_light_03.wav"
            ],
            Volume = 0.95,
            Pitch = 1.0
        },
        land_heavy = {
            Files = [
                "sounds/pale/flight/land_heavy_01.wav",
                "sounds/pale/flight/land_heavy_02.wav",
                "sounds/pale/flight/land_heavy_03.wav"
            ],
            Volume = 1.05,
            Pitch = 1.0
        },
        move = {
            Files = [
                "sounds/pale/flight/wingflap_light_01.wav",
                "sounds/pale/flight/wingflap_light_02.wav",
                "sounds/pale/flight/wingflap_light_03.wav",
                "sounds/pale/flight/wingflap_light_04.wav",
                "sounds/pale/flight/wingflap_heavy_01.wav",
                "sounds/pale/flight/wingflap_heavy_02.wav",
                "sounds/pale/flight/wingflap_heavy_03.wav",
                "sounds/pale/flight/wingflap_heavy_04.wav"
            ],
            LightFiles = [
                "sounds/pale/flight/wingflap_light_01.wav",
                "sounds/pale/flight/wingflap_light_02.wav",
                "sounds/pale/flight/wingflap_light_03.wav",
                "sounds/pale/flight/wingflap_light_04.wav"
            ],
            HeavyFiles = [
                "sounds/pale/flight/wingflap_heavy_01.wav",
                "sounds/pale/flight/wingflap_heavy_02.wav",
                "sounds/pale/flight/wingflap_heavy_03.wav",
                "sounds/pale/flight/wingflap_heavy_04.wav"
            ],
            Volume = 0.60,
            Pitch = 1.0
        },
        move_light = {
            Files = [
                "sounds/pale/flight/wingflap_light_01.wav",
                "sounds/pale/flight/wingflap_light_02.wav",
                "sounds/pale/flight/wingflap_light_03.wav",
                "sounds/pale/flight/wingflap_light_04.wav"
            ],
            Volume = 0.58,
            Pitch = 1.0
        },
        move_heavy = {
            Files = [
                "sounds/pale/flight/wingflap_heavy_01.wav",
                "sounds/pale/flight/wingflap_heavy_02.wav",
                "sounds/pale/flight/wingflap_heavy_03.wav",
                "sounds/pale/flight/wingflap_heavy_04.wav"
            ],
            Volume = 0.64,
            Pitch = 1.0
        },
        dive_bird = {
            Files = [
                "sounds/pale/flight/eagle_idle_01.wav",
                "sounds/pale/flight/eagle_idle_02.wav",
                "sounds/pale/flight/dive_wind_01.wav"
            ],
            Volume = 0.95,
            Pitch = 1.0
        },
        dive_gryphon = {
            Files = [
                "sounds/pale/flight/gryphon_idle_01.wav",
                "sounds/pale/flight/gryphon_idle_02.wav",
                "sounds/pale/flight/dive_wind_01.wav"
            ],
            Volume = 0.98,
            Pitch = 1.0
        },
        dive_wyvern = {
            Files = [
                "sounds/enemies/lindwurm_gorge_01.wav",
                "sounds/enemies/lindwurm_gorge_02.wav",
                "sounds/pale/flight/dive_wind_02.wav"
            ],
            Volume = 0.95,
            Pitch = 1.05
        },
        dive_bone_dragon = {
            Files = [
                "sounds/enemies/lindwurm_gorge_01.wav",
                "sounds/enemies/lindwurm_gorge_02.wav",
                "sounds/pale/flight/dive_wind_03.wav"
            ],
            Volume = 1.02,
            Pitch = 0.80
        },
        dive_other = {
            Files = [
                "sounds/pale/flight/dive_wind_01.wav",
                "sounds/pale/flight/dive_wind_02.wav",
                "sounds/pale/flight/dive_wind_03.wav"
            ],
            Volume = 0.92,
            Pitch = 1.0
        },
        forced_landing = {
            Files = [
                "sounds/pale/flight/forced_land_01.wav",
                "sounds/pale/flight/forced_land_02.wav",
                "sounds/pale/flight/forced_land_03.wav"
            ],
            Volume = 1.02,
            Pitch = 0.95
        },
        crash_fall = {
            Files = [
                "sounds/pale/flight/crash_fall_01.wav",
                "sounds/pale/flight/crash_fall_02.wav",
                "sounds/pale/flight/crash_fall_03.wav"
            ],
            Volume = 1.05,
            Pitch = 1.0
        },
        wing_injury_living = {
            Files = [
                "sounds/pale/flight/wing_injury_tear_01.wav",
                "sounds/pale/flight/wing_injury_tear_02.wav"
            ],
            Volume = 0.95,
            Pitch = 1.0
        },
        wing_injury_bone = {
            Files = [
                "sounds/pale/flight/wing_injury_bone_01.wav",
                "sounds/pale/flight/wing_injury_bone_02.wav"
            ],
            Volume = 0.95,
            Pitch = 0.96
        },
        venom_spit = {
            Files = [
                "sounds/enemies/lindwurm_gorge_01.wav",
                "sounds/enemies/lindwurm_gorge_02.wav",
                "sounds/enemies/lindwurm_gorge_03.wav"
            ],
            Volume = 0.95,
            Pitch = 1.12
        },
        venom_hit = {
            Files = [
                "sounds/combat/poison_applied_01.wav",
                "sounds/combat/poison_applied_02.wav"
            ],
            Volume = 0.95,
            Pitch = 1.0
        },
        ember_scatter = {
            Files = [
                "sounds/combat/dlc6/fire_pot_01.wav",
                "sounds/combat/dlc6/fire_pot_02.wav",
                "sounds/combat/dlc6/fire_pot_03.wav",
                "sounds/combat/dlc6/fire_pot_04.wav"
            ],
            Volume = 0.90,
            Pitch = 1.05
        },
        flame_breath = {
            Files = [
                "sounds/combat/dlc6/fire_lance_01.wav",
                "sounds/combat/dlc6/fire_lance_02.wav",
                "sounds/combat/dlc6/fire_lance_03.wav",
                "sounds/combat/dlc6/fire_lance_04.wav"
            ],
            Volume = 1.05,
            Pitch = 0.92
        },
        bone_dragon_breath = {
            Files = [
                "sounds/combat/dlc6/fire_lance_01.wav",
                "sounds/combat/dlc6/fire_lance_02.wav",
                "sounds/combat/dlc6/fire_lance_03.wav",
                "sounds/combat/dlc6/fire_lance_04.wav"
            ],
            Volume = 1.08,
            Pitch = 0.80
        },
        eagle_mark = {
            Files = [
                "sounds/pale/flight/eagle_idle_01.wav",
                "sounds/pale/flight/eagle_idle_02.wav"
            ],
            Volume = 0.90,
            Pitch = 0.98
        }
    },

    // §8.1.3 Solo Flyer Species Vocalization Profiles (Idle, DamageReceived, Death, Flee).
    SpeciesVoices = {
        wyvern_young = {
            Pitch = 1.25,
            Idle = ["sounds/enemies/lindwurm_idle_01.wav", "sounds/enemies/lindwurm_idle_02.wav", "sounds/enemies/lindwurm_idle_03.wav"],
            Hurt = wyvernPain,
            Death = ["sounds/enemies/lindwurm_death_01.wav", "sounds/enemies/lindwurm_death_02.wav", "sounds/enemies/lindwurm_death_03.wav", "sounds/enemies/lindwurm_death_04.wav"],
            Flee = ["sounds/enemies/lindwurm_flee_01.wav", "sounds/enemies/lindwurm_flee_02.wav", "sounds/enemies/lindwurm_flee_03.wav"]
        },
        wyvern = {
            Pitch = 1.10,
            Idle = ["sounds/enemies/lindwurm_idle_01.wav", "sounds/enemies/lindwurm_idle_02.wav", "sounds/enemies/lindwurm_idle_03.wav", "sounds/enemies/lindwurm_idle_04.wav"],
            Hurt = wyvernPain,
            Death = ["sounds/enemies/lindwurm_death_01.wav", "sounds/enemies/lindwurm_death_02.wav", "sounds/enemies/lindwurm_death_03.wav", "sounds/enemies/lindwurm_death_04.wav"],
            Flee = ["sounds/enemies/lindwurm_flee_01.wav", "sounds/enemies/lindwurm_flee_02.wav", "sounds/enemies/lindwurm_flee_03.wav"]
        },
        flamewing_boss = {
            Pitch = 0.88,
            Idle = ["sounds/enemies/lindwurm_idle_01.wav", "sounds/enemies/lindwurm_idle_02.wav", "sounds/enemies/lindwurm_idle_03.wav", "sounds/enemies/lindwurm_idle_04.wav"],
            Hurt = wyvernPain,
            Death = ["sounds/enemies/lindwurm_death_01.wav", "sounds/enemies/lindwurm_death_02.wav", "sounds/enemies/lindwurm_death_03.wav", "sounds/enemies/lindwurm_death_04.wav"],
            Flee = ["sounds/enemies/lindwurm_flee_01.wav", "sounds/enemies/lindwurm_flee_02.wav"]
        },
        bone_dragon = {
            Pitch = 0.80,
            Idle = [
                "sounds/enemies/lindwurm_idle_01.wav",
                "sounds/enemies/lindwurm_idle_02.wav",
                "sounds/enemies/lindwurm_idle_03.wav",
                "sounds/enemies/lindwurm_idle_04.wav"
            ],
            Hurt = [
                "sounds/enemies/lindwurm_hurt_01.wav",
                "sounds/enemies/lindwurm_hurt_02.wav",
                "sounds/enemies/lindwurm_hurt_03.wav",
                "sounds/enemies/lindwurm_hurt_04.wav",
                "sounds/enemies/skeleton_hurt_01.wav",
                "sounds/enemies/skeleton_hurt_02.wav",
                "sounds/enemies/skeleton_hurt_03.wav"
            ],
            Death = [
                "sounds/enemies/lindwurm_death_01.wav",
                "sounds/enemies/lindwurm_death_02.wav",
                "sounds/enemies/lindwurm_death_03.wav",
                "sounds/enemies/lindwurm_death_04.wav",
                "sounds/enemies/skeleton_death_01.wav",
                "sounds/enemies/skeleton_death_02.wav"
            ],
            Flee = [
                "sounds/enemies/lindwurm_flee_01.wav",
                "sounds/enemies/lindwurm_flee_02.wav"
            ]
        },
        eagle = {
            Pitch = 0.98,
            Idle = [
                "sounds/pale/flight/eagle_idle_01.wav",
                "sounds/pale/flight/eagle_idle_02.wav",
                "sounds/pale/flight/eagle_idle_03.wav",
                "sounds/pale/flight/eagle_idle_04.wav"
            ],
            Hurt = [
                "sounds/pale/flight/eagle_hurt_01.wav",
                "sounds/pale/flight/eagle_hurt_02.wav",
                "sounds/pale/flight/eagle_hurt_03.wav"
            ],
            Death = [
                "sounds/pale/flight/eagle_death_01.wav",
                "sounds/pale/flight/eagle_death_02.wav",
                "sounds/pale/flight/eagle_death_03.wav"
            ],
            Flee = [
                "sounds/pale/flight/eagle_flee_01.wav",
                "sounds/pale/flight/eagle_flee_02.wav"
            ]
        },
        frost_eagle = {
            Pitch = 0.91,
            Idle = [
                "sounds/pale/flight/eagle_idle_01.wav",
                "sounds/pale/flight/eagle_idle_02.wav",
                "sounds/pale/flight/eagle_idle_03.wav",
                "sounds/pale/flight/eagle_idle_04.wav"
            ],
            Hurt = [
                "sounds/pale/flight/eagle_hurt_01.wav",
                "sounds/pale/flight/eagle_hurt_02.wav",
                "sounds/pale/flight/eagle_hurt_03.wav"
            ],
            Death = [
                "sounds/pale/flight/eagle_death_01.wav",
                "sounds/pale/flight/eagle_death_02.wav",
                "sounds/pale/flight/eagle_death_03.wav"
            ],
            Flee = [
                "sounds/pale/flight/eagle_flee_01.wav",
                "sounds/pale/flight/eagle_flee_02.wav"
            ]
        },
        gryphon = {
            Pitch = 0.96,
            Idle = [
                "sounds/pale/flight/gryphon_idle_01.wav",
                "sounds/pale/flight/gryphon_idle_02.wav",
                "sounds/pale/flight/gryphon_idle_03.wav",
                "sounds/pale/flight/gryphon_idle_04.wav"
            ],
            Hurt = [
                "sounds/pale/flight/gryphon_hurt_01.wav",
                "sounds/pale/flight/gryphon_hurt_02.wav",
                "sounds/pale/flight/gryphon_hurt_03.wav"
            ],
            Death = [
                "sounds/pale/flight/gryphon_death_01.wav",
                "sounds/pale/flight/gryphon_death_02.wav",
                "sounds/pale/flight/gryphon_death_03.wav"
            ],
            Flee = [
                "sounds/pale/flight/gryphon_flee_01.wav",
                "sounds/pale/flight/gryphon_flee_02.wav"
            ]
        },
        vulture = {
            Pitch = 1.00,
            Idle = [
                "sounds/pale/flight/vulture_idle_01.wav",
                "sounds/pale/flight/vulture_idle_02.wav",
                "sounds/pale/flight/vulture_idle_03.wav"
            ],
            Hurt = [
                "sounds/pale/flight/vulture_hurt_01.wav",
                "sounds/pale/flight/vulture_hurt_02.wav"
            ],
            Death = [
                "sounds/pale/flight/vulture_death_01.wav",
                "sounds/pale/flight/vulture_death_02.wav"
            ],
            Flee = [
                "sounds/pale/flight/vulture_flee_01.wav"
            ]
        },
        raven = {
            Pitch = 1.00,
            Idle = [
                "sounds/pale/flight/raven_idle_01.wav",
                "sounds/pale/flight/raven_idle_02.wav",
                "sounds/pale/flight/raven_idle_03.wav"
            ],
            Hurt = [
                "sounds/pale/flight/raven_hurt_01.wav",
                "sounds/pale/flight/raven_hurt_02.wav"
            ],
            Death = [
                "sounds/pale/flight/raven_death_01.wav",
                "sounds/pale/flight/raven_death_02.wav"
            ],
            Flee = [
                "sounds/pale/flight/raven_flee_01.wav"
            ]
        },
        frost_raven = {
            Pitch = 0.94,
            Idle = [
                "sounds/pale/flight/raven_idle_01.wav",
                "sounds/pale/flight/raven_idle_02.wav",
                "sounds/pale/flight/raven_idle_03.wav"
            ],
            Hurt = [
                "sounds/pale/flight/raven_hurt_01.wav",
                "sounds/pale/flight/raven_hurt_02.wav"
            ],
            Death = [
                "sounds/pale/flight/raven_death_01.wav",
                "sounds/pale/flight/raven_death_02.wav"
            ],
            Flee = [
                "sounds/pale/flight/raven_flee_01.wav"
            ]
        },
        barrow_crows = {
            Pitch = 1.00,
            Idle = [
                "sounds/pale/flight/crow_swarm_idle_01.wav",
                "sounds/pale/flight/crow_swarm_idle_02.wav",
                "sounds/pale/flight/crow_swarm_idle_03.wav"
            ],
            Hurt = [
                "sounds/pale/flight/crow_swarm_hurt_01.wav",
                "sounds/pale/flight/crow_swarm_hurt_02.wav"
            ],
            Death = [
                "sounds/pale/flight/crow_swarm_death_01.wav",
                "sounds/pale/flight/crow_swarm_death_02.wav"
            ],
            Flee = [
                "sounds/pale/flight/crow_swarm_flee_01.wav"
            ]
        },
        crow_swarm = {
            Pitch = 1.00,
            Idle = [
                "sounds/pale/flight/crow_swarm_idle_01.wav",
                "sounds/pale/flight/crow_swarm_idle_02.wav",
                "sounds/pale/flight/crow_swarm_idle_03.wav"
            ],
            Hurt = [
                "sounds/pale/flight/crow_swarm_hurt_01.wav",
                "sounds/pale/flight/crow_swarm_hurt_02.wav"
            ],
            Death = [
                "sounds/pale/flight/crow_swarm_death_01.wav",
                "sounds/pale/flight/crow_swarm_death_02.wav"
            ],
            Flee = [
                "sounds/pale/flight/crow_swarm_flee_01.wav"
            ]
        },
        bat = {
            Pitch = 1.02,
            Idle = [
                "sounds/pale/flight/bat_idle_01.wav",
                "sounds/pale/flight/bat_idle_02.wav",
                "sounds/pale/flight/bat_idle_03.wav"
            ],
            Hurt = [
                "sounds/pale/flight/bat_hurt_01.wav",
                "sounds/pale/flight/bat_hurt_02.wav"
            ],
            Death = [
                "sounds/pale/flight/bat_death_01.wav",
                "sounds/pale/flight/bat_death_02.wav"
            ],
            Flee = [
                "sounds/pale/flight/bat_flee_01.wav"
            ]
        },
        vampiric_bat = {
            Pitch = 0.96,
            Idle = [
                "sounds/pale/flight/bat_idle_01.wav",
                "sounds/pale/flight/bat_idle_02.wav",
                "sounds/pale/flight/bat_idle_03.wav"
            ],
            Hurt = [
                "sounds/pale/flight/bat_hurt_01.wav",
                "sounds/pale/flight/bat_hurt_02.wav"
            ],
            Death = [
                "sounds/pale/flight/bat_death_01.wav",
                "sounds/pale/flight/bat_death_02.wav"
            ],
            Flee = [
                "sounds/pale/flight/bat_flee_01.wav"
            ]
        },
        gargoyle = {
            Pitch = 0.85,
            Idle = ["sounds/enemies/dlc6/sand_golem_idle_01.wav", "sounds/enemies/dlc6/sand_golem_idle_02.wav", "sounds/enemies/dlc6/sand_golem_idle_03.wav"],
            Hurt = ["sounds/enemies/dlc6/sand_golem_hurt_01.wav", "sounds/enemies/dlc6/sand_golem_hurt_02.wav", "sounds/enemies/dlc6/sand_golem_hurt_03.wav"],
            Death = ["sounds/enemies/dlc6/sand_golem_death_01.wav", "sounds/enemies/dlc6/sand_golem_death_02.wav", "sounds/enemies/dlc6/sand_golem_death_03.wav"],
            Flee = ["sounds/enemies/dlc6/sand_golem_idle_04.wav"]
        }
    },

    // Per-frame anti-spam sound throttle (max 2 sounds of the same category per frame).
    SoundFrameBucket = -1,
    SoundFrameCounts = {},
    MaxSameCategoryPerFrame = 2,
    PreloadedBattle = false,

    // Required P1 flight brushes checked by FV.probeAllFlightBrushes().
    RequiredP1Brushes = [
        // 5 new dive & fly-over ground marks in pale_charge_marks.brush
        "pale_charge_dive_clear", "pale_charge_dive_caution", "pale_charge_dive_danger",
        "pale_charge_flyover_clear", "pale_charge_flyover_caution",
        // Shadows & blank canvases in pale_flight_fx.brush
        "pale_fly_shadow", "pale_fly_shadow_small", "pale_fly_shadow_medium",
        "pale_fly_shadow_large", "pale_fly_shadow_crows",
        "pale_fly_canvas", "pale_fly_canvas_rider", "pale_fly_canvas_solo",
        // 8 active Overlays + 6 status Overlays + 6 IconMinis in pale_flight_icons.brush
        "pale_take_off", "pale_land", "pale_fly_over", "pale_pass_under",
        "pale_wing_buffet_takeoff", "pale_beast_charge", "pale_eagle_mark", "pale_vulture_scavenge",
        "pale_airborne", "pale_airborne_mini",
        "pale_stance_lock", "pale_stance_lock_mini",
        "pale_wing_injury", "pale_wing_injury_mini",
        "pale_forced_landing", "pale_forced_landing_mini",
        "pale_rider_stunned_aloft", "pale_rider_stunned_aloft_mini",
        "pale_eagle_marked", "pale_eagle_marked_mini",
        // P1/P2 test-only 3 solo flyers (4 states + dead) & 3 flying mounts + 3 wing bardings
        "pale_test_flyer_small", "pale_test_flyer_small_air", "pale_test_flyer_small_wingdmg", "pale_test_flyer_small_air_wingdmg", "pale_test_flyer_small_dead",
        "pale_test_flyer_medium", "pale_test_flyer_medium_air", "pale_test_flyer_medium_wingdmg", "pale_test_flyer_medium_air_wingdmg", "pale_test_flyer_medium_dead",
        "pale_test_flyer_large", "pale_test_flyer_large_air", "pale_test_flyer_large_wingdmg", "pale_test_flyer_large_air_wingdmg", "pale_test_flyer_large_dead",
        "pale_mount_back_test_fly_light", "pale_mount_front_test_fly_light",
        "pale_mount_back_test_fly_light_air", "pale_mount_front_test_fly_light_air",
        "pale_mount_back_test_fly_light_wingdmg", "pale_mount_front_test_fly_light_wingdmg",
        "pale_mount_back_test_fly_light_air_wingdmg", "pale_mount_front_test_fly_light_air_wingdmg",
        "pale_mount_back_test_fly_medium", "pale_mount_front_test_fly_medium",
        "pale_mount_back_test_fly_medium_air", "pale_mount_front_test_fly_medium_air",
        "pale_mount_back_test_fly_medium_wingdmg", "pale_mount_front_test_fly_medium_wingdmg",
        "pale_mount_back_test_fly_medium_air_wingdmg", "pale_mount_front_test_fly_medium_air_wingdmg",
        "pale_mount_back_test_fly_heavy", "pale_mount_front_test_fly_heavy",
        "pale_mount_back_test_fly_heavy_air", "pale_mount_front_test_fly_heavy_air",
        "pale_mount_back_test_fly_heavy_wingdmg", "pale_mount_front_test_fly_heavy_wingdmg",
        "pale_mount_back_test_fly_heavy_air_wingdmg", "pale_mount_front_test_fly_heavy_air_wingdmg",
        "pale_marmor_back_test_wing_barding_light", "pale_marmor_front_test_wing_barding_light",
        "pale_marmor_back_test_wing_barding_light_air", "pale_marmor_front_test_wing_barding_light_air",
        "pale_marmor_back_test_wing_barding_medium", "pale_marmor_front_test_wing_barding_medium",
        "pale_marmor_back_test_wing_barding_medium_air", "pale_marmor_front_test_wing_barding_medium_air",
        "pale_marmor_back_test_wing_barding_heavy", "pale_marmor_front_test_wing_barding_heavy",
        "pale_marmor_back_test_wing_barding_heavy_air", "pale_marmor_front_test_wing_barding_heavy_air"
    ]
};
F.Visuals <- FV;

// ───────────────────────── Register Flying Family Seats into M.Visuals ─────────────────────────
FV.registerFlyingFamilyProfiles <- function()
{
    if (!("Visuals" in M) || M.Visuals == null)
        return;
    local MV = M.Visuals;
    foreach (famID, drop in this.FlyingSeatDrops)
    {
        if (!(famID in MV.SeatDrop))
            MV.SeatDrop[famID] <- drop;
    }
    foreach (famID, profTbl in this.FlyingProfiles)
    {
        if (!(famID in MV.Profiles))
            MV.Profiles[famID] <- profTbl;
    }
    if ("MountTierScale" in MV && typeof MV.MountTierScale == "table")
    {
        foreach (mid, tsc in this.FlyingMountTierScales)
        {
            if (!(mid in MV.MountTierScale))
                MV.MountTierScale[mid] <- tsc;
        }
    }
    if (!("MountSeatDelta" in MV) || typeof MV.MountSeatDelta != "table")
        MV.MountSeatDelta <- {};
    foreach (mid, sd in this.FlyingMountSeatDeltas)
        MV.MountSeatDelta[mid] <- sd;
    if (!("FlightRestoreWrapped" in MV))
    {
        MV.FlightRestoreWrapped <- true;
        local origRestore = MV.restoreUnmounted;
        MV.restoreUnmounted = function( _actor, _setDirty = true )
        {
            local fvis = FV.getVis(_actor);
            if (fvis != null && (fvis.Active || fvis.Airborne))
                FV.hideFlightShadow(_actor);
            if (fvis != null && !fvis.IsSolo)
            {
                fvis.Active = false;
                fvis.Airborne = false;
                fvis.VisualState = "walker";
                fvis.TargetOffsets = {};
                fvis.LastBobY = 0.0;
                fvis.Anim = null;
            }
            return origRestore.call(this, _actor, _setDirty);
        };
    }
};
FV.registerFlyingFamilyProfiles();

// ───────────────────────── Per-Actor Flight Visual State ─────────────────────────
FV.getVis <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return null;
    try { return _actor.m.PaleFlightVis; }
    catch (e) { return null; }
};

FV.ensureVis <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return null;
    local fvis = this.getVis(_actor);
    if (fvis != null)
        return fvis;
    local phaseSeed = 0.0;
    try { phaseSeed = (_actor.getID() % 17) * 0.37; } catch (e) { phaseSeed = 0.0; }
    fvis = {
        Active = false,
        IsSolo = false,
        Airborne = false,
        WingInjured = false,
        VisualState = "walker",
        RootSoloBrush = "",
        SavedSoloOffsets = {},
        TargetOffsets = {},
        LastBobY = 0.0,
        BaseLift = 0.0,
        BobPhase = phaseSeed,
        Anim = null,
        MoveSoundSteps = 0
    };
    try { _actor.m.PaleFlightVis = fvis; }
    catch (e) { return null; }
    return fvis;
};

FV.nowRealF <- function()
{
    try { return ::Time.getRealTimeF(); }
    catch (e) { return ::Time.getVirtualTimeF(); }
};

// Always verify brush inequality before setBrush to eliminate atlas re-decode hitches (§7.3 #5).
FV.setBrushIfChanged <- function( _sprite, _brush )
{
    if (_sprite == null || typeof _brush != "string" || _brush == "")
        return false;
    if (_sprite.HasBrush && _sprite.getBrush().Name == _brush)
        return false;
    _sprite.setBrush(_brush);
    return true;
};

FV.isNightBattle <- F.isNightBattle;

FV.isBobAllowed <- function()
{
    try
    {
        if ("isBobEnabled" in F)
            return F.isBobEnabled() == true;
    }
    catch (e) {}
    return true;
};

// ───────────────────────── Shadow & Canvas Layer Insertion ─────────────────────────
FV.ensureShadowAndCanvas <- function( _actor, _isSolo )
{
    if (_actor == null)
        return;

    if (!_actor.hasSprite(this.ShadowSpriteID))
    {
        local MV = ("Visuals" in M) ? M.Visuals : null;
        local savedUnder = [];
        if (MV != null)
        {
            foreach (uid in this.UnderShadowLayers)
            {
                local snap = MV.snapshotSprite(_actor, uid);
                if (snap != null)
                    savedUnder.push(snap);
            }
        }
        try
        {
            local sh = _actor.insertSprite(this.ShadowSpriteID);
            if (sh != null)
                sh.Visible = false;
        }
        catch (e)
        {
            try
            {
                local sh2 = _actor.addSprite(this.ShadowSpriteID);
                if (sh2 != null)
                    sh2.Visible = false;
            }
            catch (e2) {}
        }
        if (MV != null)
        {
            for (local j = savedUnder.len() - 1; j >= 0; --j)
            {
                local snap = savedUnder[j];
                try
                {
                    _actor.removeSprite(snap.ID);
                    local re = _actor.insertSprite(snap.ID);
                    MV.restoreSpriteSnap(_actor, re, snap);
                }
                catch (e) {}
            }
        }
    }

    local canvasBrush = _isSolo ? "pale_fly_canvas_solo" : "pale_fly_canvas_rider";
    if (!::doesBrushExist(canvasBrush))
        canvasBrush = "pale_fly_canvas";
    if (::doesBrushExist(canvasBrush))
    {
        if (!_actor.hasSprite(this.CanvasSpriteID))
        {
            try
            {
                local cSpr = _actor.addSprite(this.CanvasSpriteID);
                if (cSpr != null)
                {
                    this.setBrushIfChanged(cSpr, canvasBrush);
                    cSpr.Visible = true;
                }
            }
            catch (e) {}
        }
        else
        {
            try
            {
                local cSpr2 = _actor.getSprite(this.CanvasSpriteID);
                this.setBrushIfChanged(cSpr2, canvasBrush);
                cSpr2.Visible = true;
            }
            catch (e) {}
        }
    }
};

FV.resolveShadowBrush <- function( _actor, _isNight )
{
    local isCrows = false;
    try
    {
        local flags = _actor.getFlags();
        if (flags != null && (flags.has("pale_barrow_crows") || flags.has("crow_swarm")))
            isCrows = true;
    }
    catch (e) {}
    if (!isCrows && _actor.hasSprite("body") && _actor.getSprite("body").HasBrush)
    {
        local bn = _actor.getSprite("body").getBrush().Name;
        if (bn.find("barrow_crows") != null || bn.find("crow") != null)
            isCrows = true;
    }

    local sizeTier = "medium";
    if (isCrows)
        sizeTier = "crows";
    else
    {
        local sz = 5;
        try { if ("getSizeValue" in F) sz = F.getSizeValue(_actor); } catch (e) { sz = 5; }
        if (sz <= 3)
            sizeTier = "small";
        else if (sz >= 9)
            sizeTier = "large";
        else
            sizeTier = "medium";
    }

    if (_isNight)
    {
        local nightBrush = "pale_fly_shadow_" + sizeTier + "_night";
        if (::doesBrushExist(nightBrush))
            return nightBrush;
    }
    local dayBrush = "pale_fly_shadow_" + sizeTier;
    if (::doesBrushExist(dayBrush))
        return dayBrush;
    return "pale_fly_shadow";
};

// ───────────────────────── Brush Resolution Helpers (4 States) ─────────────────────────
FV.resolveFlyingMountBrush <- function( _mountID, _part, _variant, _airborne, _wingInjured )
{
    local prefix = "pale_mount_" + _part + "_" + _mountID;
    local varSuf = _variant > 0 ? ("_v" + _variant) : "";
    local cands = [];
    if (_airborne && _wingInjured)
    {
        if (varSuf != "") cands.push(prefix + varSuf + "_air_wingdmg");
        cands.push(prefix + "_air_wingdmg");
    }
    if (_airborne)
    {
        if (varSuf != "") cands.push(prefix + varSuf + "_air");
        cands.push(prefix + "_air");
    }
    if (!_airborne && _wingInjured)
    {
        if (varSuf != "") cands.push(prefix + varSuf + "_wingdmg");
        cands.push(prefix + "_wingdmg");
    }
    if (varSuf != "")
        cands.push(prefix + varSuf);
    cands.push(prefix);

    foreach (bn in cands)
    {
        if (::doesBrushExist(bn))
            return bn;
    }
    return null;
};

FV.resolveFlyingArmorBrushes <- function( _armorID, _armorVariant, _damaged, _familyID, _airborne )
{
    local out = { Back = null, Front = null };
    if (typeof _armorID != "string" || _armorID == "")
        return out;
    local fam = (typeof _familyID == "string" && _familyID != "") ? ("_" + _familyID) : "";
    local varSuf = _armorVariant > 0 ? ("_v" + _armorVariant) : "";

    local pick = function( _side )
    {
        local cands = [];
        local stems = [];
        if (fam != "" && varSuf != "") stems.push("pale_marmor_" + _side + "_" + _armorID + fam + varSuf);
        if (fam != "") stems.push("pale_marmor_" + _side + "_" + _armorID + fam);
        if (varSuf != "") stems.push("pale_marmor_" + _side + "_" + _armorID + varSuf);
        stems.push("pale_marmor_" + _side + "_" + _armorID);

        foreach (stem in stems)
        {
            if (_airborne)
            {
                if (_damaged)
                {
                    cands.push(stem + "_damaged_air");
                    cands.push(stem + "_air_damaged");
                }
                cands.push(stem + "_air");
            }
            if (_damaged)
                cands.push(stem + "_damaged");
            cands.push(stem);
        }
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

FV.stripFlightSuffix <- function( _brushName )
{
    if (typeof _brushName != "string" || _brushName == "")
        return "";
    foreach (suf in ["_air_wingdmg", "_wingdmg", "_air"])
    {
        local idx = _brushName.find(suf);
        if (idx != null && idx + suf.len() == _brushName.len())
            return _brushName.slice(0, idx);
    }
    return _brushName;
};

FV.resolveSoloRootBrush <- function( _actor, _fvis )
{
    try
    {
        if (_actor.m.PaleFlightBrush != null && typeof _actor.m.PaleFlightBrush == "string" && _actor.m.PaleFlightBrush != "")
            return this.stripFlightSuffix(_actor.m.PaleFlightBrush);
    }
    catch (e) {}
    local fst = null;
    try { if ("getState" in F) fst = F.getState(_actor); } catch (e) { fst = null; }
    if (fst != null && "BaseBrush" in fst && typeof fst.BaseBrush == "string" && fst.BaseBrush != "")
        return this.stripFlightSuffix(fst.BaseBrush);
    if (_fvis != null && _fvis.RootSoloBrush != "")
        return _fvis.RootSoloBrush;
    if (_actor.hasSprite("body") && _actor.getSprite("body").HasBrush)
    {
        local stripped = this.stripFlightSuffix(_actor.getSprite("body").getBrush().Name);
        if (_fvis != null && stripped != "")
            _fvis.RootSoloBrush = stripped;
        return stripped;
    }
    return "";
};

FV.resolveSoloStateBrush <- function( _rootBrush, _airborne, _wingInjured )
{
    if (_rootBrush == "")
        return null;
    local cands = [];
    if (_airborne && _wingInjured)
        cands.push(_rootBrush + "_air_wingdmg");
    if (_airborne)
        cands.push(_rootBrush + "_air");
    if (!_airborne && _wingInjured)
        cands.push(_rootBrush + "_wingdmg");
    cands.push(_rootBrush);
    foreach (bn in cands)
    {
        if (::doesBrushExist(bn))
            return bn;
    }
    return null;
};

// ───────────────────────── Core 4-State Apply / Reset ─────────────────────────
FV.hideFlightShadow <- function( _actor )
{
    if (_actor != null && _actor.hasSprite(this.ShadowSpriteID))
    {
        try
        {
            local sh = _actor.getSprite(this.ShadowSpriteID);
            sh.Visible = false;
            _actor.setSpriteOffset(this.ShadowSpriteID, ::createVec(0, 0));
        }
        catch (e) {}
    }
};

FV.resetSoloVisuals <- function( _actor, _setDirty = true )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return false;
    this.hideFlightShadow(_actor);
    local fvis = this.getVis(_actor);
    if (fvis == null)
        return false;

    if (fvis.IsSolo && fvis.SavedSoloOffsets.len() > 0)
    {
        foreach (id, orig in fvis.SavedSoloOffsets)
        {
            if (_actor.hasSprite(id))
            {
                try { _actor.setSpriteOffset(id, ::createVec(orig.X, orig.Y)); } catch (e) {}
            }
        }
        try { _actor.setAlwaysApplySpriteOffset(false); } catch (e) {}
    }
    fvis.Active = false;
    fvis.Airborne = false;
    fvis.BaseLift = 0.0;
    fvis.VisualState = "walker";
    fvis.TargetOffsets = {};
    fvis.LastBobY = 0.0;
    fvis.Anim = null;
    if (_setDirty)
    {
        try { _actor.setDirty(true); } catch (e) {}
    }
    return true;
};

FV.isFlyingMountState <- function( _actor, _mState )
{
    if (_mState == null || !_mState.Riding || _mState.Record == null)
        return false;
    local mid = _mState.Record.Mount;
    try
    {
        if ("isFlyingMount" in F && F.isFlyingMount(mid))
            return true;
        if (_mState.Family != null && "isFlyingFamily" in F && F.isFlyingFamily(_mState.Family.ID))
            return true;
    }
    catch (e) {}
    // Also auto-detect any test mount that provides _air spread-wing brushes!
    return ::doesBrushExist("pale_mount_back_" + mid + "_air");
};

// Standalone wyverns, raptors, bats and birds use left-facing enemy art.
// A released companion inherits the same layers. Mounts, hands and giant spiders
// have their own right-facing art and must never receive this flip.
FV.syncSoloFacing <- function( _actor )
{
    if (!_actor.getFlags().has("pale_wild_flyer")) return;
    local flip = _actor.isAlliedWithPlayer();
    foreach (layer in ["body", "injury", "body_blood"])
    {
        if (!_actor.hasSprite(layer)) continue;
        local sprite = _actor.getSprite(layer);
        if (sprite.isFlippedHorizontally() != flip) sprite.setHorizontalFlipping(flip);
    }
};

FV.isSoloFlyerActor <- function( _actor )
{
    try
    {
        if ("isSoloFlyer" in F && F.isSoloFlyer(_actor))
            return true;
    }
    catch (e) {}
    return false;
};

// Y extents in brush coordinates. A crested helmet or full-portrait head can sit much higher
// than a bare skull. Keep the rider and the entire mount on one common vertical delta.
FV.HelmetTop <- {
    bust_pc_paladin_helm=51, bust_fh_bat_crown=62, bust_fh_thorn_crown=60, bust_fh_wolf_helm=60,
    bust_fh_goblin_cap=59, bust_goblin_01_helmet_02=34, bust_orc_01_helmet_02=47,
    bust_orc_03_helmet_04=67, bust_rf_conical_billed_helmet_01=61,
    bust_rf_half_closed_sallet_with_mail_01=59, bust_helmet_148=51,
    bust_helmet_southern_04=67, bust_helmet_southern_05=74, bust_helmet_southern_07=54,
    bust_helmet_southern_08=54, bust_helmet_southern_12=51,
    fh_unit_barbarian_firstborn_head=52, fh_unit_barbarian_frost_eagle_rider_head=53,
    fh_unit_barbarian_khan_boss_head=56, fh_unit_barbarian_wolf_marauder_head=56,
    fh_unit_wildman_skald_head=50, fh_unit_skeleton_boss_head=59, fh_unit_skeleton_boss_eternal_head=59,
    fh_unit_orc_bloodfang_boss_head=54, fh_unit_orc_mirefang_boss_head=55,
    fh_unit_orc_skullsplitter_boss_head=53, fh_unit_orc_feral_boar_reaver_head=55,
    fh_unit_orc_crimson_chanter_head=54, fh_unit_orc_bone_flayer_head=50,
    fh_unit_orc_bone_flayer_axe_head=50, fh_unit_orc_bone_flayer_shield_head=50,
    fh_unit_orc_ironscar_ravager_head=49, fh_unit_orc_scar_snatcher_head=44
};
FV.riddenLift <- function(actor,layout)
{
    local top=0, gob=layout.Archetype=="goblin", orc=layout.Archetype=="orc";
    foreach (id in ["head","helmet","rf_helmet_adornment"])
    {
        if (!actor.hasSprite(id)) continue;
        local spr=actor.getSprite(id);
        if (!spr.HasBrush || !spr.Visible) continue;
        local name=spr.getBrush().Name;
        local damage=name.find("_damaged");
        if (damage!=null) name=name.slice(0,damage);
        local risen=name.find("_risen_head");
        if (risen!=null) name=name.slice(0,risen)+"_head";
        local height=id=="head" ? (gob?40:orc?62:48) : (gob?44:orc?66:60);
        if (name in this.HelmetTop) height=this.HelmetTop[name];
        else if (name.find("bust_noble_gryphon_helm_")==0) height=58;
        top=::Math.max(top,::Math.ceil(height*spr.Scale).tointeger());
    }
    // The strip starts at 57.5 + 5 + 25. Preserve the original crest and bob clearance.
    local maxBase=::Math.max(this.MinRiderLiftY,this.MountHoverLiftY-::Math.ceil(this.RiderBobAmp).tointeger());
    return ::Math.max(this.MinRiderLiftY,::Math.min(maxBase,80-layout.Rider.Y-top));
};

FV.applyActor <- function( _actor, _animate = false, _setDirty = true )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return false;

    local alive = true;
    try { alive = _actor.isAlive() && !_actor.isDying(); } catch (e) { alive = true; }
    if (!alive)
    {
        this.resetOnDeathOrEnd(_actor, _setDirty);
        return false;
    }

    local mState = M.getState(_actor);
    local MV = ("Visuals" in M) ? M.Visuals : null;

    // Branch 1: Flying Cavalry Rider (Walker / Grounded / Airborne / Wing-Injured)
    if (mState != null && mState.Riding && this.isFlyingMountState(_actor, mState) && MV != null)
    {
        if (mState.Family != null && !(mState.Family.ID in MV.SeatDrop))
            MV.SeatDrop[mState.Family.ID] <- 0;

        local fvis = this.ensureVis(_actor);
        local prevOffsets = clone fvis.TargetOffsets;
        local prevBobY = fvis.LastBobY * 1.0;
        local wasActive = fvis.Active;

        // First let M.Visuals establish exact grounded saddle baselines & snapshot offsets.
        MV.applyMounted(_actor, mState, false);
        local mvis = MV.getVis(_actor);
        if (mvis == null || !mvis.Active)
        {
            this.hideFlightShadow(_actor);
            fvis.Active = false;
            fvis.VisualState = "walker";
            return false;
        }

        local airborne = false;
        local wingInjured = false;
        try { if ("isAirborne" in F) airborne = F.isAirborne(_actor); } catch (e) { airborne = false; }
        try { if ("hasWingInjury" in F) wingInjured = F.hasWingInjury(_actor); } catch (e) { wingInjured = false; }

        this.ensureShadowAndCanvas(_actor, false);

        local rec = mState.Record;
        local mountID = rec.Mount;
        local famID = mState.Family != null ? mState.Family.ID : "horse";
        local flip = mvis.AppliedFlip;
        local varIdx = M.clampVariant(mountID, rec.Variant);
        local layout = MV.computeLayout(_actor, famID, flip, mountID);
        // Tier-5 colossal mount visual scale guard: strictly clamp pedestal SocketScale <= 1.32
        // and proportionally back-scale MountScale so T5 bone_dragon never overflows tile bounds.
        if ("SocketScale" in layout && layout.SocketScale > 1.32)
        {
            local clampRatio = 1.32 / layout.SocketScale;
            layout.MountScale *= clampRatio;
            layout.SocketScale = 1.32;
            foreach (sid in MV.SocketLayers)
            {
                if (_actor.hasSprite(sid))
                {
                    try { _actor.getSprite(sid).Scale = 1.32; } catch (e) {}
                }
            }
            foreach (msid in MV.AllMountSpriteIDs)
            {
                if (_actor.hasSprite(msid))
                {
                    try { _actor.getSprite(msid).Scale = layout.MountScale; } catch (e) {}
                }
            }
        }
        MV.fitHandhelds(_actor, layout, famID, flip);

        local targets = {};

        // Shadow layer (§7.3.1: Grounded hidden; Airborne Y -8, Scale 0.80, day/night alpha)
        if (_actor.hasSprite(this.ShadowSpriteID))
        {
            local sh = _actor.getSprite(this.ShadowSpriteID);
            if (airborne)
            {
                local night = this.isNightBattle();
                this.setBrushIfChanged(sh, this.resolveShadowBrush(_actor, night));
                sh.Scale = this.RiderShadowScale;
                sh.Alpha = night ? this.NightShadowAlpha : this.DayShadowAlpha;
                sh.Visible = true;
                _actor.setSpriteOffset(this.ShadowSpriteID, ::createVec(0, this.ShadowOffsetY));
            }
            else
            {
                sh.Visible = false;
                _actor.setSpriteOffset(this.ShadowSpriteID, ::createVec(0, 0));
            }
        }

        // Mount & Armor brushes (Grounded / Airborne / Wing-Injured; ArmorVal == 0 hides armor!)
        local armorID = typeof rec.Armor == "string" ? rec.Armor : "";
        local armorVar = ("ArmorVariant" in rec && typeof rec.ArmorVariant == "integer") ? rec.ArmorVariant : 0;
        local armorDef = M.getArmorDef(mState);
        local armorVisible = armorDef != null && rec.ArmorVal > 0 && !mvis.AppliedSpectralHorse;
        local armorDamaged = armorVisible && (rec.ArmorVal * 2 <= armorDef.Armor);
        local armorBrushes = armorVisible
            ? this.resolveFlyingArmorBrushes(armorID, armorVar, armorDamaged, famID, airborne)
            : { Back = null, Front = null };

        local backBrush = this.resolveFlyingMountBrush(mountID, "back", varIdx, airborne, wingInjured);
        local saddleBrush = this.resolveFlyingMountBrush(mountID, "saddle", varIdx, airborne, wingInjured);
        local frontBrush = this.resolveFlyingMountBrush(mountID, "front", varIdx, airborne, wingInjured);
        local injBrush = this.resolveFlyingMountBrush(mountID, "inj", varIdx, airborne, false);
        local injured = rec.DurMax > 0 && (rec.Dur * 2 <= rec.DurMax);

        local brushUpdates = [
            { ID = "pale_mount_back", Brush = backBrush, Show = backBrush != null },
            { ID = "pale_mount_saddle", Brush = saddleBrush, Show = saddleBrush != null },
            { ID = "pale_mount_armor_back", Brush = armorBrushes.Back, Show = armorBrushes.Back != null },
            { ID = "pale_mount_front", Brush = frontBrush, Show = frontBrush != null },
            { ID = "pale_mount_armor_front", Brush = armorBrushes.Front, Show = armorBrushes.Front != null },
            { ID = "pale_mount_injury", Brush = injBrush, Show = injured && injBrush != null }
        ];
        foreach (u in brushUpdates)
        {
            if (!_actor.hasSprite(u.ID))
                continue;
            local spr = _actor.getSprite(u.ID);
            if (u.Show && u.Brush != null)
            {
                this.setBrushIfChanged(spr, u.Brush);
                spr.Visible = true;
            }
            else
            {
                spr.Visible = false;
            }
        }

        local mountLift = airborne ? this.riddenLift(_actor,layout) : 0;
        local riderExtraLift = mountLift;
        local airRiderY = layout.Rider.Y + mountLift;
        local seatDrop = famID in MV.SeatDrop ? MV.SeatDrop[famID] : 0;

        foreach (mid in MV.AllMountSpriteIDs)
        {
            if (!_actor.hasSprite(mid))
                continue;
            local tx = layout.Mount.X;
            local ty = layout.Mount.Y + mountLift;
            if (mid == "pale_mount_hand")
                ty = layout.Mount.Y + layout.SeatAdjust - ::Math.round(seatDrop * layout.MountScale).tointeger() + riderExtraLift;
            targets[mid] <- { X = tx, Y = ty };
            try { _actor.setSpriteOffset(mid, ::createVec(tx, ty)); } catch (e) {}
        }

        local shieldPose = MV.getShieldPose(_actor);
        local riderDelta = { X = layout.Rider.X, Y = layout.Rider.Y + riderExtraLift };
        local shieldDelta = { X = layout.Shield.X, Y = layout.Shield.Y + riderExtraLift };
        local armsDelta = { X = layout.Arms.X, Y = layout.Arms.Y + riderExtraLift };
        local statusY = airborne ? ::Math.min(this.RiderHoverCapY, layout.Status.Y + riderExtraLift) : layout.Status.Y;
        local statusDelta = { X = layout.Status.X, Y = statusY };

        MV.applyOffsetGroup(_actor, mvis, MV.RiderBodyLayers, riderDelta);
        MV.applyOffsetGroup(_actor, mvis, MV.ShieldLayers, { X = shieldDelta.X + shieldPose.X, Y = shieldDelta.Y + shieldPose.Y });
        MV.applyOffsetGroup(_actor, mvis, MV.ArmsLayers, armsDelta);
        MV.applyOffsetGroup(_actor, mvis, MV.StatusLayers, statusDelta);

        // Keep M.Visuals deltas synced so shield raise/lower & ghost render hooks preserve airborne lift.
        mvis.RiderDelta = riderDelta;
        mvis.ShieldDelta = shieldDelta;
        mvis.ArmsDelta = armsDelta;

        foreach (grp in [MV.RiderBodyLayers, MV.ShieldLayers, MV.ArmsLayers, MV.StatusLayers])
        {
            foreach (lid in grp)
            {
                if (!_actor.hasSprite(lid))
                    continue;
                try
                {
                    local cur = _actor.getSpriteOffset(lid);
                    if (cur != null)
                        targets[lid] <- { X = cur.X, Y = cur.Y };
                }
                catch (e) {}
            }
        }

        try { _actor.setAlwaysApplySpriteOffset(true); } catch (e) {}
        if (airborne || _animate)
        {
            try { _actor.setRenderCallbackEnabled(true); } catch (e) {}
        }

        fvis.Active = true;
        fvis.IsSolo = false;
        fvis.Airborne = airborne;
        fvis.WingInjured = wingInjured;
        fvis.BaseLift = mountLift;
        fvis.VisualState = wingInjured ? (airborne ? "airborne_wing_injured" : "wing_injured") : (airborne ? "airborne" : "grounded");
        fvis.TargetOffsets = targets;
        fvis.LastBobY = 0.0;
        if (_animate && wasActive && prevOffsets.len() > 0)
        {
            local animFrom = {};
            foreach (pid, po in prevOffsets)
            {
                local fx = po.X;
                local fy = po.Y + prevBobY;
                animFrom[pid] <- { X = fx, Y = fy };
                if (_actor.hasSprite(pid))
                {
                    try { _actor.setSpriteOffset(pid, ::createVec(fx, fy)); } catch (eF0) {}
                }
            }
            fvis.Anim = { Start = this.nowRealF(), Duration = this.TransitionDuration, From = animFrom };
        }
        else
        {
            fvis.Anim = null;
        }

        if (_setDirty)
        {
            try { _actor.setDirty(true); } catch (e) {}
        }
        return true;
    }

    // Branch 2: Solo Flyer (Grounded / Airborne / Wing-Injured)
    if ((mState == null || !mState.Riding) && this.isSoloFlyerActor(_actor))
    {
        local fvis = this.ensureVis(_actor);
        local prevOffsets = clone fvis.TargetOffsets;
        local prevBobY = fvis.LastBobY * 1.0;
        local wasActive = fvis.Active;

        if (!fvis.IsSolo || fvis.SavedSoloOffsets.len() == 0)
        {
            fvis.SavedSoloOffsets = {};
            foreach (lid in this.SoloLiftLayers)
            {
                if (!_actor.hasSprite(lid))
                    continue;
                try
                {
                    local off = _actor.getSpriteOffset(lid);
                    fvis.SavedSoloOffsets[lid] <- off != null ? { X = off.X, Y = off.Y } : { X = 0, Y = 0 };
                }
                catch (e)
                {
                    fvis.SavedSoloOffsets[lid] <- { X = 0, Y = 0 };
                }
            }
        }

        local airborne = false;
        local wingInjured = false;
        try { if ("isAirborne" in F) airborne = F.isAirborne(_actor); } catch (e) { airborne = false; }
        try { if ("hasWingInjury" in F) wingInjured = F.hasWingInjury(_actor); } catch (e) { wingInjured = false; }

        this.ensureShadowAndCanvas(_actor, true);

        local rootBrush = this.resolveSoloRootBrush(_actor, fvis);
        local stateBrush = this.resolveSoloStateBrush(rootBrush, airborne, wingInjured);
        if (stateBrush != null && _actor.hasSprite("body"))
        {
            local bSpr = _actor.getSprite("body");
            this.setBrushIfChanged(bSpr, stateBrush);
        }
        if (rootBrush != "" && _actor.hasSprite("injury"))
        {
            local baseStem = rootBrush;
            foreach (vSuf in ["_v1", "_v2", "_v3"])
            {
                local vi = baseStem.find(vSuf);
                if (vi != null && vi + vSuf.len() == baseStem.len())
                {
                    baseStem = baseStem.slice(0, vi);
                    break;
                }
            }
            local injCand = airborne ? (baseStem + "_air_injured") : (baseStem + "_injured");
            if (::doesBrushExist(injCand))
                this.setBrushIfChanged(_actor.getSprite("injury"), injCand);
        }
        this.syncSoloFacing(_actor);

        if (_actor.hasSprite(this.ShadowSpriteID))
        {
            local sh = _actor.getSprite(this.ShadowSpriteID);
            if (airborne)
            {
                local night = this.isNightBattle();
                this.setBrushIfChanged(sh, this.resolveShadowBrush(_actor, night));
                sh.Scale = this.SoloShadowScale;
                sh.Alpha = night ? this.NightShadowAlpha : this.DayShadowAlpha;
                sh.Visible = true;
                _actor.setSpriteOffset(this.ShadowSpriteID, ::createVec(0, this.ShadowOffsetY));
            }
            else
            {
                sh.Visible = false;
                _actor.setSpriteOffset(this.ShadowSpriteID, ::createVec(0, 0));
            }
        }

        local liftY = airborne ? this.SoloHoverLiftY : 0;
        local targets = {};
        foreach (lid, orig in fvis.SavedSoloOffsets)
        {
            if (!_actor.hasSprite(lid))
                continue;
            local tx = orig.X;
            local ty = orig.Y + liftY;
            targets[lid] <- { X = tx, Y = ty };
            try { _actor.setSpriteOffset(lid, ::createVec(tx, ty)); } catch (e) {}
        }

        try { _actor.setAlwaysApplySpriteOffset(airborne || _animate); } catch (e) {}
        if (airborne || _animate)
        {
            try { _actor.setRenderCallbackEnabled(true); } catch (e) {}
        }

        fvis.Active = true;
        fvis.IsSolo = true;
        fvis.Airborne = airborne;
        fvis.WingInjured = wingInjured;
        fvis.BaseLift = 0.0;
        fvis.VisualState = wingInjured ? (airborne ? "airborne_wing_injured" : "wing_injured") : (airborne ? "airborne" : "grounded");
        fvis.TargetOffsets = targets;
        fvis.LastBobY = 0.0;
        if (_animate && wasActive && prevOffsets.len() > 0)
        {
            local animFromSolo = {};
            foreach (pid, po in prevOffsets)
            {
                local fx = po.X;
                local fy = po.Y + prevBobY;
                animFromSolo[pid] <- { X = fx, Y = fy };
                if (_actor.hasSprite(pid))
                {
                    try { _actor.setSpriteOffset(pid, ::createVec(fx, fy)); } catch (eFS0) {}
                }
            }
            fvis.Anim = { Start = this.nowRealF(), Duration = this.TransitionDuration, From = animFromSolo };
        }
        else
        {
            fvis.Anim = null;
        }

        if (_setDirty)
        {
            try { _actor.setDirty(true); } catch (e) {}
        }
        return true;
    }

    // Branch 3: Walker or Ground Cavalry (ensure zero residual shadow / solo offset)
    local fvisOld = this.getVis(_actor);
    if (fvisOld != null && fvisOld.Active)
    {
        this.hideFlightShadow(_actor);
        if (fvisOld.IsSolo)
            this.resetSoloVisuals(_actor, _setDirty);
        else
        {
            fvisOld.Active = false;
            fvisOld.Airborne = false;
            fvisOld.BaseLift = 0.0;
            fvisOld.VisualState = "walker";
            fvisOld.TargetOffsets = {};
            fvisOld.LastBobY = 0.0;
            fvisOld.Anim = null;
        }
    }
    return false;
};

FV.refreshActor <- function( _actor, _setDirty = true )
{
    return this.applyActor(_actor, false, _setDirty);
};

FV.resetOnDeathOrEnd <- function( _actor, _setDirty = false )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return;
    local fvis = this.getVis(_actor);
    if (fvis == null || !fvis.Active)
        return;
    this.hideFlightShadow(_actor);
    if (fvis.IsSolo)
    {
        this.resetSoloVisuals(_actor, _setDirty);
        return;
    }
    fvis.Active = false;
    fvis.Airborne = false;
    fvis.BaseLift = 0.0;
    fvis.VisualState = "walker";
    fvis.TargetOffsets = {};
    fvis.LastBobY = 0.0;
    fvis.Anim = null;
    local MV = ("Visuals" in M) ? M.Visuals : null;
    local mState = M.getState(_actor);
    if (MV != null && (mState == null || !mState.Riding))
        MV.restoreUnmounted(_actor, _setDirty);
};

// ───────────────────────── §8.1.3 Event-Driven Flight Sound Dispatcher ─────────────────────────
FV.getSizePitchScale <- function( _actor )
{
    local sz = 5;
    try { if ("getSizeValue" in F) sz = F.getSizeValue(_actor); } catch (e) { sz = 5; }
    local scale = 1.0;
    if (sz <= 3) scale = 1.12;
    else if (sz <= 5) scale = 1.04;
    else if (sz <= 7) scale = 0.98;
    else if (sz <= 9) scale = 0.90;
    else scale = 0.80;

    local isBoneDragon = false;
    local isUndead = false;
    try
    {
        local mSt = M.getState(_actor);
        if (mSt != null && mSt.Riding && mSt.Mount != null)
        {
            isUndead = mSt.Mount.Undead == true;
            if (mSt.Record != null && mSt.Record.Mount == "bone_dragon")
                isBoneDragon = true;
        }
        else if (_actor.getFlags() != null && _actor.getFlags().has("undead"))
            isUndead = true;
    }
    catch (e) {}
    if (isBoneDragon)
        return 0.80;
    if (isUndead)
        scale *= 0.85;
    return scale;
};

FV.canEmitSoundNow <- function( _category )
{
    local nowBucket = 0;
    try { nowBucket = ::Math.floor(::Time.getRealTimeF() * 50.0).tointeger(); }
    catch (e)
    {
        try { nowBucket = ::Math.floor(::Time.getVirtualTimeF() * 50.0).tointeger(); } catch (e2) { nowBucket = 0; }
    }
    if (nowBucket != this.SoundFrameBucket)
    {
        this.SoundFrameBucket = nowBucket;
        this.SoundFrameCounts = {};
    }
    local cur = (_category in this.SoundFrameCounts) ? this.SoundFrameCounts[_category] : 0;
    if (cur >= this.MaxSameCategoryPerFrame)
        return false;
    this.SoundFrameCounts[_category] <- cur + 1;
    return true;
};

FV.playSound <- function( _actor, _category, _pitchMult = 1.0, _volMult = 1.0 )
{
    _actor = unwrapActor(_actor);
    if (_actor == null || !(_category in this.SoundTable))
        return false;
    local alive = false;
    try { alive = _actor.isAlive() && !_actor.isDying(); } catch (e) { alive = false; }
    if (!alive)
        return false;

    local placed = false;
    try { placed = _actor.isPlacedOnMap(); } catch (e) { placed = false; }
    if (!placed)
        return false;
    local tile = null;
    try { tile = _actor.getTile(); } catch (e) { tile = null; }
    // §8.1.3 Visibility Rule: play ONLY when the actor's tile is visible to the player (never in fog).
    if (tile == null || !tile.IsVisibleForPlayer)
        return false;

    local entry = this.SoundTable[_category];
    local pool = entry.Files;
    if ("LightFiles" in entry && "HeavyFiles" in entry)
    {
        local isHeavy = false;
        local sz = 5;
        try { if ("getSizeValue" in F) sz = F.getSizeValue(_actor); } catch (e) { sz = 5; }
        if (sz >= 7)
            isHeavy = true;
        else
        {
            try
            {
                local mSt = M.getState(_actor);
                if (mSt != null && mSt.Riding && mSt.Family != null)
                {
                    local fid = mSt.Family.ID;
                    if (fid == "wyvern" || fid == "gryphon" || fid == "pegasus")
                        isHeavy = true;
                }
            }
            catch (e) {}
        }
        pool = isHeavy ? entry.HeavyFiles : entry.LightFiles;
    }
    if (pool.len() == 0)
        return false;
    if (!this.canEmitSoundNow(_category))
        return false;

    local snd = pool[::Math.rand(0, pool.len() - 1)];
    local jitter = ::Math.rand(95, 105) * 0.01;
    local pitch = entry.Pitch * this.getSizePitchScale(_actor) * _pitchMult * jitter;
    if (pitch < 0.50) pitch = 0.50;
    if (pitch > 1.75) pitch = 1.75;
    local vol = ::Const.Sound.Volume.Skill * entry.Volume * _volMult;

    try
    {
        ::Sound.play(snd, vol, _actor.getPos(), pitch);
        return true;
    }
    catch (e)
    {
        return false;
    }
};

FV.resolveDiveSoundCategory <- function( _actor )
{
    local fam = "";
    local mid = "";
    try
    {
        local mSt = M.getState(_actor);
        if (mSt != null && mSt.Riding)
        {
            if (mSt.Family != null)
                fam = mSt.Family.ID;
            if (mSt.Record != null && typeof mSt.Record.Mount == "string")
                mid = mSt.Record.Mount;
        }
    }
    catch (e) {}
    if (mid == "bone_dragon")
        return "dive_bone_dragon";
    if (fam == "wyvern")
        return "dive_wyvern";
    if (fam == "gryphon")
        return "dive_gryphon";
    if (fam == "raptor" || fam == "vulture")
        return "dive_bird";
    if (fam != "")
        return "dive_other";

    local bn = "";
    try
    {
        if (_actor.hasSprite("body") && _actor.getSprite("body").HasBrush)
            bn = _actor.getSprite("body").getBrush().Name;
    }
    catch (e) {}
    if (bn.find("wyvern") != null)
        return "dive_wyvern";
    if (bn.find("gryphon") != null)
        return "dive_gryphon";
    if (bn.find("eagle") != null || bn.find("vulture") != null || bn.find("raven") != null || bn.find("crow") != null)
        return "dive_bird";
    return "dive_other";
};

FV.isSkeletalFlyer <- function( _actor )
{
    try
    {
        local mSt = M.getState(_actor);
        if (mSt != null && mSt.Riding && mSt.Mount != null)
            return mSt.Mount.Undead == true;
        local flags = _actor.getFlags();
        if (flags != null && (flags.has("skeleton") || flags.has("undead")))
            return true;
    }
    catch (e) {}
    return false;
};

FV.applySpeciesVoices <- function( _actor, _speciesKey, _isUndead = false )
{
    _actor = unwrapActor(_actor);
    if (_actor == null || !(_speciesKey in this.SpeciesVoices))
        return false;
    local prof = this.SpeciesVoices[_speciesKey];
    try
    {
        _actor.m.Sound[::Const.Sound.ActorEvent.Idle] = clone prof.Idle;
        _actor.m.Sound[::Const.Sound.ActorEvent.DamageReceived] = clone prof.Hurt;
        _actor.m.Sound[::Const.Sound.ActorEvent.Death] = clone prof.Death;
        _actor.m.Sound[::Const.Sound.ActorEvent.Flee] = clone prof.Flee;
        if (_isUndead)
        {
            _actor.m.Sound[::Const.Sound.ActorEvent.DamageReceived].extend(this.SoundTable.wing_injury_bone.Files);
            _actor.m.Sound[::Const.Sound.ActorEvent.Death].push("sounds/enemies/skeleton_death_01.wav");
            _actor.m.Sound[::Const.Sound.ActorEvent.Death].push("sounds/enemies/skeleton_death_02.wav");
        }
        _actor.m.SoundPitch = prof.Pitch * (_isUndead ? 0.85 : 1.0) * (::Math.rand(95, 105) * 0.01);
        return true;
    }
    catch (e)
    {
        return false;
    }
};

FV.preloadResources <- function()
{
    if (this.PreloadedBattle)
        return;
    this.PreloadedBattle = true;
    local gfxSheets = [
        "gfx/pale_flight_fx.png",
        "gfx/pale_flight_icons.png",
        "gfx/pale_flight_p3_fx.png",
        "gfx/pale_flight_p4_1_fx.png",
        "gfx/pale_flight_p4_34_fx.png",
        "gfx/pale_crusader_fx.png",
        "gfx/ui/pale_flight_p3_icons.png",
        "gfx/ui/pale_flight_p4_1_icons.png",
        "gfx/ui/pale_flight_p4_2_icons.png",
        "gfx/ui/pale_flight_p4_34_icons.png",
        "gfx/ui/pale_flight_t5_dragon_icons.png",
        "gfx/pale_mounts_t5_dragon.png"
    ];
    foreach (gp in gfxSheets)
    {
        try { ::Tactical.addResource(gp); } catch (e) {}
    }
    local seen = {};
    foreach (_, entry in this.SoundTable)
    {
        foreach (k in ["Files", "LightFiles", "HeavyFiles"])
        {
            if (!(k in entry))
                continue;
            foreach (snd in entry[k])
            {
                if (snd in seen)
                    continue;
                seen[snd] <- true;
                try { ::Tactical.addResource(snd); } catch (e) {}
            }
        }
    }
    foreach (_, prof in this.SpeciesVoices)
    {
        foreach (k in ["Idle", "Hurt", "Death", "Flee"])
        {
            if (!(k in prof))
                continue;
            foreach (snd in prof[k])
            {
                if (snd in seen)
                    continue;
                seen[snd] <- true;
                try { ::Tactical.addResource(snd); } catch (e) {}
            }
        }
    }
};

// ───────────────────────── Flight & Mount Event Bus Subscriptions ─────────────────────────
if ("on" in F && typeof F.on == "function")
{
    F.on("stance", function( _ctx )
    {
        if (_ctx == null || !("Actor" in _ctx))
            return;
        local actor = _ctx.Actor;
        local instant = ("Instant" in _ctx) && _ctx.Instant == true;
        local oldSt = ("OldStance" in _ctx) ? _ctx.OldStance : "";
        local newSt = ("NewStance" in _ctx) ? _ctx.NewStance : "";
        local reason = ("Reason" in _ctx) ? _ctx.Reason : "";

        FV.applyActor(actor, !instant && oldSt != newSt);

        if (!instant && oldSt != newSt)
        {
            if (newSt == "airborne")
            {
                local isBuffet = reason == "wing_buffet";
                FV.playSound(actor, isBuffet ? "wing_buffet" : "takeoff");
                if (!isBuffet) FV.spawnStanceFX(actor);
            }
            else if (newSt == "grounded")
            {
                if (reason == "forced" || reason == "exhausted")
                {
                    FV.playSound(actor, "forced_landing");
                    FV.spawnStanceFX(actor, true);
                }
                else if (reason != "crash" && reason != "destroyed" && reason != "net" && reason != "stun" && reason != "sleep")
                {
                    FV.playSound(actor, "land");
                    FV.spawnStanceFX(actor, reason == "dive");
                }
            }
        }
    });

    F.on("wing_injury", function( _ctx )
    {
        if (_ctx == null || !("Actor" in _ctx))
            return;
        FV.refreshActor(_ctx.Actor);
        if (("Injured" in _ctx) && _ctx.Injured == true)
            FV.playSound(_ctx.Actor, FV.isSkeletalFlyer(_ctx.Actor) ? "wing_injury_bone" : "wing_injury_living");
    });

    F.on("crash", function( _ctx )
    {
        if (_ctx == null || !("Actor" in _ctx))
            return;
        FV.applyActor(_ctx.Actor, false);
        FV.playSound(_ctx.Actor, "crash_fall");
        FV.spawnStanceFX(_ctx.Actor, true, true);
    });

    F.on("fly_over", function( _ctx )
    {
        if (_ctx == null || !("Actor" in _ctx))
            return;
        local dist = ("Path" in _ctx && typeof _ctx.Path == "array") ? _ctx.Path.len() : 2;
        local flaps = ::Math.max(1, ::Math.min(2, (dist + 1) / 2));
        if ("FromTile" in _ctx && "Path" in _ctx)
            FV.playFlightPath(_ctx.Actor, _ctx.FromTile, _ctx.Path, "fly_over");
        for (local i = 0; i < flaps; ++i)
            FV.playSound(_ctx.Actor, "move");
    });

    F.on("dive_start", function( _ctx )
    {
        if (_ctx == null || !("Actor" in _ctx))
            return;
        FV.playSound(_ctx.Actor, FV.resolveDiveSoundCategory(_ctx.Actor));
        if ("Plan" in _ctx && _ctx.Plan != null && "Path" in _ctx.Plan && _ctx.Actor.isPlacedOnMap())
            FV.playFlightPath(_ctx.Actor, _ctx.Actor.getTile(), _ctx.Plan.Path, "ChargeMode" in _ctx.Plan ? _ctx.Plan.ChargeMode : "dive");
    });

    F.on("eagle_mark", function( _ctx )
    {
        if (_ctx == null || !("Actor" in _ctx))
            return;
        if (!("Removed" in _ctx && _ctx.Removed == true))
            FV.playSound(_ctx.Actor, "eagle_mark");
    });
}

M.on("rider.attached", function( _ctx )
{
    if (_ctx != null && "Actor" in _ctx)
        FV.refreshActor(_ctx.Actor);
});

M.on("rider.detached", function( _ctx )
{
    if (_ctx != null && "Actor" in _ctx)
        FV.resetOnDeathOrEnd(_ctx.Actor, true);
});

M.on("rider.dismounted", function( _ctx )
{
    if (_ctx != null && "Actor" in _ctx)
        FV.resetOnDeathOrEnd(_ctx.Actor, true);
});

M.on("rider.killed", function( _ctx )
{
    if (_ctx != null && "Actor" in _ctx)
        FV.resetOnDeathOrEnd(_ctx.Actor, false);
});

FV.playWyvernPain <- function( _ctx )
{
    // An armor-only hit or a rider's own injury should not make the mount cry out.
    if (_ctx == null || !("Durability" in _ctx) || _ctx.Durability <= 0 || !("State" in _ctx))
        return false;
    local st = _ctx.State;
    if (st == null || !st.Riding || st.Mount == null || st.Mount.Family != "wyvern" || st.Mount.ID == "bone_dragon")
        return false;
    return this.playSound(_ctx.Actor, "wyvern_hurt");
};

M.on("mount.damaged", function( _ctx )
{
    if (_ctx == null || !("Actor" in _ctx)) return;
    FV.refreshActor(_ctx.Actor);
    FV.playWyvernPain(_ctx);
});

// ───────────────────────── Actor & Tactical State Visual Hooks ─────────────────────────
// Royal flight gear has a full silhouette. Injury layers update independently
// of the head and torso, even when an actor is fighting on foot.
local function coverRoyalInjuries(a)
{
    local cover = a.m.PaleRoyalCoverage;
    if ((cover & 1) && a.hasSprite("injury")) a.getSprite("injury").Visible = false;
    if ((cover & 2) && a.hasSprite("injury_body")) a.getSprite("injury_body").Visible = false;
}
foreach (path in ["scripts/entity/tactical/human", "scripts/entity/tactical/player"])
{
    mod.hook(path, function(q)
    {
        q.onUpdateInjuryLayer = @(__original) function()
        {
            __original();
            if (this.m.PaleRoyalCoverage) coverRoyalInjuries(this);
        };
    });
}
mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.m.PaleRoyalCoverage <- 0;
    q.m.PaleFlightVis <- null;
    q.m.PaleFlightBrush <- null;

    q.onInit = @(__original) function()
    {
        this.m.PaleFlightVis = null;
        __original();
    };

    // Keep airborne wingtip canvas ONLY on active airborne portraits / camp preview; hide on grounded/unmounted.
    // Note: C++ entity.getImagePath() on non-player actors takes 0 arguments (only player overrides getImagePath(_ignoreLayers = [])).
    q.getImagePath = @(__original) function( ... )
    {
        local hasShadow = this.hasSprite(FV.ShadowSpriteID);
        local hasCanvas = this.hasSprite(FV.CanvasSpriteID);
        if (!hasShadow && !hasCanvas)
        {
            local fastArgs = [this];
            fastArgs.extend(vargv);
            return __original.acall(fastArgs);
        }

        local ignoreArg = (vargv.len() >= 1 && typeof vargv[0] == "array") ? vargv[0] : null;
        local MV = ("Visuals" in M) ? M.Visuals : null;
        local compact = MV != null && ignoreArg != null && ignoreArg.find(MV.CanvasID) != null;
        local fvis = FV.getVis(this);
        local keepFlyCanvas = !compact && ((MV != null && MV.OpenCanvas) || (fvis != null && fvis.Active && fvis.Airborne));

        local shSpr = hasShadow ? this.getSprite(FV.ShadowSpriteID) : null;
        local cvSpr = (!keepFlyCanvas && hasCanvas) ? this.getSprite(FV.CanvasSpriteID) : null;
        local prevShVis = shSpr != null ? shSpr.Visible : false;
        local prevCvVis = cvSpr != null ? cvSpr.Visible : false;
        if (shSpr != null)
            shSpr.Visible = false;
        if (cvSpr != null)
            cvSpr.Visible = false;

        local args = [this];
        args.extend(vargv);
        local ret = null;
        try
        {
            ret = __original.acall(args);
        }
        catch (e)
        {
            if (shSpr != null)
                shSpr.Visible = prevShVis;
            if (cvSpr != null)
                cvSpr.Visible = prevCvVis;
            throw e;
        }
        if (shSpr != null)
            shSpr.Visible = prevShVis;
        if (cvSpr != null)
            cvSpr.Visible = prevCvVis;
        return ret;
    };

    // Strip solo-flyer & airborne hover deltas around serialization so .sav files never persist offset drift.
    q.onSerialize = @(__original) function( ... )
    {
        local fvis = FV.getVis(this);
        local wasSoloActive = fvis != null && fvis.Active && fvis.IsSolo;
        if (wasSoloActive)
            FV.resetSoloVisuals(this, false);
        else if (fvis != null && fvis.Active)
            FV.hideFlightShadow(this);

        local args = [this];
        args.extend(vargv);
        local ret = null;
        try
        {
            ret = __original.acall(args);
        }
        catch (e)
        {
            if (wasSoloActive)
                FV.refreshActor(this, false);
            throw e;
        }
        if (fvis != null && (wasSoloActive || fvis.Airborne))
            FV.refreshActor(this, false);
        return ret;
    };

    q.onAppearanceChanged = @(__original) function( _appearance, _setDirty = true )
    {
        local old = this.m.PaleRoyalCoverage, cover = 0;
        if (_appearance.HideHead && (_appearance.Helmet.find("bust_noble_gryphon_helm_") == 0 ||
            _appearance.Helmet.find("bust_noble_pegasus_winged_helm_") == 0))
        {
            if (this.m.IsHidingHelmet)
            {
                // Do not write the portrait preference back to the item container.
                _appearance = clone _appearance;
                _appearance.HideHead = false;
            }
            else cover = 1;
        }
        if (_appearance.HideBody && (_appearance.Armor.find("bust_fh_marshal_mail") == 0 ||
            _appearance.Armor.find("bust_fh_winged_plate") == 0)) cover = cover | 2;
        __original(_appearance, _setDirty);
        if ((cover || old) && this.m.IsAlive && !this.m.IsDying)
        {
            this.m.PaleRoyalCoverage = cover;
            if ((old & ~cover) && this.hasSprite("injury")) this.onUpdateInjuryLayer();
            if (cover) coverRoyalInjuries(this);
        }
        local fvis = FV.getVis(this);
        local mSt = M.getState(this);
        if ((fvis != null && fvis.Active) || FV.isFlyingMountState(this, mSt) || FV.isSoloFlyerActor(this))
            FV.refreshActor(this, _setDirty);
    };

    q.onFactionChanged = @(__original) function()
    {
        __original();
        local fvis = FV.getVis(this);
        local mSt = M.getState(this);
        if ((fvis != null && fvis.Active) || FV.isFlyingMountState(this, mSt) || FV.isSoloFlyerActor(this))
            FV.refreshActor(this);
        else
            FV.syncSoloFacing(this); // Before flight state is attached, or with flight disabled.
    };

    q.onUpdateInjuryLayer = @(__original) function()
    {
        __original();
        local fvis = FV.getVis(this);
        local mSt = M.getState(this);
        if ((fvis != null && fvis.Active) || FV.isFlyingMountState(this, mSt) || FV.isSoloFlyerActor(this))
            FV.refreshActor(this);
    };

    // Airborne movement step flap sound: emit once every 2 tiles moved (§8.1.3).
    q.onMovementStep = @(__original) function( _tile, _levelDifference )
    {
        local ret = __original(_tile, _levelDifference);
        if (ret)
        {
            local air = false;
            try { if ("isAirborne" in F) air = F.isAirborne(this); } catch (e) { air = false; }
            if (air)
            {
                local fvis = FV.ensureVis(this);
                if (fvis != null)
                {
                    fvis.MoveSoundSteps += 1;
                    if (fvis.MoveSoundSteps % 2 == 1)
                        FV.playSound(this, "move");
                }
            }
        }
        return ret;
    };

    q.onMovementStart = @(__original) function( _tile, _numTiles )
    {
        local fvis = FV.getVis(this);
        if (fvis != null)
            fvis.MoveSoundSteps = 0;
        return __original(_tile, _numTiles);
    };

    q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
    {
        FV.resetOnDeathOrEnd(this, false);
        return __original(_killer, _skill, _tile, _fatalityType);
    };

    // Per-frame real-time 0.25s smoothstep takeoff/landing interpolation & sub-pixel 60-144 FPS sine hover bobbing.
    q.onRender = @(__original) function()
    {
        __original();
        local fvis = FV.getVis(this);
        if (fvis == null || !fvis.Active)
            return;

        if (fvis.Anim != null)
        {
            local now = FV.nowRealF();
            local dt = now - fvis.Anim.Start;
            if (dt < 0.0)
                dt = 0.0;
            if (dt < fvis.Anim.Duration && fvis.Anim.Duration > 0.001)
            {
                local u = dt / fvis.Anim.Duration;
                u = u * u * (3.0 - 2.0 * u);
                local raisingAnim = false;
                try { raisingAnim = this.m.IsRaisingShield || this.m.IsLoweringShield; } catch (eRA) { raisingAnim = false; }
                foreach (id, tgt in fvis.TargetOffsets)
                {
                    if (raisingAnim && id == "shield_icon")
                        continue;
                    if (!this.hasSprite(id))
                        continue;
                    local fr = (id in fvis.Anim.From) ? fvis.Anim.From[id] : { X = tgt.X, Y = 0.0 };
                    try { this.setSpriteOffset(id, ::createVec(fr.X + (tgt.X - fr.X) * u, fr.Y + (tgt.Y - fr.Y) * u)); }
                    catch (e) {}
                }
                return;
            }
            fvis.Anim = null;
            fvis.LastBobY = 0.0;
            if (fvis.Airborne)
                fvis.BobPhase = -now * FV.BobAngularSpeed;
            foreach (id, tgt in fvis.TargetOffsets)
            {
                if (this.hasSprite(id))
                {
                    try { this.setSpriteOffset(id, ::createVec(tgt.X, tgt.Y)); } catch (e) {}
                }
            }
        }

        if (!fvis.Airborne)
            return;

        local baseShadowScale = fvis.IsSolo ? FV.SoloShadowScale : FV.RiderShadowScale;
        if (!FV.isBobAllowed())
        {
            if (::fabs(fvis.LastBobY) > 0.001)
            {
                fvis.LastBobY = 0.0;
                foreach (id, tgt in fvis.TargetOffsets)
                {
                    if (this.hasSprite(id))
                    {
                        try { this.setSpriteOffset(id, ::createVec(tgt.X, tgt.Y)); } catch (e) {}
                    }
                }
                if (this.hasSprite(FV.ShadowSpriteID))
                {
                    try
                    {
                        local sh0 = this.getSprite(FV.ShadowSpriteID);
                        if (sh0.Visible)
                            sh0.Scale = baseShadowScale;
                    }
                    catch (eSh0) {}
                }
            }
            return;
        }

        local amp = fvis.IsSolo ? FV.SoloBobAmp : FV.RiderBobAmp;
        local bobY = ::sin(FV.nowRealF() * FV.BobAngularSpeed + fvis.BobPhase) * amp;
        if (!fvis.IsSolo && "BaseLift" in fvis && fvis.BaseLift > 0)
        {
            local lo = FV.MinRiderLiftY - fvis.BaseLift;
            local hi = FV.MountHoverLiftY - fvis.BaseLift;
            if (bobY < lo) bobY = lo;
            else if (bobY > hi) bobY = hi;
        }
        if (::fabs(bobY - fvis.LastBobY) < 0.01)
            return;
        fvis.LastBobY = bobY;
        local raising = false;
        try { raising = this.m.IsRaisingShield || this.m.IsLoweringShield; } catch (e) { raising = false; }
        foreach (id, tgt in fvis.TargetOffsets)
        {
            if (raising && id == "shield_icon")
                continue;
            if (this.hasSprite(id))
            {
                try { this.setSpriteOffset(id, ::createVec(tgt.X, tgt.Y + bobY)); } catch (e) {}
            }
        }
        if (this.hasSprite(FV.ShadowSpriteID) && amp > 0.001)
        {
            try
            {
                local sh = this.getSprite(FV.ShadowSpriteID);
                if (sh.Visible)
                    sh.Scale = baseShadowScale * (1.0 - 0.025 * (bobY / amp));
            }
            catch (eSh) {}
        }
    };
});

mod.hook("scripts/entity/tactical/player", function(q)
{
    q.getImagePath = @(__original) function( _ignoreLayers = [] )
    {
        if (!this.hasSprite(FV.CanvasSpriteID) && !this.hasSprite(FV.ShadowSpriteID))
            return __original(_ignoreLayers);
        local layers = clone _ignoreLayers;
        if (this.hasSprite(FV.ShadowSpriteID) && layers.find(FV.ShadowSpriteID) == null)
            layers.push(FV.ShadowSpriteID);
        local MV = ("Visuals" in M) ? M.Visuals : null;
        local compact = MV != null && layers.find(MV.CanvasID) != null;
        local fvis = FV.getVis(this);
        local keepFlyCanvas = !compact && ((MV != null && MV.OpenCanvas) || (fvis != null && fvis.Active && fvis.Airborne));
        if (!keepFlyCanvas && this.hasSprite(FV.CanvasSpriteID) && layers.find(FV.CanvasSpriteID) == null)
            layers.push(FV.CanvasSpriteID);
        return __original(layers);
    };
});

mod.hook("scripts/states/tactical_state", function(q)
{
    q.initMap = @(__original) function()
    {
        FV.PreloadedBattle = false;
        __original();
        FV.preloadResources();
    };

    q.onFinish = @(__original) function()
    {
        try
        {
            if ("Tactical" in ::getroottable() && ::Tactical != null && "Entities" in ::Tactical && ::Tactical.Entities != null)
            {
                local all = ::Tactical.Entities.getAllInstancesAsArray();
                foreach (u in all)
                {
                    if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying())
                        continue;
                    local fvis = FV.getVis(u);
                    if (fvis != null && fvis.Active)
                        FV.resetOnDeathOrEnd(u, false);
                }
            }
        }
        catch (e) {}
        FV.PreloadedBattle = false;
        __original();
    };
});

// ───────────────────────── Public Diagnostics & Probe API (for g11) ─────────────────────────
FV.probeAllFlightBrushes <- function()
{
    local present = [];
    local missing = [];
    foreach (bn in this.RequiredP1Brushes)
    {
        if (::doesBrushExist(bn))
            present.push(bn);
        else
            missing.push(bn);
    }
    return {
        Total = this.RequiredP1Brushes.len(),
        PresentCount = present.len(),
        MissingCount = missing.len(),
        OK = (missing.len() == 0),
        Missing = missing
    };
};

FV.probeActorFlightVisuals <- function( _actor )
{
    _actor = unwrapActor(_actor);
    if (_actor == null)
        return null;
    local fvis = this.getVis(_actor);
    local shInfo = { Exists = _actor.hasSprite(this.ShadowSpriteID), Visible = false, Brush = "", Scale = 0.0, Alpha = 0, Offset = [0, 0] };
    if (shInfo.Exists)
    {
        local sh = _actor.getSprite(this.ShadowSpriteID);
        shInfo.Visible = sh.Visible;
        shInfo.Brush = sh.HasBrush ? sh.getBrush().Name : "";
        shInfo.Scale = sh.Scale;
        shInfo.Alpha = sh.Alpha;
        try
        {
            local off = _actor.getSpriteOffset(this.ShadowSpriteID);
            if (off != null) shInfo.Offset = [off.X, off.Y];
        }
        catch (e) {}
    }
    local offsets = {};
    foreach (lid in ["body", "head", "armor", "helmet", "shield_icon", "arms_icon", "miniboss", "pale_mount_back", "pale_mount_front", "pale_mount_armor_front"])
    {
        if (!_actor.hasSprite(lid))
            continue;
        try
        {
            local o = _actor.getSpriteOffset(lid);
            offsets[lid] <- o != null ? [o.X, o.Y] : [0, 0];
        }
        catch (e) {}
    }
    local bodyBrush = (_actor.hasSprite("body") && _actor.getSprite("body").HasBrush) ? _actor.getSprite("body").getBrush().Name : "";
    local mFrontBrush = (_actor.hasSprite("pale_mount_front") && _actor.getSprite("pale_mount_front").HasBrush) ? _actor.getSprite("pale_mount_front").getBrush().Name : "";
    local mBackBrush = (_actor.hasSprite("pale_mount_back") && _actor.getSprite("pale_mount_back").HasBrush) ? _actor.getSprite("pale_mount_back").getBrush().Name : "";
    local mArmorFrontVisible = _actor.hasSprite("pale_mount_armor_front") ? _actor.getSprite("pale_mount_armor_front").Visible : false;
    local mArmorFrontBrush = (_actor.hasSprite("pale_mount_armor_front") && _actor.getSprite("pale_mount_armor_front").HasBrush) ? _actor.getSprite("pale_mount_armor_front").getBrush().Name : "";

    return {
        Active = fvis != null ? fvis.Active : false,
        VisualState = fvis != null ? fvis.VisualState : "walker",
        IsSolo = fvis != null ? fvis.IsSolo : false,
        Airborne = fvis != null ? fvis.Airborne : false,
        WingInjured = fvis != null ? fvis.WingInjured : false,
        LastBobY = fvis != null ? fvis.LastBobY : 0.0,
        BodyBrush = bodyBrush,
        MountBackBrush = mBackBrush,
        MountFrontBrush = mFrontBrush,
        MountArmorVisible = mArmorFrontVisible,
        MountArmorFrontBrush = mArmorFrontBrush,
        Shadow = shInfo,
        Offsets = offsets
    };
};
