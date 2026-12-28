local mod = ::Hooks.register("z_tmp_cavalry_test_g152", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g152",{
        Title="Faction world 152", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_152",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                T.caseRun(1520,"test_1520_mounted",function(c)
                {
                    local rows=[["Knight","knight","knight_warhorse"],["Conscript","conscript","camel"],["BanditRaider","bandit_raider","nag"],
                        ["Conscript","southern_eagle_archer","desert_eagle"],["Conscript","southern_eagle_archer","golden_eagle"],
                        ["PaleCrusaderPaladin","pale_crusader_paladin","sanctum_pegasus"],["OrcWarrior","orc_warrior","war_boar"]];
                    foreach(i,entry in rows)
                    {
                        local t=clone ::Const.World.Spawn.Troops[entry[0]];
                        t.Script <- E.mountedScriptOf(entry[1],entry[2]); t.Faction <- enemy; t.Variant <- 0;
                        local a=T.spawnUnit(t.Script,enemy,ar.X+2+(i%4)*3,ar.Y+2+(i/4)*3,false);
                        ::Tactical.Entities.setupEntity(a,t);
                        local st=M.getState(a), mount=st!=null && st.Riding?st.Record.Mount:"none";
                        c.eq(mount,entry[2],"mounted "+entry[1]);
                        if(entry[1]=="southern_eagle_archer") c.eq(S.soulSpeciesOfActor(a),30,"eagle soul");
                        if(entry[1]=="knight") c.eq(S.soulSpeciesOfActor(a),15,"knight soul");
                        T.logPair("tactical",{actor=entry[1],ride=mount});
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
