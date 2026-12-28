local mod = ::Hooks.register("z_tmp_cavalry_test_g165", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g165",{
        Title="Faction world 165", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_165",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                local all=[], player=::Const.Faction.Player, f=S.Flight, ai=f.AI;
                local make=function(path,side,tile)
                {
                    local a=T.spawnUnit("scripts/entity/tactical/"+path,side,tile.SquareCoords.X,tile.SquareCoords.Y,false);
                    a.setActionPoints(9); all.push(a);
                    return a;
                };
                local clear=function(){foreach(a in all) T.despawnUnit(a); all.clear();};
                local center=::Tactical.getTileSquare(ar.X+6,ar.Y+4);
                T.caseRun(1650,"test_1650_flame",function(c)
                {
                    local a=make("enemies/bp_flamewing_wyvern_boss",enemy,center);
                    local sk=a.getSkills().getSkillByID("actives.pale_flamewing_breath"), tile=center.getNextTile(2);
                    local cone=sk.getAffectedTiles(center,tile);
                    local one=make("enemies/bandit_raider",player,tile);
                    T.lightArena();
                    local before=ai.flameCone(a,sk,center,tile);
                    c.ok(before>0,"can hit");
                    one.setHitpoints(18);
                    c.ok(ai.flameCone(a,sk,center,tile)>before,"finisher");
                    local other=make("enemies/bandit_raider",enemy,cone[1]);
                    c.eq(ai.flameCone(a,sk,center,tile),0.0,"no friendly fire");
                    other.setFaction(player);
                    c.ok(ai.flameCone(a,sk,center,tile)>before+0.5,"sweep");
                    a.triggerEnragedPhase2();
                    c.ok(!f.isAirborne(a) && !a.getSkills().hasSkill("actives.pale_flamewing_breath"),"broken wing");
                    local tail=a.getSkills().getSkillByID("actives.pale_flamewing_tail");
                    local two=make("enemies/bandit_raider",player,center.getNextTile(5));
                    c.ok(ai.beastStrike(a,tail,one)>0,"sweep pair");
                    two.setFaction(enemy);
                    c.eq(ai.beastStrike(a,tail,one),0.0,"tail avoids ally");
                });
                clear();
                T.caseRun(1651,"test_1651_indict",function(c)
                {
                    local a=make("humans/boss/pale_crusader_boss_chief_witch_hunter",enemy,center);
                    local tile=::Tactical.getTileSquare(ar.X+8,ar.Y+4), t=make("enemies/bandit_raider",player,tile);
                    a.assignRandomEquipment();
                    a.getSkills().update();
                    c.ok(a.getMainhandItem()!=null,"equipped");
                    local logic=::new("scripts/ai/tactical/behaviors/ai_pale_crusader_indictment");
                    T.lightArena();
                    a.setActionPoints(0);
                    c.eq(logic.canFollowUpOnTarget(a,t,[]),0,"no follow up");
                    local slow=make("enemies/bandit_raider",enemy,::Tactical.getTileSquare(ar.X+4,ar.Y+5));
                    c.eq(logic.canFollowUpOnTarget(a,t,[slow]),0,"no idle footman");
                    local front=make("enemies/bandit_raider",enemy,tile.getNextTile(2));
                    c.eq(logic.canFollowUpOnTarget(a,t,[front]),1,"ally engaged");
                    a.setActionPoints(9);
                    c.eq(logic.canFollowUpOnTarget(a,t,[]),2,"shot");
                    local aura=::new("scripts/skills/effects/pale_crusader_aura_receiver_effect");
                    a.getSkills().add(aura);
                    c.ok(!aura.isAltarLost(),"no altar");
                    F.Active=F.battleSession("holy",F.getHub("holy"),"location",enemy);
                    F.Active.Objectives <- {altar={Broken=true}};
                    c.ok(aura.isAltarLost(),"sanctuary disabled");
                });
                F.Active=null;clear();
                T.caseRun(1652,"test_1652_order",function(c)
                {
                    local h=F.hubs("south")[0];
                    local unit=function(i,tile){
                        local t=F.troop(h,h.Roster[i],enemy);
                        local a=T.spawnUnit(t.Script,enemy,tile.SquareCoords.X,tile.SquareCoords.Y,false);
                        ::Tactical.Entities.setupEntity(a,t);
                        a.getSkills().onCombatStarted(); a.setActionPoints(9); all.push(a);return a;
                    };
                    local leader=unit(0,center),left=unit(2,center.getNextTile(1)),right=unit(3,center.getNextTile(3));
                    local foe=make("enemies/bandit_raider",player,center.getNextTile(2));
                    T.lightArena();
                    local plan=F.commandPlan(leader,[{Actor=foe}]);
                    c.ok(plan!=null && plan.Skill.getID()=="actives.pale_fh_vizier_decree","close support");
                    c.ok(F.bossThreats(leader,[{Actor=foe},{Actor=foe},{Actor=null},{Actor=left}]).len()==1,"filter");
                });
                clear();
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd=false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
