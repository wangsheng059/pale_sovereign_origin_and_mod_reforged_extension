local S = ::PaleSovereign;

// Dedicated tactical sprite + multi-stage particle VFX for Flight, Beast, Orc Shaman, Dragon Breath, and Ground Cavalry skills.
// Follows crusader_fx.nut architecture: strict visibility/null guards, ::doesBrushExist checks, try/catch safety, and zero ::Math.rand RNG calls.

local function canPlayTile( _tile )
{
    if (_tile == null || !::Tactical.isActive() || !_tile.IsVisibleForPlayer)
        return false;
    if (_tile.IsOccupiedByActor)
    {
        local e = _tile.getEntity();
        if (e != null && !::MSU.isNull(e) && e.isHiddenToPlayer())
            return false;
    }
    return true;
}

local function spawnSprite( _brush, _colorHex, _tile, _x, _y, _s0, _s1, _inMs, _holdMs, _outMs )
{
    if (!canPlayTile(_tile) || !::doesBrushExist(_brush))
        return;
    try
    {
        ::Tactical.spawnSpriteEffect(_brush, ::createColor(_colorHex), _tile, _x, _y,
            _s0, _s1, _inMs, _holdMs, _outMs);
    }
    catch (e) {}
}

local function spawnProj( _brush, _fromTile, _toTile, _timeMult = 1.0, _scale = 1.0, _rotate = true, _flip = false )
{
    if (_fromTile == null || _toTile == null || !::Tactical.isActive())
        return;
    if (!_fromTile.IsVisibleForPlayer && !_toTile.IsVisibleForPlayer)
        return;
    if (!::doesBrushExist(_brush))
        return;
    try
    {
        ::Tactical.spawnProjectileEffect(_brush, _fromTile, _toTile, _timeMult, _scale, _rotate, _flip);
    }
    catch (e) {}
}

local function spawnParticles( _brushes, _tile, _delay, _qty, _lifeQty, _rate, _stages )
{
    if (!canPlayTile(_tile))
        return;
    local valid = [];
    foreach (b in _brushes)
    {
        if (::doesBrushExist(b))
            valid.push(b);
    }
    if (valid.len() == 0)
        return;
    try
    {
        ::Tactical.spawnParticleEffect(false, valid, _tile, _delay, _qty, _lifeQty, _rate, _stages);
    }
    catch (e) {}
}

local function risingMotes( _tile, _brushes, _qty, _c0, _c1, _sMin, _sMax, _vMin, _vMax, _delay = 0 )
{
    spawnParticles(_brushes, _tile, _delay, _qty, _qty, 150, [
        {
            LifeTimeMin = 0.42, LifeTimeMax = 0.74,
            ColorMin = ::createColor(_c0), ColorMax = ::createColor(_c1),
            ScaleMin = _sMin, ScaleMax = _sMax,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin, VelocityMax = _vMax,
            DirectionMin = ::createVec(-0.48, 0.50), DirectionMax = ::createVec(0.48, 1.0),
            SpawnOffsetMin = ::createVec(-24, -10), SpawnOffsetMax = ::createVec(24, 34),
            ForceMin = ::createVec(-10, 20), ForceMax = ::createVec(10, 50)
        },
        {
            LifeTimeMin = 0.28, LifeTimeMax = 0.48,
            ColorMin = ::createColor(_c0.slice(0, 6) + "00"), ColorMax = ::createColor(_c1.slice(0, 6) + "00"),
            ScaleMin = _sMin * 0.45, ScaleMax = _sMax * 0.70,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin * 0.45, VelocityMax = _vMax * 0.60,
            DirectionMin = ::createVec(-0.35, 0.45), DirectionMax = ::createVec(0.35, 1.0),
            ForceMin = ::createVec(0, 14), ForceMax = ::createVec(0, 34)
        }
    ]);
}

local function radialBurst( _tile, _brushes, _qty, _c0, _c1, _sMin, _sMax, _vMin, _vMax, _forceY = 35, _delay = 0 )
{
    spawnParticles(_brushes, _tile, _delay, _qty, _qty, 250, [
        {
            LifeTimeMin = 0.34, LifeTimeMax = 0.64,
            ColorMin = ::createColor(_c0), ColorMax = ::createColor(_c1),
            ScaleMin = _sMin, ScaleMax = _sMax,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin, VelocityMax = _vMax,
            DirectionMin = ::createVec(-1.0, -0.45), DirectionMax = ::createVec(1.0, 1.0),
            SpawnOffsetMin = ::createVec(-18, 2), SpawnOffsetMax = ::createVec(18, 40),
            ForceMin = ::createVec(-12, _forceY * 0.4), ForceMax = ::createVec(12, _forceY)
        },
        {
            LifeTimeMin = 0.24, LifeTimeMax = 0.44,
            ColorMin = ::createColor(_c0.slice(0, 6) + "00"), ColorMax = ::createColor(_c1.slice(0, 6) + "00"),
            ScaleMin = _sMin * 0.38, ScaleMax = _sMax * 0.65,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin * 0.30, VelocityMax = _vMax * 0.50,
            DirectionMin = ::createVec(-0.85, 0.05), DirectionMax = ::createVec(0.85, 1.0),
            ForceMin = ::createVec(0, _forceY * 0.25), ForceMax = ::createVec(0, _forceY * 0.65)
        }
    ]);
}

local function swirlVortex( _tile, _brushes, _qty, _c0, _c1, _sMin, _sMax, _vMin, _vMax, _delay = 0 )
{
    spawnParticles(_brushes, _tile, _delay, _qty, _qty, 200, [
        {
            LifeTimeMin = 0.30, LifeTimeMax = 0.55,
            ColorMin = ::createColor(_c0), ColorMax = ::createColor(_c1),
            ScaleMin = _sMin, ScaleMax = _sMax,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin, VelocityMax = _vMax,
            DirectionMin = ::createVec(-1.0, -0.30), DirectionMax = ::createVec(1.0, 0.85),
            SpawnOffsetMin = ::createVec(-26, -6), SpawnOffsetMax = ::createVec(26, 36),
            ForceMin = ::createVec(-28, 12), ForceMax = ::createVec(28, 42)
        },
        {
            LifeTimeMin = 0.26, LifeTimeMax = 0.46,
            ColorMin = ::createColor(_c0.slice(0, 6) + "00"), ColorMax = ::createColor(_c1.slice(0, 6) + "00"),
            ScaleMin = _sMin * 0.55, ScaleMax = _sMax * 0.90,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin * 0.35, VelocityMax = _vMax * 0.55,
            DirectionMin = ::createVec(-0.90, 0.15), DirectionMax = ::createVec(0.90, 1.0),
            ForceMin = ::createVec(-18, 10), ForceMax = ::createVec(18, 30)
        }
    ]);
}

local function terrainDustBrushes( _tile )
{
    local out = [];
    if (_tile != null)
    {
        try
        {
            local TT = ::Const.Tactical.TerrainType;
            local isSnow = ("Snow" in TT && _tile.Type == TT.Snow) || ("Tundra" in TT && _tile.Type == TT.Tundra);
            local isSand = ("Sand" in TT && _tile.Type == TT.Sand) || ("Desert" in TT && _tile.Type == TT.Desert);
            if (isSnow)
            {
                out.push("pale_fx_takeoff_dust_snow");
                out.push("pale_fx_flight_dust_snow_01");
            }
            else if (isSand)
            {
                out.push("pale_fx_takeoff_dust_sand");
                out.push("pale_fx_flight_dust_sand_01");
            }
            else
            {
                out.push("pale_fx_takeoff_dust_grass");
                out.push("pale_fx_flight_dust_grass_01");
            }
        }
        catch (e) {}
    }
    out.push("pale_cfx_mote");
    return out;
}

local function cameraQuake( _tile, _intensity = 2.2, _d1 = 0.12, _d2 = 0.22 )
{
    if (!canPlayTile(_tile))
        return;
    try
    {
        ::Tactical.getCamera().quake(::createVec(0, -1.0), _intensity, _d1, _d2);
    }
    catch (e) {}
}

// Note: tactical_state.initMap -> FV.preloadResources() already preloads all 4 FX PNG sheets unconditionally
// for all campaign origins. Do NOT push ::Tactical.addResource from skill.addResources() on the World Map or
// mid-battle (M.attach / M.syncRider), or C++ Temporary Tactical Resources will stall the next loading screen.
S.addFlightSkillFXResources <- function( _fromInitMap = false )
{
    if (!_fromInitMap)
        return;
    foreach (res in [
        "gfx/pale_flight_p3_fx.png",
        "gfx/pale_flight_p4_1_fx.png",
        "gfx/pale_flight_p4_34_fx.png",
        "gfx/pale_crusader_fx.png"
    ])
    {
        try { ::Tactical.addResource(res); } catch (e) {}
    }
};

S.playFlightSkillFX <- function( _key, _userTile, _targetTile = null, _extra = null )
{
    if (!::Tactical.isActive())
        return;

    switch (_key)
    {
        case "orc_ere_we_go":
        {
            if (_userTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "58e868", _userTile, 0, 18, 0.32, 0.88, 40, 130, 240);
                risingMotes(_userTile, ["pale_cfx_ember", "pale_cfx_mote"], 14, "48e05ce8", "b4ff8cf2", 0.28, 0.54, 28, 72);
            }
            if (_extra != null && "BuffedTiles" in _extra && _extra.BuffedTiles != null)
            {
                foreach (t in _extra.BuffedTiles)
                {
                    if (t == null)
                        continue;
                    spawnSprite("pale_cfx_holy_ring", "6cf278", t, 0, 14, 0.26, 0.68, 35, 110, 210);
                    radialBurst(t, ["pale_cfx_ember", "pale_cfx_mote"], 12, "46dc58e0", "a8ff82f0", 0.24, 0.48, 32, 84, 40);
                    risingMotes(t, ["pale_cfx_mote"], 10, "58ec6ad8", "d0ffb4ec", 0.26, 0.48, 24, 62, 40);
                }
            }
            break;
        }
        case "orc_skull_crack":
        {
            if (_userTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "4ef07a", _userTile, 0, 28, 0.24, 0.56, 30, 95, 175);
                risingMotes(_userTile, ["pale_cfx_mote", "pale_cfx_ember"], 8, "42e86ed8", "a8ff88ec", 0.24, 0.44, 24, 58);
            }
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "62ff84", _targetTile, 0, 44, 0.72, 0.34, 30, 110, 210);
                spawnSprite("pale_proj_totem_gaze_splash", "88ff9c", _targetTile, 0, 42, 0.48, 0.92, 25, 120, 220);
                radialBurst(_targetTile, ["pale_proj_totem_gaze_splash", "pale_cfx_mote", "pale_cfx_ember"], 20, "4ef07ae8", "b8ff90f5", 0.28, 0.56, 48, 132, 52);
                cameraQuake(_targetTile, 1.9, 0.10, 0.18);
            }
            break;
        }
        case "orc_totem_gaze_shot":
        {
            if (_userTile != null)
                radialBurst(_userTile, ["pale_cfx_ember", "pale_cfx_mote"], 8, "48ec72e0", "b4ff90f0", 0.20, 0.40, 28, 72, 30);
            if (_targetTile != null)
            {
                spawnSprite("pale_proj_totem_gaze_splash", "7aff96", _targetTile, 0, 28, 0.42, 0.84, 25, 110, 190);
                radialBurst(_targetTile, ["pale_cfx_ember", "pale_cfx_mote"], 14, "48ec72e8", "c0ffa0f5", 0.24, 0.50, 38, 106, 42, 80);
            }
            break;
        }
        case "bone_dragon_breath":
        {
            if (_userTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "66e8ff", _userTile, 0, 26, 0.36, 0.92, 35, 130, 240);
                radialBurst(_userTile, ["pale_fx_undead_wing_wisp", "pale_cfx_ember", "pale_cfx_mote"], 18, "48dcffe8", "b468fff5", 0.30, 0.62, 42, 115, 48);
            }
            local tiles = (_extra != null && "Tiles" in _extra && _extra.Tiles != null) ? _extra.Tiles : (_targetTile != null ? [_targetTile] : []);
            foreach (t in tiles)
            {
                if (t == null)
                    continue;
                spawnProj("pale_fx_undead_wing_wisp", _userTile, t, 1.0, 1.20, false, false);
                spawnSprite("pale_fx_flamewing_breath_cone", "66e8ff", t, 0, 20, 0.48, 0.92, 35, 160, 260);
                spawnSprite("pale_cfx_holy_ring", "b468ff", t, 0, 12, 0.32, 0.78, 40, 140, 250);
                swirlVortex(t, ["pale_fx_undead_wing_wisp", "pale_fx_undead_wing_cold_glow", "pale_cfx_purify_wisp"], 14, "48dcffe0", "b468fff0", 0.36, 0.72, 28, 78, 40);
                radialBurst(t, ["pale_cfx_ember", "pale_cfx_mote"], 16, "48dcffe8", "9c58fff5", 0.26, 0.54, 38, 108, 55, 60);
            }
            if (_targetTile != null)
                cameraQuake(_targetTile, 2.6, 0.14, 0.26);
            break;
        }
        case "flamewing_breath":
        {
            local targetLayerAir = _extra != null && "TargetLayerAir" in _extra && _extra.TargetLayerAir;
            if (_userTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "ff7828", _userTile, 0, 28, 0.38, 0.94, 30, 130, 230);
                radialBurst(_userTile, ["pale_cfx_ember", "pale_cfx_crimson_spark"], 20, "ff4814ec", "ffd460f8", 0.32, 0.64, 46, 128, 56);
            }
            local tiles = (_extra != null && "Tiles" in _extra && _extra.Tiles != null) ? _extra.Tiles : (_targetTile != null ? [_targetTile] : []);
            foreach (t in tiles)
            {
                if (t == null)
                    continue;
                spawnSprite("pale_fx_flamewing_breath_cone", "ffaa48", t, 0, 22, 0.50, 0.96, 30, 180, 280);
                if (!targetLayerAir)
                    spawnSprite("pale_fx_flamewing_ground_scorch", "ff8830", t, 0, 4, 0.56, 0.86, 45, 260, 360);
                radialBurst(t, ["pale_cfx_ember", "pale_cfx_crimson_spark"], 20, "ff5218ec", "ffe068f8", 0.30, 0.62, 44, 124, 62, 50);
            }
            if (_targetTile != null)
                cameraQuake(_targetTile, 2.8, 0.14, 0.26);
            break;
        }
        case "wyvern_spit":
        {
            if (_userTile != null)
                radialBurst(_userTile, ["pale_cfx_mote", "pale_cfx_ember"], 7, "68e838dc", "c8ff5cf0", 0.20, 0.38, 24, 64, 24);
            if (_targetTile != null)
            {
                spawnSprite("pale_proj_wyvern_venom_splash", "98ff4c", _targetTile, 0, 20, 0.42, 0.86, 25, 130, 220);
                radialBurst(_targetTile, ["pale_proj_wyvern_venom_splash", "pale_cfx_mote"], 12, "5cd82ce8", "c4ff64f2", 0.24, 0.48, 32, 88, 28, 80);
                risingMotes(_targetTile, ["pale_cfx_purify_wisp", "pale_cfx_mote"], 10, "64e034c8", "b8ff68dc", 0.30, 0.58, 18, 46, 110);
            }
            break;
        }
        case "vulture_ember":
        {
            if (_userTile != null)
                radialBurst(_userTile, ["pale_cfx_ember"], 7, "ff581ee0", "ffc054f0", 0.20, 0.38, 26, 66, 28);
            if (_targetTile != null)
            {
                spawnSprite("pale_proj_vulture_ember_splash", "ff9440", _targetTile, 0, 18, 0.44, 0.88, 25, 140, 230);
                spawnSprite("pale_fx_ash_vulture_ember_aura", "ffb060", _targetTile, 0, 12, 0.48, 0.84, 35, 180, 280);
                risingMotes(_targetTile, ["pale_cfx_purify_wisp", "pale_fx_ash_vulture_ember_aura"], 10, "382c26d8", "6e5246e0", 0.36, 0.68, 20, 52, 80);
                radialBurst(_targetTile, ["pale_cfx_ember", "pale_cfx_crimson_spark"], 15, "ff4a18ec", "ffd264f5", 0.26, 0.52, 36, 98, 48, 70);
            }
            break;
        }
        case "vulture_scavenge":
        {
            if (_targetTile != null)
                radialBurst(_targetTile, ["pale_cfx_crimson_spark", "pale_fx_shed_feather", "pale_cfx_mote"], 16, "a81818ec", "ff5848f2", 0.28, 0.56, 34, 92, 38);
            if (_userTile != null)
                risingMotes(_userTile, ["pale_cfx_mote", "pale_fx_shed_feather"], 12, "c82424d8", "ff7868ec", 0.26, 0.50, 22, 56, 40);
            break;
        }
        case "bat_shriek":
        {
            if (_userTile != null)
                spawnSprite("pale_fx_bat_shriek_wave", "ff4058", _userTile, 0, 28, 0.30, 0.86, 25, 110, 200);
            if (_targetTile != null)
            {
                spawnSprite("pale_fx_bat_shriek_wave", "ff3850", _targetTile, 0, 28, 0.32, 0.92, 25, 130, 230);
                spawnSprite("pale_cfx_holy_ring", "ff5870", _targetTile, 0, 24, 0.26, 0.80, 40, 120, 220);
                radialBurst(_targetTile, ["pale_cfx_crimson_spark", "pale_fx_shed_membrane"], 16, "d81c34ec", "ff788cf5", 0.26, 0.52, 42, 112, 36);
            }
            break;
        }
        case "frost_raven_cry":
        {
            if (_userTile != null)
                risingMotes(_userTile, ["pale_fx_frost_raven_mist", "pale_cfx_mote"], 8, "78d4ffd8", "e0f8fff0", 0.28, 0.52, 20, 50);
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "8ce0ff", _targetTile, 0, 22, 0.30, 0.84, 35, 140, 240);
                spawnSprite("pale_fx_frost_eagle_rime", "bcefff", _targetTile, 0, 24, 0.44, 0.82, 40, 180, 280);
                swirlVortex(_targetTile, ["pale_fx_frost_raven_mist", "pale_fx_frost_eagle_rime", "pale_cfx_mote"], 16, "68ccffe0", "eafafff8", 0.30, 0.62, 28, 78);
            }
            break;
        }
        case "crows_blind":
        {
            if (_userTile != null)
                radialBurst(_userTile, ["pale_fx_shed_feather"], 8, "242832e8", "4c586ef0", 0.28, 0.52, 28, 72, 32);
            if (_targetTile != null)
            {
                spawnSprite("pale_fx_crow_feathers_burst", "d8ecff", _targetTile, 0, 32, 0.46, 0.88, 25, 150, 240);
                swirlVortex(_targetTile, ["pale_fx_crow_feathers_burst", "pale_fx_shed_feather"], 14, "1e222cf0", "485468f5", 0.32, 0.64, 32, 86);
                radialBurst(_targetTile, ["pale_fx_undead_wing_wisp", "pale_cfx_mote"], 10, "54dcffe0", "c4f6fff5", 0.22, 0.44, 28, 76, 36);
            }
            break;
        }
        case "eagle_mark":
        {
            if (_userTile != null)
                risingMotes(_userTile, ["pale_fx_shed_feather", "pale_cfx_mote"], 7, "e8b448d8", "fff0a8f0", 0.24, 0.46, 22, 54);
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_sunburst_sigil", "ffd868", _targetTile, 0, 46, 0.66, 0.48, 35, 200, 260);
                spawnSprite("pale_cfx_holy_ring", "ffca4c", _targetTile, 0, 18, 0.58, 0.36, 35, 150, 230);
                risingMotes(_targetTile, ["pale_cfx_mote", "pale_fx_shed_feather"], 12, "f0b83ce0", "fff4b8f5", 0.26, 0.50, 24, 62);
            }
            break;
        }
        case "gargoyle_petrify":
        {
            if (_userTile != null)
            {
                spawnSprite("pale_fx_obsidian_shards", "f0d088", _userTile, 0, 26, 0.44, 0.78, 35, 200, 300);
                spawnSprite("pale_cfx_holy_ring", "e8be58", _userTile, 0, 12, 0.30, 0.74, 40, 160, 260);
                risingMotes(_userTile, ["pale_cfx_mote", "pale_cfx_ember"], 14, "d8a83ce0", "ffe89cf5", 0.26, 0.50, 20, 54);
                radialBurst(_userTile, ["pale_fx_obsidian_shards", "pale_fx_takeoff_dust_sand"], 12, "3c3430e8", "8c7864f0", 0.28, 0.56, 26, 68, 28);
            }
            break;
        }
        case "wing_buffet_takeoff":
        {
            local onBoneDragon = _extra != null && "OnBoneDragon" in _extra && _extra.OnBoneDragon;
            local isUndead = onBoneDragon || (_extra != null && "IsUndead" in _extra && _extra.IsUndead);
            local familyID = (_extra != null && "FamilyID" in _extra && _extra.FamilyID != null) ? _extra.FamilyID : "";
            if (_userTile != null)
            {
                spawnSprite("pale_fx_crash_ring", isUndead ? "8ce8ff" : "f4efe4", _userTile, 0, 10, 0.36, onBoneDragon ? 1.08 : 0.90, 25, 130, 240);
                radialBurst(_userTile, terrainDustBrushes(_userTile), onBoneDragon ? 22 : 16, "e8dfc8c8", "ffffffe8", 0.44, onBoneDragon ? 0.92 : 0.76, 46, 128, 32);
                if (isUndead)
                {
                    radialBurst(_userTile, ["pale_fx_shed_bone", "pale_fx_undead_wing_wisp", "pale_cfx_ember"], onBoneDragon ? 20 : 14, "54dcffe8", "c8a0fff5", 0.30, 0.62, 42, 118, 48);
                }
                else if (familyID == "giant_bat")
                {
                    radialBurst(_userTile, ["pale_fx_shed_membrane", "pale_cfx_mote"], 12, "684858d8", "b88ca0e8", 0.28, 0.54, 38, 102, 40);
                }
                else
                {
                    radialBurst(_userTile, ["pale_fx_shed_feather", "pale_cfx_mote"], 14, "e8e0d0d8", "fffffff0", 0.28, 0.56, 38, 104, 42);
                }
                if (onBoneDragon)
                    cameraQuake(_userTile, 2.2, 0.11, 0.20);
            }
            if (_extra != null && "PushedTiles" in _extra && _extra.PushedTiles != null)
            {
                foreach (pt in _extra.PushedTiles)
                {
                    if (pt == null)
                        continue;
                    radialBurst(pt, terrainDustBrushes(pt), 8, "dcd4c0c0", "f8f4ece0", 0.32, 0.62, 28, 74, 22, 40);
                }
            }
            break;
        }
        case "spectral_soul_impact":
        {
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "70ecff", _targetTile, 0, 20, 0.34, 0.88, 30, 140, 240);
                radialBurst(_targetTile, ["pale_fx_undead_wing_wisp", "pale_cfx_purify_wisp", "pale_cfx_ember"], 18, "50e0ffec", "d8fafff8", 0.28, 0.58, 42, 116, 48);
            }
            break;
        }
        case "mount_web":
        {
            local poisoned = _extra != null && "Poisoned" in _extra && _extra.Poisoned;
            local projBrush = ("Web" in ::Const.ProjectileType) ? ::Const.ProjectileSprite[::Const.ProjectileType.Web][0] : "pale_cfx_mote";
            if (!::doesBrushExist(projBrush))
                projBrush = "pale_cfx_mote";
            spawnProj(projBrush, _userTile, _targetTile, 1.0, 1.15, true, false);
            if (_targetTile != null)
            {
                radialBurst(_targetTile, ["pale_cfx_mote", "pale_cfx_purify_wisp"], 14, "e4eef8e0", "fffffff8", 0.26, 0.54, 32, 86, 30, 70);
                if (poisoned)
                    risingMotes(_targetTile, ["pale_cfx_purify_wisp", "pale_cfx_mote"], 11, "58dc34d8", "b8ff6ce8", 0.28, 0.56, 18, 48, 95);
            }
            break;
        }
        case "mount_serpent_bite":
        {
            if (_targetTile != null)
            {
                spawnSprite("pale_proj_wyvern_venom_splash", "68f254", _targetTile, 0, 22, 0.36, 0.74, 20, 110, 190);
                radialBurst(_targetTile, ["pale_proj_wyvern_venom_splash", "pale_cfx_mote", "pale_cfx_purify_wisp"], 14, "42d838e8", "a8ff6cf5", 0.24, 0.50, 34, 92, 34);
            }
            break;
        }
        case "mount_devour":
        {
            if (_targetTile != null)
                radialBurst(_targetTile, ["pale_cfx_crimson_spark", "pale_fx_shed_bone", "pale_cfx_mote"], 16, "a81616ec", "ff6454f5", 0.28, 0.56, 36, 96, 38);
            if (_userTile != null)
                risingMotes(_userTile, ["pale_cfx_mote", "pale_cfx_crimson_spark"], 12, "b81c28dc", "ff7c7cf0", 0.26, 0.50, 22, 58, 45);
            break;
        }
        case "mount_bite":
        {
            if (_targetTile == null)
                break;
            local mountID = (_extra != null && "MountID" in _extra && _extra.MountID != null) ? _extra.MountID : "";
            local bleeding = _extra != null && "TargetBleeding" in _extra && _extra.TargetBleeding;
            if (mountID == "undead_direwolf")
            {
                spawnSprite("pale_fx_frost_eagle_rime", "a8ecff", _targetTile, 0, 22, 0.38, 0.74, 25, 130, 220);
                radialBurst(_targetTile, ["pale_fx_frost_raven_mist", "pale_fx_frost_eagle_rime", "pale_cfx_mote"], 14, "68d0ffe8", "e8fbfff8", 0.26, 0.54, 34, 92, 34);
            }
            else if (mountID == "frenzied_hellwolf" || mountID == "hellwolf_king" || mountID == "hellhound")
            {
                radialBurst(_targetTile, ["pale_cfx_ember", "pale_cfx_crimson_spark"], 16, "ff4818ec", "ffd05cf8", 0.28, 0.56, 40, 108, 48);
            }
            else if (mountID == "tamed_direwolf" && bleeding)
            {
                radialBurst(_targetTile, ["pale_cfx_crimson_spark", "pale_cfx_mote"], 16, "b4141cec", "ff5858f5", 0.28, 0.56, 40, 108, 42);
            }
            break;
        }
        case "wheel_about":
        {
            if (_userTile == null)
                break;
            local airborne = _extra != null && "Airborne" in _extra && _extra.Airborne;
            local isUndead = _extra != null && "IsUndead" in _extra && _extra.IsUndead;
            local familyID = (_extra != null && "FamilyID" in _extra && _extra.FamilyID != null) ? _extra.FamilyID : "";
            if (airborne)
            {
                if (isUndead)
                    swirlVortex(_userTile, ["pale_fx_undead_wing_wisp", "pale_fx_shed_bone"], 10, "5cd8ffd8", "dcf6ffec", 0.28, 0.54, 24, 64);
                else if (familyID == "giant_bat")
                    swirlVortex(_userTile, ["pale_fx_shed_membrane", "pale_cfx_mote"], 9, "684858d8", "b88ca0e8", 0.26, 0.50, 24, 62);
                else
                    swirlVortex(_userTile, ["pale_fx_shed_feather", "pale_cfx_mote"], 10, "ece4d4d8", "fffffff0", 0.28, 0.54, 24, 64);
            }
            else
            {
                swirlVortex(_userTile, terrainDustBrushes(_userTile), 10, "dcd2bed0", "f8f2e6e8", 0.34, 0.68, 24, 66);
            }
            break;
        }
    }
};

// Ground & Spectral Cavalry Charge Event Bus Listeners (purely visual, zero gameplay/RNG side-effects).
if ("Mounts" in S && "on" in S.Mounts && typeof S.Mounts.on == "function")
{
    local M = S.Mounts;

    local HellfireChargeMounts = {
        hellfire_destrier = true,
        nightmare = true,
        hellhound = true,
        frenzied_hellwolf = true,
        hellwolf_king = true
    };

    local SacredChargeMounts = {
        sanctum_warhorse = true,
        unicorn = true,
        sanctum_pegasus = true,
        sanctum_gryphon = true
    };

    local UndeadChargeMounts = {
        bone_nag = true,
        bone_warhorse = true,
        rotten_warhorse = true,
        nether_iron_steed = true,
        bone_camel = true,
        bone_war_camel = true,
        undead_direwolf = true,
        rotten_wolf = true,
        rotten_hyena = true,
        frenzied_rotten_hyena = true,
        rotten_boar = true,
        ironmane_rotten_boar = true,
        necroserpent = true,
        gilded_necroserpent = true,
        rotten_spider = true,
        undead_spider = true
    };

    M.on("charge.start", function( _ctx )
    {
        if (_ctx == null || !("Charge" in _ctx) || _ctx.Charge == null || !::Tactical.isActive())
            return;
        local charge = _ctx.Charge;
        if ("Target" in charge && charge.Target != null && !::MSU.isNull(charge.Target) && charge.Target.isPlacedOnMap())
            charge.FXTargetTile <- charge.Target.getTile();

        local tiles = ("Tiles" in charge && charge.Tiles != null) ? charge.Tiles : [];
        if (("Spectral" in charge) && charge.Spectral)
        {
            foreach (idx, t in tiles)
            {
                if (t == null)
                    continue;
                swirlVortex(t, ["pale_fx_frost_raven_mist", "pale_fx_undead_wing_wisp", "pale_cfx_purify_wisp"], 10, "80f0ffd8", "dcfcffec", 0.32, 0.64, 20, 56, idx * 45);
            }
            if ("Plan" in charge && charge.Plan != null && "PassedEnemies" in charge.Plan && charge.Plan.PassedEnemies != null)
            {
                foreach (enemy in charge.Plan.PassedEnemies)
                {
                    if (enemy == null || ::MSU.isNull(enemy) || !enemy.isPlacedOnMap())
                        continue;
                    local et = enemy.getTile();
                    spawnSprite("pale_cfx_holy_ring", "80f0ff", et, 0, 18, 0.28, 0.72, 30, 110, 210);
                    radialBurst(et, ["pale_fx_undead_wing_wisp", "pale_cfx_mote"], 12, "64e4ffe8", "e0fcfff8", 0.24, 0.50, 34, 90, 38, 60);
                }
            }
            return;
        }

        if (!("State" in charge) || charge.State == null || !("Mount" in charge.State) || charge.State.Mount == null)
            return;
        local mount = charge.State.Mount;
        local mountID = mount.ID;
        local isUndeadMount = (mountID in UndeadChargeMounts) || ("Undead" in mount && mount.Undead);

        if (mountID in HellfireChargeMounts)
        {
            foreach (idx, t in tiles)
                if (t != null)
                    risingMotes(t, ["pale_cfx_ember", "pale_cfx_crimson_spark"], 9, "ff4c18e8", "ffd25cf5", 0.26, 0.52, 26, 68, idx * 45);
        }
        else if (mountID in SacredChargeMounts)
        {
            foreach (idx, t in tiles)
                if (t != null)
                    risingMotes(t, ["pale_cfx_mote", "pale_cfx_ember"], 8, "ffe084e0", "fffff2f5", 0.24, 0.48, 22, 56, idx * 45);
        }
        else if (isUndeadMount)
        {
            foreach (idx, t in tiles)
                if (t != null)
                    risingMotes(t, ["pale_fx_undead_wing_wisp", "pale_fx_shed_bone", "pale_cfx_purify_wisp"], 8, "5cd8ffd8", "dcf6ffec", 0.26, 0.52, 20, 54, idx * 45);
        }
    });

    M.on("charge.ram", function( _ctx )
    {
        if (_ctx == null || !("Charge" in _ctx) || _ctx.Charge == null || !::Tactical.isActive())
            return;
        local charge = _ctx.Charge;
        if (!("Ram" in charge) || charge.Ram == null || charge.Ram.Total <= 0)
            return;
        local targetTile = null;
        if ("Target" in charge && charge.Target != null && !::MSU.isNull(charge.Target) && charge.Target.isPlacedOnMap())
        {
            targetTile = charge.Target.getTile();
            charge.FXTargetTile <- targetTile;
        }
        else if ("FXTargetTile" in charge)
        {
            targetTile = charge.FXTargetTile;
        }
        if (targetTile == null)
            return;

        local pincer = ("PincerTier" in charge) ? charge.PincerTier : 0;
        spawnSprite("pale_fx_crash_ring", pincer >= 1 ? "ffe0a8" : "ece4d4", targetTile, 0, 12, 0.24, pincer >= 1 ? 0.76 : 0.56, 20, 100, 190);
        radialBurst(targetTile, ["pale_cfx_ember", "pale_cfx_mote", "pale_fx_takeoff_dust_grass"], pincer >= 1 ? 18 : 11, "e8c894d8", "fff4dcf2", 0.26, pincer >= 1 ? 0.58 : 0.46, 36, pincer >= 1 ? 112 : 84, 38);
        if (pincer >= 1)
            cameraQuake(targetTile, 1.8, 0.09, 0.16);
    });

    M.on("charge.hit", function( _ctx )
    {
        if (_ctx == null || !("Charge" in _ctx) || _ctx.Charge == null || !::Tactical.isActive())
            return;
        local charge = _ctx.Charge;
        if (!("Trample" in charge) || charge.Trample <= 0)
            return;
        local targetTile = null;
        if ("Target" in charge && charge.Target != null && !::MSU.isNull(charge.Target) && charge.Target.isPlacedOnMap())
            targetTile = charge.Target.getTile();
        else if ("FXTargetTile" in charge)
            targetTile = charge.FXTargetTile;
        if (targetTile == null)
            return;

        spawnSprite("pale_fx_crash_crack", "d8ccb8", targetTile, 0, 4, 0.44, 0.72, 25, 180, 280);
        radialBurst(targetTile, terrainDustBrushes(targetTile), 16, "d8ceb8dc", "f6efe2f0", 0.38, 0.74, 38, 98, 28);
    });
}
