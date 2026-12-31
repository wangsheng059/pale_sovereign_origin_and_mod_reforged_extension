local mod = ::Hooks.register("z_tmp_cavalry_test_g83", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g83",{
        Title="Faction world 83", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, h=F.hubs("north")[0], site=F.site(h), b=h, epoch=h.Epoch, w=::World.Assets;
            local player=world.getPlayer(), ev=null, req=null, battle=null, before=w.getMoralReputation();
            D.Day=160;
            world.setPause(true);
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
                    if (attempts>=90) { T.fail(830,"dialog","not visible");done();return; }
                    ::Time.scheduleEvent(::TimeUnit.Real,120,check,null);
                };
                ::Time.scheduleEvent(::TimeUnit.Real,580,check,null);
                return true;
            }
            if (b==null) {T.fail(830,"creation","empty");done();return;}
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
                T.caseRun(831,"test_831_enter",function(c)
                {
                    battle=F.Active;
                    c.ok(battle!=null && battle.Started && battle.Hub==h.UID && battle.PlanA,"wave battle");
                    c.eq(battle.Kind,"assault","type");
                    c.eq(battle.Enlisted.len(),36,"enlisted");
                    c.eq(battle.Outcomes.len(),36,"all defenders at deployment");
                    c.eq(battle.PendingWaves.len(),0,"no pending garrison");
                    c.ok(C.Battle==req && req.State=="active","committed");
                    c.eq(w.getMoralReputation(),before-5,"single war cost");
                    local startRound=::Time.getRound();
                    c.eq(F.beginWave(battle,1,false),0,"not yet");
                    local added=F.beginWave(battle,2,false);
                    c.eq(added,0,"no second spawn");
                    c.eq(F.beginWave(battle,2,true),0,"once per round");
                    c.eq(battle.Waiting.len()+battle.PendingWaves.len()+battle.Deferred.len(),0,"exhausted");
                    local seen={}, n=0, sky=0;
                    foreach (unit,row in battle.Outcomes)
                    {
                        c.ok(!(row.ActorID in seen),"unique soldier");
                        seen[row.ActorID] <- true;
                        local a=battle.Actors[unit].get();
                        c.ok(a!=null && a.isPlacedOnMap() && a.getFlags().get("FH_UnitUID")==unit,"approved");
                        if (row.Boss) { ++n; c.ok(!M.isMounted(a) || M.getState(a).Record.Champ,"fixed mounted boss bloodline"); }
                        if (S.Flight.isFlyingMount(row.Mount)) ++sky;
                    }
                    c.eq(n,2,"all bosses");
                    T.logPair("strongpoint", {kind=h.Kind, total=seen.len(), joined=added, sky=sky, bosses=n, initial=startRound});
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
                    T.caseRun(832,"test_832_return",function(c)
                    {
                        c.ok(F.Active==null && battle.Exchanged && battle.Completed,"reconciled");
                        c.ok(battle.UID in D.History,"ledger");
                        local receipt=D.History[battle.UID];
                        c.ok(receipt.Valid && receipt.Outcome=="victory","victory "+receipt.Outcome);
                        c.eq(receipt.Dead.len(),36,"casualties");
                        c.eq(receipt.Entered.len(),36,"all served");
                        c.eq(receipt.Absent.len(),0,"all appeared");
                        c.eq(receipt.Bosses.len(),2,"all killed");
                        local assets=0, jades=0, prizes=D.Rewards.len();
                        foreach (k,v in D.Rewards) {
                            if (k.find("FirstLoot.")==0 && v.Kind=="asset") ++assets;
                            if (k.find("FirstJade.")==0) ++jades;
                        }
                        c.ok(C.Battle==null && req.State=="closed" && req.Receipt==receipt && receipt.Captured,"event capture");
                        c.ok(C.isOwnedByPlayer(site) && h.Frozen && h.Owner!=h.Original && h.Epoch==epoch+1,"capital");
                        c.eq(assets,2,"distinct weapons");
                        c.eq(jades,S.isActive()?2:0,"origin loot");
                        c.ok(C.resolveEvent(ev,true)==receipt,"re-enter");
                        c.eq(h.Epoch,epoch+1,"single transfer");
                        c.eq(D.Rewards.len(),prizes,"no duplicate");
                        T.logPair("strongpoint_result",{kind=h.Kind, rewards=prizes, ledger=receipt.Dead.len(), route=h.Route});
                    });
                    done();
                },null);
            };
            if (!(start())) {T.fail(830,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
