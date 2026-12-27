local mod = ::Hooks.register("z_tmp_cavalry_test_g47", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g47",{
        Title="Faction world 47", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local h=F.getHub("holy"), D=F.D;
            D.Crises.Live="undead";
            local v=F.beginStory("E12"), fac=::World.FactionManager;
            if (v!=null) F.prepareAction(v,0);
            local b=D.Encounter, allied=fac.isAlliedWithPlayer(h.Owner);
            if (b==null) {T.fail(470,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                T.caseRun(471,"test_471_enter",function(c)
                {
                    c.ok(F.actionBattle()==b,"attached");
                    c.eq(b.Entered.len(),b.Units.len(),"all entered");
                    c.ok(b.Started && b.CostsPaid,"paid at entry");
                    local a=null,z=null;
                    foreach (e in ::Tactical.Entities.getAllInstancesAsArray())
                    {
                        if (e.getFaction()==h.Owner) a=e;
                        if (e.getFaction()==v.OtherFaction) z=e;
                        if (!e.getFlags().has("FH_TaskUnit")) continue;
                        c.ok(!e.isAlliedWithPlayer() && e.getHitpoints()*100<e.getHitpointsMax()*75,"depleted enemy "+e.getName());
                    }
                    c.ok(a!=null && z!=null && !a.isAlliedWith(z) && !z.isAlliedWith(a),"real factions");
                });
                T.finishCombatAndContinue(ts);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(472,"test_472_return",function(c)
                    {
                        c.ok(D.Encounter==null,"settled "+b.Stage+" "+b.Resolution);
                        c.ok(b.UID in D.History,"receipt");
                        c.ok(b.Entered.len()>0 && b.Deaths.len()>=b.Entered.len(),"actual deaths "+b.Deaths.len()+"/"+b.Entered.len());
                        c.eq(D.History[b.UID].Outcome,"victory","result");
                        c.ok(v.Claimed && !F.finishEncounter(b,"victory"),"idempotency");
                        c.eq(fac.isAlliedWithPlayer(h.Owner),allied,"temporary hostility ended");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(470,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
