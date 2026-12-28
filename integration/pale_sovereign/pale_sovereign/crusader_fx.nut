local S = ::PaleSovereign;

// Dedicated tactical sprite + multi-stage particle VFX for Crusader active skills.
// Uses the 2x HD atlas gfx/pale_crusader_fx.png (brushes/pale_crusader_fx.brush).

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

local function spawnParticles( _brushes, _tile, _delay, _qty, _lifeQty, _rate, _stages )
{
    if (!canPlayTile(_tile))
        return;
    local valid = [];
    foreach (b in _brushes)
        if (::doesBrushExist(b))
            valid.push(b);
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
    spawnParticles(_brushes, _tile, _delay, _qty, _qty, 140, [
        {
            LifeTimeMin = 0.45, LifeTimeMax = 0.75,
            ColorMin = ::createColor(_c0), ColorMax = ::createColor(_c1),
            ScaleMin = _sMin, ScaleMax = _sMax,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin, VelocityMax = _vMax,
            DirectionMin = ::createVec(-0.45, 0.55), DirectionMax = ::createVec(0.45, 1.0),
            SpawnOffsetMin = ::createVec(-24, -10), SpawnOffsetMax = ::createVec(24, 34),
            ForceMin = ::createVec(-8, 22), ForceMax = ::createVec(8, 52)
        },
        {
            LifeTimeMin = 0.30, LifeTimeMax = 0.50,
            ColorMin = ::createColor(_c0.slice(0, 6) + "00"), ColorMax = ::createColor(_c1.slice(0, 6) + "00"),
            ScaleMin = _sMin * 0.45, ScaleMax = _sMax * 0.70,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin * 0.45, VelocityMax = _vMax * 0.60,
            DirectionMin = ::createVec(-0.35, 0.50), DirectionMax = ::createVec(0.35, 1.0),
            ForceMin = ::createVec(0, 15), ForceMax = ::createVec(0, 35)
        }
    ]);
}

local function radialBurst( _tile, _brushes, _qty, _c0, _c1, _sMin, _sMax, _vMin, _vMax, _forceY = 35, _delay = 0 )
{
    spawnParticles(_brushes, _tile, _delay, _qty, _qty, 240, [
        {
            LifeTimeMin = 0.35, LifeTimeMax = 0.65,
            ColorMin = ::createColor(_c0), ColorMax = ::createColor(_c1),
            ScaleMin = _sMin, ScaleMax = _sMax,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin, VelocityMax = _vMax,
            DirectionMin = ::createVec(-1.0, -0.35), DirectionMax = ::createVec(1.0, 1.0),
            SpawnOffsetMin = ::createVec(-16, 4), SpawnOffsetMax = ::createVec(16, 40),
            ForceMin = ::createVec(-10, _forceY * 0.5), ForceMax = ::createVec(10, _forceY)
        },
        {
            LifeTimeMin = 0.25, LifeTimeMax = 0.45,
            ColorMin = ::createColor(_c0.slice(0, 6) + "00"), ColorMax = ::createColor(_c1.slice(0, 6) + "00"),
            ScaleMin = _sMin * 0.35, ScaleMax = _sMax * 0.60,
            RotationMin = 0, RotationMax = 359,
            VelocityMin = _vMin * 0.3, VelocityMax = _vMax * 0.5,
            DirectionMin = ::createVec(-0.8, 0.1), DirectionMax = ::createVec(0.8, 1.0),
            ForceMin = ::createVec(0, _forceY * 0.3), ForceMax = ::createVec(0, _forceY * 0.7)
        }
    ]);
}

local function playHolySealNow( _userTile, _vanguardTile, _inquisitorTile )
{
    if (!::Tactical.isActive())
        return;
    if (_userTile != null)
    {
        spawnSprite("pale_cfx_holy_ring", "ffebb0", _userTile, 0, 22, 0.32, 0.78, 50, 140, 240);
        risingMotes(_userTile, ["pale_cfx_mote"], 10, "fff0b8d8", "ffffffe8", 0.28, 0.50, 24, 58);
    }
    if (_vanguardTile != null)
    {
        spawnSprite("pale_cfx_sunburst_sigil", "fff2c2", _vanguardTile, 0, 46, 0.42, 0.74, 55, 220, 280);
        spawnSprite("pale_cfx_holy_ring", "ffd882", _vanguardTile, 0, 14, 0.34, 0.78, 45, 130, 220);
        risingMotes(_vanguardTile, ["pale_cfx_mote", "pale_cfx_ember"], 14, "ffe49cd8", "ffffffeb", 0.30, 0.54, 28, 72);
    }
    if (_inquisitorTile != null)
    {
        spawnSprite("pale_cfx_indict_seal", "ff9c78", _inquisitorTile, 0, 48, 0.68, 0.56, 50, 240, 280);
        radialBurst(_inquisitorTile, ["pale_cfx_crimson_spark", "pale_cfx_ember"], 14, "ff7a4cd8", "ffcf86e8", 0.28, 0.52, 35, 92, 42);
    }
}

S.playCrusaderSkillFX <- function( _key, _userTile, _targetTile = null, _extra = null )
{
    if (!::Tactical.isActive())
        return;

    switch (_key)
    {
        case "sanctify":
        {
            local isHigh = _extra != null && "IsHighPriest" in _extra && _extra.IsHighPriest;
            if (_userTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "ffe8a0", _userTile, 0, 24, 0.28, 0.56, 35, 100, 180);
                risingMotes(_userTile, ["pale_cfx_mote"], 6, "ffe8a8c8", "ffffe8e0", 0.24, 0.40, 22, 50);
            }
            if (_targetTile != null)
            {
                local pScale = isHigh ? 0.84 : 0.72;
                spawnSprite("pale_cfx_holy_pillar", "fff4cc", _targetTile, 0, 52, pScale * 0.78, pScale, 45, 230, 320);
                spawnSprite("pale_cfx_holy_ring", "ffcf72", _targetTile, 0, 8, 0.34, isHigh ? 0.90 : 0.78, 40, 140, 260);
                radialBurst(_targetTile, ["pale_cfx_ember", "pale_cfx_mote"], isHigh ? 22 : 16, "ffcf68e8", "fff4c4f0", 0.30, 0.60, 42, 118, 65);
                risingMotes(_targetTile, ["pale_cfx_purify_wisp"], isHigh ? 10 : 7, "ffe6a8b8", "fff8d8c8", 0.42, 0.72, 24, 62);
                if (isHigh && canPlayTile(_targetTile))
                {
                    try { ::Tactical.getCamera().quake(::createVec(0, -1.0), 2.2, 0.12, 0.22); } catch (e) {}
                }
            }
            if (_extra != null && "PurifiedTiles" in _extra && _extra.PurifiedTiles != null)
            {
                foreach (pt in _extra.PurifiedTiles)
                {
                    if (pt == null || pt == _targetTile)
                        continue;
                    spawnSprite("pale_cfx_holy_ring", "ffe49a", pt, 0, 6, 0.26, 0.64, 40, 110, 220);
                    risingMotes(pt, ["pale_cfx_purify_wisp", "pale_cfx_ember"], 12, "ffdc96d0", "fff6d8e0", 0.32, 0.64, 28, 76, 80);
                }
            }
            break;
        }
        case "holy_smite":
        {
            local hit = _extra != null && "Hit" in _extra && _extra.Hit;
            if (_userTile != null)
            {
                spawnSprite("pale_cfx_sunburst_sigil", "ffe8a4", _userTile, 0, 36, 0.26, 0.48, 30, 90, 160);
                radialBurst(_userTile, ["pale_cfx_ember"], 8, "ffd678d0", "fff6ccf0", 0.22, 0.42, 28, 70, 35);
            }
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_slash_arc", "fff6d4", _targetTile, 0, 34, 0.50, 0.84, 30, 120, 210);
                if (hit)
                {
                    spawnSprite("pale_cfx_holy_pillar", "fff2c0", _targetTile, 0, 48, 0.54, 0.74, 35, 200, 290);
                    spawnSprite("pale_cfx_sunburst_sigil", "ffe69c", _targetTile, 0, 36, 0.42, 0.76, 40, 180, 260);
                    radialBurst(_targetTile, ["pale_cfx_ember", "pale_cfx_mote"], 20, "ffd264f0", "fff8d8f5", 0.30, 0.58, 48, 128, 55);
                    if (canPlayTile(_targetTile))
                    {
                        try { ::Tactical.getCamera().quake(::createVec(0, -1.0), 2.5, 0.12, 0.22); } catch (e) {}
                    }
                }
                else
                {
                    radialBurst(_targetTile, ["pale_cfx_ember"], 7, "ffd264b8", "fff4c4c8", 0.22, 0.40, 30, 72, 25);
                }
            }
            break;
        }
        case "redemption":
        {
            if (_userTile != null)
                spawnSprite("pale_cfx_holy_ring", "fff0bc", _userTile, 0, 32, 0.26, 0.52, 40, 110, 180);
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_holy_pillar", "fff6d8", _targetTile, 0, 46, 0.46, 0.62, 55, 220, 300);
                spawnSprite("pale_cfx_sunburst_sigil", "ffefb8", _targetTile, 0, 42, 0.38, 0.68, 50, 200, 280);
                risingMotes(_targetTile, ["pale_cfx_mote"], 18, "ffeaace8", "fffffffa", 0.30, 0.56, 26, 68);
                risingMotes(_targetTile, ["pale_cfx_purify_wisp"], 8, "ffe8b8a8", "fff8dcc0", 0.38, 0.68, 18, 46, 60);
            }
            break;
        }
        case "blessing":
        {
            if (_userTile != null)
                risingMotes(_userTile, ["pale_cfx_mote"], 5, "ffebb8c8", "ffffecd8", 0.22, 0.38, 20, 44);
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_sunburst_sigil", "fff0be", _targetTile, 0, 44, 0.34, 0.64, 45, 190, 260);
                spawnSprite("pale_cfx_holy_ring", "ffe29c", _targetTile, 0, 16, 0.30, 0.72, 40, 140, 230);
                risingMotes(_targetTile, ["pale_cfx_mote"], 14, "ffe6a4e0", "fffff2f2", 0.26, 0.50, 24, 62);
            }
            break;
        }
        case "indictment":
        {
            local desecrated = _extra != null && "Desecrated" in _extra && _extra.Desecrated;
            local sealTint = desecrated ? "e878b8" : "ff9672";
            local c0 = desecrated ? "c44098e8" : "e83828e8";
            local c1 = desecrated ? "f0a0dcf0" : "ffc470f0";
            if (_userTile != null)
                radialBurst(_userTile, ["pale_cfx_crimson_spark"], 8, c0, c1, 0.22, 0.42, 26, 66, 30);
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_indict_seal", sealTint, _targetTile, 0, 48, 0.72, 0.56, 45, 280, 320);
                radialBurst(_targetTile, ["pale_cfx_crimson_spark", "pale_cfx_ember"], 16, c0, c1, 0.28, 0.54, 38, 102, 46);
            }
            break;
        }
        case "mercy_ally":
        {
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "ffeaa8", _targetTile, 0, 20, 0.32, 0.76, 45, 160, 250);
                spawnSprite("pale_cfx_sunburst_sigil", "fff2c8", _targetTile, 0, 40, 0.30, 0.56, 45, 160, 230);
                risingMotes(_targetTile, ["pale_cfx_mote"], 12, "ffe8b0dc", "fffff4ee", 0.26, 0.48, 22, 56);
            }
            break;
        }
        case "mercy_undead":
        {
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_holy_ring", "ffd478", _targetTile, 0, 24, 0.28, 0.68, 35, 130, 220);
                radialBurst(_targetTile, ["pale_cfx_ember", "pale_cfx_purify_wisp"], 16, "ffc85ce8", "fff4ccf0", 0.30, 0.58, 36, 96, 58);
            }
            break;
        }
        case "inspiration":
        {
            if (_userTile != null)
                spawnSprite("pale_cfx_holy_ring", "ffe296", _userTile, 0, 26, 0.28, 0.60, 35, 110, 190);
            if (_targetTile != null)
            {
                spawnSprite("pale_cfx_sunburst_sigil", "fff2bc", _targetTile, 0, 46, 0.38, 0.72, 45, 190, 260);
                risingMotes(_targetTile, ["pale_cfx_mote", "pale_cfx_ember"], 16, "ffde8ce0", "fffff0f2", 0.28, 0.52, 32, 82);
            }
            break;
        }
        case "cleanse_ally":
        {
            foreach (t in [_userTile, _targetTile])
            {
                if (t == null)
                    continue;
                spawnSprite("pale_cfx_holy_ring", "ffebb4", t, 0, 18, 0.28, 0.68, 40, 140, 220);
                risingMotes(t, ["pale_cfx_purify_wisp", "pale_cfx_mote"], 12, "ffe8b4d2", "fffff0e8", 0.30, 0.58, 24, 62);
            }
            break;
        }
        case "flagellate":
        {
            if (_userTile != null)
            {
                spawnSprite("pale_cfx_lash_arc", "ff8060", _userTile, 0, 34, 0.42, 0.72, 25, 120, 210);
                radialBurst(_userTile, ["pale_cfx_crimson_spark", "pale_cfx_ember"], 14, "e63022e8", "ffb85cf0", 0.26, 0.50, 36, 98, 52);
            }
            break;
        }
        case "holy_seal":
        {
            local vTile = _extra != null && "VanguardTile" in _extra ? _extra.VanguardTile : null;
            local iTile = _extra != null && "InquisitorTile" in _extra ? _extra.InquisitorTile : null;
            local ctx = { User = _userTile, Vanguard = vTile, Inquisitor = iTile };
            try
            {
                ::Time.scheduleEvent(::TimeUnit.Virtual, 350, function( _d ) {
                    playHolySealNow(_d.User, _d.Vanguard, _d.Inquisitor);
                }, ctx);
            }
            catch (e)
            {
                playHolySealNow(_userTile, vTile, iTile);
            }
            break;
        }
    }
};

// One short, visibility-gated cue per action. No emitters on passive property refresh.
S.playBalanceFX <- function(kind,tile)
{
    if(!canPlayTile(tile)) return;
    switch(kind)
    {
        case "break":
            radialBurst(tile,["pale_cfx_crimson_spark","pale_cfx_ember"],22,"ff5923f0","ffc759ec",0.35,0.76,48,116,55);
            risingMotes(tile,["pale_cfx_ember"],10,"ff892ad8","ffc468f0",0.28,0.54,38,72,105);
            break;
        case "burn":
            risingMotes(tile,["pale_cfx_ember"],5,"ff5223de","ffbc56d0",0.22,0.40,22,42);
            break;
        case "frost":
            radialBurst(tile,["pale_cfx_mote"],6,"89c6ffcc","dcffffff",0.24,0.39,20,48);
            break;
        case "dive":
            radialBurst(tile,["pale_cfx_purify_wisp","pale_cfx_mote"],12,"a9cbffcf","f5fafcff",0.23,0.54,45,94);
            break;
        case "snipe":
            radialBurst(tile,["pale_cfx_ember"],7,"ffb93bdb","fff4b9fa",0.23,0.45,23,60);
            break;
        case "marshal":
            radialBurst(tile,["pale_cfx_mote"],13,"eed694df","fffbe0fa",0.30,0.48,38,94);
            break;
        case "decree":
            radialBurst(tile,["pale_cfx_ember"],13,"e79345db","ffe594ef",0.30,0.48,38,94);
            break;
        case "rally":
            risingMotes(tile,["pale_cfx_mote"],4,"a4c8f9de","fff6caec",0.23,0.37,24,48);
            break;
        case "haste":
            risingMotes(tile,["pale_cfx_ember"],4,"e4a44cdb","ffdd95e0",0.23,0.37,24,48);
            break;
    }
};
