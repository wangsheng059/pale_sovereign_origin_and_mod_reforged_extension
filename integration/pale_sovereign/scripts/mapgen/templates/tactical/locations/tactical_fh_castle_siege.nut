// Phase 1 Siege Tactical Map: Northern Noble Castle / Citadel (tactical.fh_castle_siege)
// Elevated stone courtyard, smoothed approach corridor, outer stone curtain wall with 3 wide breaches,
// inner flank parapet segments, and medieval camp props (zero new art risk).
this.tactical_fh_castle_siege <- ::inherit("scripts/mapgen/tactical_template", {
    m = {},

    function init()
    {
        this.m.Name = "tactical.fh_castle_siege";
        this.m.MinX = 32;
        this.m.MinY = 32;
    }

    function fill( _rect, _properties, _pass = 1 )
    {
        if (_pass != 1)
            return;

        local cx = ::Math.max(_rect.X + 4, ::Math.min(_rect.X + _rect.W - 5, _rect.W / 2 + _properties.ShiftX));
        local cy = ::Math.max(_rect.Y + 4, ::Math.min(_rect.Y + _rect.H - 5, _rect.H / 2 + _properties.ShiftY));
        local centerTile = ::Tactical.getTileSquare(cx, cy);
        local radius = ::Const.Tactical.Settings.CampRadius + 3;

        // 1. Carve paved castle bailey & clear west approach corridor.
        for (local x = _rect.X; x < _rect.X + _rect.W; ++x)
        {
            for (local y = _rect.Y; y < _rect.Y + _rect.H; ++y)
            {
                local tile = ::Tactical.getTileSquare(x, y);
                local d = centerTile.getDistanceTo(tile);
                local inApproach = (x <= cx && ::Math.abs(y - cy) <= 7);

                if (d <= radius + 2 || inApproach)
                {
                    tile.removeObject();
                    tile.clear();
                    tile.IsBadTerrain = false;

                    if (d <= radius)
                    {
                        tile.Type = ::Const.Tactical.TerrainType.PavedGround;
                        tile.BlendPriority = ::Const.Tactical.TileBlendPriority.Road;
                        tile.setBrush("tile_road");
                        if (x >= cx + 2 && d <= radius - 3)
                            tile.Level = 2;
                        else if (x >= cx - 1 && d <= radius - 1)
                            tile.Level = 1;
                        else
                            tile.Level = 0;
                    }
                    else
                    {
                        if (d <= radius + 1 && ::Math.rand(1, 100) <= 55)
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

        // 2. Smooth outer elevation transitions so no adjacent pair forms an accidental >=2-level cliff wall.
        for (local iter = 0; iter < 4; ++iter)
        {
            for (local x = _rect.X + 1; x < _rect.X + _rect.W - 1; ++x)
            {
                for (local y = _rect.Y + 1; y < _rect.Y + _rect.H - 1; ++y)
                {
                    local tile = ::Tactical.getTileSquare(x, y);
                    if (centerTile.getDistanceTo(tile) <= radius - 1)
                        continue;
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
                    if (tile.Level > minNb + 1) tile.Level = minNb + 1;
                    else if (tile.Level < maxNb - 1) tile.Level = maxNb - 1;
                }
            }
        }

        // 3. Outer stone curtain wall (graveyard_wall) with wide central gate & flank breaches + inner parapet cover.
        for (local x = _rect.X; x < _rect.X + _rect.W; ++x)
        {
            for (local y = _rect.Y; y < _rect.Y + _rect.H; ++y)
            {
                local tile = ::Tactical.getTileSquare(x, y);
                local d = centerTile.getDistanceTo(tile);
                local dy = ::Math.abs(y - cy);

                if (d == radius && tile.IsEmpty)
                {
                    // Leave wide central gate (dy <= 2), north/south flank breaches (dy == 6..7), and east rear open for reinforcements.
                    if (dy <= 2 || dy == 6 || dy == 7 || x > cx + radius - 2)
                        continue;
                    if (::Math.rand(1, 100) <= 82)
                    {
                        local wall = tile.spawnObject("entity/tactical/objects/graveyard_wall");
                        if (wall != null && ("setDirBasedOnCenter" in wall))
                            wall.setDirBasedOnCenter(centerTile, radius);
                    }
                }
                else if (d == radius - 3 && x >= cx + 1 && x <= cx + radius - 3 && tile.IsEmpty)
                {
                    if (dy <= 3 || dy == 5)
                        continue;
                    if (::Math.rand(1, 100) <= 75)
                    {
                        local inner = tile.spawnObject("entity/tactical/objects/graveyard_wall");
                        if (inner != null && ("setDirBasedOnCenter" in inner))
                            inner.setDirBasedOnCenter(centerTile, radius - 3);
                    }
                }
            }
        }

        // 4. Courtyard siege props placed away from gate lanes.
        local props = [
            [cx + 1, cy - 3, "entity/tactical/objects/human_camp_supplies"],
            [cx + 1, cy + 3, "entity/tactical/objects/human_camp_wood"],
            [cx + 3, cy, "entity/tactical/objects/human_camp_large_fireplace"]
        ];
        foreach (row in props)
        {
            if (row[0] >= _rect.X + 2 && row[0] < _rect.X + _rect.W - 2 && row[1] >= _rect.Y + 2 && row[1] < _rect.Y + _rect.H - 2)
            {
                local pt = ::Tactical.getTileSquare(row[0], row[1]);
                if (pt != null && pt.IsEmpty)
                    pt.spawnObject(row[2]);
            }
        }
    }
});
