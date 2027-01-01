// Phase 1 Siege Tactical Map: Tribal Palisade Stronghold (tactical.fh_tribal_palisade)
// Spiked timber palisade ring (orc_camp_wall) with wide breach lanes for large beasts/trolls/mammoths,
// raised inner totem/war-fire hill, and faction-aware camp props (Orcs vs Barbarians).
this.tactical_fh_tribal_palisade <- ::inherit("scripts/mapgen/tactical_template", {
    m = {},

    function init()
    {
        this.m.Name = "tactical.fh_tribal_palisade";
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

        local isBarb = false;
        try
        {
            if ("LocationTemplate" in _properties && _properties.LocationTemplate != null && "OwnedByFaction" in _properties.LocationTemplate)
            {
                local fac = ::World.FactionManager.getFaction(_properties.LocationTemplate.OwnedByFaction);
                if (fac != null && fac.getType() == ::Const.FactionType.Barbarians)
                    isBarb = true;
            }
        }
        catch (e) {}

        // 1. Clear camp interior & west approach corridor; raise inner war-fire mound.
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

                    if (d <= radius - 3 && x >= cx + 1)
                        tile.Level = 2;
                    else if (d <= radius - 1 && x >= cx - 2)
                        tile.Level = 1;
                    else
                        tile.Level = 0;
                }
            }
        }

        // 2. Smooth outer elevation transitions (<= 1 level delta).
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

        // 3. Spiked palisade ring with wide gates (dy <= 2 central + dy == 6..7 flank) so mammoths/trolls never bottleneck.
        for (local x = _rect.X; x < _rect.X + _rect.W; ++x)
        {
            for (local y = _rect.Y; y < _rect.Y + _rect.H; ++y)
            {
                local tile = ::Tactical.getTileSquare(x, y);
                local d = centerTile.getDistanceTo(tile);
                local dy = ::Math.abs(y - cy);

                if (d == radius && tile.IsEmpty)
                {
                    if (dy <= 2 || dy == 6 || dy == 7 || x > cx + radius - 2)
                        continue;
                    if (::Math.rand(1, 100) <= 84)
                    {
                        local wall = tile.spawnObject("entity/tactical/objects/orc_camp_wall");
                        if (wall != null && ("setDirBasedOnCenter" in wall))
                            wall.setDirBasedOnCenter(centerTile, radius);
                    }
                }
            }
        }

        // 4. Faction-appropriate central camp props.
        local props = isBarb
            ? [
                [cx + 2, cy, "entity/tactical/objects/barbarian_camp_fireplace"],
                [cx + 3, cy - 2, "entity/tactical/objects/barbarian_camp_large_idol"],
                [cx + 1, cy + 3, "entity/tactical/objects/barbarian_camp_standard"],
                [cx - 1, cy - 3, "entity/tactical/objects/barbarian_camp_nithing_pole"]
              ]
            : [
                [cx + 2, cy, "entity/tactical/objects/orc_camp_fireplace"],
                [cx + 3, cy - 2, "entity/tactical/objects/orc_camp_idol"],
                [cx + 1, cy + 3, "entity/tactical/objects/orc_camp_supplies"],
                [cx - 1, cy - 3, "entity/tactical/objects/orc_camp_standard"]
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
