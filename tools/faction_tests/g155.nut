local mod = ::Hooks.register("z_tmp_cavalry_test_g155", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g155",{
        Title="Faction world 155", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_155",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                local idx=0;
                local spawn=function(key,f)
                {
                    local i=idx++;
                    return T.spawnUnit("scripts/entity/tactical/"+key,f,ar.X+1+(i%12),ar.Y+1+(i/12),false);
                };
                T.caseRun(1550,"test_1550_crusade",function(c)
                {
                    local a=spawn("humans/pale_crusader_witch_hunter_champion",enemy);
                    local s=a.getSkills().getSkillByID("actives.pale_crusader_indictment");
                    c.eq(s.m.FatigueCost,10,"fatigue");
                    c.eq(s.m.ActionPointCost,0,"ap");
                    c.eq(s.m.MaxRange,7,"range");
                    local p=clone a.getBaseProperties(), initial=p.MeleeDefense;
                    ::new("scripts/skills/effects/pale_crusader_indicted_effect").onUpdate(p);
                    c.eq(p.MeleeDefense,initial-15,"defense");
                    p.RerollMoraleChance=0;
                    foreach(key in ["minor","full","minor"])
                        ::new("scripts/skills/traits/pale_crusader_ward_"+key+"_trait").onUpdate(p);
                    c.eq(p.RerollMoraleChance,50,"nonstacking");
                    local b=spawn("humans/pale_crusader_priest",enemy);
                    c.ok(b.isAlive(),"priest");
                });
                T.caseRun(1551,"test_1551_gifts",function(c)
                {
                    local a=spawn("humans/noble_footman",enemy), t=spawn("enemies/wild_wyvern",::Const.Faction.PlayerAnimals);
                    local g=::new("scripts/skills/perks/perk_bgp_gods_gaze");
                    a.getSkills().add(g);
                    for(local i=0;i<6;++i) g.onTargetKilled(t,null);
                    c.eq(g.m.Gifts,30,"four gifts once");
                    c.eq(g.m.StunCharges,1,"one stun");
                    c.eq(g.m.MoveStacks,1,"one move");
                    c.eq(g.m.ShellStacks,1,"one shell");
                    c.eq(g.m.APRound,::Time.getRound()+1,"delayed");
                    local ap=a.getCurrentProperties().ActionPoints;
                    g.m.APRound=::Time.getRound();g.onNewRound();
                    c.eq(a.getCurrentProperties().ActionPoints,ap+2,"next round");
                    g.m.APRound--;g.onNewRound();
                    c.eq(a.getCurrentProperties().ActionPoints,ap,"gift expired");
                });
                T.caseRun(1552,"test_1552_frost",function(c)
                {
                    local a=spawn("enemies/frost_eagle",enemy), t=spawn("humans/noble_footman",::Const.Faction.PlayerAnimals);
                    local p=a.getSkills(), i=t.getCurrentProperties().Initiative;
                    p.getSkillByID("racial.pale_frost_eagle").onTargetHit(p.getSkillByID("actives.pale_frost_peck"),t,0,0,0);
                    t.getSkills().update();
                    c.eq(t.getCurrentProperties().Initiative,i-15,"frost");
                    local x=t.getSkills().getSkillByID("effects.pale_frost_peck");
                    x.onTurnEnd();t.getSkills().update();
                    c.eq(t.getCurrentProperties().Initiative,i,"expired");
                    a.onMovementUndo(a.getTile(),0);
                    local tt=::Const.Tactical.TerrainType;
                    local ground={m={ActionPointCosts=[0,1,2,3],FatigueCosts=[0,2,4,6]},actor={onMovementStep=function(t,l){return this.m.ActionPointCosts[t.Type];},onMovementUndo=function(t,l){return this.m.FatigueCosts[t.Type];}}};
                    local proxy={Flight={isAirborne=function(a){return false;}}}, tile={Type=tt.RoughGround,Subtype=::Const.Tactical.TerrainSubtype.Snow};
                    c.eq(S.snowMovement.call(proxy,ground,tile,0,false),2,"snow step");
                    c.eq(S.snowMovement.call(proxy,ground,tile,0,true),4,"snow undo");
                    c.eq(ground.m.ActionPointCosts[tt.RoughGround],3,"restore");
                });
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd=false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
