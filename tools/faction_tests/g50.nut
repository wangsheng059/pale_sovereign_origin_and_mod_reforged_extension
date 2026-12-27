local mod = ::Hooks.register("z_tmp_cavalry_test_g50", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g50",{
        Title="Faction world 50", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D,h=F.getHub("court"),w=::World.Assets,api=::World.Contracts;
            D.Day=160;
            w.addMoney(9000);
            w.addBusinessReputation(2000);
            D.Court.Proof="头目";D.Court.Invited=true;
            F.signPact();
            F.opinion("fixture","trust",[50,10]);
            local site=F.entity(F.child(h,2).ID), j=F.acceptJob("C1",h), v=D.Events[j.Link];
            local money=w.getMoney(), prior=h.Balance.SpiderBrood, trust=D.Court.Trust;
            world.getPlayer().setPos(site.getPos());
            F.storyChoice(v,0);
            local b=D.Encounter;
            if (b==null) {T.fail(500,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                T.caseRun(501,"test_501_enter",function(c)
                {
                    c.ok(F.actionBattle()==b && b.CostsPaid,"running");
                    c.ok(!(v.Unit in b.Entered),"mother safe");
                    foreach(e in clone ::Tactical.Entities.getAllInstancesAsArray())
                        if (!e.isAlliedWithPlayer() && e.getFlags().has("FH_TaskUnit") && e.isAlive())
                            e.kill(null,null,::Const.FatalityType.None,true);
                    c.ok(v.Unit in b.Entered,"second phase");
                    local m=::Tactical.getEntityByID(b.Entered[v.Unit]);
                    c.ok(m!=null && m.isAlive() && m.getFlags().has("FH_NoCapture"),"one unique brood");
                });
                ::Time.scheduleEvent(::TimeUnit.Real,700,function(_){T.finishCombatAndContinue(ts);},null);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(502,"test_502_return",function(c)
                    {
                        c.ok(D.Encounter==null,"settled "+b.Stage+" "+b.Resolution);
                        c.ok(b.UID in D.History,"receipt");
                        c.ok(b.Entered.len()>0 && b.Deaths.len()>=b.Entered.len(),"actual deaths "+b.Deaths.len()+"/"+b.Entered.len());
                        c.eq(D.History[b.UID].Outcome,"victory","result");
                        c.ok(v.Claimed && !F.finishEncounter(b,"victory"),"idempotency");
                        c.eq(j.State,"success","aged contract");
                        c.eq(w.getMoney()-money,2304,"tail");
                        c.eq(h.Balance.SpiderBrood,::Math.min(400,prior+80),"delivery");
                        c.eq(D.Court.Trust,::Math.min(100,trust+12),"trust");
                        c.ok(("Brood."+v.Unit) in D.History,"identity");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(500,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
