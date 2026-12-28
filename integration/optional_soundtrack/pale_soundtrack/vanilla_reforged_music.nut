// Complete 107-track instrumental Lyria 4 soundtrack replacement (optional standalone package).
// Every Const.Music pool is replaced in-place via setPool() so existing array references stay valid
// and zero vanilla / legacy Historical_Music background tracks remain in rotation.

local function setPool( _key, _tracks )
{
    // Registered battle/faction lists can retain the existing array reference.
    if (_key in ::Const.Music && typeof ::Const.Music[_key] == "array")
    {
        local pool = ::Const.Music[_key];
        pool.clear();
        foreach (track in _tracks) pool.push(track);
    }
    else ::Const.Music[_key] <- clone _tracks;
}

::PaleSovereign.applyVanillaReforgedMusic <- function()
{
    // --- Menu, Overworld Intros, Victory / Defeat, Credits & Retirements ---
    setPool("MenuTracks", [
        "music/menu_theme_01.ogg",
        "music/menu_theme_02.ogg"
    ]);
    setPool("IntroTracks", [
        "music/intro_north_new.ogg"
    ]);
    setPool("SouthernIntroTracks", [
        "music/intro_south_new.ogg"
    ]);
    setPool("PaleSovereignIntroTracks", [
        "music/intro_pale_sovereign.ogg"
    ]);
    setPool("VictoryTracks", [
        "music/victory_01_new.ogg",
        "music/victory_02_new.ogg"
    ]);
    setPool("DefeatTracks", [
        "music/defeat_01_new.ogg"
    ]);
    setPool("CreditsTracks", [
        "music/credits_new.ogg"
    ]);
    setPool("Retirement1Tracks", [
        "music/retirement_triumph_new.ogg",
        "music/retirement_triumph_new_02.ogg"
    ]);
    setPool("Retirement2Tracks", [
        "music/retirement_bleak_new.ogg",
        "music/retirement_bleak_new_02.ogg"
    ]);
    setPool("Retirement3Tracks", [
        "music/retirement_triumph_new.ogg"
    ]);
    setPool("Retirement4Tracks", [
        "music/retirement_bleak_new.ogg"
    ]);
    setPool("CampfireTracks", [
        "music/campfire_new_01.ogg",
        "music/campfire_new_02.ogg"
    ]);

    // --- Overworld Travel Pools ---
    setPool("WorldmapTracks", [
        "music/worldmap_north_new_01.ogg",
        "music/worldmap_north_new_02.ogg",
        "music/worldmap_north_new_03.ogg",
        "music/worldmap_north_new_04.ogg",
        "music/worldmap_north_new_05.ogg",
        "music/worldmap_north_new_06.ogg",
        "music/worldmap_north_new_07.ogg",
        "music/worldmap_north_new_08.ogg"
    ]);
    setPool("WorldmapTracksSouth", [
        "music/worldmap_south_new_01.ogg",
        "music/worldmap_south_new_02.ogg",
        "music/worldmap_south_new_03.ogg",
        "music/worldmap_south_new_04.ogg",
        "music/worldmap_south_new_05.ogg",
        "music/worldmap_south_new_06.ogg"
    ]);
    local crisisTracks = [
        "music/worldmap_crisis_new_01.ogg",
        "music/worldmap_crisis_new_02.ogg",
        "music/worldmap_crisis_new_03.ogg",
        "music/worldmap_crisis_new_04.ogg"
    ];
    setPool("WorldmapTracksGreaterEvil", crisisTracks);
    setPool("WorldmapTracksGreaterEvilSouth", crisisTracks);

    // --- Settlements & Stronghold Interior ---
    setPool("VillageTracks", [
        "music/village_new_01.ogg",
        "music/village_new_02.ogg",
        "music/village_new_03.ogg"
    ]);
    setPool("CityTracks", [
        "music/city_new_01.ogg",
        "music/city_new_02.ogg",
        "music/city_new_03.ogg"
    ]);
    setPool("StrongholdTracks", [
        "music/stronghold_new_01.ogg",
        "music/stronghold_new_02.ogg",
        "music/stronghold_new_03.ogg"
    ]);
    setPool("CityStateTracks", [
        "music/city_state_new_01.ogg",
        "music/city_state_new_02.ogg",
        "music/city_state_new_03.ogg"
    ]);
    setPool("NecropolisInteriorTracks", [
        "music/necropolis_interior.ogg"
    ]);

    // --- All Standard Battle Pools (complete replacement) ---
    setPool("BanditTracks", [
        "music/bandits_new_01.ogg",
        "music/bandits_new_02.ogg",
        "music/bandits_new_03.ogg",
        "music/bandits_new_04.ogg"
    ]);
    setPool("NobleTracks", [
        "music/noble_new_01.ogg",
        "music/noble_new_02.ogg",
        "music/noble_new_03.ogg"
    ]);
    setPool("CivilianTracks", [
        "music/civilian_new_01.ogg",
        "music/civilian_new_02.ogg",
        "music/civilian_new_03.ogg"
    ]);
    setPool("UndeadTracks", [
        "music/undead_new_01.ogg",
        "music/undead_new_02.ogg",
        "music/undead_new_03.ogg",
        "music/undead_new_04.ogg"
    ]);
    setPool("OrcsTracks", [
        "music/orcs_new_01.ogg",
        "music/orcs_new_02.ogg",
        "music/orcs_new_03.ogg"
    ]);
    setPool("GoblinsTracks", [
        "music/goblins_new_01.ogg",
        "music/goblins_new_02.ogg",
        "music/goblins_new_03.ogg"
    ]);
    setPool("BarbarianTracks", [
        "music/barbarians_new_01.ogg",
        "music/barbarians_new_02.ogg",
        "music/barbarians_new_03.ogg",
        "music/barbarians_new_04.ogg"
    ]);
    setPool("BeastsTracks", [
        "music/beasts_new_01.ogg",
        "music/beasts_new_02.ogg"
    ]);
    setPool("BeastsTracksSouth", [
        "music/beasts_south_new_01.ogg",
        "music/beasts_south_new_02.ogg"
    ]);
    setPool("ArenaTracks", [
        "music/arena_new_01.ogg",
        "music/arena_new_02.ogg"
    ]);
    setPool("OrientalCityStateTracks", [
        "music/oriental_battle_new_01.ogg",
        "music/oriental_battle_new_02.ogg"
    ]);
    setPool("OrientalBanditTracks", [
        "music/nomads_new_01.ogg",
        "music/nomads_new_02.ogg",
        "music/nomads_new_03.ogg",
        "music/nomads_new_04.ogg"
    ]);
    setPool("RF_DraugrTracks", [
        "music/rf_draugr_new_01.ogg",
        "music/rf_draugr_new_02.ogg",
        "music/rf_draugr_new_03.ogg",
        "music/rf_draugr_new_04.ogg"
    ]);
    setPool("PaleInquisitionTracks", [
        "music/pale_inquisition_chase.ogg"
    ]);

    // Refresh RF Draugr faction reference if already instantiated.
    try {
        if ("RF_Draugr" in ::Const.FactionType)
        {
            local df = ::World.FactionManager.getFactionOfType(::Const.FactionType.RF_Draugr);
            if (df != null)
                df.m.CombatMusic = ::Const.Music.RF_DraugrTracks;
        }
    } catch (e) {}
};

// Optional scenario hook: Pale Sovereign campaign opening track (safe if scenario absent).
try {
    ::PaleSovereign.Mod.hook("scripts/scenarios/world/pale_sovereign_scenario", function(q)
    {
        q.onSpawnPlayer = @(__original) function()
        {
            local ret = __original();
            try {
                if ("PaleSovereignIntroTracks" in ::Const.Music && "Music" in ::getroottable())
                    ::Music.setTrackList(::Const.Music.PaleSovereignIntroTracks, ::Const.Music.CrossFadeTime);
            } catch (e) {}
            return ret;
        };
    });
} catch (eS) {}

// Optional Stronghold hook: Necropolis interior theme when entering player Stronghold as Pale Sovereign.
try {
    ::PaleSovereign.Mod.hook("scripts/entity/world/settlements/stronghold_player_base", function(q)
    {
        q.onEnter = @(__original) function()
        {
            local ret = __original();
            try {
                if (::PaleSovereign.isActive() && "NecropolisInteriorTracks" in ::Const.Music && "Music" in ::getroottable())
                    ::Music.setTrackList(::Const.Music.NecropolisInteriorTracks, ::Const.Music.CrossFadeTime);
            } catch (e) {}
            return ret;
        };
    });
} catch (eH) {}
