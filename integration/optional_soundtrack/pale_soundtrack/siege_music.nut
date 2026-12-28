// Unified faction stronghold, legendary location, special monster, Inquisition chase,
// and Necropolis defense boss music routing (optional standalone soundtrack package).
// Routes 12 dedicated boss/special tracks + 1 town raid track + 1 Inquisition chase track.

local function registerTrack( _table, _key, _path )
{
    if (!(_key in _table))
        _table[_key] <- [_path];
    else
        _table[_key] = [_path];
}

if (!("FactionBossTracks" in ::Const.Music))
    ::Const.Music.FactionBossTracks <- {};

local B = ::Const.Music.FactionBossTracks;
registerTrack(B, "NobleCitadel", "music/noble_citadel_siege_boss.ogg");
registerTrack(B, "SouthernCity", "music/southern_city_siege_boss.ogg");
registerTrack(B, "GoblinCourt", "music/goblin_court_boss.ogg");
registerTrack(B, "OrcStronghold", "music/orc_stronghold_boss.ogg");
registerTrack(B, "UndeadCitadel", "music/undead_citadel_boss.ogg");
registerTrack(B, "SunkenLibrary", "music/sunken_library_boss.ogg");
registerTrack(B, "BarbarianStronghold", "music/barbarian_stronghold_boss.ogg");
registerTrack(B, "NecropolisDefense", "music/necropolis_defense_boss.ogg");
registerTrack(B, "Kraken", "music/boss_kraken.ogg");
registerTrack(B, "Ijirok", "music/boss_ijirok.ogg");
registerTrack(B, "WitchHut", "music/boss_witch_hut.ogg");
registerTrack(B, "Lindwurm", "music/boss_lindwurm.ogg");

if (!("TownRaidTracks" in ::Const.Music))
    ::Const.Music.TownRaidTracks <- ["music/town_raid_battle.ogg"];
else
    ::Const.Music.TownRaidTracks = ["music/town_raid_battle.ogg"];

if (!("PaleInquisitionTracks" in ::Const.Music))
    ::Const.Music.PaleInquisitionTracks <- ["music/pale_inquisition_chase.ogg"];
else
    ::Const.Music.PaleInquisitionTracks = ["music/pale_inquisition_chase.ogg"];

local function classifyLocationMusic( _loc )
{
    if (_loc == null) return null;
    local tid = "";
    try { tid = _loc.getTypeID(); } catch (e0) {}
    if (tid == null) tid = "";

    // Keep Pale Crusader HQ and Davkul Grand Ritual Site on their dedicated faction hooks.
    if (tid == "location.pale_crusader_hq" || tid == "location.cultist_legendary_camp")
        return null;

    // Special legendary beast & horror sites.
    if (tid.find("kraken") != null)
        return B.Kraken;
    if (tid.find("ijirok") != null || tid.find("hunting_ground") != null)
        return B.Ijirok;
    if (tid.find("witch_hut") != null)
        return B.WitchHut;

    // Goblin Court (unique goblin city / managed court).
    try {
        if (tid.find("goblin_city") != null || ::isKindOf(_loc, "unique_goblin_city_location"))
            return B.GoblinCourt;
    } catch (e1) {}

    // Split Sunken Library out from Black Pyramid / Black Monolith / Ancient Undead Citadels.
    if (tid.find("sunken_library") != null)
        return B.SunkenLibrary;
    if (tid.find("black_pyramid") != null || tid.find("monolith") != null || tid.find("undead_necropolis") != null)
        return B.UndeadCitadel;

    // Orc unique stronghold / sea city.
    if (tid.find("orc_sea_city") != null)
        return B.OrcStronghold;

    // Inspect faction + Unique/resources threshold for generic high-tier faction strongholds.
    local isUnique = false;
    local res = 0;
    local ftype = -1;
    try { isUnique = _loc.isLocationType(::Const.World.LocationType.Unique); } catch (e2) {}
    try { res = _loc.getResources(); } catch (e3) {}
    try {
        local fac = ::World.FactionManager.getFaction(_loc.getFaction());
        if (fac != null) ftype = fac.getType();
    } catch (e4) {}

    if (ftype == ::Const.FactionType.Goblins && isUnique)
        return B.GoblinCourt;
    if (ftype == ::Const.FactionType.Orcs && (isUnique || res >= 300))
        return B.OrcStronghold;
    if ((ftype == ::Const.FactionType.Undead || ftype == ::Const.FactionType.Zombies) && (isUnique || res >= 350))
        return B.UndeadCitadel;
    if ("Barbarians" in ::Const.FactionType && ftype == ::Const.FactionType.Barbarians && (isUnique || res >= 300))
        return B.BarbarianStronghold;

    return null;
}

local function isInquisitionFight( _props )
{
    if (_props == null) return false;
    try {
        if (("PaleInquisitionFight" in _props) && _props.PaleInquisitionFight)
            return true;
    } catch (eF) {}
    try {
        if (("Parties" in _props) && _props.Parties != null)
        {
            foreach (p in _props.Parties)
            {
                if (p == null || ::MSU.isNull(p)) continue;
                try {
                    if (p.getFlags().has("PaleInquisitionSquad"))
                        return true;
                } catch (ePF) {}
            }
        }
    } catch (eP) {}
    return false;
}

local function classifyEntityMusic( _props )
{
    if (_props == null || !("Entities" in _props) || _props.Entities == null) return null;
    local hasHexen = false;
    local hasLindwurm = false;
    try {
        foreach (e in _props.Entities)
        {
            if (e == null) continue;
            local s = "";
            if (("Template" in e) && e.Template != null) s = e.Template;
            else if (("Script" in e) && e.Script != null) s = e.Script;
            if (s == "") continue;
            if (s.find("kraken") != null)
                return B.Kraken;
            if (s.find("ijirok") != null || s.find("trickster_god") != null)
                return B.Ijirok;
            if (s.find("hexen") != null || s.find("hexe") != null)
                hasHexen = true;
            if (s.find("lindwurm") != null)
                hasLindwurm = true;
        }
    } catch (eE) {}
    if (hasHexen) return B.WitchHut;
    if (hasLindwurm) return B.Lindwurm;
    return null;
}

local function resolveBossMusic( _props )
{
    if (_props == null) return null;

    local combatID = "";
    try { combatID = _props.CombatID; } catch (eC) {}
    if (combatID == "Stronghold")
    {
        try {
            if (::PaleSovereign.isActive())
                return B.NecropolisDefense;
        } catch (ePS) {}
        return B.NobleCitadel;
    }
    if (combatID == "GoblinCity")
        return B.GoblinCourt;
    if (combatID == "Kraken")
        return B.Kraken;

    // Template fallback for legendary tactical maps.
    local isCrusaderHQ = false;
    try {
        if (("LocationTemplate" in _props) && _props.LocationTemplate != null
            && ("Template" in _props.LocationTemplate) && _props.LocationTemplate.Template != null
            && _props.LocationTemplate.Template.len() > 0)
        {
            local tpl = _props.LocationTemplate.Template[0];
            if (tpl == "tactical.pale_crusader_hq")
            {
                isCrusaderHQ = true;
                return null;
            }
            if (tpl.find("kraken") != null)
                return B.Kraken;
            if (tpl.find("ijirok") != null)
                return B.Ijirok;
            if (tpl.find("witch_hut") != null)
                return B.WitchHut;
            if (tpl.find("goblin_city") != null)
                return B.GoblinCourt;
            if (tpl.find("sunken_library") != null)
                return B.SunkenLibrary;
            if (tpl.find("black_monolith") != null || tpl.find("black_pyramid") != null)
                return B.UndeadCitadel;
        }
    } catch (eT) {}

    // Pale Inquisition chase squad music (kept inside optional soundtrack package).
    if (!isCrusaderHQ && isInquisitionFight(_props) && ("PaleInquisitionTracks" in ::Const.Music))
        return ::Const.Music.PaleInquisitionTracks;

    // Direct location check across Parties.
    try {
        if (("Parties" in _props) && _props.Parties != null)
        {
            foreach (p in _props.Parties)
            {
                if (p == null) continue;
                local hit = classifyLocationMusic(p);
                if (hit != null) return hit;
            }
        }
    } catch (eP) {}

    // Fallback: last clicked world location near the combat tile.
    try {
        local lastLoc = ::World.State.getLastLocation();
        if (lastLoc != null && !::MSU.isNull(lastLoc) && lastLoc.isAlive())
        {
            if (("Tile" in _props) && _props.Tile != null && lastLoc.getTile() != null
                && lastLoc.getTile().getDistanceTo(_props.Tile) <= 2)
            {
                local hit2 = classifyLocationMusic(lastLoc);
                if (hit2 != null) return hit2;
            }
        }
    } catch (eL) {}

    // Special monster entity scan (Kraken, Ijirok, Hexen, Lindwurm packs).
    local entHit = classifyEntityMusic(_props);
    if (entHit != null) return entHit;

    return null;
}

::PaleSovereign.Mod.hook("scripts/states/world_state", function(q)
{
    q.getLocalCombatProperties = @(__original) function( _pos, _ignoreNoEnemies = false )
    {
        local props = __original(_pos, _ignoreNoEnemies);
        local track = resolveBossMusic(props);
        if (track != null)
            props.Music = track;
        return props;
    };

    q.startScriptedCombat = @(__original) function( _properties = null, _isPlayerInitiated = true, _isCombatantsVisible = true, _allowFormationPicking = true )
    {
        local track = resolveBossMusic(_properties);
        if (track != null)
            _properties.Music = track;
        return __original(_properties, _isPlayerInitiated, _isCombatantsVisible, _allowFormationPicking);
    };
});
