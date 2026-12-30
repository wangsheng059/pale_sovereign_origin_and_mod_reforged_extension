// Measure real enemy perks after setup, including Reforged and weapon-dependent variants.
local mod=::Hooks.register("z_tmp_cavalry_test_g185","1.0.0","Elite loadouts");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_local_rules",">mod_reforged",">mod_pale_sovereign"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, F=::PaleSovereign.FH;
    T.registerGroup(mod,"g185",{
        Title="Elite kit census", Kind="tactical", Scenario="scenario.pale_sovereign", Seed="CAVTESTG3",
        ArenaW=15, ArenaH=11, Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            local rows=[], units=[];
            foreach (k,v in F.FrontierSpecies) rows.push(k);
            foreach (k,v in F.FrontierGear) rows.push(k);
            foreach (k,v in F.Kits) rows.push(k);
            rows.extend(["wild_giant_spider","bp_flamewing_wyvern_boss","orc_shaman","orc_sky_raider","orc_wyvern_rider",
                "goblin_bat_rider","goblin_sky_hunter","noble_gryphon_knight","noble_pegasus_knight","noble_pegasus_scout",
                "humans/boss/pale_crusader_boss_cardinal","humans/boss/pale_crusader_boss_chief_witch_hunter",
                "humans/boss/pale_crusader_boss_grandmaster","humans/pale_crusader_paladin_exemplar"]);
            local prices={}, championKeys=[];
            foreach (name,t in ::Const.World.Spawn.Troops)
            {
                if (typeof t!="table" || !("Script" in t) || !("Strength" in t) || !("Cost" in t)
                    || t.Script==null || t.Script.find("scripts/entity/tactical/")!=0) continue;
                local path=t.Script.slice("scripts/entity/tactical/".len());
                if (path.find("mounted/")==0 || name.find("FH_")==0) continue;
                if (!(path in prices) || t.Cost<prices[path].Cost) prices[path] <- t;
                if ("Variant" in t && t.Variant>0)
                {
                    local k=path.find("enemies/")==0?path.slice(8):path=="humans/barbarian_wolf_marauder"?"barbarian_wolf_marauder":path;
                    if (rows.find(k)!=null && championKeys.find(k)==null) championKeys.push(k);
                }
            }
            foreach (name in ["Unhold","UnholdFrost","UnholdBog","BarbarianChosen","BarbarianChampion","BarbarianMarauder",
                "BarbarianUnhold","OrcWarrior","OrcBerserker","OrcYoung","OrcWarlord","GoblinShaman","GoblinOverseer",
                "NobleKnight","Knight","Mercenary","Swordmaster","HedgeKnight","NobleBillman","GoblinAmbusher",
                "RF_SkeletonHeavyElite","RF_KnightAnointed","RF_Marshal","RF_DraugrHero","RF_DraugrShaman","RF_Squire",
                "RF_Fencer","RF_SkeletonLegatus","RF_SkeletonCenturion"])
            {
                if (!(name in ::Const.World.Spawn.Troops)) continue;
                local t=::Const.World.Spawn.Troops[name];
                local k=t.Script.slice("scripts/entity/tactical/".len());
                if (rows.find(k)==null) rows.push(k);
            }
            rows.sort();
            local ordinary=rows.len();
            rows.extend(championKeys);
            T.caseRun(1850,"enemy_and_elite_perks",function(c)
            {
                foreach (i,k in rows)
                {
                    local path=k=="barbarian_wolf_marauder"?"humans/"+k:k.find("/")==null?"enemies/"+k:k;
                    local champ=i>=ordinary;
                    local fac=::World.FactionManager.getFactionOfType(k.find("southern")==0?::Const.FactionType.OrientalCityState : ::Const.FactionType.NobleHouse).getID();
                    local a=T.spawnUnit("scripts/entity/tactical/"+path,fac,ar.X+1+i%12,ar.Y+1+i/12);
                    units.push(a);
                    if (champ) a.makeMiniboss();
                    if (k=="skeleton_boss") { F.frontAttributes(a,k); F.frontEquipment(a,k); }
                    else a.assignRandomEquipment();
                    a.setFaction(::Const.Faction.Enemy);
                    a.onSpawned();
                    a.getSkills().onCombatStarted();
                    a.getSkills().update();
                    local perks="", racials="", sk=a.getSkills(), seen={};
                    foreach (s in sk.m.Skills)
                    {
                        if (s==null || s.isGarbage()) continue;
                        if (s.isType(::Const.SkillType.Perk))
                        {
                            local id=s.getID();
                            c.ok(!(id in seen),k+" duplicate "+id);
                            seen[id] <- true;
                            perks+=id+",";
                        }
                        if (s.isType(::Const.SkillType.Racial)) racials+=s.getID()+",";
                    }
                    local id=a.ClassName;
                    if (id in F.Training)
                    {
                        local grade=champ?2:1;
                        c.eq(a.getFlags().getAsInt("FH_TrainingGrade"),grade,"native training "+k);
                        for (local j=0;j<grade;++j)
                        {
                            local extra=F.Training[id][j];
                            if (extra=="") continue;
                            foreach (key in ::split(extra," "))
                            {
                                local perk=::new("scripts/skills/perks/perk_"+key);
                                c.ok(sk.hasSkill(perk.getID()) && !perk.isActive(),"passive present "+k+"/"+key);
                            }
                        }
                        if (k in F.FrontierSpecies || k in F.FrontierGear)
                        {
                            local defense=0;
                            foreach (pid in ["perk.nimble","perk.rf_poise","perk.battle_forged"])
                                if (sk.hasSkill(pid)) ++defense;
                            c.ok(defense<=1,"one armor doctrine "+k);
                            if (k.find("orc_")==0 || k.find("unhold")!=null || k.find("mammoth")!=null)
                                c.ok(!sk.hasSkill("perk.nimble"),"no nimble stack "+k);
                        }
                    }
                    local main=a.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
                    local agent=a.getAIAgent();
                    c.ok(agent!=null && agent.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge)!=null,"agent "+k);
                    local def=path in prices?prices[path]:null;
                    local price=k in F.FrontierGear ? F.frontierDef(k)[4] : def==null?-1:def.Cost;
                    local power=k in F.FrontierGear ? F.frontierDef(k)[3] : def==null?-1:def.Strength;
                    T.logPair((champ?"champ_":"")+k,{perks=perks+"-",cost=price,power=power,star=a.m.IsMiniboss?1:0,racial=racials+"-",agent=agent.ClassName,
                        head=a.getArmor(::Const.BodyPart.Head),body=a.getArmor(::Const.BodyPart.Body),hp=a.getHitpointsMax(),
                        main=main==null?"-":main.getID(),fatigue=a.getFatigueMax()});
                }
            });
            foreach (u in units) if (T.isOnField(u)) T.despawnUnit(u);
            T.waitUntilIdle(done,100);
        }
    });
},::Hooks.QueueBucket.VeryLate);
