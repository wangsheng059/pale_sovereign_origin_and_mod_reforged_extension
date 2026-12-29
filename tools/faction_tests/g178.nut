// Paired world-speed samples, using actual game updates and no spawned test parties.
local mod=::Hooks.register("z_tmp_cavalry_test_g178","1.0.0","Orc population and frame timing");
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
    local seeds=["CAVTESTG15","VFRONT1008","VFRONT1025"];
    local startGroup=T.logGroupStart, endGroup=T.logGroupDone;
    T.logGroupStart=function(id,title) {if (!this.PlanIndex) startGroup.call(this,id,title);};
    T.logGroupDone=function(id)
    {
        if (this.Failed>0) this.Plans.resize(this.PlanIndex+1);
        if (this.PlanIndex+1==this.Plans.len()) endGroup.call(this,id);
    };
    T.registerGroup(mod,"g178",{
        Title="Orc population",Kind="world",Affixes=false,
        OnWorld=function(world,done)
        {
            local c=T.newChecker(), w=::World.Assets, player=world.getPlayer(), seed=seeds[T.PlanIndex];
            local stock=w.getStash(), lastDay=0, prev=0.0, lastStamp=-1, sampleAt=0.0;
            local nn=0,activeGroups=0,events=0,closed=0,peak=0,native={},big={},first=true;
            local targetSpeed=16,pausedSince=-1.0,recovered=false;
            local horizon=21;
            local perf={}, elapsed=0, topWorld=0, calls=0, nowClock="clock" in ::getroottable();
            local orig=F.tick, enabled=F.Enabled;
            c.ok(enabled && F.on("OrcHub"),"tribes active");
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
                T.logPair("clock_"+key,{ seed=seed,ms=r.Duration.tointeger(),n=r.Frames,meanUs=(r.Duration*1000.0/r.Frames).tointeger(),p50=percentile(r,50),p95=percentile(r,95),
                    p99=percentile(r,99),peak=r.Max.tointeger(),frames33=r.Spikes,frames50=r.Long,dates=r.Dates,datePeak=r.DateMax.tointeger(),
                    parties=r.Units/r.Frames,peakParties=r.MaxUnits,tracked10=r.Groups*10/r.Frames,updates=calls,taskUs=calls>0?(elapsed/calls).tointeger():-1,topUs=topWorld });
            }
            local function survey(day)
            {
                local all={}, bosses=0,small=0,warbands=0,roamers=0;
                foreach (fac in ::World.FactionManager.getFactions())
                {
                    if (fac==null || ::MSU.isNull(fac)) continue;
                    local orc=fac.getType()==::Const.FactionType.Orcs, minor=orc && F.tribeID(fac.getID())==null;
                    if (minor) small+=F.activeCamps(fac);
                    else if (orc) bosses+=F.activeCamps(fac);
                    foreach(p in fac.getUnits())
                    {
                        if (p==null || ::MSU.isNull(p) || !p.isAlive() || !p.isParty() || p.getID() in all) continue;
                        local id=p.getID();
                        all[id] <- true;
                        if (minor) {++roamers; native[id] <- true;}
                        else if (orc) {++warbands; big[id] <- true;}
                    }
                }
                nn=all.len();activeGroups=F.D.Parties.len();peak=::Math.max(peak,nn);
                if (day%4==1 || first || day==horizon)
                    T.logPair("orc_world",{seed=seed,day=day,major=bosses,minor=small,all=nn,peak=peak,large=warbands,small=roamers,seenMajor=big.len(),seenSmall=native.len()});
                if (first) {c.eq(bosses,F.tribePlan().Total,"major camps at start"); first=false;}
            }
            local function finish()
            {
                afterFrame=null;F.tick=orig;world.setPause(true);
                foreach (k,r in perf) { flush(k,r);c.ok(r.Frames>100,"sample "+k); }
                c.eq(perf.len(),2,"both speeds");
                c.ok(lastDay>=horizon,"completed interval");
                foreach (h in F.hubs()) c.ok(F.reconcile(h),"balance "+h.UID);
                T.finishCase(1780+T.PlanIndex,"test_178_world_"+seed,c);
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
                    local change=day!=lastDay, hour=24*day+tm.Hours;
                    if (day>=3 && prev>0.0 && now>prev) measure("s"+targetSpeed,now-prev,change);
                    prev=now;
                    if (sampleAt>0.0 && now>=sampleAt) { sampleAt=-1.0; speed(16); }
                    if (lastStamp!=hour)
                    {
                        lastStamp=hour;
                        if (hour%6==0 || change) survey(day);
                    }
                    if (!change) return;
                    lastDay=day;
                    if (w.getFood()<60)
                        for (local i=0;i<7 && stock.hasEmptySlot();++i) stock.add(::new("scripts/items/supplies/ground_grains_item"));
                    if (w.getMoney()<10000) w.addMoney(50000);
                    if (S.isActive() && S.get("Reserve")<10) S.changeReserve(35);
                    if (day==12) { sampleAt=now+20.0;speed(3); }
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
        T.Plans.push({Kind="world",Groups=["g178"],Scenario="scenario.pale_sovereign",Seed=seed,Affixes=false});
},::Hooks.QueueBucket.VeryLate);
