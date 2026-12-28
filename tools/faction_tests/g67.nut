local mod = ::Hooks.register("z_tmp_cavalry_test_g67", "1.0.0", "Faction combat 67");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g67",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;

            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_67",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                T.caseRun(670,"test_670_bats_are_size_five_without_dive_bonus",function(c)
                {
                    local A=S.Flight, fam=M.Families.giant_bat;
                    c.eq(fam.SizeClass,5,"family");
                    c.eq(A.FlyingFamilies.giant_bat.Size,5,"flight family");
                    c.eq(fam.Reach,0,"zero reach bonus");
                    c.ok(fam.Light=="always" && fam.LimitWeight && M.WeightLimit==30,"light, armor limit thirty");
                    c.eq(A.FlyingFamilies.giant_bat.NightHoverDiscount,3,"night discount");
                    c.eq(A.ramStancePct("giant_bat","dive"),100,"family impact");
                    c.eq(A.ramStancePct("carrion_vulture","dive"),120,"normal medium dive");
                    c.eq(A.SoloFlyerSpecs.rf_draugr_frost_raven.Size,3,"raven stays small");
                    c.eq(A.getMountSizeValue("spider"),3,"spider stays small");
                    c.eq(A.getMountSizeValue("tamed_eagle"),7,"raptor stays large");
                    foreach (idx,id in ["cave_bat","sky_hunter_bat","vampiric_bat_mount"])
                    {
                        local a=spawn("enemies/bandit_thug",pc,1+idx,1);
                        T.equipLoadout(a,null,null,null,null);
                        M.attach(a,M.newRecord(id, { SkipTraits = true }));
                        c.ok(M.isMounted(a),id+" riding");
                        c.eq(A.getSizeClass(a),5,id+" mounted size");
                        c.eq(M.Mounts[id].SizeClass,5,id+" configured");
                        c.eq(A.getMountSizeValue(id),5,id+" hover input");
                        c.eq(A.ramStancePct(id,"dive"),100,id+" dive");
                        c.eq(A.ramStancePct(id,"air"),100,id+" air");
                        c.eq(A.ramStancePct(id,"ground"),65,id+" ground");
                        c.eq(A.getBaseHoverWeight(a),9,id+" unarmored human");
                        c.eq(A.getHoverFatigue(a,null,null,false,true),6,id+" night");
                        c.eq(A.getHoverFatigue(a,null,null,true,true),11,id+" wing injury");
                        c.eq(A.calcFullFallDamage(a),42,id+" fall");
                        M.detach(a);T.despawnUnit(a);
                    }
                    local v=spawn("enemies/vampiric_bat",enemy,6,3);
                    c.eq(A.getSizeClass(v),5,"independent size");
                    c.eq(M.bodyMass(v),30,"independent mass");
                    c.eq(A.getHoverFatigue(v,null,null,false,false),5,"day");
                    c.eq(A.getHoverFatigue(v,null,null,false,true),2,"night");
                    c.eq(A.getHoverFatigue(v,null,null,true,true),7,"wing injury");
                    c.eq(A.calcFullFallDamage(v),34,"fall");
                    local imp=A.calcBeastRamDamage(v,4,4,"dive");
                    c.eq(imp.BaseImpact,imp.Distance+imp.Weight+imp.Tier+imp.Speed,"live beast dive x1");
                    c.eq(imp.Tier,10,"size term");
                    c.eq(A.ramStancePct("vampiric_bat","dive"),100,"independent preview");
                    T.despawnUnit(v);
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
