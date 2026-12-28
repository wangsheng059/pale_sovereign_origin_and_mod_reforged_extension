// Tactical battlefield template for Legendary HQ "净世圣廷":
// Elevated stone sanctuary plateau on the defender side, stepped stone stairs, pillar/ruined-wall flank cover,
// central Holy Fire Main Altar, and guaranteed <=1-level terraced transition to surrounding Hills/Plains terrain.
this.tactical_pale_crusader_hq <- ::inherit("scripts/mapgen/tactical_template", {
    m = {},
    function init()
    {
        this.m.Name = "tactical.pale_crusader_hq";
        this.m.MinX = 32;
        this.m.MinY = 32;
    }

    function fill( _rect, _properties, _pass = 1 )
    {
        if (_pass != 1)
            return;

        local cx = _rect.W / 2 + _properties.ShiftX;
        local cy = _rect.H / 2 + _properties.ShiftY;
        local centerTile = ::Tactical.getTileSquare(cx, cy);
        local radius = ::Const.Tactical.Settings.CampRadius + 4;

        // 1. Carve clean sanctuary courtyard & approach plaza so Hills terrain never leaves sheer Level 3 cliffs blocking deployment connectivity.
        for (local x = _rect.X; x < _rect.X + _rect.W; ++x)
        {
            for (local y = _rect.Y; y < _rect.Y + _rect.H; ++y)
            {
                local tile = ::Tactical.getTileSquare(x, y);
                local d = centerTile.getDistanceTo(tile);
                local inApproachCorridor = (x <= cx && ::Math.abs(y - cy) <= 6);

                if (d <= radius + 2 || inApproachCorridor)
                {
                    tile.removeObject();
                    tile.clear();
                    tile.IsBadTerrain = false;

                    if (d <= radius - 1)
                    {
                        tile.Type = ::Const.Tactical.TerrainType.PavedGround;
                        tile.BlendPriority = ::Const.Tactical.TileBlendPriority.Road;
                        tile.setBrush("tile_road");
                        if (x >= cx + 2 && d <= radius - 3)
                            tile.Level = 2;
                        else if (x >= cx - 1)
                            tile.Level = 1;
                        else
                            tile.Level = 0;
                    }
                    else
                    {
                        if (d <= radius + 1 && ::Math.rand(1, 100) <= 60)
                        {
                            tile.Type = ::Const.Tactical.TerrainType.PavedGround;
                            tile.BlendPriority = ::Const.Tactical.TileBlendPriority.Road;
                            tile.setBrush("tile_road");
                        }
                        tile.Level = 0;
                    }
                }
            }
        }

        // 2. Smooth all elevation transitions outside the courtyard/approach so no adjacent hex pair forms an accidental >=2-level cliff wall.
        for (local iter = 0; iter < 4; ++iter)
        {
            for (local x = _rect.X + 1; x < _rect.X + _rect.W - 1; ++x)
            {
                for (local y = _rect.Y + 1; y < _rect.Y + _rect.H - 1; ++y)
                {
                    local tile = ::Tactical.getTileSquare(x, y);
                    local d = centerTile.getDistanceTo(tile);
                    if (d <= radius - 1)
                        continue; // Keep exact sanctuary steps intact
                    local minNb = tile.Level;
                    local maxNb = tile.Level;
                    for (local dir = 0; dir < 6; ++dir)
                    {
                        if (!tile.hasNextTile(dir))
                            continue;
                        local nl = tile.getNextTile(dir).Level;
                        if (nl < minNb) minNb = nl;
                        if (nl > maxNb) maxNb = nl;
                    }
                    if (tile.Level > minNb + 1)
                        tile.Level = minNb + 1;
                    else if (tile.Level < maxNb - 1)
                        tile.Level = maxNb - 1;
                }
            }
        }

        // 3. Outer ruined stone perimeter with wide central & flank stair breaches so 30v16 combat never bottlenecks.
        for (local x = _rect.X; x < _rect.X + _rect.W; ++x)
        {
            for (local y = _rect.Y; y < _rect.Y + _rect.H; ++y)
            {
                local tile = ::Tactical.getTileSquare(x, y);
                local d = centerTile.getDistanceTo(tile);
                local dy = ::Math.abs(y - cy);
                if (d == radius - 1 && tile.IsEmpty)
                {
                    if (dy <= 3 || dy == 6 || dy == 7 || x > cx + 5)
                        continue;
                    if (::Math.rand(1, 100) <= 65)
                    {
                        local wall = tile.spawnObject("entity/tactical/objects/graveyard_wall");
                        if (wall != null && ("setDirBasedOnCenter" in wall))
                            wall.setDirBasedOnCenter(centerTile, radius - 1);
                    }
                }
            }
        }

        // 4. Central indestructible Holy Fire Main Altar slightly behind the frontline center on Level 2 stone dais.
        local altarTile = ::Tactical.getTileSquare(::Math.min(_rect.X + _rect.W - 3, cx + 2), cy);
        if (altarTile != null)
        {
            altarTile.removeObject();
            altarTile.clear();
            altarTile.Level = 2;
            altarTile.spawnObject("entity/tactical/objects/tactical_pale_crusader_altar");
            if ("FH" in ::PaleSovereign && ::PaleSovereign.FH.Active!=null) ::PaleSovereign.FH.Active.AltarTile <- altarTile;
        }
    }
});
