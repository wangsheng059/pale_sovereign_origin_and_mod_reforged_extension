local mod = ::Hooks.register("z_tmp_cavalry_test_g86", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g86",{
        Title="Faction world 86", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, h=F.hubs("holy")[0], site=F.site(h), b=h, epoch=h.Epoch, w=::World.Assets;
            local player=world.getPlayer(), ev=null, req=null, battle=null, before=w.getMoralReputation();
            D.Day=160;
            world.setPause(true);
            site.setDiscovered(true);
            player.setPos(site.getPos());
            ::World.getCamera().setPos(site.getPos());
            local function start()
            {
                if (!world.enterLocation(site)) return false;
                local attempts=0, check=null;
                check=function(_)
                {
                    ++attempts;
                    local page=world.m.EventScreen;
                    local e=::World.Events.m.ActiveEvent;
                    if (e!=null && e.getID()=="event.location.pale_crusader_hq_enter" && page.isVisible() && !page.isAnimating()) page.onButtonPressed(0);
                    local dialog=world.m.CombatDialog;
                    if (dialog.isVisible() && !dialog.isAnimating())
                    {
                        world.combat_dialog_module_onEngagePressed();
                        return;
                    }
                    if (attempts>=90) { T.fail(860,"dialog","not visible");done();return; }
                    ::Time.scheduleEvent(::TimeUnit.Real,120,check,null);
                };
                ::Time.scheduleEvent(::TimeUnit.Real,580,check,null);
                return true;
            }
            if (b==null) {T.fail(860,"creation","empty");done();return;}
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
                T.caseRun(861,"test_861_enter",function(c)
                {
                    battle=F.Active;
                    c.ok(battle!=null && battle.Started && battle.Hub==h.UID && battle.PlanA,"wave battle");
                    c.eq(battle.Kind,"location","type");
                    c.eq(battle.Enlisted.len(),33,"enlisted");
                    c.eq(battle.Outcomes.len(),33,"all defenders at deployment");
                    c.eq(battle.PendingWaves.len(),0,"no pending garrison");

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
                    c.eq(n,3,"all bosses");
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
                    T.caseRun(862,"test_862_return",function(c)
                    {
                        c.ok(F.Active==null && battle.Exchanged && battle.Completed,"reconciled");
                        c.ok(battle.UID in D.History,"ledger");
                        local receipt=D.History[battle.UID];
                        c.ok(receipt.Valid && receipt.Outcome=="victory","victory "+receipt.Outcome);
                        c.eq(receipt.Dead.len(),33,"casualties");
                        c.eq(receipt.Entered.len(),33,"all served");
                        c.eq(receipt.Absent.len(),0,"all appeared");
                        c.eq(receipt.Bosses.len(),3,"all killed");
                        local assets=0, jades=0, prizes=D.Rewards.len();
                        foreach (k,v in D.Rewards) {
                            if (k.find("FirstLoot.")==0 && v.Kind=="asset") ++assets;
                            if (k.find("FirstJade.")==0) ++jades;
                        }
                        c.ok((h.Frozen || h.Destroyed) && h.Route=="ruins","defeated");
                        c.ok("FirstLoot.Holy.Sets" in D.Rewards && D.Rewards["FirstJade.Holy"].Count==2,"nine and two");
                        c.eq(F.HolyItems.len(),9,"equipment");
                        c.ok(!F.onLocationVictory(h,receipt),"not twice");
                        c.eq(D.Rewards.len(),prizes,"no duplicate");
                        T.logPair("strongpoint_result",{kind=h.Kind, rewards=prizes, ledger=receipt.Dead.len(), route=h.Route});
                    });
                    done();
                },null);
            };
            if (!(start())) {T.fail(860,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
