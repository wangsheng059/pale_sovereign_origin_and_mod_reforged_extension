local mod = ::Hooks.register("z_tmp_cavalry_test_g163", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g163",{
        Title="Faction world 163", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- ::Const.Faction.Enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Check_163",[dummy],function(ts)
            {
                local ar=T.prepareFlatArena(14,9), E=M.Enemies, enemy=::Const.Faction.Enemy;
                local all=[], foes=[], spawn=function(h,index,x,y){
                    local t=F.troop(h,h.Roster[index],enemy);
                    local a=T.spawnUnit(t.Script,enemy,ar.X+x,ar.Y+y,false);
                    ::Tactical.Entities.setupEntity(a,t);
                    a.getSkills().onCombatStarted(); a.setActionPoints(9); all.push(a);
                    return a;
                };
                local add=function(x,y){
                    local a=T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider",::Const.Faction.Player,ar.X+x,ar.Y+y,false);
                    foes.push({Actor=a}); all.push(a); return a;
                };
                local court=F.getHub("court"), north=F.hubs("north")[0], south=F.hubs("south")[0];
                T.caseRun(1630,"test_1630_swarm",function(c){
                    local a=spawn(court,1,5,4), b=F.battleSession("test",court,"location",enemy);
                    F.Active=b; F.lockBats(court,b);
                    local f1=add(7,4), f2=add(7,5), f3=add(8,4);
                    T.lightArena();
                    local seen=F.bossThreats(a,foes);
                    c.eq(seen.len(),3,"visible");
                    foreach(f in seen) f.Ready=true;
                    local p=F.bestSkill(a,foes,seen);
                    c.ok(p!=null && p.Skill.getID()=="actives.pale_dark_swarm","cluster");
                    foreach(f in seen) S.fhApplyStatus(f.Actor,"pale_arch_swarm",1);
                    p=F.bestSkill(a,foes,seen);
                    c.ok(p!=null && p.Skill.getID()=="actives.pale_bat_tide","avoid duplicate");
                    b.Objectives <- {brood={Broken=true}};
                    c.ok(F.bestSkill(a,foes,seen)==null,"no summons after sabotage");
                    F.closeBats(b); F.Active=null;
                });
                F.Active=null;
                T.caseRun(1631,"test_1631_tempo",function(c){
                    local a=spawn(north,0,4,3),order=a.getSkills().getSkillByID("actives.pale_fh_marshal_rally");
                    local l=spawn(north,2,6,3), r=spawn(north,3,6,4);
                    local seen=F.bossThreats(a,foes);
                    c.ok(F.orderScore(a,order,seen,true)>0,"line fighting");
                    c.eq(F.orderScore(a,order,[],true),0,"no premature order");
                    S.applyBriefEffect(l,"fh_marshal_rally"); S.applyBriefEffect(r,"fh_marshal_rally");
                    c.eq(F.orderScore(a,order,seen,true),0,"no duplicate effect");
                    c.ok(a.getAIAgent().getBehavior(::Const.AI.Behavior.ID.FH_Special)!=null,"agent");
                    c.ok(F.commandPlan(a,[])==null,"no hidden target");
                });
                T.caseRun(1632,"test_1632_switch",function(c){
                    local a=spawn(south,1,8,5);
                    local st=F.planBossSwap(a,foes);
                    c.ok(S.Flight.isAirborne(a) && st==null,"ground enemy does not pin flyer");
                    S.Flight.landActor(a,"active");
                    local p=F.commandPlan(a,foes);
                    c.ok(p!=null && "Swap" in p && p.Swap,"melee emergency");
                    a.getFlags().set("FH_SwapRound",::Time.getRound());
                    c.ok(F.planBossSwap(a,foes)==null,"no loop");
                    a.getFlags().remove("FH_SwapRound");
                    local ammo=a.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
                    ammo.setAmmo(0);
                    c.ok(F.planBossSwap(a,[{Actor=add(2,1)}]).Swap,"empty quiver");
                });
                foreach(a in all) T.despawnUnit(a);
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real,150,function(end){ T.CombatLockEnd=false; done(ts); },null);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
