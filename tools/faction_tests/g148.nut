local mod = ::Hooks.register("z_tmp_cavalry_test_g148", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g148",{
        Title="Faction world 148", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local get=::World.getTime, now=100;
            ::World.getTime=function()
            {
                local t=get.call(::World), copy={};
                foreach (k in ["Days","Hours","Minutes","Seconds","TimeOfDay","IsDaytime","Time","SecondsPerDay","SecondsPerHour"])
                    try { copy[k] <- t[k]; } catch (ignored) {}
                copy.Days <- now;
                return copy;
            };
            now=150;
            T.caseRun(1480,"test_1480_siege",function(c)
            {
                local w=::Const.World.Spawn, FT=::Const.FactionType;
                local host=H.getHostileFaction();
                if(host==null){host=::new("scripts/factions/stronghold_enemy_faction");host.setID(::World.FactionManager.m.Factions.len());::World.FactionManager.m.Factions.push(host);}
                local total=0;
                foreach(k in ["north","south","bandit"]) {
                    local source=k=="north"?FT.NobleHouse:k=="south"?FT.OrientalCityState:FT.Bandits;
                    local template=k=="north"?w.Noble:k=="south"?w.Southern:w.BanditRaiders;
                    foreach(lv in [1,2,3,4]) {local conf=S.CastleSiegeWaveTable[lv]; foreach(ix,spec in conf.WaveSpecs){
                        local list=S.castleWaveSpecialists(lv,ix+1==conf.Waves,k!="bandit",k=="south"), budget=spec.ResMax;
                        local p=S.spawnTieredSiegeParty(host,world.getPlayer().getTile(),"QA",template,budget,spec.MinUnits,spec.MaxUnits,spec.MinChamps,source,conf.ExcludeTopElites,list,S.castleUpgradeBudget(lv,150,budget)-budget);
                        local intel=M.Enemies.getWorldIntel(p), names={};
                        foreach(u in p.getTroops()) names[::split(u.Script,"/").top()] <- true;
                        local tags="";foreach(v,_ in names)tags+=v+",";
                        c.ok(p.getTroops().len()>=spec.MinUnits && p.getTroops().len()<=spec.MaxUnits,"size");
                        total+=intel.TotalCavalry;
                        c.eq(M.Enemies.finalizeWorldEntity(p,{SiegeOrigin=source}),null,"no reroll");
                        T.logPair("siege",{kind=k,lv=lv,n=p.getTroops().len(),riders=intel.TotalCavalry,units=tags});p.die();
                    }}
                }
                c.ok(total>0,"mounted siege troops");
            });
            T.caseRun(1481,"test_1481_prosperity",function(c)
            {
                local town=F.site(F.hubs("north")[0]), flags=town.getFlags();
                flags.set("ConquestProsperity",19);
                local active=C.tradeOpen;
                C.tradeOpen=@(s) true;
                C.tradeCredit(town,6,200);
                C.tradeCredit(town,6,212);
                C.tradeOpen=active;
                c.eq(C.getProsperity(town),20,"trade cap");
                c.eq(C.MaxProsperity,20,"cap");
                c.eq(::Math.round(100*C.getBuyMult(town)),60,"buy");
                c.eq(::Math.round(100*C.getSellMult(town)),130,"sell");
                c.eq(::Math.round(100*C.getHiringMult(town)),50,"hire");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
