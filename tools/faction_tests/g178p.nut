// Same-condition 202-day performance + dispatch telemetry probe (CAVTESTG15, Affixes=false).
// Run foreground-exclusive via: python mod_src/tools/faction_tests/check.py --timeout 2400 g178p
local mod=::Hooks.register("z_tmp_cavalry_test_g178p","1.0.0","V4.6 bucketed perf and dispatch probe");
local afterFrame=null, onOrigTime=null, onFmTime=null, onPcUpdate=null, onBbUpdate=null;
local hasClock="clock" in ::getroottable();

mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
    q.onUpdate = @(__original) function()
    {
        local t0=hasClock?::clock():0.0;
        local r=__original();
        if (onOrigTime!=null && hasClock) onOrigTime((::clock()-t0)*1000000.0);
        if (afterFrame!=null)
        {
            local t1=hasClock?::clock():0.0;
            afterFrame(this);
            if (onOrigTime!=null && hasClock) onOrigTime(-((::clock()-t1)*1000000.0));
        }
        return r;
    };
});
mod.hook("scripts/factions/faction_manager",function(q)
{
    q.update = @(__original) function()
    {
        local t0=hasClock?::clock():0.0;
        local r=__original();
        if (onFmTime!=null && hasClock) onFmTime((::clock()-t0)*1000000.0);
        return r;
    };
});
mod.hook("scripts/factions/pale_crusader_faction",function(q)
{
    q.onUpdate = @(__original) function()
    {
        local t0=hasClock?::clock():0.0;
        local r=__original();
        if (onPcUpdate!=null && hasClock) onPcUpdate((::clock()-t0)*1000000.0);
        return r;
    };
});
mod.hook("scripts/factions/barbarian_faction",function(q)
{
    q.onUpdate = @(__original) function()
    {
        local t0=hasClock?::clock():0.0;
        local r=__original();
        if (onBbUpdate!=null && hasClock) onBbUpdate((::clock()-t0)*1000000.0);
        return r;
    };
});

mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest,S=::PaleSovereign,F=S.FH;
    local seeds=["CAVTESTG15"];
    local startGroup=T.logGroupStart, endGroup=T.logGroupDone;
    T.logGroupStart=function(id,title) { if (!this.PlanIndex) startGroup.call(this,id,title); };
    T.logGroupDone=function(id)
    {
        if (this.Failed>0) this.Plans.resize(this.PlanIndex+1);
        if (this.PlanIndex+1==this.Plans.len()) endGroup.call(this,id);
    };

    T.registerGroup(mod,"g178p",{
        Title="V4.6 bucketed perf and dispatch probe",Kind="world",Affixes=false,
        OnWorld=function(world,done)
        {
            local c=T.newChecker(), w=::World.Assets, player=world.getPlayer(), seed=seeds[T.PlanIndex];
            local stock=w.getStash(), lastDay=0, prev=0.0, lastStamp=-1, sampleAt=0.0;
            local nn=0, activeGroups=0, events=0, closed=0, peak=0, peakCrusaders=0, first=true;
            local targetSpeed=16, pausedSince=-1.0, recovered=false, horizon=202;
            local perf={}, curKey="d01_20_s16";
            local nativeLife={}, majorLife={}, sentByHub={}, deferByHub={}, coreMin={};
            local decadeOrcBudget=0, maxDecadeOrcBudget=0, routeClears=0;
            local pcCallsTotal=0, pcSyncsTotal=0, bbCallsTotal=0, bbSyncsTotal=0;

            c.ok(F.Enabled && F.on("OrcHub") && F.on("BarbarianHub") && F.on("UndeadHub"),"all frontier hubs enabled");
            player.setAttackableByAI(false);
            w.addMoney(100000);
            if (S.isActive()) S.changeReserve(40);

            local function bucketFor(day,spd)
            {
                if (spd==3) return "s3_d"+(day<=100?"01":"101");
                local idx=::Math.min(9,::Math.max(0,(day-1)/20));
                local lo=idx*20+1, hi=idx==9?202:(idx+1)*20;
                return "d"+(lo<10?"0":"")+lo+"_"+(hi<10?"0":"")+hi+"_s16";
            }
            local function slot(key)
            {
                if (!(key in perf))
                    perf[key] <- {
                        Frames=0, Duration=0.0, Max=0.0, Spikes=0, Long=0, Dates=0, DateMax=0.0,
                        Hist=array(502,0), Units=0, Groups=0, MaxUnits=0,
                        OrigUs=0.0, ProbeUs=0.0,
                        TickCalls=0, TickUs=0.0, TickTop=0,
                        ArchCalls=0, ArchTop=0,
                        FmCalls=0, FmUs=0.0, FmTop=0,
                        PcCalls=0, PcUs=0.0, PcTop=0, PcSyncs=0,
                        BbCalls=0, BbUs=0.0, BbTop=0, BbSyncs=0,
                        CampsEnd=0, RoutesEnd=0, HistEnd=0, RecEnd=0
                    };
                return perf[key];
            }

            // Save original methods and attach scoped per-bucket telemetry wrappers.
            local origTick=F.tick, origArchive=F.archiveOrders, origNewParty=F.newParty;
            local origDeferred=F.deferredOrder, origSyncRoads=F.syncRoads;
            local origPcSync=S.syncCrusaderAlliances, origBbSync=F.syncNorth;

            onOrigTime=function(us)
            {
                local r=slot(curKey);
                if (us>=0.0) r.OrigUs+=us;
                else r.ProbeUs+=(-us);
            };
            onFmTime=function(us)
            {
                local r=slot(curKey);
                ++r.FmCalls; r.FmUs+=us;
                if (us>r.FmTop) r.FmTop=us.tointeger();
            };
            onPcUpdate=function(us)
            {
                local r=slot(curKey);
                ++r.PcCalls; ++pcCallsTotal; r.PcUs+=us;
                if (us>r.PcTop) r.PcTop=us.tointeger();
            };
            onBbUpdate=function(us)
            {
                local r=slot(curKey);
                ++r.BbCalls; ++bbCallsTotal; r.BbUs+=us;
                if (us>r.BbTop) r.BbTop=us.tointeger();
            };
            S.syncCrusaderAlliances=function(_c=null)
            {
                ++slot(curKey).PcSyncs; ++pcSyncsTotal;
                return origPcSync.call(this,_c);
            };
            F.syncNorth=function()
            {
                ++slot(curKey).BbSyncs; ++bbSyncsTotal;
                return origBbSync.call(this);
            };
            F.tick=function()
            {
                local t=hasClock?::clock():0.0;
                local v=origTick.call(this);
                if (hasClock)
                {
                    local dt=(::clock()-t)*1000000.0, r=slot(curKey);
                    ++r.TickCalls; r.TickUs+=dt;
                    if (dt>r.TickTop) r.TickTop=dt.tointeger();
                }
                return v;
            };
            F.archiveOrders=function(day)
            {
                local t=hasClock?::clock():0.0;
                local v=origArchive.call(this,day);
                if (hasClock)
                {
                    local dt=(::clock()-t)*1000000.0, r=slot(curKey);
                    ++r.ArchCalls;
                    if (dt>r.ArchTop) r.ArchTop=dt.tointeger();
                }
                return v;
            };
            F.syncRoads=function()
            {
                local before=this.Routes.len(), last=this.Track.LastRoads;
                local v=origSyncRoads.call(this);
                if (last!="" && before>0 && this.Routes.len()<before && ::World.getTime().Days>2) ++routeClears;
                return v;
            };
            F.newParty=function(h,origin,target,kind,label,members,uid=null)
            {
                local g=origNewParty.call(this,h,origin,target,kind,label,members,uid);
                if (g!=null && h!=null)
                {
                    local k=h.Kind+"."+kind;
                    sentByHub[k] <- (k in sentByHub?sentByHub[k]:0)+1;
                }
                return g;
            };
            F.deferredOrder=function(h,kind,reason)
            {
                local k=(h==null?"none":h.Kind)+"."+kind+"."+reason;
                deferByHub[k] <- (k in deferByHub?deferByHub[k]:0)+1;
                if (h!=null && this.isTribe(h.Kind) && kind=="patrol" && reason=="budget_or_stock") ++decadeOrcBudget;
                return origDeferred.call(this,h,kind,reason);
            };

            local function measure(key,dt,boundary)
            {
                local r=slot(key), ms=dt*1000.0;
                ++r.Frames;
                r.Duration+=ms; r.Units+=nn; r.Groups+=activeGroups; r.MaxUnits=::Math.max(nn,r.MaxUnits);
                if (ms>r.Max) r.Max=ms;
                if (ms>33.333) ++r.Spikes;
                if (ms>50.0) ++r.Long;
                if (boundary) { ++r.Dates; if (ms>r.DateMax) r.DateMax=ms; }
                ++r.Hist[::Math.min(501,::Math.floor(ms+0.5).tointeger())];
                r.CampsEnd=("Front" in F.D && "Camps" in F.D.Front)?F.D.Front.Camps.len():0;
                r.RoutesEnd=F.Routes.len();
                r.HistEnd=F.D.History.len();
                r.RecEnd=F.D.Receipts.len();
            }
            local function percentile(r,p)
            {
                local seen=0;
                foreach (i,n in r.Hist) { seen+=n; if (seen*100>=p*r.Frames) return i; }
                return 501;
            }
            local function flush(key,r)
            {
                if (r.Frames<=0) return;
                T.logPair("perf_"+key,{
                    seed=seed, ms=r.Duration.tointeger(), n=r.Frames,
                    meanUs=(r.Duration*1000.0/r.Frames).tointeger(),
                    p50=percentile(r,50), p95=percentile(r,95), p99=percentile(r,99),
                    peak=r.Max.tointeger(), frames33=r.Spikes, frames50=r.Long,
                    dates=r.Dates, datePeak=r.DateMax.tointeger(),
                    parties=r.Units/r.Frames, peakParties=r.MaxUnits, tracked10=r.Groups*10/r.Frames,
                    origUs=(r.OrigUs/r.Frames).tointeger(), probeUs=(r.ProbeUs/r.Frames).tointeger(),
                    tickCalls=r.TickCalls, tickUs=r.TickCalls>0?(r.TickUs/r.TickCalls).tointeger():0, tickTop=r.TickTop,
                    archCalls=r.ArchCalls, archTop=r.ArchTop,
                    fmCalls=r.FmCalls, fmUs=r.FmCalls>0?(r.FmUs/r.FmCalls).tointeger():0, fmTop=r.FmTop,
                    pcCalls=r.PcCalls, pcUs=r.PcCalls>0?(r.PcUs/r.PcCalls).tointeger():0, pcSyncs=r.PcSyncs,
                    bbCalls=r.BbCalls, bbUs=r.BbCalls>0?(r.BbUs/r.BbCalls).tointeger():0, bbSyncs=r.BbSyncs,
                    camps=r.CampsEnd, routes=r.RoutesEnd, hist=r.HistEnd, rec=r.RecEnd
                });
            }
            local function census(day,registered)
            {
                local mgr=::World.FactionManager, em=::World.EntityManager, types=::Const.World.LocationType;
                local factionNames={}, bySide={}, units={}, towns={}, posts={}, hubs={}, locations={};
                local lairs=0, hostile=0, friendly=0, stockCnt=0, nonHub=0, independent=0, liveHubs=0, sovereign=0;
                foreach (k,v in ::Const.FactionType) if (typeof v=="integer" && k!="COUNT") factionNames[v] <- k;
                local function side(e)
                {
                    local id=e.getFaction(), owner=id<0 || id>=mgr.m.Factions.len()?null:mgr.getFaction(id);
                    local ft=owner==null?-1:owner.getType(), tribe=F.tribeID(id);
                    local name=tribe!=null?tribe:ft in factionNames?factionNames[ft]:"NoFaction";
                    if (ft==::Const.FactionType.Orcs && tribe==null) name="orc_native";
                    if (e.getID()==player.getID()) name="Player";
                    if (!(name in bySide)) bySide[name] <- {Parties=0,Camps=0,Hubs=0,Towns=0,Enemies=0};
                    return name;
                }
                local function live(e) { return e!=null && !::MSU.isNull(e) && e.isAlive(); }
                local function party(p)
                {
                    if (!live(p) || !p.isParty()) return;
                    local id=p.getID();
                    if (id in units) return;
                    units[id] <- true;
                    local row=bySide[side(p)];
                    ++row.Parties;
                    if (!p.isAlliedWithPlayer()) { ++hostile; ++row.Enemies; } else ++friendly;
                }
                foreach (f in mgr.getFactions()) if (f!=null && !::MSU.isNull(f)) foreach (p in f.getUnits()) party(p);
                party(player);
                local size=::World.getMapSize(), center=::World.getTileSquare(size.X/2,size.Y/2).Pos;
                local far=::World.getTileSquare(size.X-1,size.Y-1).Pos;
                local radius=2.0*(::Math.abs(far.X-center.X)+::Math.abs(far.Y-center.Y));
                foreach (p in ::World.getAllEntitiesAtPos(center,radius))
                {
                    if (!live(p)) continue;
                    if (p.isParty()) party(p);
                    else if (p.isLocation()) locations[p.getID()] <- p;
                }
                foreach (town in em.getSettlements()) if (live(town))
                {
                    if (town.getID() in towns) continue;
                    towns[town.getID()] <- true;
                    ++bySide[side(town)].Towns;
                    foreach (att in town.getAttachedLocations()) if (live(att)) posts[att.getID()] <- true;
                }
                foreach (h in F.hubs())
                {
                    local s=F.site(h);
                    if (!live(s)) continue;
                    local id=s.getID();
                    if (!(id in hubs))
                    {
                        hubs[id] <- true;
                        if (id in towns) ++sovereign;
                        else { ++liveHubs; ++bySide[side(s)].Hubs; }
                    }
                    foreach (a in h.Children) { local e=F.entity(a.ID); if (live(e)) posts[e.getID()] <- true; }
                }
                foreach (s in em.getLocations()) if (live(s)) locations[s.getID()] <- s;
                foreach (id,s in locations)
                {
                    if (id in towns || id in posts || id in hubs) continue;
                    local flags=s.getFlags();
                    if (flags.has("FH_Post") || flags.has("FH_ManagedFacility") || flags.has("IsPlayerBase")) continue;
                    if (s.isLocationType(types.Unique) || flags.has("IsContractLocation") || flags.has("IsQuestLocation")) continue;
                    if (!s.isLocationType(types.Lair)) continue;
                    local who=side(s);
                    ++lairs; ++bySide[who].Camps;
                    if (who=="orc_native") ++independent;
                    else if (F.isTribe(who)) ++stockCnt;
                    else ++nonHub;
                }
                T.logPair("world_total",{seed=seed,day=day,active=units.len(),enemy=hostile,friendly=friendly,
                    camps=lairs,major=stockCnt,minor=independent,nonOrc=nonHub,hubs=liveHubs,urban=sovereign,
                    tracked=F.D.Parties.len(),campsRec=("Front" in F.D?F.D.Front.Camps.len():0)});
                foreach (name,r in bySide)
                {
                    if (r.Parties+r.Camps+r.Hubs+r.Towns==0) continue;
                    T.logPair("world_faction",{seed=seed,day=day,side=name,parties=r.Parties,camps=r.Camps,hubs=r.Hubs,towns=r.Towns});
                }
                local pools={};
                foreach (h in F.hubs())
                {
                    local p0=F.Pools[h.Kind][0], p1=F.Pools[h.Kind].len()>1?F.Pools[h.Kind][1]:"";
                    pools[h.UID+"."+p0] <- h.Balance[p0];
                    if (p1!="") pools[h.UID+"."+p1] <- h.Balance[p1];
                }
                pools.seed <- seed; pools.day <- day;
                T.logPair("hub_stocks",pools);
            }
            local function avgLife10(table)
            {
                local sum=0, cnt=0;
                foreach (id,r in table) { sum+=(r.Last-r.First+1)*10; ++cnt; }
                return cnt>0 ? sum/cnt : 0;
            }
            local function survey(day)
            {
                local all={}, bosses=0, small=0, warbands=0, roamers=0, crusaders=0;
                foreach (fac in ::World.FactionManager.getFactions())
                {
                    if (fac==null || ::MSU.isNull(fac)) continue;
                    local ft=fac.getType(), orc=ft==::Const.FactionType.Orcs, minor=orc && F.tribeID(fac.getID())==null;
                    local holy=("PaleCrusaders" in ::Const.FactionType && ft==::Const.FactionType.PaleCrusaders);
                    if (minor) small+=F.activeCamps(fac);
                    else if (orc) bosses+=F.activeCamps(fac);
                    foreach (p in fac.getUnits())
                    {
                        if (p==null || ::MSU.isNull(p) || !p.isAlive() || !p.isParty() || p.getID() in all) continue;
                        local id=p.getID();
                        all[id] <- true;
                        if (holy) ++crusaders;
                        if (minor)
                        {
                            ++roamers;
                            if (!(id in nativeLife)) { nativeLife[id] <- {First=day,Last=day}; }
                            else { nativeLife[id].Last=day; }
                        }
                        else if (orc)
                        {
                            ++warbands;
                            if (!(id in majorLife)) { majorLife[id] <- {First=day,Last=day}; }
                            else { majorLife[id].Last=day; }
                        }
                    }
                }
                nn=all.len(); activeGroups=F.D.Parties.len();
                peak=::Math.max(peak,nn);
                peakCrusaders=::Math.max(peakCrusaders,crusaders);
                foreach (h in F.hubs())
                {
                    local p0=F.Pools[h.Kind][0], p1=F.Pools[h.Kind].len()>1?F.Pools[h.Kind][1]:"";
                    foreach (pk in [p0,p1])
                    {
                        if (pk=="") continue;
                        local k=h.UID+"."+pk, v=h.Balance[pk];
                        if (!(k in coreMin) || v<coreMin[k]) coreMin[k] <- v;
                    }
                }
                if (first || day!=lastDay && (day%10==1 || day==horizon))
                    T.logPair("orc_world",{seed=seed,day=day,major=bosses,minor=small,all=nn,peak=peak,
                        large=warbands,small=roamers,crusaders=crusaders,peakCrusaders=peakCrusaders,
                        seenMajor=majorLife.len(),seenSmall=nativeLife.len(),
                        majorLife10=avgLife10(majorLife),nativeLife10=avgLife10(nativeLife)});
                if (day!=lastDay && (day==21 || day==61 || day==101 || day==151 || day==202)) census(day,all);
                if (first) { c.eq(bosses,F.tribePlan().Total,"major camps at start"); first=false; }
            }
            local function restoreHooks()
            {
                afterFrame=null; onOrigTime=null; onFmTime=null; onPcUpdate=null; onBbUpdate=null;
                F.tick=origTick; F.archiveOrders=origArchive; F.newParty=origNewParty;
                F.deferredOrder=origDeferred; F.syncRoads=origSyncRoads;
                S.syncCrusaderAlliances=origPcSync; F.syncNorth=origBbSync;
            }
            local function finish()
            {
                restoreHooks();
                world.setPause(true);
                local keys=[];
                foreach (k,_ in perf) keys.push(k);
                keys.sort();
                foreach (k in keys) flush(k,perf[k]);

                // Log dispatch, deferred, and stock minimums summary.
                local sumSent={seed=seed}, sumDef={seed=seed};
                foreach (k,v in sentByHub) sumSent[k] <- v;
                foreach (k,v in deferByHub) sumDef[k] <- v;
                T.logPair("dispatch_sent",sumSent);
                T.logPair("dispatch_deferred",sumDef);
                coreMin.seed <- seed;
                T.logPair("core_stock_min",coreMin);

                local function getCnt(tbl,k) { return k in tbl ? tbl[k] : 0; }
                // D1: Black Monolith owned by valid Undead faction and actually dispatches parties.
                local uh=F.getHub("undead"), uSite=F.site(uh), uFac=uh!=null?::World.FactionManager.getFaction(uh.Owner):null;
                local undeadSent=getCnt(sentByHub,"undead.patrol")+getCnt(sentByHub,"undead.raid")+getCnt(sentByHub,"undead.expedition");
                c.ok(uh!=null && uh.Owner>0 && uFac!=null && uSite!=null && uSite.getFaction()==uh.Owner,"D1 undead hub bound to valid faction");
                c.ok(undeadSent>0,"D1 undead hub dispatched parties ("+undeadSent+")");

                // D2 & D3: Three orc tribes + barbarian hub actively dispatch patrols and raids/expeditions.
                local frontierBig=0;
                foreach (k in ["orc_bloodfang","orc_mirefang","orc_skullsplitter"])
                {
                    local sp=getCnt(sentByHub,k+".patrol");
                    c.ok(sp>0,"D2 "+k+" dispatched patrols ("+sp+")");
                    frontierBig+=getCnt(sentByHub,k+".raid")+getCnt(sentByHub,k+".expedition");
                }
                local barbSent=getCnt(sentByHub,"barbarian.patrol")+getCnt(sentByHub,"barbarian.raid")+getCnt(sentByHub,"barbarian.expedition");
                frontierBig+=getCnt(sentByHub,"barbarian.raid")+getCnt(sentByHub,"barbarian.expedition");
                c.ok(barbSent>0,"D3 barbarian hub dispatched parties ("+barbSent+")");
                c.ok(frontierBig>0,"D2/D3 frontier hubs dispatched raids/expeditions ("+frontierBig+")");

                // D4: PaleCrusaders no longer hard-capped at 1-2 patrols.
                c.ok(peakCrusaders>=3,"D4 PaleCrusaders peak active parties >= 3 ("+peakCrusaders+")");

                // P1-P4: Leak bounded, retry storm eliminated, onUpdate throttled, route cache preserved.
                local campsNow=("Front" in F.D && "Camps" in F.D.Front)?F.D.Front.Camps.len():0;
                c.ok(campsNow<120,"P1 Front.Camps pruned and bounded ("+campsNow+")");
                c.ok(maxDecadeOrcBudget<=60,"P2 max 10-day orc patrol budget_or_stock retries <= 60 ("+maxDecadeOrcBudget+")");
                if (pcCallsTotal>20) c.ok(pcSyncsTotal*5<pcCallsTotal,"P3 pale_crusader sync throttled ("+pcSyncsTotal+"/"+pcCallsTotal+")");
                if (bbCallsTotal>20) c.ok(bbSyncsTotal*5<bbCallsTotal,"P3 barbarian syncNorth throttled ("+bbSyncsTotal+"/"+bbCallsTotal+")");
                c.ok(routeClears<=2,"P4 route cache not wiped every 10 days ("+routeClears+")");

                c.ok(lastDay>=horizon,"completed 202-day interval");
                foreach (h in F.hubs()) c.ok(F.reconcile(h),"ledger balance "+h.UID);

                T.logPair("probe_summary",{
                    seed=seed, peak=peak, peakCrusaders=peakCrusaders, undeadSent=undeadSent,
                    frontierBig=frontierBig, campsEnd=campsNow, maxDecadeOrcBudget=maxDecadeOrcBudget,
                    routeClears=routeClears, pcSyncs=pcSyncsTotal, pcCalls=pcCallsTotal,
                    bbSyncs=bbSyncsTotal, bbCalls=bbCallsTotal,
                    majorLife10=avgLife10(majorLife), nativeLife10=avgLife10(nativeLife)
                });
                T.finishCase(1785+T.PlanIndex,"test_178p_perf_dispatch_"+seed,c);
                done();
            }
            local function speed(next)
            {
                world.setAutoPause(false);
                world.quicker_setWorldSpeed(next*1.0);
                targetSpeed=next;
                prev=0.0;
            }
            afterFrame=function(ws)
            {
                try
                {
                    local now=::Time.getRealTimeF(), tm=::World.getTime(), day=tm.Days;
                    curKey=bucketFor(day,targetSpeed);
                    if (ws.m.CombatProperties!=null || ws.m.IsGameOver) throw "battle or game over on day "+day;
                    if (ws.isPaused() || ::World.getSpeedMult()<=0)
                    {
                        prev=0.0;
                        if (pausedSince<0.0) pausedSince=now;
                        if (now-pausedSince>40) throw "modal timeout day "+day;
                        local ev=::World.Events.m.ActiveEvent;
                        if (ev!=null && ev.m.ActiveScreen!=null && !ws.m.EventScreen.isAnimating() && ws.m.EventScreen.isVisible())
                        {
                            local a=ev.m.ActiveScreen.Options;
                            if (a.len()>0) { ++events; ::World.Events.processInput(ev.getID().find("event.fr_")==0?a.len()-1:0); }
                        }
                        if (ev==null && "DialogScreen" in ::getroottable() && ::DialogScreen!=null && ::DialogScreen.isVisible() && !::DialogScreen.isAnimating())
                        { ++events; ws.m.MenuStack.pop(true); }
                        else if (ev==null && ws.m.CombatDialog.isVisible() && !ws.m.CombatDialog.isAnimating())
                        { ++events; ws.combat_dialog_module_onCancelPressed(); }
                        else if (ev==null && ws.m.WorldEventPopupScreen.isVisible() && !ws.m.WorldEventPopupScreen.isAnimating())
                        { ++events; ws.m.MenuStack.pop(); }
                        else if (ev==null && ws.m.EventScreen.isVisible() && !ws.m.EventScreen.isAnimating())
                        { ++events; ws.m.EventScreen.onButtonPressed(0); }
                        else if (ev==null && ws.m.MenuStack.hasBacksteps() && now-pausedSince>2 && ws.m.MenuStack.isAllowingCancel())
                        { ++events; ws.m.MenuStack.pop(); }
                        if (now-pausedSince>3 && ws.m.MenuStack.hasBacksteps() && ev==null && !recovered)
                        {
                            recovered=true;
                            if (ws.m.CombatProperties==null && !ws.m.IsGameOver) { ++closed; ws.m.MenuStack.pop(true); }
                        }
                        if (!ws.m.MenuStack.hasBacksteps() && ::World.Events.m.ActiveEvent==null) speed(targetSpeed);
                        return;
                    }
                    pausedSince=-1.0; recovered=false;
                    local change=day!=lastDay, hour=24*day+tm.Hours;
                    if (day>=3 && prev>0.0 && now>prev) measure(curKey,now-prev,change);
                    prev=now;
                    if (sampleAt>0.0 && now>=sampleAt) { sampleAt=-1.0; speed(16); }
                    if (lastStamp!=hour)
                    {
                        lastStamp=hour;
                        if (hour%6==0 || change) survey(day);
                    }
                    if (!change) return;
                    if (day%10==0)
                    {
                        if (decadeOrcBudget>maxDecadeOrcBudget) maxDecadeOrcBudget=decadeOrcBudget;
                        decadeOrcBudget=0;
                    }
                    lastDay=day;
                    if (w.getFood()<60)
                        for (local i=0;i<7 && stock.hasEmptySlot();++i) stock.add(::new("scripts/items/supplies/ground_grains_item"));
                    if (w.getMoney()<10000) w.addMoney(50000);
                    if (S.isActive() && S.get("Reserve")<10) S.changeReserve(35);
                    if (day==12 || day==62 || day==125 || day==175) { sampleAt=now+20.0; speed(3); }
                    if (day>=horizon) finish();
                }
                catch (err) { c.ok(false,"world clock "+err); finish(); }
            };
            survey(::World.getTime().Days);
            if (S.isActive() && ::World.Events.m.ActiveEvent==null && ::World.Events.fire("event.pale_sovereign_intro",false)) S.set("IntroPending",0);
        }
    });
    T.Plans=[];
    foreach (seed in seeds)
        T.Plans.push({Kind="world",Groups=["g178p"],Scenario="scenario.pale_sovereign",Seed=seed,Affixes=false});
},::Hooks.QueueBucket.VeryLate);
