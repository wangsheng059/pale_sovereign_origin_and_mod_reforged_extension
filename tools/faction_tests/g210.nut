local mod = ::Hooks.register("z_tmp_cavalry_test_g210", "1.0.0", "Player assault on an occupied citadel");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.hook("scripts/states/tactical_state",function(q)
{
    q.tactical_combat_result_screen_onLeavePressed = @(__original) function()
    {
        local ts=this;
        ::Time.scheduleEvent(::TimeUnit.Real,1800,function(_){ __original.call(ts); },null);
    };
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    // Native victory events depend on event_manager.update after the return to the world.
    local install=T.installSuiteRunner;
    T.installSuiteRunner=function(m,cfg) { cfg.SuppressAutoEvents <- false; install.call(this,m,cfg); };
    T.registerGroup(mod,"g210",{
        Title="Player assault on an occupied citadel", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, h=F.hubs("north")[0], site=F.site(h), b=h, epoch=h.Epoch, w=::World.Assets;
            local player=world.getPlayer(), ev=null, req=null, battle=null, before=w.getMoralReputation();
            D.Day=160;
            world.setPause(true);
            // A real order takes the citadel first. Its survivors are the garrison under test.
            local thief=F.hubs("north")[1], fa=::World.FactionManager.getFaction(thief.Original), fb=::World.FactionManager.getFaction(h.Original), stay=0;
            foreach (pair in [[fa,h.Original],[fb,thief.Original]]) { local i=pair[0].m.Allies.find(pair[1]); if (i!=null) pair[0].m.Allies.remove(i); }
            if (!("Epoch" in D.Crises)) D.Crises.Epoch <- 1;
            D.Crises.Live <- "noble";F.crisisTick=function() {};
            foreach (k,v in thief.Cap) F.credit(thief,k,v,"Delivered",false);
            thief.LastMobilized=-30;thief.LastTotal=-30;
            local plan=F.buildOperation(thief,"expedition",site,null,true);
            D.Day=plan.Day;
            local g=F.launchPlan(plan);
            foreach (i,u in h.Roster) { u.HP=1; if (i>3 && !u.Boss) u.Alive=false; }
            F.entity(g.ID).setPos(site.getPos());
            F.assaultTarget(thief,g,F.entity(g.ID),h);
            if (!F.occupied(h)) {T.fail(2100,"capture","not occupied");done();return;}
            stay=F.guardCount(h);epoch=h.Epoch;before=w.getMoralReputation();
            local band=h.Occupiers.map(@(u) u.UID);
            site.setDiscovered(true);
            player.setPos(site.getPos());
            ::World.getCamera().setPos(site.getPos());
            local function start()
            {
                if (!C.openSite(site,false)) return false;
                ev=::World.Events.m.ActiveEvent;
                req=ev.m.Request;
                if (req==null) return false;
                local attempts=0, check=null;
                check=function(_)
                {
                    ++attempts;
                    local dialog=world.m.EventScreen;
                    if (dialog.isVisible() && !dialog.isAnimating())
                    {
                        dialog.onButtonPressed(0);
                        return;
                    }
                    if (attempts>=90) { T.fail(2100,"dialog","not visible");done();return; }
                    ::Time.scheduleEvent(::TimeUnit.Real,120,check,null);
                };
                ::Time.scheduleEvent(::TimeUnit.Real,580,check,null);
                return true;
            }
            if (b==null) {T.fail(2100,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                local whenPlayer=null, tries=0;
                whenPlayer=function(_)
                {
                    local a=::Tactical.TurnSequenceBar.getActiveEntity();
                    if (++tries<100 && (a==null || !a.isAlliedWithPlayer()))
                    {
                        ::Time.scheduleEvent(::TimeUnit.Real,160,whenPlayer,null);
                        return;
                    }
                    ::Time.scheduleEvent(::TimeUnit.Real,650,function(tag)
                    {
                T.caseRun(2101,"occupied_enter",function(c)
                {
                    battle=F.Active;
                    c.ok(battle!=null && battle.Started && battle.Hub==h.UID && ("PlanA" in battle && battle.PlanA)==(stay>32),"castle battle");
                    c.eq(battle.Kind,"assault","type");
                    c.eq(battle.Enlisted.len(),stay,"only the occupiers");
                    foreach (uid,_ in battle.Enlisted) c.ok(band.find(uid)!=null,"known soldier");
                    c.eq(battle.Outcomes.len(),::Math.min(32,stay),"first wave");
                    c.ok(C.Battle==req && req.State=="active","committed");
                    c.eq(w.getMoralReputation(),before-5,"single war cost");
                    foreach (uid,row in battle.Outcomes)
                    {
                        local a=battle.Actors[uid].get();
                        c.ok(a!=null && a.isPlacedOnMap() && !a.isAlliedWithPlayer(),"hostile on the map");
                        c.eq(row.Source,thief.UID,"captor's soldier");
                    }
                    T.logPair("occupied_assault",{garrison=stay,first=battle.Outcomes.len()});
                });
                ::Time.scheduleEvent(::TimeUnit.Real,1050,function(more){ T.finishCombatAndContinue(ts); },null);
                    },null);
                };
                whenPlayer(null);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,1400,function(_)
                {
                    T.caseRun(2102,"occupied_return",function(c)
                    {
                        c.ok(F.Active==null && battle.Exchanged && battle.Completed,"reconciled");
                        c.ok(battle.UID in D.History,"ledger");
                        local receipt=D.History[battle.UID];
                        c.ok(receipt.Valid && receipt.Outcome=="victory","victory "+receipt.Outcome);
                        c.eq(receipt.Dead.len(),stay,"casualties");
                        c.eq(receipt.Absent.len(),0,"all appeared");
                        c.ok(C.Battle==null && req.State=="closed" && req.Receipt==receipt && receipt.Captured,"event capture");
                        c.ok(C.isOwnedByPlayer(site) && h.Frozen && h.Owner!=h.Original && h.Epoch==epoch+1,"capital");
                        c.ok(!F.occupied(h) && !("Retake" in h) && !("Occupiers" in h) && h.Reconquest==0,"counter-attack cancelled");
                        c.eq(h.Epoch,epoch+1,"single transfer");
                        c.ok(F.reconcile(h) && F.reconcile(thief),"ledgers");
                    });
                    done();
                },null);
            };
            if (!(start())) {T.fail(2100,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
