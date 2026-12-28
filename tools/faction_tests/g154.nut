local mod = ::Hooks.register("z_tmp_cavalry_test_g154", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g154",{
        Title="Faction world 154", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_154",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                local idx=0, pets=::Const.Faction.PlayerAnimals;
                local spawn=function(key,f)
                {
                    local i=idx++;
                    return T.spawnUnit("scripts/"+key,f,ar.X+1+(i%12),ar.Y+1+(i/12),false);
                };
                T.caseRun(1540,"test_1540_pets",function(c)
                {
                    foreach(pair in [["WildWyvern","pale_wild_wyvern"],["BGP_wild_wyvern","bgp_pale_wild_wyvern"],["Hollenhund","rf_hollenhund"]])
                    {
                        local it=::new("scripts/items/accessory/wardog_item");
                        it.setType(::Const.Companions.TypeList[pair[0]]);
                        it.m.Quirks=["scripts/skills/perks/perk_steel_brow"];
                        local a=spawn("companions/types/companions_"+pair[1],pets), sk=a.getSkills();
                        a.setItem(it);
                        sk.add(::new("scripts/skills/perks/perk_rf_command"));
                        sk.add(::new("scripts/skills/traits/huge_trait"));
                        S.applyBriefEffect(a,"fh_king_bane");
                        a.applyCompanionScaling();
                        local ids="";
                        foreach(s in sk.m.Skills) if(!s.isGarbage()) ids+=s.getID()+",";
                        T.logPair("release",{key=pair[0],ids=ids});
                        c.ok(!sk.hasSkill("effects.pale_fh_king_bane") && !sk.hasSkill("trait.huge") && !sk.hasSkill("actives.rf_command"),"clean");
                        c.ok(sk.hasSkill("perk.steel_brow"),"learned");
                        if(pair[0]!="Hollenhund")
                        {
                            c.ok(sk.hasSkill("actives.pale_wyvern_bite") && sk.hasSkill("racial.pale_wyvern_scales"),"native");
                            c.ok(sk.hasSkill(pair[0]=="WildWyvern"?"effects.ac_tamed_restraint":"effects.bgp_bound_restraint"),"constraint");
                        }
                        else c.ok(ids.find("ethereal_bite")!=null,"hound attack");
                    }
                });
                T.caseRun(1541,"test_1541_shaman",function(c)
                {
                    local path="entity/tactical/bgp_undead/bgp_undead_orc_shaman";
                    local a=spawn(path,pets), it=::new("scripts/items/accessory/wardog_item");
                    it.setType(::BGP.NecroPet.Types["scripts/"+path]);
                    a.assignRandomEquipment();
                    ::BGP.NecroPet.fillFromEntity(it,a);
                    local b=spawn("entity/tactical/bgp_pet/bgp_pet_orc_shaman",pets);
                    b.setItem(it); b.applyCompanionScaling();
                    local ids="";
                    foreach(s in b.getSkills().m.Skills) if(!s.isGarbage()) ids+=s.getID()+",";
                    T.logPair("shaman",{ids=ids});
                    foreach(id in ["racial.orc_shaman","actives.orc_shaman_ere_we_go","actives.orc_shaman_skull_crack","actives.orc_shaman_totem_gaze"])
                        c.ok(b.getSkills().hasSkill(id),id);
                    c.ok(!b.getSkills().hasSkill("actives.footwork") && !b.getSkills().hasSkill("perk.footwork"),"no enemy kit");
                });
                T.caseRun(1542,"test_1542_burn",function(c)
                {
                    local boss=spawn("entity/tactical/enemies/bp_flamewing_wyvern_boss",enemy);
                    local t=spawn("entity/tactical/enemies/frost_eagle",pets);
                    local hp=t.getHitpoints();
                    boss.getSkills().getSkillByID("racial.pale_flamewing_boss").onTurnStart();
                    c.eq(hp-t.getHitpoints(),6,"burn");
                    boss.triggerEnragedPhase2();
                    c.ok(boss.getSkills().hasSkill("effects.pale_flamewing_phase2"),"phase2");
                    local tt="";
                    foreach(k,v in ::Const.Tactical.TerrainSubtype) tt+=k+"_"+v+",";
                    T.logPair("subtype",{tags=tt});
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd=false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
