local mod = ::Hooks.register("z_tmp_cavalry_test_g36", "1.0.0", "Faction combat 36");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g36",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;
            F.D.Court.Invited=true; F.D.Court.Proof="首领"; F.signPact();
            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_36",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local PF=S.Flight;
                T.caseRun(361,"test_361_night_discount",function(c)
                {
                    local ally=spawn("player",pc,1,1), foe=T.spawnUnit(::Const.World.Spawn.Troops.BanditThug.Script,enemy,x+3,y+1,false);
                    local baseCost=PF.getBaseHoverWeight(ally,"cave_bat","");
                    local day=PF.getHoverFatigue(ally,"cave_bat","",false,false);
                    local night=PF.getHoverFatigue(ally,"cave_bat","",false,true);
                    local enemyNight=PF.getHoverFatigue(foe,"cave_bat","",false,true);
                    local take=PF.getTakeOffFatigue(ally,"cave_bat","");
                    c.eq(night,::Math.max(0,day-3),"ordinary bat");
                    c.ok(F.opinion("advisor","test",[50,0]),"credit");
                    c.ok(F.hasAdvisor(),"available");
                    c.eq(PF.getBaseHoverWeight(ally,"cave_bat",""),baseCost,"no weight");
                    c.eq(PF.getTakeOffFatigue(ally,"cave_bat",""),take,"no takeoff");
                    c.eq(PF.getHoverFatigue(ally,"cave_bat","",false,false),day,"day");
                    c.eq(PF.getHoverFatigue(ally,"cave_bat","",true,true),::Math.max(0,day+5-4),"night + injury");
                    c.eq(PF.getHoverFatigue(ally,"cave_bat","",false,true),::Math.max(0,night-1),"night");
                    c.eq(PF.getHoverFatigue(foe,"cave_bat","",false,true),enemyNight,"foe");
                    F.breakPact();
                    c.eq(PF.getHoverFatigue(ally,"cave_bat","",false,true),night,"loss");
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
