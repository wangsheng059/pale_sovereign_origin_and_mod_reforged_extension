local mod = ::Hooks.register("z_tmp_cavalry_test_g65", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g65",{
        Title="Faction world 65", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.caseRun(650,"test_650_observed_world_grid_and_routes",function(c)
            {
                local cfg=::Const.World.Settings, size=::World.getMapSize(), tt=::Const.World.TerrainType;
                local land=0, total=0, desert=0, swamp=0, roads=0, maxRoute=0, maxDetour=0;
                for (local x=0;x<size.X;++x)
                for (local y=0;y<size.Y;++y)
                {
                    local tile=::World.getTileSquare(x,y), k=tile.Type;
                    total++;
                    if (k==tt.Ocean || k==tt.Shore) continue;
                    land++;
                    if (k==tt.Desert) desert++;
                    if (k==tt.Swamp) swamp++;
                    if (tile.HasRoad) roads++;
                }
                local all=::World.EntityManager.getSettlements(),nav=::World.getNavigator(), rootTown=null;
                c.eq(size.X,cfg.SizeX,"actual X");
                c.eq(size.Y,cfg.SizeY,"actual Y");
                local allNorth=0, allSouth=0, navSuccess=0, linked=0, maxDistance=0;
                foreach (a in all)
                {
                    if (!a.isAlive() || a.getFlags().get("IsPlayerBase")==true || a.isIsolated()) continue;
                    if (a.isSouthern()) ++allSouth;
                    else ++allNorth;
                    if (rootTown==null) rootTown=a;
                    else
                    {
                        local path=nav.findPath(rootTown.getTile(),a.getTile(),nav.createSettings(),0);
                        ++linked;
                        if (!path.isEmpty())
                        {
                            ++navSuccess;
                            maxRoute=::Math.max(maxRoute,path.getSize());
                            maxDetour=::Math.max(maxDetour,path.getSize()-rootTown.getTile().getDistanceTo(a.getTile()));
                        }
                        maxDistance=::Math.max(maxDistance,rootTown.getTile().getDistanceTo(a.getTile()));
                    }
                }
                local reused=0, added=0, used={},n=0,down=0,distant=0;
                if (F.Enabled)
                {
                    foreach (h in F.hubs())
                    {
                        local s=F.site(h);
                        foreach (a in h.Children)
                        {
                            local e=F.entity(a.ID);
                            c.ok(e!=null,"live facility "+a.UID);
                            if (e==null) continue;
                            local t=e.getTile(),dist=s.getTile().getDistanceTo(t);
                            c.ok(!(t.ID in used),"no overlap");
                            used[t.ID] <- true;
                            if (a.Reused) ++reused;
                            else
                            {
                                ++added;
                                c.ok(dist>=2 && dist<=8 && !t.HasRoad,"range and road");
                                if (dist>6) ++distant;
                            }
                        }
                        ++n;
                    }
                    down=F.D.Degraded.len();
                }
                c.ok(land>0 && desert>0 && roads>0,"land");
                c.ok(allNorth>0 && allSouth>0,"towns");
                T.logPair("fr_map",{ x=size.X,y=size.Y,land=land,area=total,desert=desert,minimum=cfg.MinDesertTiles,swamp=swamp,road=roads,
                    towns=all.len(),north=allNorth,south=allSouth,hubs=n,added=added,reused=reused,missing=down,distant=distant,
                    routes=linked,connected=navSuccess,span=maxDistance,path=maxRoute,detour=maxDetour });
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
