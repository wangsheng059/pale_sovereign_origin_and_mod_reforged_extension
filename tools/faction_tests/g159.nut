local mod = ::Hooks.register("z_tmp_cavalry_test_g159", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g159",{
        Title="Faction world 159", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_159",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                T.caseRun(1590,"test_1590_sabotage",function(c)
                {
                    local h=F.hubs("north")[0], b=F.battleSession("siegecheck",h,"assault",enemy);
                    local a=T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider",::Const.Faction.Player,ar.X+4,ar.Y+4,false);
                    local guard=T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider",enemy,ar.X+6,ar.Y+4,false);
                    local second=T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider",enemy,ar.X+11,ar.Y+4,false);
                    b.Actors.other <- ::WeakTableRef(second);
                    F.Active=b; b.Started=true; b.Actors.guard <- ::WeakTableRef(guard);
                    F.installObjectives(b);
                    c.ok("banner" in b.Objectives && "roost" in b.Objectives,"spawn");
                    local skill=a.getSkills().getSkillByID("actives.fh_sabotage");
                    c.ok(skill!=null && !skill.isHidden() && skill.getTooltip().len()>2,"granted");
                    foreach(o in b.Objectives) o.Tile.removeObject();
                    b.Objectives.clear();
                    local t=a.getTile().getNextTile(0);
                    foreach(key in ["banner","roost","altar","brood","powder"])
                    {
                        c.ok(F.addObjective(b,key,t,h),"place "+key);
                        c.ok(skill.onVerifyTarget(a.getTile(),t) && skill.onUse(a,t),"destroy "+key);
                        c.ok(!skill.onUse(a,t) && F.brokenObjective(key) && t.IsEmpty,"once "+key);
                    }
                    c.ok(skill.isHidden() && b.DelayUntil>=4,"consumed");
                    c.ok(guard.getFlags().has("FH_BannerShock"),"shock");
                    F.Active=null;
                    T.despawnUnit(second); T.despawnUnit(guard); T.despawnUnit(a);
                });
                F.Active=null;
                T.caseRun(1591,"test_1591_boss",function(c)
                {
                    local h=F.hubs("north")[0], u=h.Roster[0], t=F.troop(h,u,enemy);
                    local a=T.spawnUnit(t.Script,enemy,ar.X+5,ar.Y+3,false);
                    ::Tactical.Entities.setupEntity(a,t);
                    local who=a.getTile().getNextTile(1), foe=T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider",::Const.Faction.Player,who.SquareCoords.X,who.SquareCoords.Y,false);
                    if(S.Flight.isAirborne(a)) S.Flight.landActor(a,"active");
                    a.setActionPoints(9);
                    local swap=F.planBossSwap(a,[{Actor=foe}]);
                    c.ok(swap!=null && swap.Swap,"close");
                    local n=a.getItems().getAllItems().len(), cost=a.getItems().getActionCost(F.bossSwap(a,true).Cost);
                    c.ok(F.switchBossWeapon(a,true,true) && a.getActionPoints()==9-cost,"paid");
                    c.ok(F.switchBossWeapon(a,false) && a.getItems().getAllItems().len()==n,"restored");
                    T.despawnUnit(foe); T.despawnUnit(a);
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd=false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
