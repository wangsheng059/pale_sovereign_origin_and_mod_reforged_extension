local mod = ::Hooks.register("z_tmp_cavalry_test_g64", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g64",{
        Title="Faction world 64", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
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
            T.caseRun(640,"test_640_contract_and_external",function(c)
            {
                local p=make(a,7,3,false), q=make(b,8,0), bills=w.getMoney();
                local owner=::World.FactionManager.getFaction(t.getFaction()), job=::new("scripts/contracts/contracts/drive_away_cultists_contract");
                job.setFaction(owner.getID());job.setHome(t);job.setOrigin(t);
                job.setEmployerID(owner.getRandomCharacter().getID());
                c.ok(job.setDestination(),"contract");
                c.eq(job.m.Destination.getID(),a.getID(),"original camp");
                ::World.Contracts.addContract(job);job.start();job.setState("Running");
                local j=dispatch(a,p,3), k=dispatch(b,q);
                c.ok(j!=null && j.Contract && k!=null && !k.Contract,"distinct commission");
                lose(p,3);lose(q,0,false);
                c.eq(j.Outcome,"rescued","rescue while employed");
                c.eq(k.Outcome,"third_party","other army");
                j.Receipt=true;
                c.ok(F.lampChoose(j.CaseUID,"home"),"protection only");
                c.eq(w.getMoney(),bills,"no double cash");
                c.ok(t.getFlags().has("CultistProtection"),"protection");
                c.ok(!F.lampChoose(k.CaseUID,"home") && k.RewardUID=="","no third party prize");
                c.ok(::World.Contracts.getActiveContract()==job,"same active slot");
                local ff=fac.getFlags(), old=ff.getAsInt("RitualSitesBeat");
                ritual.onCombatLost();
                c.eq(ff.getAsInt("RitualSitesBeat"),old+1,"ritual once");
                c.eq(ff.getAsInt("DelayUntilRitualSite"),::World.getTime().Days+7,"seven days");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
