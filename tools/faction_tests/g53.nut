local mod = ::Hooks.register("z_tmp_cavalry_test_g53", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g53",{
        Title="Faction world 53", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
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
            T.caseRun(531,"test_531_levy",function(c)
            {
                c.ok(S.isCastle(castle) && S.castleHere()!=null,"real castle");
                c.eq(castle.getFaction(),house.getID(),"owner");
                c.ok(F.jobOpen("C7",holy),"employer");
                local n=F.hubs("north")[0];
                F.credit(n,"SkyAeriePool",100);F.credit(n,"Armory",100);
                local sh=F.sendCargo(n,holy,{Armory=48,SkyAeriePool=48},"圣廷征调车队");
                local j=F.acceptJob("C7",holy), v=D.Events[j.Link];
                c.ok(F.shipInMotion(v,true),"real cargo");
                c.ok(F.locked(v.Cargo,"E7"),"exclusive");
                local start=holy.Balance.SanctumAerie;
                c.ok(F.resolveShipment(sh,"delivered"),"arrive");
                c.ok(holy.Balance.SanctumAerie>=start,"credit");
                c.eq(j.State,"expired","no penalty");
                c.ok(!F.locked(v.Cargo),"released");
            });
            T.caseRun(532,"test_532_sanctum",function(c)
            {
                local j=F.acceptJob("C8",holy), v=D.Events[j.Link], a=F.child(holy,0);
                player.setPos(F.entity(a.ID).getPos());
                c.eq(F.jobChoiceBlock(v,1),"","poison option");
                F.storyChoice(v,1);
                c.eq(j.State,"success","done");
                c.eq(holy.PoisonUntil,D.Day+10,"ten days");
                c.ok(a.Active,"no fire");
                c.ok(!(("FirstRaidWreck."+holy.UID+"."+a.Slot) in D.Rewards),"no claim");
                D.Day+=8;
                player.setPos(castle.getPos());
                j=F.acceptJob("C8",holy); v=D.Events[j.Link];
                player.setPos(F.entity(a.ID).getPos());
                F.credit(holy,"SanctumAerie",240);
                local old=holy.Reserved.SanctumAerie;
                a.InitialAwards=1;
                c.eq(F.jobChoiceBlock(v,0),"","rush");
                c.eq(F.storyChoice(v,0),"","assembled");
                c.ok(holy.Reserved.SanctumAerie-old>=100,"reservation");
                local b=D.Encounter;
                c.ok(b.Units.filter(@(_,u) "Wave" in u && u.Wave==10).len()==6,"reinforcement");
                c.ok(F.finishEncounter(b,"void"),"void");
                c.eq(holy.Reserved.SanctumAerie,old,"released");
                c.ok(a.Active && F.reconcile(holy),"no damage");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
