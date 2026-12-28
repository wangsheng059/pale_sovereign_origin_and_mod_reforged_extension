local mod = ::Hooks.register("z_tmp_cavalry_test_g73", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g73",{
        Title="Faction world 73", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, n=F.hubs("north")[0], s=F.hubs("south")[0],fc=S.FlightContent;
            T.caseRun(731,"test_731_ground_routes",function(c)
            {
                local counts=0,paved=0,hr=0,size=::World.getMapSize();
                foreach (h in F.hubs())
                {
                    local from=F.site(h), t=F.site(h==s?n:s);
                    local g=F.newParty(h,from,t,"supply","勘路试车",F.makeFoot(h,4));
                    c.ok(g!=null,"spawn "+h.UID);
                    if (g==null) continue;
                    local v=g.Trip,p=F.entity(g.ID), control=p.getController();
                    c.ok(control.hasOrders() && v.Steps>0,"ordered");
                    c.eq(p.m.BaseMovementSpeed,95,"native speed");
                    c.ok(v.Hours>0 && v.Hours<600 && v.Paved<=v.Steps+1,"distance "+v.Steps+" time "+v.Hours);
                    c.ok(g.Ends>=D.Day+4 && (g.Ends-D.Day)*24>=v.Hours+48,"margin");
                    local first=control.getCurrentOrder();
                    c.ok(F.route(p,t.getTile()) && control.getCurrentOrder()==first,"retain same order");
                    g.LastMove=D.Day-2;
                    F.recoverTrip(g,p,t);
                    c.eq(g.Replans,1,"recover");
                    c.eq(g.LastMove,D.Day-2,"no artificial progress");
                    F.recoverTrip(g,p,t);c.eq(g.Replans,1,"cooldown");
                    g.LastMove=D.Day-3;
                    F.recoverTrip(g,p,t);c.eq(g.Replans,2,"last retry");
                    g.LastMove=D.Day-4;
                    F.recoverTrip(g,p,t);c.eq(g.Replans,2,"respect limit");
                    ++counts;hr+=v.Hours;paved+=v.Paved;
                    T.logPair("trip",{src=h.Kind,steps=v.Steps,paved=v.Paved,hours=v.Hours,margin=g.Ends-D.Day,road=v.PreferRoads?1:0});
                    F.endParty(g);
                }
                c.ok(counts>=6 && hr>0 && paved>0,"routes");
                local a=F.getHub("court");
                foreach (f in a.Children) if (!f.Reused)
                {
                    local t=F.entity(f.ID).getTile();
                    c.ok(!t.HasRoad && !t.HasRiver,"no road/river");
                    c.eq(f.Placement,F.plotRank(F.Facilities[a.Kind][f.Index],t,F.site(a).getTile().getDistanceTo(t)),"plot priority");
                }
                local quote={Trip={Hours=540}};
                c.ok(F.journeyLimit(quote)>D.Day+30,"long journey");
                F.lantern().Cargo[n.ID] <- D.Day+3;
                local before=n.Balance.Armory;
                c.ok(F.sendCargo(n,s,{Armory=4},"停运")==null,"raided");
                c.eq(n.Balance.Armory,before,"no cargo charge");
            });
            T.caseRun(732,"test_732_regional_ecology",function(c)
            {
                local land=::World.getMapSize(),tt=::Const.World.TerrainType,spots={},types={},roads=0,bad=0,spiders=0;
                for (local x=1;x<land.X-1;++x)
                for (local y=1;y<land.Y-1;++y)
                {
                    local t=::World.getTileSquare(x,y), pool=fc.habitatPool(t,175,land);
                    if (t.HasRoad && pool.len()>0) ++roads;
                    foreach (r in pool)
                    {
                        local k=r.ID;
                        if (k=="wild_gryphon" && y*100<land.Y*60) ++bad;
                        if (k=="flamewing_roamer" && y*100>=land.Y*40) ++bad;
                        if (k=="wild_wyvern" && t.Type!=tt.Swamp && x*100<land.X*62 && x*100>=land.X*17 && y*100<land.Y*84) ++bad;
                        if (!(k in types)) types[k] <- 0;
                        ++types[k];
                        if (!(k in spots)) spots[k] <- t;
                    }
                    if (fc.rareMarshPack(t,60,8) && !t.HasRoad && !t.IsOccupied)
                    {
                        if (t.Type!=tt.Swamp) ++bad;
                        if (spiders==0) spots.marsh_brood <- t;
                        ++spiders;
                    }
                }
                c.eq(bad,0,"habitats");
                c.eq(roads,0,"road exclusion");
                c.ok(spiders>0 && types.len()==6,"native habitats");
                T.logPair("zone",types);
                local beasts=::World.FactionManager.getFactionOfType(::Const.FactionType.Beasts);
                local brood=fc.spawnMarshBrood(beasts,spots.marsh_brood,160);
                c.ok(brood!=null && brood.getController().hasOrders() && brood.getTroops().len()>=3,"brood");
                c.ok(fc.spawnMarshBrood(beasts,spots.marsh_brood,160)==null,"one wild brood");
                local flame=fc.trySpawnFlamewingRoamer(beasts,spots.flamewing_roamer,160,true);
                c.ok(flame!=null && flame.getController().hasOrders(),"flamewing");
                foreach (entry in [brood,flame]) if (entry!=null) entry.die();
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
