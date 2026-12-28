local mod = ::Hooks.register("z_tmp_cavalry_test_g153", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g153",{
        Title="Faction world 153", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_153",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                local idx=0;
                local spawn=function(key,f=null)
                {
                    local i=idx++;
                    return T.spawnUnit("scripts/entity/tactical/"+key,f==null?enemy:f,ar.X+1+(i%12),ar.Y+1+(i/12),false);
                };
                T.caseRun(1530,"test_1530_bestiary",function(c)
                {
                    foreach(name in ["pale_fh_marshal_rally","pale_fh_vizier_decree","mini_pale_fh_marshal_rally","mini_pale_fh_vizier_decree","mini_pale_flamewing_phase2"])
                        c.ok(::doesBrushExist(name),"brush "+name);
                    local tt="";
                    foreach(k,v in ::Const.Tactical.TerrainType) tt+=k+"_"+v+",";
                    T.logPair("terrain",{tags=tt});
                    foreach(pair in [["wild_wyvern_young","wyvern_scales"],["wild_wyvern","wyvern_scales"],["bp_flamewing_wyvern_boss","flamewing_boss"],
                        ["wild_gryphon","gryphon_apex"],["wild_eagle","eagle_eyes"],["frost_eagle","frost_eagle"],["bp_ash_vulture","vulture_carrion"],
                        ["bp_gargoyle","gargoyle_stone"],["vampiric_bat","vampiric_bat"],["rf_draugr_frost_raven","frost_raven"],["pale_barrow_crows","barrow_crows"],["wild_giant_spider","giant_spider"]])
                    {
                        local a=spawn("enemies/"+pair[0]), skills=a.getSkills();
                        c.ok(skills.hasSkill("racial.pale_"+pair[1]),pair[0]);
                        local tags="";
                        foreach(x in skills.getAllSkillsOfType(::Const.SkillType.Active | ::Const.SkillType.StatusEffect | ::Const.SkillType.Racial)) tags+=x.getID()+",";
                        T.logPair("beast",{name=pair[0],perks=skills.getAllSkillsOfType(::Const.SkillType.Perk).len(),tags=tags});
                        if(pair[1]=="flamewing_boss")
                        {
                            a.triggerEnragedPhase2();
                            c.ok(skills.hasSkill("effects.pale_flamewing_phase2") && !skills.hasSkill("actives.pale_take_off"),"grounded");
                        }
                    }
                });
                T.caseRun(1531,"test_1531_command",function(c)
                {
                    foreach(key in ["goblin_king_boss","goblin_arch_shaman_boss","goblin_marshal_boss","noble_citadel_marshal_boss","noble_aerie_commander_boss",
                        "southern_vizier_general_boss","southern_golden_eagle_captain_boss","southern_eagle_archer","goblin_infantry_sapper","orc_shaman","noble_gryphon_knight"])
                    {
                        local a=spawn("enemies/"+key), list=a.getSkills();
                        T.logPair("leader",{unit=key,n=list.getAllSkillsOfType(::Const.SkillType.Perk).len()});
                        c.ok(list.getAllSkillsOfType(::Const.SkillType.Perk).len()>=5,"perks "+key);
                        if(key!="noble_citadel_marshal_boss" && key!="southern_vizier_general_boss") continue;
                        local north=key=="noble_citadel_marshal_boss", name=north?"pale_fh_marshal_rally":"pale_fh_vizier_decree";
                        local order=list.getSkillByID("actives."+name);
                        local ally=spawn(north?"humans/noble_footman":"humans/conscript");
                        local other=spawn(north?"humans/conscript":"humans/noble_footman");
                        c.ok(order!=null && order.onUse(a,a.getTile()),"command "+key);
                        c.ok(!order.isUsable(),"cooldown");
                        c.ok(!other.getSkills().hasSkill("effects."+name),"other nation");
                        local buff=ally.getSkills().getSkillByID("effects."+name);
                        c.ok(buff!=null,"ally");
                        if(buff!=null)
                        {
                            if(!north) {buff.onTurnEnd(); c.eq(buff.m.Turns,1,"duration");}
                            buff.onTurnEnd();
                            c.ok(!ally.getSkills().hasSkill("effects."+name),"expires");
                        }
                    }
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd=false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
