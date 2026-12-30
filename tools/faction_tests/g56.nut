local mod = ::Hooks.register("z_tmp_cavalry_test_g56", "1.0.0", "Faction live map");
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
    T.registerGroup(mod,"g56",{
        Title="Faction world 56", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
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
            local player=world.getPlayer(), holy=F.getHub("holy");
            local fm=::World.FactionManager, castleTile=F.findPlot(F.site(F.hubs("north")[0]),{Terrain=["Plains"]});
            local house=H.getPlayerFaction();
            if (house==null)
            {
                house=::new("scripts/factions/stronghold_player_faction");
                house.setID(fm.m.Factions.len());
                house.setName("古堡");
                house.m.Banner=w.getBannerID();
                house.setDiscovered(true);
                house.m.PlayerRelation=100;
                house.updatePlayerRelation();
                fm.m.Factions.push(house);
                house.onUpdateRoster();
                local foes=::new("scripts/factions/stronghold_enemy_faction");
                foes.setID(fm.m.Factions.len());
                fm.m.Factions.push(foes);
            }
            local castle=::World.spawnLocation("scripts/entity/world/settlements/stronghold_player_base",castleTile.Coords);
            house.addSettlement(castle);
            castle.startUpgrading();
            castle.onBuild();
            castle.finishUpgrading(true);
            player.setPos(castle.getPos());
            local j=F.acceptJob("C8",holy), v=D.Events[j.Link], a=F.child(holy,0);
            F.credit(holy,"SanctumAerie",240); a.InitialAwards=1;
            player.setPos(F.entity(a.ID).getPos());
            local gold=w.getMoney();
            F.storyChoice(v,0);
            local b=D.Encounter;
            if (b==null) {T.fail(560,"creation","empty");done();return;}
            T.CombatActive=true;
            T.CombatReadyFired=false;
            T.CombatLeaveSent=false;
            T.MirrorActive=false;
            T.CombatLockEnd=true;
            T.CombatOnReady=function(ts)
            {
                T.caseRun(561,"test_561_enter",function(c)
                {
                    c.ok(F.actionBattle()==b && b.CostsPaid,"attached");
                    c.eq(b.Units.len()-b.Entered.len(),6,"wave delayed");
                    c.eq(F.reinforceTenth(b),0,"not round ten");
                });
                T.finishCombatAndContinue(ts);
            };
            T.CombatOnFinished=function()
            {
                ::Time.scheduleEvent(::TimeUnit.Real,380,function(_)
                {
                    T.caseRun(562,"test_562_return",function(c)
                    {
                        c.ok(D.Encounter==null,"settled "+b.Stage+" "+b.Resolution);
                        c.ok(b.UID in D.History,"receipt");
                        c.ok(b.Entered.len()>0 && b.Deaths.len()>=b.Entered.len(),"actual deaths "+b.Deaths.len()+"/"+b.Entered.len());
                        c.eq(D.History[b.UID].Outcome,"victory","result");
                        c.ok(v.Claimed && !F.finishEncounter(b,"victory"),"idempotency");
                        c.eq(j.State,"success","won");
                        c.eq(w.getMoney()-gold,3648,"tail");
                        c.ok(!a.Active && !("FixedDays" in a),"burned");
                        c.ok(!b.C8Wave && holy.Reserved.SanctumAerie==0,"unused released");
                        c.ok(!F.raidPrize(holy,a,true),"not twice");
                        c.ok(F.reconcile(holy),"books");
                        local generation="Raid."+holy.UID+"."+a.Slot+"."+a.Damage;
                        c.eq(D.Rewards[generation].Count,2,"quota");
                    });
                    done();
                },null);
            };
            if (!(F.startEncounter(b))) {T.fail(560,"creation","start failed");done();}
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
