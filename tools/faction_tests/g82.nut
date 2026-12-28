// Isolated new campaigns only. No player settings, production assets, saves or simulation time jumps.
local mod=::Hooks.register("z_tmp_cavalry_test_g82","1.0.0","Moving party pressure test");
local afterFrame=null;
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
    q.onUpdate = @(__original) function()
    {
        local r=__original();
        if (afterFrame!=null) afterFrame(this);
        return r;
    };
});
mod.queue([">mod_msu",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest,S=::PaleSovereign,F=S.FH;
    local features=true, scenario="scenario.pale_sovereign";
    local normalize=F.normalize;
    F.normalize=function(raw,pale)
    {
        local r=normalize.call(this,raw,pale);
        if (!features) foreach (k in this.Switches) r[k]=false;
        return r;
    };
    T.registerGroup(mod,"g82",{
        Title="World performance",Kind="world",Scenario=scenario,Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local c=T.newChecker(), w=::World.Assets, player=world.getPlayer(), start=::World.getTime().Days;
            local stock=w.getStash(), lastDay=0, prev=0.0;
            local targetSpeed=16,pausedSince=-1.0,recovered=false,closed=0;
            local events=0, limit=0, top=0, samples=0, total=0, stalls=0;
            local nn=0, owned=0, nearCount=0, surveys=0, activeGroups=0, delayed=0;
            local hourTrack={}, contact={}, reached=0, recent=0, peakAge=0, returned=0;
            local observed={}, packs=0, brood=0;
            local perf={}, elapsed=0, topWorld=0, calls=0, nowClock="clock" in ::getroottable();
            local orig=F.tick, enabled=F.Enabled;
            c.ok(features==enabled,"switches before map");
            player.setAttackableByAI(false);
            w.addMoney(100000);
            if (S.isActive()) S.changeReserve(40);
            if (nowClock)
            {
                F.tick=function()
                {
                    local t=::clock();
                    local value=orig.call(this);
                    local dt=(::clock()-t)*1000000.0;
                    elapsed+=dt; ++calls; topWorld=::Math.max(topWorld,dt.tointeger());
                    return value;
                };
            }
            local function measure(key,dt,boundary)
            {
                if (!(key in perf)) perf[key] <- { Frames=0,Duration=0.0,Max=0.0,Spikes=0,Long=0,Dates=0,DateMax=0.0,Hist=array(502,0),Units=0,Groups=0,MaxUnits=0 };
                local r=perf[key],ms=dt*1000.0;
                ++r.Frames;
                r.Duration+=ms; r.Units+=nn;r.Groups+=activeGroups;r.MaxUnits=::Math.max(nn,r.MaxUnits);
                if (ms>r.Max) r.Max=ms;
                if (ms>33.333) ++r.Spikes;
                if (ms>50.0) ++r.Long;
                if (boundary) { ++r.Dates; if (ms>r.DateMax) r.DateMax=ms; }
                ++r.Hist[::Math.min(501,::Math.floor(ms+0.5).tointeger())];
            }
            local function percentile(r,p)
            {
                local seen=0;
                foreach (i,n in r.Hist) { seen+=n;if (seen*100>=p*r.Frames) return i; }
                return 501;
            }
            local function flush(key,r)
            {
                if (r.Frames<=0) return;
                T.logPair("clock_"+key,{ n=r.Frames,meanUs=(r.Duration*1000.0/r.Frames).tointeger(),p50=percentile(r,50),p95=percentile(r,95),
                    p99=percentile(r,99),peak=r.Max.tointeger(),frames33=r.Spikes,frames50=r.Long,dates=r.Dates,datePeak=r.DateMax.tointeger(),
                    parties=r.Units/r.Frames,peakParties=r.MaxUnits,tracked10=r.Groups*10/r.Frames,updates=calls,taskUs=calls>0?(elapsed/calls).tointeger():-1,topUs=topWorld });
            }
            local function takeCount(day)
            {
                local units={}, num=0, nearby=0, ownedNow=0, edge={},pt=player.getTile();
                foreach (fac in ::World.FactionManager.getFactions())
                {
                    if (fac==null || ::MSU.isNull(fac)) continue;
                    foreach (p in fac.getUnits())
                    {
                        if (p==null || ::MSU.isNull(p) || !p.isAlive() || p.getID() in units || !p.isParty()) continue;
                        local id=p.getID();
                        units[id] <- true;
                        ++num;
                        if (!(id in observed) && p.getFlags().has("PaleHabitat"))
                        {
                            observed[id] <- true;
                            ++packs;
                            if (p.getFlags().get("PaleHabitat")=="marsh_brood") ++brood;
                        }
                        if (p.getFlags().has("FH_Group")) ++ownedNow;
                        local dist=pt.getDistanceTo(p.getTile());
                        if (dist>9 || p.isAlliedWithPlayer()) continue;
                        ++nearby;
                        if (dist>3) continue;
                        edge[id] <- true;
                        if (!(id in contact)) ++recent;
                    }
                }
                contact=edge;
                nn=num;
                activeGroups=enabled?F.D.Parties.len():0;
                total+=num; ++samples; ++surveys; owned+=ownedNow; nearCount+=nearby;
                top=::Math.max(top,num); limit=::Math.max(limit,activeGroups);
            }
            local testGroups=[], levels=[0,45,95,165,0], phase=-1,settle=0.0,begin=0.0;
            local lastClock="", homes=F.hubs("north"), targets=F.hubs("south");
            local function nextLevel()
            {
                ++phase;
                if (phase>=levels.len())
                {
                    afterFrame=null;
                    F.tick=orig;
                    world.setPause(true);

                    c.eq(testGroups.len(),0,"all probe groups retired");
                    c.eq(perf.len(),levels.len(),"all phases");
                    foreach (h in F.hubs()) c.ok(F.reconcile(h),"ledger "+h.UID);
                    T.finishCase(820,"test_820_concurrent_moving_columns",c);
                    done();
                    return;
                }
                local goal=levels[phase];
                while (testGroups.len()>goal) F.endParty(testGroups.pop());
                while (testGroups.len()<goal)
                {
                    local i=testGroups.len(),h=i%2==0?homes[(i/2)%homes.len()]:targets[(i/2)%targets.len()];
                    local q=i%2==0?targets[(i/6)%targets.len()]:homes[(i/6)%homes.len()];
                    local g=F.newParty(h,F.site(h),F.site(q),"supply","压力测试行军队",F.makeFoot(h,10));
                    if (g==null) throw "failed to start column "+i;
                    local p=F.entity(g.ID);
                    p.setAttackable(false); p.setAttackableByAI(false);
                    g.Native <- true;
                    // Distribute columns along the actual route instead of stacking them at town gates.
                    local nav=::World.getNavigator(), path=nav.findPath(p.getTile(),F.site(q).getTile(),nav.createSettings(),0);
                    if (!path.isEmpty())
                    {
                        local offset=(i*23)%::Math.max(1,(path.getSize()*2/3).tointeger());
                        for (local j=0;j<offset && !path.isEmpty();++j) path.pop();
                        if (!path.isEmpty()) p.setPos(::World.tileToWorld(path.getCurrent()));
                    }
                    testGroups.push(g);
                }
                targetSpeed=3;
                world.setAutoPause(false);
                world.quicker_setWorldSpeed(3.0);
                takeCount(::World.getTime().Days);
                elapsed=0;topWorld=0;calls=0;
                prev=0.0; settle=::Time.getRealTimeF()+2.0;begin=0.0;
                lastClock="stress_"+phase+"_plus"+goal;
                T.logPair("pressure_start",{index=phase,live=nn,extra=goal,tracked=activeGroups});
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
                    local now=::Time.getRealTimeF(),tm=::World.getTime(),day=tm.Days;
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
                            if (a.len()>0)
                            {
                                ++events;
                                ::World.Events.processInput(ev.getID().find("event.fr_")==0?a.len()-1:0);
                            }
                        }
                        if (ev==null && "DialogScreen" in ::getroottable() && ::DialogScreen!=null && ::DialogScreen.isVisible() && !::DialogScreen.isAnimating())
                        {
                            ++events;
                            ws.m.MenuStack.pop(true);
                        }
                        else if (ev==null && ws.m.CombatDialog.isVisible() && !ws.m.CombatDialog.isAnimating())
                        {
                            ++events;
                            ws.combat_dialog_module_onCancelPressed();
                        }
                        else if (ev==null && ws.m.WorldEventPopupScreen.isVisible() && !ws.m.WorldEventPopupScreen.isAnimating())
                        {
                            ++events;
                            ws.m.MenuStack.pop();
                        }
                        else if (ev==null && ws.m.EventScreen.isVisible() && !ws.m.EventScreen.isAnimating())
                        {
                            ++events;
                            ws.m.EventScreen.onButtonPressed(0);
                        }
                        else if (ev==null && ws.m.MenuStack.hasBacksteps() && now-pausedSince>2 && ws.m.MenuStack.isAllowingCancel())
                        {
                            ++events;
                            ws.m.MenuStack.pop();
                        }
                        if (now-pausedSince>3 && ws.m.MenuStack.hasBacksteps() && ev==null && !recovered)
                        {
                            recovered=true;
                            local open="";
                            foreach (k,m in ws.m)
                                if ((k.find("Screen")!=null || k.find("Dialog")!=null) && m!=null) try { if (m.isVisible()) open+=k+","; } catch(ignore) {}
                            T.logPair("clock_modal",{day=day,stack=ws.m.MenuStack.hasBacksteps()?1:0,panels=open==""?"global":open,cancel=ws.m.MenuStack.isAllowingCancel()?1:0});
                            // Close only test-campaign global announcements without an active event.
                            if (ws.m.CombatProperties==null && !ws.m.IsGameOver)
                            {
                                ++closed;
                                ws.m.MenuStack.pop(true);
                            }
                        }
                        if (!ws.m.MenuStack.hasBacksteps() && ::World.Events.m.ActiveEvent==null) speed(targetSpeed);
                        return;
                    }
                    pausedSince=-1.0;
                    recovered=false;
                    if (phase<0) {if (day>=9) nextLevel();return;}
                    if (now<settle) return;
                    if (begin==0.0) {begin=now; takeCount(day);}
                    if (now-prev>0.0 && prev>0.0) measure(lastClock,now-prev,lastDay!=day);
                    prev=now;lastDay=day;
                    if (now-begin>=14)
                    {
                        local moving=0;
                        foreach(g in testGroups)
                        {
                            local p=F.entity(g.ID);
                            if (p!=null && p.getController().hasOrders()) ++moving;
                        }
                        takeCount(day);
                        T.logPair("pressure_end",{index=phase,live=nn,extra=testGroups.len(),travel=moving});
                        c.ok(perf[lastClock].Frames>100 && moving>=testGroups.len()/2,"moving population");
                        flush(lastClock,perf[lastClock]);
                        nextLevel();
                    }
                }
                catch (err)
                {
                    afterFrame=null;
                    F.tick=orig;
                    c.ok(false,"pressure "+err);
                    T.finishCase(820,"test_820_concurrent_moving_columns",c);
                    done();
                }
            };
            if (S.isActive() && ::World.Events.m.ActiveEvent==null && ::World.Events.fire("event.pale_sovereign_intro",false)) S.set("IntroPending",0);
        }
    });
},::Hooks.QueueBucket.VeryLate);
