local mod = ::Hooks.register("z_tmp_cavalry_test_g61", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g61",{
        Title="Faction world 61", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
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
            T.caseRun(610,"test_610_light_ledger",function(c)
            {
                S.changeReserve(4);
                local p=make(a,9,0),q=make(b,8,4,false);
                local l=F.lantern();
                c.ok(F.lampsOn() && F.lampTown(a,t,true),"valid linked town");
                D.Day=30;
                c.ok(dispatch(a,p)==null,"d30");
                D.Day=31;
                c.ok(dispatch(a,p)==null,"8+ rejected");
                D.Day=121;
                local amount=w.getMoney(), reserve=S.get("Reserve"),old=::World.Flags.getAsInt(L.RescueFlag);
                local j=dispatch(a,p), other=dispatch(b,q,4);
                c.ok(j!=null && j.Night && j.SiteUID!=0 && j.Partner!=a.getID(),"night cap");
                c.ok(other!=null && !other.Night && other.Taken==4,"linked camp, no remote village");
                c.eq(D.Cases.len(),2,"two parties");
                F.lampTick();
                local id=j.CaseUID;
                c.ok(j.Announced && F.lampChoose(id,"dead"),"pale reserve");
                c.eq(S.get("Reserve"),reserve-2,"paid once");
                c.ok(!F.lampChoose(id,"ask") && !F.lampChoose(id,"dead"),"no second payment");
                c.ok(F.lampChoose(id,"watch"),"take watch");
                local now=F.lampHours();
                F.lampStep(j,p,t,a,now+1,1,true,true,false,4,true);
                F.lampStep(j,p,t,a,now+2,1,true,false,false,4,true);
                c.eq(j.WatchHours,1,"interrupted");
                for (local m=3;m<=7;++m) F.lampStep(j,p,t,a,now+m,1,true,true,false,4,true);
                c.eq(j.Clues,2,"watch");
                c.ok(j.MarkUntil>=now+24 && j.LastPoint!=null,"24h sighting");
                local ctrl=p.getController(), before=ctrl.getOrders().len();
                c.ok(F.lampChoose(id,"swap"),"safe branch");
                c.ok(j.Branch!=null && ctrl.getOrders().len()==before+1,"insert, no reset");
                c.eq(j.RouteUntil,now+12,"fork ttl");
                c.eq(w.getMoney(),amount-180,"fork paid");
                c.ok(!F.lampChoose(id,"swap"),"no second fork");
                F.lampLeaveFork(j,p);
                c.eq(ctrl.getOrders().len(),before,"resume route");
                p.setPos(t.getPos());
                local raid=ctrl.getOrders()[0];
                raid.m.Start=::Time.getVirtualTimeF()-65.0;
                raid.onExecute(p,false);
                c.ok(j.Taken>=5 && j.Stage=="return","native raid to return");
                c.eq(j.Taken,p.getTroops().len()-9,"prisoner count");
                c.ok(!F.lampChoose(id,"bridge"),"no second raid");
                lose(p,2);lose(q,3);
                c.eq(j.Rescued,2,"first survivors only");
                c.eq(other.Rescued,3,"second survivors only");
                c.eq(::World.Flags.getAsInt(L.RescueFlag),old+5,"merged native queue");
                c.ok(!F.lampReady() && !F.lampChoose(id,"home"),"native handoff before bonus");
                c.eq(j.Clues,3,"testimony");
                c.eq(other.Clues,0,"no phantom witness");
                j.Receipt=true;other.Receipt=true;
                c.ok(F.lampChoose(id,"home") && !F.lampChoose(id,"lead"),"exclusive");
                c.eq(w.getMoney(),amount+320,"one prize");
                c.ok(t.getFlags().get("CultistProtection")>=::Time.getVirtualTimeF()+14*::World.getTime().SecondsPerDay-1,"14 days");
                c.ok(F.lampChoose(other.CaseUID,"lead") && other.CampUntil==now+120,"witness 5 days");
                c.eq(w.getMoney(),amount+320,"info only");
                c.eq(l.NextNight,D.Day+25,"25 day cooldown");
                c.eq(l.Village[t.getID()],D.Day+20,"village lock");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
