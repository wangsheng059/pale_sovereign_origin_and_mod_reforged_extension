// Exercise both admission limits and real summoned actors in a disposable campaign.
local mod=::Hooks.register("z_tmp_cavalry_test_g189","1.0.0","Leader summons and phase transitions");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave=@(__original) function(){};
    q.saveCampaign=@(__original) function(...){};
});
mod.queue([">mod_msu",">mod_local_rules",">mod_reforged",">mod_pale_sovereign",">mod_conquest",">mod_stronghold"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest,S=::PaleSovereign,F=S.FH,M=S.Mounts,AI=M.AI;
    local enemy=::Const.Faction.Enemy, player=::Const.Faction.PlayerAnimals, ids=::Const.AI.Behavior.ID;
    T.registerGroup(mod,"g189",{
        Title="Leaders and reinforcements",Kind="world",Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG15",Affixes=false,
        OnWorld=function(world,done)
        {
            T.CombatLockEnd=true;
            local dummy=clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy; dummy.Variant <- 0;
            T.startFlatCombat(world,"FH_Summons_189",[dummy],function(ts)
            {
                T.enableTurbo50(ts);
                local ar=T.prepareFlatArena(15,11), center=::Tactical.getTileSquare(ar.X+7,ar.Y+5), all=[], graves=[];
                local at=function(dir,n=1)
                {
                    local pos=center;
                    for(local i=0;i<n;++i) pos=pos.getNextTile(dir);
                    return pos;
                };
                local spawn=function(key,tile,side)
                {
                    local path=key.find("scripts/")==0?key:"scripts/entity/tactical/enemies/"+key;
                    local a=T.spawnUnit(path,side,tile.SquareCoords.X,tile.SquareCoords.Y,false);
                    all.push(a);
                    if (key=="skeleton_boss")
                    {
                        F.frontAttributes(a,key); F.frontEquipment(a,key);
                        a.getFlags().set("FH_EmperorPhase",1);
                    }
                    else a.assignRandomEquipment();
                    a.onSpawned(); a.getSkills().onCombatStarted(); a.getSkills().update();
                    a.setHitpoints(a.getHitpointsMax());a.setActionPoints(a.getActionPointsMax());a.setFatigue(0);
                    return a;
                };
                local clear=function()
                {
                    F.Active=null;
                    foreach(u in all) if (T.isOnField(u)) T.despawnUnit(u);
                    foreach(t in graves) if (t.Properties.has("Corpse")) ::BGP.Necro.removeCorpse(t);
                    all.clear();graves.clear();
                };
                local see=function(a,t)
                {
                    T.lightArena();T.ensureVisible(a,t.getTile());
                    local ag=a.getAIAgent();
                    AI.ensureAgentBehavior(ag,true);ag.onTurnStarted();
                    local row=ag.getKnownOpponents();
                    row.clear();row.push({Actor=::MSU.asWeakTableRef(t),Tile=t.getTile(),TTL=6});
                    return row;
                };
                T.caseRun(1890,"ascension_and_reinforcements",function(c)
                {
                    local a=spawn("skeleton_boss",center,enemy), f=a.getFlags(), team=F.getHub("undead");
                    local t=spawn("bandit_raider",at(1,3),player);
                    F.Active=F.battleSession("probe",team,"location",enemy);
                    c.eq(F.guardPlan(a),null,"no early reinforcement");
                    a.setHitpoints(::Math.floor(a.getHitpointsMax()*0.5));
                    F.checkEmperor(a);
                    c.eq(f.getAsInt("FH_EmperorPhase"),2,"second phase");
                    c.eq(a.getActionPointsMax(),12,"extra action points");
                    a.setActionPoints(12);
                    local rows=see(a,t);
                    foreach(dir in [1,2,4,5])
                    {
                        local tile=at(dir,2);graves.push(tile);
                        local guard=spawn(::Const.World.Spawn.Troops.RF_SkeletonHeavyElite.Script,tile,enemy);
                        guard.kill(t,null,::Const.FatalityType.None,true);
                    }
                    T.lightArena();
                    local bodies=F.guardCorpses(a), plan=F.guardPlan(a);
                    c.eq(bodies.len(),4,"actual heavy guard corpses");
                    if (bodies.len()<2) return;
                    c.ok(plan!=null && plan.len()==2,"two free seats");
                    c.ok(plan[0].ID==at(1,2).ID,"screen the emperor");
                    local chosen=F.commandPlan(a,rows);
                    c.ok(chosen!=null && chosen.Skill.getID()=="actives.pale_conqueror_awaken_guard","actual AI wake choice");
                    if (chosen==null) return;
                    local active=F.Active;
                    for (local i=0;i<55;++i) active.Reserved["lock"+i] <- true;
                    local limited=F.guardPlan(a);
                    c.ok(limited!=null && !limited.len(),"capacity fallback");
                    active.Reserved.clear();
                    local blocked=plan[0], corpse=blocked.Properties.get("Corpse");
                    corpse.FH_Reserved <- true;
                    local alternative=F.guardPlan(a);
                    c.ok(alternative!=null && alternative.find(blocked)==null,"never steal reserved corpse");
                    delete corpse.FH_Reserved;
                    c.ok(F.awaken(a,chosen.Skill),"created guards");
                    c.eq(f.getAsInt("FH_EmperorWakes"),1,"only one use spent");
                    c.eq(active.Reserved.len(),0,"all reservations released");
                    foreach(tile in plan)
                    {
                        c.ok(tile.IsOccupiedByActor && !tile.Properties.has("Corpse"),"admitted and consumed");
                        if (!tile.IsOccupiedByActor) continue;
                        local u=tile.getEntity();all.push(u);
                        c.ok(u.getFlags().has("FH_NoCredit") && u.getFlags().has("PaleNoResurrection"),"no reward feedback");
                        c.eq(u.getActionPoints(),0,"does not attack on spawn");
                        u.getAIAgent().onTurnStarted();
                        c.ok(u.getAIAgent().getBehavior(ids.PaleMountedCharge)!=null,"guard uses heuristics");
                    }
                    f.set("FH_EmperorWakes",2);
                    c.eq(F.guardPlan(a),null,"finite reserves");
                });
                clear();
                T.caseRun(1891,"bat_tide_selection",function(c)
                {
                    local leader=spawn("goblin_arch_shaman_boss",center,enemy), target=spawn("bandit_raider",at(1,5),player);
                    local h=F.getHub("court"); F.Active=F.battleSession("probe2",h,"location",enemy);
                    local b=F.Active;b.BatReserve=2;
                    local foes=see(leader,target);
                    local st=F.commandPlan(leader,foes);
                    c.ok(st!=null && st.Skill.getID()=="actives.pale_bat_tide","summon when swarm is out of reach");
                    c.ok(F.invoke(leader,"bat_tide",center),"real summon");
                    c.eq(b.BatUsed,2,"reserve spent");
                    c.eq(F.batCount(),2,"two registered bats");
                    foreach (ref in b.BatActors)
                    {
                        local bat=ref.get();all.push(bat);
                        c.ok(S.Flight.isAirborne(bat) && bat.getActionPoints()==0,"bats enter flying without AP");
                        bat.getAIAgent().onTurnStarted();
                        c.ok(bat.getAIAgent().getBehavior(ids.PaleMountedCharge)!=null,"bat uses heuristics");
                    }
                    c.ok(!F.canInvoke(leader,"bat_tide"),"no more reserves");
                });
                clear();
                T.caseRun(1892,"guest_autopilot",function(c)
                {
                    foreach(i,key in ["barbarian_champion_guest","barbarian_firstborn","barbarian_marauder_guest","barbarian_thrall_guest"])
                    {
                        local pos=at(i,2);
                        local guest=T.spawnUnit("scripts/entity/tactical/humans/"+key,::Const.Faction.Player,pos.SquareCoords.X,pos.SquareCoords.Y);
                        all.push(guest);
                        guest.m.IsControlledByPlayer=true;
                        guest.enableAIControl();
                        local ag=guest.getAIAgent();
                        ag.onTurnStarted();
                        c.ok(::Autopilot.isUnderAIControl(guest) && ag.getBehavior(ids.PaleMountedCharge)!=null,key+" joins Plan A");
                        F.trainEnemy(guest);
                        c.ok(!guest.getFlags().has("FH_TrainingGrade"),key+" cannot inherit enemy training during AI control");
                        guest.cancelAIControl();
                        c.ok(!::Autopilot.isUnderAIControl(guest),key+" returns to player");
                    }
                });
                clear();
                T.waitUntilIdle(function(){::Time.scheduleEvent(::TimeUnit.Real,150,function(end){T.CombatLockEnd=false;done(ts);},null);});
            });
        }
    });
},::Hooks.QueueBucket.VeryLate);
