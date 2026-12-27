local mod = ::Hooks.register("z_tmp_cavalry_test_g46", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g46",{
        Title="Faction world 46", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local h=F.getHub("court"),D=F.D,v=F.link("E2",h,F.child(h,2)),prior=F.available(h,"SpiderBrood",true);
            v.UID=F.next("e2proof");v.Seed=1;D.Events[v.UID] <- v;
            F.prepareAction(v,0);
            local b=D.Encounter;
            if (b==null) {T.fail(460,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                T.caseRun(461,"test_461_enter",function(c)
                {
                    c.ok(F.actionBattle()==b,"attached");
                    c.eq(b.Entered.len(),b.Units.len(),"all entered");
                    c.ok(b.Started && b.CostsPaid,"paid at entry");
                });
                T.finishCombatAndContinue(ts);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(462,"test_462_return",function(c)
                    {
                        c.ok(D.Encounter==null,"settled "+b.Stage+" "+b.Resolution);
                        c.ok(b.UID in D.History,"receipt");
                        c.ok(b.Entered.len()>0 && b.Deaths.len()>=b.Entered.len(),"actual deaths "+b.Deaths.len()+"/"+b.Entered.len());
                        c.eq(D.History[b.UID].Outcome,"victory","result");
                        c.ok(v.Claimed && !F.finishEncounter(b,"victory"),"idempotency");
                        c.eq(F.available(h,"SpiderBrood",true),::Math.max(0,prior-48),"lost");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(460,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
