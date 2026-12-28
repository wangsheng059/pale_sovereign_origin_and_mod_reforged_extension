local mod = ::Hooks.register("z_tmp_cavalry_test_g80", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g80",{
        Title="Faction world 80", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D,n=F.hubs("north")[0], s=F.hubs("south")[0], w=::World.Assets,api=::World.Contracts, fm=::World.FactionManager;
            D.Day=160; w.addMoney(9000);
            foreach (hub in [n,s]) fm.getFaction(hub.Owner).setPlayerRelation(85.0);
            local j=F.acceptJob("C3",n),v=D.Events[j.Link],sh=D.Shipments[v.Cargo], p=F.liveGroup(v.Party);
            world.getPlayer().setPos(p.getPos());
            local money=w.getMoney();
            F.jobChoice(v,0);
            local b=D.Encounter;
            if (b==null) {T.fail(800,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                T.caseRun(801,"test_801_enter",function(c)
                {
                    c.ok(F.actionBattle()==b && b.CostsPaid && b.Night,"night ambush");
                    local joined=0,allies=0,sky=0;
                    foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
                    {
                        if (!a.getFlags().has("FH_TaskUnit")) continue;
                        ++joined;
                        if (a.isAlliedWithPlayer()) {++allies;c.ok(a.getFlags().has("FH_NoCapture"),"ally");}
                        if (M.isMounted(a) && S.Flight.isFlyingMount(M.getState(a).Mount.ID)) ++sky;
                    }
                    c.eq(allies,4,"guard count");
                    c.ok(joined==13 && sky>=3,"fielded "+joined+" riders="+sky);
                    c.eq(sh.State,"outbound","not already paid");
                });
                T.finishCombatAndContinue(ts);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(802,"test_802_return",function(c)
                    {
                        c.ok(D.Encounter==null,"settled");
                    c.ok(j.State=="active" && j.Progress==1 && j.Battle=="","follow cargo");
                    c.eq(w.getMoney(),money,"no payment before arrival");
                    c.ok(F.resolveShipment(sh,"delivered"),"delivery");
                    c.eq(j.State,"success","completed");
                    c.eq(w.getMoney()-money,2304,"remainder");
                    c.ok(!F.resolveShipment(sh,"delivered"),"no duplicate");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(800,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
