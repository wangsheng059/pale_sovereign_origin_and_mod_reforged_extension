// Vanilla, Reforged, and Tier 1-3 special music refresh (optional standalone soundtrack package).
// Replaces repetitive small pools and misassigned battle music in-place;
// idempotently mixes new tracks into larger battle, worldmap, retirement, and town pools.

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

local function appendUnique( _key, _tracks )
{
    if (!(_key in ::Const.Music) || typeof ::Const.Music[_key] != "array")
    {
        ::Const.Music[_key] <- clone _tracks;
        return;
    }
    local pool = ::Const.Music[_key];
    foreach (t in _tracks)
    {
        if (pool.find(t) == null)
            pool.push(t);
    }
}

::PaleSovereign.applyVanillaReforgedMusic <- function()
{
    // Direct replacements for tiny/repetitive pools and misassigned music.
    setPool("MenuTracks", [
        "music/menu_theme_01.ogg",
        "music/menu_theme_02.ogg"
    ]);
    setPool("VictoryTracks", [
        "music/victory_01_new.ogg",
        "music/victory_02_new.ogg"
    ]);
    setPool("DefeatTracks", [
        "music/defeat_01_new.ogg"
    ]);
    setPool("RF_DraugrTracks", [
        "music/rf_draugr_new_01.ogg",
        "music/rf_draugr_new_02.ogg"
    ]);
    setPool("BeastsTracks", [
        "music/beasts_new_01.ogg",
        "music/beasts_new_02.ogg"
    ]);
    setPool("BeastsTracksSouth", [
        "music/beasts_south_new_01.ogg",
        "music/beasts_south_new_02.ogg"
    ]);
    setPool("OrientalCityStateTracks", [
        "music/oriental_battle_new_01.ogg",
        "music/oriental_battle_new_02.ogg"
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
    setPool("CreditsTracks", [
        "music/credits_new.ogg"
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
    setPool("PaleInquisitionTracks", [
        "music/pale_inquisition_chase.ogg"
    ]);
    setPool("NecropolisInteriorTracks", [
        "music/necropolis_interior.ogg"
    ]);

    // Mix-ins to freshen high-frequency combat, overworld, retirement, and town pools.
    appendUnique("Retirement1Tracks", [
        "music/retirement_triumph_new.ogg"
    ]);
    appendUnique("Retirement2Tracks", [
        "music/retirement_bleak_new.ogg"
    ]);
    appendUnique("ArenaTracks", [
        "music/arena_new_01.ogg",
        "music/arena_new_02.ogg"
    ]);
    appendUnique("BanditTracks", [
        "music/bandits_new_01.ogg",
        "music/bandits_new_02.ogg"
    ]);
    appendUnique("OrientalBanditTracks", [
        "music/nomads_new_01.ogg",
        "music/nomads_new_02.ogg"
    ]);
    appendUnique("NobleTracks", [
        "music/noble_new_01.ogg"
    ]);
    appendUnique("UndeadTracks", [
        "music/undead_new_01.ogg"
    ]);
    appendUnique("OrcsTracks", [
        "music/orcs_new_01.ogg"
    ]);
    appendUnique("GoblinsTracks", [
        "music/goblins_new_01.ogg"
    ]);
    appendUnique("BarbarianTracks", [
        "music/barbarians_new_01.ogg",
        "music/barbarians_new_02.ogg"
    ]);
    appendUnique("CivilianTracks", [
        "music/civilian_new_01.ogg"
    ]);
    appendUnique("CityStateTracks", [
        "music/city_state_new_01.ogg"
    ]);
    appendUnique("WorldmapTracks", [
        "music/worldmap_north_new_01.ogg",
        "music/worldmap_north_new_02.ogg"
    ]);
    appendUnique("WorldmapTracksGreaterEvil", [
        "music/worldmap_crisis_new_01.ogg",
        "music/worldmap_crisis_new_02.ogg"
    ]);
    appendUnique("WorldmapTracksSouth", [
        "music/worldmap_south_new_01.ogg",
        "music/worldmap_south_new_02.ogg"
    ]);
    appendUnique("WorldmapTracksGreaterEvilSouth", [
        "music/worldmap_crisis_new_01.ogg",
        "music/worldmap_crisis_new_02.ogg"
    ]);
    appendUnique("VillageTracks", [
        "music/village_new_01.ogg"
    ]);
    appendUnique("CityTracks", [
        "music/city_new_01.ogg"
    ]);
    appendUnique("StrongholdTracks", [
        "music/stronghold_new_01.ogg"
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

// Dedicated Pale Sovereign campaign opening track.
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

// Dedicated Necropolis interior theme when entering the player Stronghold as Pale Sovereign.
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
