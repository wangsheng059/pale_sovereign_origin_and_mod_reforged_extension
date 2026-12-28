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
    // Retirement 1 is early dissolution and 2 is a bitter end. The two
    // crisis victories, including the highest legacy score, are 3 and 4.
    foreach (key in ["Retirement1Tracks","Retirement2Tracks"])
        setPool(key, ["music/retirement_bleak_new.ogg", "music/retirement_bleak_new_02.ogg"]);
    foreach (key in ["Retirement3Tracks","Retirement4Tracks"])
        setPool(key, ["music/retirement_triumph_new.ogg", "music/retirement_triumph_new_02.ogg"]);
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

    // Reforged falls back to this separate array when combat has no strategic
    // properties. The old entries are copies and can predate faction additions.
    local fallback = ::Const.Music.BattleTracks;
    local byFaction = {
        Civilian = "CivilianTracks", NobleHouse = "NobleTracks", Bandits = "BanditTracks",
        Beasts = "BeastsTracks", Undead = "UndeadTracks", Zombies = "UndeadTracks",
        Orcs = "OrcsTracks", Goblins = "GoblinsTracks", Barbarians = "BarbarianTracks",
        OrientalCityState = "OrientalCityStateTracks", OrientalBandits = "OrientalBanditTracks",
        Arena = "ArenaTracks", Cultists = "CultistTracks", RF_Draugr = "RF_DraugrTracks",
        PaleCrusaders = "PaleCrusaderTracks", StrongholdEnemies = "BeastsTracks"
    };
    foreach (tag, key in byFaction)
    {
        if (!(tag in ::Const.Faction)) continue;
        local idx = ::Const.Faction[tag];
        while (fallback.len() <= idx) fallback.push([]);
        fallback[idx] = ::Const.Music[key];
    }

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

// These scenarios select a fixed vanilla world-map file immediately before
// firing the opening event. Changing the SouthernIntroTracks array alone cannot
// affect them. Only change the score after the event was actually accepted.
local southernIntros = {
    ["event.southern_quickstart_scenario_intro"] = true,
    ["event.gladiators_scenario_intro"] = true,
    ["event.manhunters_scenario_intro"] = true
};
local otherIntros = {
    ["event.deserters_scenario_intro"] = true,
    ["event.militia_scenario_intro"] = true,
    ["event.trader_scenario_intro"] = true,
    ["event.lone_wolf_scenario_intro"] = true,
    ["event.raiders_scenario_intro"] = true,
    ["event.barbarian_raiders_scenario_intro"] = true,
    ["event.rf_old_swordmaster_scenario_intro"] = true,
    ["event.jianzong_create_intro"] = true,
    ["event.slave_scenario_intro"] = true
};
local pyramidOpen = false;
local function transition(tracks)
{
    ::Music.setTrackList(tracks, ::Math.min(1200, ::Const.Music.CrossFadeTime), false);
}
::PaleSovereign.Mod.hook("scripts/states/world_state", function(q)
{
    q.showEventScreen = @(__original) function(_event, _isContract = false, _playSound = true)
    {
        local shown = __original(_event, _isContract, _playSound);
        if (shown && !_isContract && _playSound && _event != null && !::MSU.isNull(_event))
        {
            local id = null;
            try { id = _event.getID(); } catch (e) { return shown; }
            if (id in southernIntros) transition(::Const.Music.SouthernIntroTracks);
            else if (id in otherIntros) transition(::Const.Music.IntroTracks);
            else if (id == "event.location.black_pyramid_enter" && !pyramidOpen)
            {
                pyramidOpen = true;
                transition(::Const.Music.FactionBossTracks.BlackPyramid);
            }
        }
        return shown;
    };
});

// The Black Pyramid is a non-attackable card encounter in this collection.
// The location event, rather than a combat template, is its normal entry point.
::PaleSovereign.Mod.hook("scripts/events/events/event_location_black_pyramid_enter", function(q)
{
    q.onClear = @(__original) function()
    {
        local result = __original();
        if (pyramidOpen)
        {
            pyramidOpen = false;
            if (::World.State != null && ::World.State.getPlayer() != null && !::Tactical.isActive())
                ::World.State.setWorldmapMusic(false);
        }
        return result;
    };
});

::PaleSovereign.Mod.hook("scripts/scenarios/world/pale_sovereign_scenario", function(q)
{
    q.onSpawnPlayer = @(__original) function()
    {
        local result = __original();
        transition(::Const.Music.PaleSovereignIntroTracks);
        return result;
    };
});

// Both direct entry and ship travel ask the town for its music. An onEnter
// override plays too early and is replaced by the next showTownScreen call.
::PaleSovereign.Mod.hook("scripts/entity/world/settlements/stronghold_player_base", function(q)
{
    q.getMusic = @(__original) function()
    {
        return ::PaleSovereign.isActive() ? ::Const.Music.NecropolisInteriorTracks : __original();
    };
});

// The credits panel and its back/escape action do not select music in vanilla.
::PaleSovereign.Mod.hook("scripts/ui/screens/menu/main_menu_screen", function(q)
{
    q.showCredits = @(__original) function()
    {
        local result = __original();
        if (this.isVisible()) transition(::Const.Music.CreditsTracks);
        return result;
    };
    q.hideCredits = @(__original) function()
    {
        local result = __original();
        if (this.isVisible()) transition(::Const.Music.MenuTracks);
        return result;
    };
});
