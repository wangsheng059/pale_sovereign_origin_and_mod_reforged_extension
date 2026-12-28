// Isolated new campaigns only. No player settings, production assets, saves or simulation time jumps.
local mod=::Hooks.register("z_tmp_cavalry_test_g68","1.0.0","World-clock scaling survey");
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
    local features=true, horizon=202, scenario="scenario.pale_sovereign";
    local normalize=F.normalize;
    F.normalize=function(raw,pale)
    {
        local r=normalize.call(this,raw,pale);
        if (!features) foreach (k in this.Switches) r[k]=false;
        return r;
    };
    T.registerGroup(mod,"g68",{
        Title="World performance",Kind="world",Scenario=scenario,Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            local c=T.newChecker(), w=::World.Assets, player=world.getPlayer(), start=::World.getTime().Days;
            local stock=w.getStash(), lastDay=0, prev=0.0, lastStamp=-1, phase=0, remaining=0.0;
            local nextProbe=0, probes=[25,105,155,195], targetSpeed=16, pausedSince=-1.0, recovered=false;
            local events=0, closed=0, limit=0, top=0, samples=0, total=0, stalls=0;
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
            local function recordRoster(o,kind,day,fac)
            {
                local roster=o.getTroops();
                if (roster==null || roster.len()==0) return;
                local all={}, strength=0, champs=0;
                foreach (u in roster)
                {
                    local key="Script" in u && u.Script!=null?::split(u.Script,"/").top():"unknown";
                    if ("FH_Profile" in u && u.FH_Profile!=null && u.FH_Profile.Mount!="") key+="@"+u.FH_Profile.Mount;
                    if ("Variant" in u && u.Variant!=null && u.Variant>0) ++champs;
                    all[key] <- (key in all ? all[key] : 0)+1;
                    if ("Strength" in u && u.Strength!=null) strength+=u.Strength;
                }
                local tags="";
                foreach (key,n in all) tags+=key+":"+n+",";
                T.logPair("formation",{day=day,fac=fac,mode=kind,id=o.getID(),n=roster.len(),power=strength,champ=champs,roster=tags});
            }
            local function recordFront(day)
            {
                local seen={}, names={};
                foreach (k,v in ::Const.FactionType) if (typeof v=="integer" && k!="COUNT") names[v] <- k;
                foreach (f in ::World.FactionManager.getFactions())
                {
                    if (f==null || ::MSU.isNull(f)) continue;
                    local ft=f.getType(), name=ft in names?names[ft]:"other";
                    foreach (o in f.getUnits())
                    {
                        if (o==null || ::MSU.isNull(o) || !o.isAlive() || !o.isParty() || o.getID() in seen) continue;
                        seen[o.getID()] <- true;
                        local flags=o.getFlags();
                        recordRoster(o,flags.has("FH_FieldHome")?"band":flags.has("FH_Group")?"ordered":o.isAlliedWithPlayer()?"friendly":"field",day,name);
                    }
                }
                foreach (o in ::World.EntityManager.getLocations())
                {
                    if (o==null || ::MSU.isNull(o) || !o.isAlive() || !S.Difficulty.isEligibleScalingCamp(o)) continue;
                    local f=::World.FactionManager.getFaction(o.getFaction());
                    if (f==null || ::MSU.isNull(f)) continue;
                    local ft=f.getType();
                    recordRoster(o,"camp",day,ft in names?names[ft]:"other");
                }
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
            local function movement(hour)
            {
                if (!enabled) return;
                foreach (uid,g in F.D.Parties)
                {
                    if ("Native" in g) continue;
                    local p=F.entity(g.ID);
                    if (p==null) continue;
                    local tile=p.getTile(), dest=F.entity(g.Destination);
                    if (!(uid in hourTrack)) hourTrack[uid] <- { Start=hour, Pos=tile.ID, Last=hour, Cargo=g.Cargo, Pending=false, End=g.Ends,
                        ETA="Trip" in g?g.Trip.Hours:-1, Kind=g.Kind, Paved="Trip" in g?g.Trip.Paved:0 };
                    local r=hourTrack[uid];
                    if (tile.ID!=r.Pos) {r.Last=hour;r.Pos=tile.ID;}
                    if (hour-r.Last>=120 && !r.Pending)
                    {
                        r.Pending=true;++delayed;
                        if (!p.isInCombat() && g.State=="outbound" && dest!=null && tile.getDistanceTo(dest.getTile())>1) ++stalls;
                    }
                    if (hour-r.Start>peakAge) peakAge=hour-r.Start;
                }
                foreach (uid,r in clone hourTrack)
                {
                    if (uid in F.D.Parties) continue;
                    if (r.Cargo!="" && r.Cargo in F.D.Shipments)
                    {
                        local s=F.D.Shipments[r.Cargo];
                        if (s.State=="delivered") ++reached;
                        if (s.State=="returned") ++returned;
                        T.logPair("clock_route",{ id=uid, depart=r.Start, hours=hour-r.Start, outcome=s.State, blocked=r.Pending?1:0,
                            eta=r.ETA, kind=r.Kind, paved=r.Paved });
                    }
                    delete hourTrack[uid];
                }
            }
            local function finish()
            {
                afterFrame=null;
                F.tick=orig;
                world.setPause(true);
                foreach (key,r in perf) flush(key,r);
                c.ok(lastDay>=horizon,"campaign duration");
                c.ok(surveys>=horizon-2 && top>0,"daily counts");
                if (enabled) foreach (h in F.hubs()) c.ok(F.reconcile(h),"ledger "+h.UID);
                T.logPair("clock_result",{ day=lastDay, enabled=enabled?1:0, peak=top,tracked=limit, delayed=delayed, stalled=stalls,
                    oldest=peakAge,arrived=reached,returned=returned,events=events,closed=closed,clock=nowClock?1:0,habitat=packs,marsh=brood });
                T.finishCase(680,"test_680_real_world_frame_times",c);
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
                    local now=::Time.getRealTimeF(),tm=::World.getTime(),day=tm.Days,hour=day*24+tm.Hours;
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
                    local change=day!=lastDay;
                    if (prev>0.0 && now>prev)
                    {
                        local rung=phase>0?"sample"+probes[nextProbe]:(day<=30?"d01":day<=100?"d31":day<=150?"d101":"d151");
                        measure(rung+"_s"+targetSpeed,now-prev,change);
                    }
                    prev=now;
                    if (phase>0 && now>=remaining)
                    {
                        if (phase==1) {phase=2;remaining=now+10.0;speed(3);}
                        else {phase=0; ++nextProbe;speed(16);}
                    }
                    if (hour!=lastStamp)
                    {
                        lastStamp=hour;
                        movement(hour);
                        if (hour%6==0 || change) takeCount(day);
                    }
                    if (!change) return;
                    lastDay=day;
                    if (day==100 || day==125 || day==150)
                    {
                        try { recordFront(day); } catch(err) { T.logPair("formation_failed",{day=day,message=err}); }
                        prev=0.0;
                    }
                    if (w.getFood()<60)
                        for (local i=0;i<7 && stock.hasEmptySlot();++i) stock.add(::new("scripts/items/supplies/ground_grains_item"));
                    if (w.getMoney()<10000) w.addMoney(50000);
                    if (S.isActive() && S.get("Reserve")<10) S.changeReserve(35);
                    if (phase==0 && nextProbe<probes.len() && day>=probes[nextProbe])
                    {
                        phase=1;remaining=now+10.0;speed(1);
                    }
                    if (day%10==1 || day==horizon)
                    {
                        T.logPair("clock_days",{ day=day, active=nn,peak=top, tracked=activeGroups, avg=total/::Math.max(1,samples),
                            hostile10=nearCount*10/::Math.max(1,samples), near3=recent, field10=owned*10/::Math.max(1,samples), pending=hourTrack.len(), probes=samples });
                        total=0;nearCount=0;recent=0;owned=0;samples=0;
                        if (enabled) foreach (h in F.hubs()) if (!F.reconcile(h)) throw "ledger "+h.UID;
                    }
                    if (day>=horizon) finish();
                }
                catch (err) { c.ok(false,"world clock "+err); finish(); }
            };
            if (S.isActive() && ::World.Events.m.ActiveEvent==null && ::World.Events.fire("event.pale_sovereign_intro",false)) S.set("IntroPending",0);
        }
    });
},::Hooks.QueueBucket.VeryLate);
