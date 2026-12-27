local mod = ::Hooks.register("z_tmp_cavalry_test_g63", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g63",{
        Title="Faction world 63", Kind="world", Scenario="scenario.cultists", Seed="CAVTESTG15", Affixes=false,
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
            T.caseRun(630,"test_630_origin_cultist_bridge",function(c)
            {
                local p=make(a,10,0), j=dispatch(a,p), bills=w.getMoney();
                F.lampTick();
                c.ok(j!=null && j.Announced && j.Night,"cultist access");
                c.ok(!F.lampChoose(j.CaseUID,"dead"),"pale only");
                c.ok(!F.lampChoose(j.CaseUID,"prayer"),"needs clues");
                F.lampClue(j,2,p);
                c.ok(F.lampPrayer(),"living worshipper");
                c.ok(F.lampChoose(j.CaseUID,"prayer"),"prayer");
                c.ok(j.Branch!=null && (j.PaidMask & 4)!=0,"one temporary fork");
                c.eq(w.getMoney(),bills,"free");
                c.ok(!F.lampChoose(j.CaseUID,"prayer"),"once");
                lose(p,0);
                c.eq(j.Outcome,"held","win before capture");
                c.eq(j.Clues,2,"no testimony");
                j.Receipt=true;
                c.ok(F.lampChoose(j.CaseUID,"home"),"bridge prize");
                c.eq(w.getMoney(),bills+500,"local cash");
                D.Day=152;fac.getFlags().set("CultistLegendaryLocationBeat",true);
                local q=make(b,11,0), k=dispatch(b,q);
                c.ok(k!=null && !k.Night,"legendary down");
                L.linkNotice("taken",q,null,b.m.TargetSettlement,5);
                lose(q,0);
                c.eq(k.Outcome,"no_survivor","no fabricated witness");
                c.ok(!F.lampChoose(k.CaseUID,"home"),"no empty reward");
                D.Day=170;D.Locked.DavkulLink=false;
                local r=make(b,6,0);
                c.ok(dispatch(b,r)==null && D.Cases.len()==2,"off");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
