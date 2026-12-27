local mod = ::Hooks.register("z_tmp_cavalry_test_g44", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g44",{
        Title="Faction world 44", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.caseRun(441,"test_441_units",function(c)
            {
                local types=::Const.World.Spawn.Troops;
                foreach (key in ["Spider","WildGiantSpider","SkeletonPriest","RF_SkeletonLegatus","OrcWyvernRider","OrcSkyRaider","NomadOutlaw","SkeletonHeavy","NomadArcher","Gladiator","Direwolf","VampiricBat","WildWyvernYoung"])
                    c.ok(key in types && types[key].Script!="",key);
                c.ok(::Const.Faction.Enemy!=::Const.Faction.Player && ::Const.Faction.PlayerAnimals!=::Const.Faction.Enemy,"distinct factions");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
