local mod = ::Hooks.register("z_tmp_cavalry_test_g102", "1.0.0", "Faction combat 102");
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
    T.registerGroup(mod,"g102",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_102",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local function checkProfile(kind,role,mount,champ,expect)
                {
                    local h=F.hubs(kind)[0], u=F.unit(h,role,mount,champ), t=F.troop(h,u,enemy);
                    local a=T.spawnUnit(t.Script,enemy,x+4,y+2,false);
                    ::Tactical.Entities.setupEntity(a,t);
                    local c=T.newChecker(), name=role+"_"+mount+"_"+champ;
                    c.eq(a.m.PaleApprovedMountID,mount,"real approved mount");
                    a.setHitpoints(1);
                    c.eq(S.soulSpeciesOfActor(a),expect,"live source");
                    c.eq(S.canMarkEnemy(a),expect>0,"mark gate");
                    if (mount!="")
                    {
                        M.detach(a);
                        c.ok(!M.isMounted(a),"dismounted");
                        c.eq(S.soulSpeciesOfActor(a),expect,"entry decision locked");
                    }
                    if (role=="eagle")
                    {
                        a.getFlags().set("FH_Role","conscript");
                        c.eq(S.soulSpeciesOfActor(a),0,"model-only substitute");
                        a.getFlags().set("FH_Role","eagle");
                    }
                    a.getFlags().set("FH_NoSoul",true);
                    c.eq(S.soulSpeciesOfActor(a),0,"temporary");
                    a.getFlags().remove("FH_NoSoul");
                    a.getFlags().set("FH_PatrolBoss","test");
                    c.eq(S.soulSpeciesOfActor(a),0,"patrol");
                    T.logPair("soul_filter",{profile=name,kind=expect});
                    T.despawnUnit(a);
                    return c;
                }
                foreach (i,r in [["south","eagle","desert_eagle",false,30],["south","eagle","golden_eagle",true,30],
                    ["north","scout","pegasus",true,0],["north","scout","royal_pegasus",false,0],
                    ["north","scout","royal_pegasus",true,34],["north","scout","",true,0],
                    ["north","pegasus","royal_pegasus",false,34],["north","gryphon","royal_gryphon",false,33]])
                {
                    local c=checkProfile(r[0],r[1],r[2],r[3],r[4]);
                    T.finishCase(1021+i,"test_"+(1021+i)+"_unit_profile",c);
                }
                T.caseRun(1029,"test_1029_excluded_monsters",function(c)
                {
                    foreach (k in ["wild_wyvern_young","bp_gargoyle","goblin_bat_rider","vampiric_bat","rf_draugr_frost_raven","pale_barrow_crows","bp_ash_vulture","goblin_infantry_sapper"])
                    {
                        local a=spawn("enemies/"+k,enemy,5,4);
                        a.setHitpoints(1);
                        c.ok(!S.canMarkEnemy(a) && S.soulSpeciesOfActor(a)==0,"unmarked "+k);
                        a.makeMiniboss();
                        a.setHitpoints(1);
                        c.ok(!S.canMarkEnemy(a) && S.soulSpeciesOfActor(a)==0,"not unlocked by promotion "+k);
                        T.despawnUnit(a);
                    }
                    c.eq(S.Souls.len(),36,"no new soul ID");
                    c.ok(S.enemyLabelsForScripts(S.Souls[30].Scripts).find("城邦巨鹰射手")!=null,"eagle in codex");
                    c.ok(S.enemyLabelsForScripts(S.Souls[34].Scripts).find("贵族飞马斥候（仅冠军且入场骑皇家飞马）")!=null,"conditional source in codex");
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
