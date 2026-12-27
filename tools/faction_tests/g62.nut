local mod = ::Hooks.register("z_tmp_cavalry_test_g62", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g62",{
        Title="Faction world 62", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local L=::LocalDavkul, fac=L.faction(), D=F.D, w=::World.Assets;
            if (fac==null) { w.update(world);fac=L.faction(); }
            local player=world.getPlayer();
            local action=::new("scripts/factions/actions/spawn_cultist_camp_action");
            action.setFaction(fac);
            local function site(kind="camp")
            {
                foreach (t in ::World.EntityManager.getSettlements())
                {
                    if (!L.live(t) || t.isMilitary() || t.isSouthern() || t.isIsolated() || t.getSize()>1 || !t.isEnterable() ||
                        L.findLair(t)!=null || F.of(t)!=null || !C.canTarget(t) || t.getFactionOfType(::Const.FactionType.NobleHouse)==null) continue;
                    local tile=action.getTileToSpawnLocation(300,[::Const.World.TerrainType.Mountains,::Const.World.TerrainType.Swamp],
                        5,18,1000,1,1,t.getTile());
                    if (tile==null) continue;
                    local s=::World.spawnLocation("scripts/entity/world/locations/cultist_"+kind+"_location",tile.Coords);
                    if (kind=="camp") s.setTargetSettlement(t);
                    s.onSpawned();
                    fac.addSettlement(s,false);
                    if (kind=="camp") s.m.NextRaiderSpawn=-1;
                    return s;
                }
                throw "no site";
            }
            local function make(camp,n,res,raid=true)
            {
                local p=::World.spawnEntity("scripts/entity/world/cultist_party",camp.getTile().Coords);
                p.setFaction(fac.getID());
                p.setMovementSpeed(100);
                for (local z=0;z<n+res;z++)
                    ::Const.World.Common.addTroop(p,{Type=::Const.World.Spawn.Troops[z<n?"Cultist_Acolyte":"Cultist_Sacrifice"]},true);
                fac.addUnit(p);
                if (raid)
                {
                    local order=::new("scripts/ai/world/orders/cultist_raid_order"),t=camp.m.TargetSettlement;
                    order.setTargetTile(t.getTile());order.setTargetID(t.getID());order.setOriginID(camp.getID());
                    order.setTime(60.0);
                    p.getController().addOrder(order);
                }
                return p;
            }
            local function dispatch(camp,p,n=0)
            {
                L.linkNotice(n>0?"roam":"raid",p,camp,camp.m.TargetSettlement,n);
                local key=p.getFlags().get("FH_Lamp");
                return key in D.Cases?D.Cases[key]:null;
            }
            local function lose(p,count,joined=true)
            {
                if (joined) world.m.PartiesInCombat.push(p);
                if (count>0) p.getFlags().set("SlavesFreed",count);
                p.onCombatLost();
                if (joined) world.m.PartiesInCombat.pop();
            }
            D.Day=121;
            w.addMoney(9000);
            local a=site(),b=site(),ritual=site("ritual_site"),t=a.m.TargetSettlement;
            fac.reskinAllUnitsWithCurrentBanner();
            player.setPos(t.getPos());
            T.caseRun(620,"test_620_trip_and_delivery",function(c)
            {
                local p=make(a,6,3,false), q=make(b,7,0), l=F.lantern(), bills=w.getMoney();
                D.Day=61;
                local j=dispatch(a,p,3);
                c.ok(j!=null && !j.Night && dispatch(b,q)==null,"d61 one only");
                F.lampTick();
                c.ok(F.lampChoose(j.CaseUID,"ask") && !F.lampChoose(j.CaseUID,"ask"),"guide once");
                c.eq(w.getMoney(),bills-120,"120 spent");
                c.ok(F.lampChoose(j.CaseUID,"tail"),"tail");
                for (local h=9;h<14;h++) F.lampStep(j,p,t,a,61*24+h,1,false,false,true,4,false);
                c.eq(j.TailHours,4,"five sightings four hours");
                F.lampStep(j,p,t,a,61*24+14,1,false,false,false,4,false);
                F.lampStep(j,p,t,a,61*24+15,1,false,false,true,2,false);
                c.eq(j.TailHours,4,"wrong distance");
                for (local h=16;h<=18;h++) F.lampStep(j,p,t,a,61*24+h,1,false,false,true,5,false);
                c.eq(j.Clues,3,"followed to source");
                local d=::new("scripts/ai/world/orders/cultist_despawn_order");
                p.getController().addOrder(d);
                a.m.SacrificeCount=12;
                player.setPos(a.getPos());
                d.onExecute(p,false);
                c.eq(a.m.SacrificeCount,15,"delivered to camp");
                c.eq(a.getSize(),2,"15 level two");
                c.eq(j.Outcome,"home","one home outcome");
                c.ok(!F.lampChoose(j.CaseUID,"home"),"no receipt for prisoners at camp");
                a.addSacrifices(15);
                c.eq(a.getSize(),3,"30 level three");
                c.ok(!a.readyToSpawnRaiders(),"no more raids");
                D.Day=120;player.setPos(b.m.TargetSettlement.getPos());
                local k=dispatch(b,q);
                c.ok(k!=null && k.Night,"new night");
                F.lampTick();
                L.linkNotice("taken",q,null,b.m.TargetSettlement,5);
                L.linkNotice("destroyed",b);
                c.eq(k.Stage,"return","still on road");
                c.ok(!k.Network,"network removed");
                L.linkNotice("home",q,b,null,4);
                c.eq(k.Arrived,4,"actual count");
                c.ok(!F.lampSupplyReady(k.TargetTownUID),"supply paused");
                D.Day=123;c.ok(F.lampSupplyReady(k.TargetTownUID),"three days");
                c.eq(w.getMoney(),bills-120,"unchanged");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
