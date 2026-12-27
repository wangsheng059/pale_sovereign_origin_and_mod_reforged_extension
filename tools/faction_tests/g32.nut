local mod = ::Hooks.register("z_tmp_cavalry_test_g32", "1.0.0", "Faction combat 32");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g32",{
        Title = "Faction tactical checks", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = true,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local F = S.FH, M = S.Mounts;
            F.D.Day=105;
                foreach (id,g0 in clone F.D.Parties)
                    if (g0.Source=="holy" && "Native" in g0 && g0.Kind=="patrol")
                        F.settleParty(F.getHub("holy"),g0,F.entity(g0.ID));
            S.set("CrusaderStage",1);
            local h=F.getHub("holy"), g=F.prepareBorder(h,"grandmaster"), other=F.prepareBorder(h,"witch_master");
            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_32",[dummy],function(ts)
            {
                local ar = T.prepareFlatArena(14,9), x = ar.X+2, y = ar.Y+2;
                local enemy = ::Const.Faction.Enemy, pc = ::Const.Faction.Player, pets = ::Const.Faction.PlayerAnimals;
                local spawn = @(key,f,dx,dy) T.spawnUnit("scripts/entity/tactical/" + key,f,x+dx,y+dy,false);
                local killer=spawn("player",pc,1,2);
                T.caseRun(321,"test_321_knockdown",function(c)
                {
                    local p=F.entity(g.ID), t=p.getTroops().top();
                    local a=T.spawnUnit(t.Script,enemy,x,y,false);
                    ::Tactical.Entities.setupEntity(a,t);
                    c.eq(a.getFlags().get("FH_PatrolBoss"),g.UID,"identity");
                    c.ok(!S.canMarkEnemy(a),"no binding");
                    c.ok(!a.getFlags().has("PaleLegendaryChampion"),"not a kill");
                    foreach (it in a.getItems().getAllItems()) c.ok(F.isCopy(it),"no drops");
                    local tile=a.getTile(), xp=killer.getXP(), n=p.getTroops().len();
                    a.kill(killer,null,::Const.FatalityType.None,false);
                    c.eq(a.getHitpoints(),1,"saint");
                    c.ok(a.isAlive(),"first rescue");
                    c.eq(killer.getXP(),xp,"no false credit");
                    a.kill(killer,null,::Const.FatalityType.None,false);
                    c.ok(g.Escaped,"retreat marker");
                    c.ok(killer.getXP()>xp,"credit");
                    c.ok(!tile.IsCorpseSpawned,"no corpse");
                    c.eq(p.getTroops().len(),n-1,"off roster");
                    F.resolveBorderBattle(g,false);
                    c.eq(F.peekEscape(),null,"no notice for survivors");
                });
                T.caseRun(322,"test_322_retreat",function(c)
                {
                    local p=F.entity(other.ID), t=p.getTroops().top();
                    local a=T.spawnUnit(t.Script,enemy,x+3,y,false);
                    ::Tactical.Entities.setupEntity(a,t);
                    local tile=a.getTile(), xp=killer.getXP();
                    a.retreat();
                    c.eq(killer.getXP(),xp,"no credit for rout");
                    c.ok(!tile.IsCorpseSpawned,"no corpse");
                    c.ok(other.Escaped,"rout");
                    F.resolveBorderBattle(other,true);
                    c.eq(F.peekEscape().Victor,"player","win");
                    c.eq(F.peekEscape().Role,"witch_master","role");
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd = false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
