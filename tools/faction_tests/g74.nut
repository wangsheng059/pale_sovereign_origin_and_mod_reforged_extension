local mod = ::Hooks.register("z_tmp_cavalry_test_g74", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    local configs=[
        {Mask=127,Scenario="scenario.pale_sovereign",Seed="CAVTESTG15"}
    ];
    local normalize=S.FH.normalize;
    S.FH.normalize=function(raw,pale)
    {
        local bits=configs[T.PlanIndex].Mask,settings={};
        foreach (i,key in this.Switches) settings[key] <- (bits & (1<<i))!=0;
        return normalize.call(this,settings,pale);
    };
    local start=T.logGroupStart, finish=T.logGroupDone;
    T.logGroupStart=function(id,title)
    {
        if (T.PlanIndex==0) start.call(T,id,title);
    };
    T.logGroupDone=function(id)
    {
        if (T.PlanIndex+1>=configs.len()) finish.call(T,id);
    };
    T.registerGroup(mod,"g74",{
        Title="Fresh campaign matrix", Kind="world", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH;
            local idx=T.PlanIndex, config=T.Plans[idx], D=F.D;
            T.caseRun(7400+idx,"test_map_"+config.Mask+"_"+config.Seed,function(c)
            {
                local expected=0;
                foreach (i,k in F.Switches)
                {
                    local val=(config.Mask & (1<<i))!=0;
                    if (i==3) val=val && (config.Mask&4)!=0 && S.isActive();
                    c.eq(D.Locked[k],val,"flag "+k);
                    c.eq(::World.Flags.get("FH.Locked."+k),val,"game flag "+k);
                    if (val) expected=expected | (1<<i);
                }
                c.eq(F.Enabled,expected!=0,"activation");
                c.ok(!F.IsPreSim && !F.Creating && !F.Loading,"post-sim");
                c.eq(D.Shipments.len(),0,"no early supplies");
                local tier=[0,0,0,0,0], planted=0;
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
                        c.ok(s!=null && F.of(s)==h && s.getFlags().get("IsPlayerBase")!=true,"binding "+h.UID);
                        c.ok(F.reconcile(h),"ledger");
                        c.eq(h.Balance.StrategicCrowns,F.Mints[h.Kind],"starting gold");
                        if (!F.isLocation(h)) c.eq(s.m.AttachedLocationsMax,h.SavedCapacity+h.Added,"kept capacity");
                        else if (h.Kind=="court") c.ok(s.m.IsAttackable,"hostile court");
                        if (h.Kind=="north")
                        {
                            local title=s.getName(),suffix="家族主堡", index=title.find(suffix);
                            c.ok(index!=null && index>0 && index+suffix.len()==title.len() && title.find("家族")==index,"house title "+title);
                            c.eq(s.getLabel("name").Text,title,"map label");
                        }
                        planted+=h.Children.len();
                        foreach (a in h.Children)
                        {
                            local e=F.entity(a.ID);
                            c.ok(e!=null,"live facility "+a.UID);
                            if (e==null) continue;
                            local t=e.getTile(),dist=s.getTile().getDistanceTo(t);
                            c.ok(!(t.ID in used),"no overlap");
                            used[t.ID] <- true;
                            ++tier[a.Placement];
                            if (a.Reused) ++reused;
                            else
                            {
                                ++added;
                                c.ok(dist>=2 && dist<=8 && !t.HasRoad,"range and road");
                                c.ok(!t.HasRiver,"river");
                                local path=nav.findPath(s.getTile(),t,nav.createSettings(),0);
                                c.ok(path!=null && !path.isEmpty(),"disconnected "+a.UID);
                                if (dist>6) ++distant;
                            }
                        }
                        ++n;
                    }
                    down=F.D.Degraded.len();
                }
                local nobles=::World.FactionManager.getFactionsOfType(::Const.FactionType.NobleHouse).len();
                local cities=all.filter(@(_,s) ::isKindOf(s,"city_state")).len();
                local needN=F.on("NobleCitadels")?nobles:0,needS=F.on("SouthernCities")?cities:0;
                local needC=F.on("GoblinEcology")?1:0,needH=F.on("CrusaderLink") && S.isCrusadersEnabled()?1:0;
                c.eq(F.hubs("north").len(),needN,"house quota");
                c.eq(F.hubs("south").len(),needS,"city quota");
                c.eq(F.hubs("court").len(),needC,"court quota");
                c.eq(F.hubs("holy").len(),needH,"holy quota");
                c.eq(planted+down,4*(needN+needS)+3*(needH+needC),"site quota");
                c.eq(navSuccess,linked,"connected roads and passes");
                c.ok(land>0 && desert>0 && roads>0,"land");
                c.ok(allNorth>0 && allSouth>0,"towns");
                T.logPair("fr_map",{ seed=config.Seed,mask=config.Mask,effective=expected,role=config.Scenario,
                    inner=tier[1],outer=tier[2],fallback=tier[3],fringe=tier[4],x=size.X,y=size.Y,land=land,area=total,desert=desert,minimum=cfg.MinDesertTiles,swamp=swamp,road=roads,
                    towns=all.len(),north=allNorth,south=allSouth,hubs=n,added=added,reused=reused,missing=down,distant=distant,
                    routes=linked,connected=navSuccess,span=maxDistance,path=maxRoute,detour=maxDetour });
            });
            done();
        }
    });
    T.Plans=[];
    foreach (row in configs)
        T.Plans.push({Kind="world",Groups=["g74"],Mask=row.Mask,Scenario=row.Scenario,Seed=row.Seed,Affixes=false});
}, ::Hooks.QueueBucket.VeryLate);
