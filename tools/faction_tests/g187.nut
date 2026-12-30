// Each case uses real tactical actors and the installed skill/behavior dispatch.
local mod=::Hooks.register("z_tmp_cavalry_test_g187","1.0.0","Elite AI and kill boundaries");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave=@(__original) function() {};
    q.saveCampaign=@(__original) function(...) {};
});
mod.queue([">mod_msu",">mod_local_rules",">mod_reforged",">mod_pale_sovereign"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, F=S.FH, M=S.Mounts, AI=M.AI, flight=S.Flight;
    local enemy=::Const.Faction.Enemy, other=::Const.Faction.PlayerAnimals, ids=::Const.AI.Behavior.ID;
    T.registerGroup(mod,"g187",{
        Title="Elite choices", Kind="tactical", Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3", ArenaW=16, ArenaH=12, Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local units=[], middle=::Tactical.getTileSquare(ar.X+7,ar.Y+6);
            local hex=function(dir,n=1)
            {
                local t=middle;
                for (local i=0;i<n;++i) t=t.getNextTile(dir);
                return t;
            };
            local make=function(id,place,side=enemy)
            {
                local path=id.find("/")==null?"enemies/"+id:id;
                local fac=::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
                local a=T.spawnUnit("scripts/entity/tactical/"+path,fac,place.SquareCoords.X,place.SquareCoords.Y);
                units.push(a);
                a.assignRandomEquipment();
                a.setFaction(side);
                a.onSpawned();
                if (M.isMounted(a)) M.detach(a);
                a.getSkills().onCombatStarted(); a.getSkills().update();
                a.setHitpoints(a.getHitpointsMax()); a.setActionPoints(a.getActionPointsMax()); a.setFatigue(0);
                return a;
            };
            local see=function(a,targets)
            {
                T.lightArena();
                local ag=a.getAIAgent();
                AI.ensureAgentBehavior(ag,true); ag.onTurnStarted();
                local rows=ag.getKnownOpponents();
                rows.clear();
                foreach(t in targets)
                {
                    T.ensureVisible(a,t.getTile());
                    rows.push({Actor=::MSU.asWeakTableRef(t),Tile=t.getTile(),TTL=6});
                }
                return rows;
            };
            local test=function(n,id,fn)
            {
                local saved=flight.ForceEnabled;
                T.caseRun(n,id,fn);
                flight.ForceEnabled=saved;
                foreach(u in units) if(T.isOnField(u)) T.despawnUnit(u);
                units.clear();
            };
            local cast=function(p) { return p==null?"-":"Swap" in p?"swap":p.Skill.getID(); };
            test(1870,"trample_and_follow",function(c)
            {
                local a=make("barbarian_tundra_mammoth",middle), x=make("bandit_raider",hex(1),other);
                local y=make("bandit_raider",hex(4),other), rows=see(a,[x,y]);
                local p=F.commandPlan(a,rows);
                c.eq(cast(p),"actives.mammoth_stomp","two opposite victims");
                c.ok(p!=null && p.Hits==2,"counts exact neighbors");
                local b=a.getAIAgent().getBehavior(ids.FH_Special);
                c.ok(b!=null && b.onEvaluate(a)>0 && cast(b.m.Plan)==cast(p),"selected by agent");
                a.setActionPoints(4);
                c.eq(cast(F.commandPlan(a,rows)),"actives.mammoth_wild_sweep","four AP remaining");
                a.setActionPoints(3);
                c.eq(F.commandPlan(a,rows),null,"no free attack");
            });
            test(1871,"charge_lane",function(c)
            {
                local a=make("wild_tundra_mammoth",middle), t=make("bandit_thug",hex(2,3),other);
                local rows=see(a,[t]), b=a.getAIAgent().getBehavior(ids.FH_Special);
                c.eq(cast(F.commandPlan(a,rows)),"actives.mammoth_wild_charge","clean lane");
                c.ok(b.onEvaluate(a)>0,"charge plan");
                local friend=make("bandit_raider",hex(2,4));
                T.lightArena();
                c.eq(F.commandPlan(a,rows),null,"no collision with friend");
                local ap=a.getActionPoints();
                b.onExecute(a);
                c.eq(a.getActionPoints(),ap,"intervening ally cancels cached action");
                c.eq(b.onEvaluate(a),0,"does not repeat failed plan");
            });
            test(1872,"reserve_for_rush",function(c)
            {
                local a=make("wild_tundra_mammoth",middle), t=make("bandit_thug",hex(1,4),other);
                local rows=see(a,[t]), b=a.getAIAgent().getBehavior(ids.PaleMountedCharge);
                local p=F.rushStep(b,a,[t],{});
                c.ok(p!=null && p.StepTile!=null && p.PaidAP+5<=a.getActionPoints(),"legal approach and attack");
                if (p!=null) c.ok(p.StepTile.getDistanceTo(t.getTile())<=3,"launch is in range");
                a.setActionPoints(5);
                c.eq(F.rushStep(b,a,[t],{}),null,"insufficient action points");
                a.setActionPoints(9); a.setFatigue(a.getFatigueMax()-24);
                c.eq(F.rushStep(b,a,[t],{}),null,"insufficient stamina");
            });
            test(1873,"blood_magic_target",function(c)
            {
                local a=make("orc_crimson_chanter",middle), ally=make("orc_ironscar_ravager",hex(2));
                local t=make("bandit_thug",hex(2,2),other), low=make("bandit_thug",hex(3,3),other);
                local rows=see(a,[t,low]), fs=F.bossThreats(a,rows);
                c.ok(F.supportValue(a,ally,fs)>0,"frontliner can capitalize");
                ally.setHitpoints(33);
                c.eq(F.supportValue(a,ally,fs),0,"no blood tax at low health");
                low.setHitpoints(9);
                local p=F.commandPlan(a,rows);
                c.eq(cast(p),"actives.orc_scar_bone_shard","damage spell");
                c.ok(p!=null && p.TargetID==low.getID(),"finish the wounded enemy");
                local b=a.getAIAgent().getBehavior(ids.FH_Special), ap=a.getActionPoints();
                c.ok(b.onEvaluate(a)>0,"planned spell");
                T.despawnUnit(low);
                local replacement=make("bandit_thug",hex(3,3),other);
                b.onExecute(a);
                c.eq(a.getActionPoints(),ap,"no stale cast into replacement");
                c.eq(replacement.getHitpoints(),replacement.getHitpointsMax(),"new occupant intact");
            });
            test(1874,"warlord_call",function(c)
            {
                local a=make("orc_skullsplitter_boss",middle), ally=make("orc_ironscar_ravager",hex(1));
                local t=make("orc_warrior",hex(2),other), rows=see(a,[t]), foes=F.bossThreats(a,rows);
                local score=F.callValue(a,"fh_scar_roar",foes,6);
                c.ok(score>250,"can follow through with crush");
                c.eq(F.callValue(a,"fh_scar_roar",foes,2),0,"last attack takes precedence");
                F.frontCall(a,"fh_scar_roar");
                c.eq(F.callValue(a,"fh_scar_roar",foes,6),0,"does not overwrite existing buff");
                a.setActionPoints(6);
                c.eq(cast(F.commandPlan(a,rows)),"actives.fh_skull_crush","charged crush");
            });
            test(1875,"ground_shaman",function(c)
            {
                local a=make("orc_shaman",middle), t=make("bandit_raider",hex(1,3),other);
                local rows=see(a,[t]), b=a.getAIAgent().getBehavior(ids.PaleMountedCharge);
                flight.ForceEnabled=false;
                local p=AI.evaluateActor(b,a,{});
                c.ok(p!=null && p.Mode=="flyer_skill" && p.SkillID.find("orc_shaman")!=null,"ground casting when flight disabled");
                if (p!=null) c.ok(p.TargetID==t.getID(),"hostile target");
            });
            test(1877,"support_position_and_target",function(c)
            {
                local a=make("orc_bloodfang_boss",middle), t=make("bandit_raider",hex(1,2),other);
                local rows=see(a,[t]), ahead=hex(1), behind=hex(4);
                local ranks=F.rankReserves(a,[behind,ahead],false);
                c.eq(ranks[0].ID,ahead.ID,"block approaching foe");
                local before=F.eliteFocus(a,t,null);
                t.setHitpoints(13);
                c.ok(F.eliteFocus(a,t,null)>before,"weapon finish priority");
                c.eq(F.eliteFocus(t,a,null),1.0,"player side unchanged");
                local b=make("bandit_raider",hex(4),other);
                c.eq(F.eliteFocus(b,a,null),1.0,"no generic boost");
            });
            test(1878,"crusader_revalidation",function(c)
            {
                local a=make("humans/pale_crusader_paladin_exemplar",middle);
                local t=make("humans/barbarian_champion",hex(2)), foe=make("bandit_raider",hex(2,2),other);
                local rows=see(a,[foe]);
                local sk=a.getSkills().getSkillByID("actives.pale_crusader_inspiration");
                c.ok(sk!=null,"inspire present");
                if(sk==null) return;
                local plan={Skill=sk,TargetTile=t.getTile(),PaleTargetID=t.getID(),PaleAlly=true};
                c.ok(AI.crusaderTargetValid(a,plan),"legal support");
                plan.PaleTargetID=foe.getID();
                c.ok(!AI.crusaderTargetValid(a,plan),"never buff another occupant");
                plan.PaleTargetID=t.getID();plan.PaleAlly=false;
                c.ok(!AI.crusaderTargetValid(a,plan),"cancel when side changed");
                plan.PaleAlly=true;a.setActionPoints(0);
                c.ok(!AI.crusaderTargetValid(a,plan),"cancel when AP lost");
            });
            test(1879,"chanter_staging",function(c)
            {
                local a=make("orc_crimson_chanter",middle), foe=make("bandit_raider",hex(1,5),other);
                local rows=see(a,[foe]), b=a.getAIAgent().getBehavior(ids.PaleMountedCharge);
                local p=F.chanterStep(b,a,[foe],{});
                c.ok(p!=null && p.SkillID=="move_fh_chanter","step instead of blind charge");
                if (p!=null)
                {
                    local d=p.StepTile.getDistanceTo(foe.getTile());
                    c.ok(d<=4 && d>=2 && p.PaidAP+5<=a.getActionPoints(),"curse from cover this turn");
                }
                local inRange=make("bandit_raider",hex(3,3),other);
                see(a,[foe,inRange]);
                c.eq(F.chanterStep(b,a,[foe,inRange],{}),null,"cast immediately if possible");
                c.ok(F.commandPlan(a,a.getAIAgent().getKnownOpponents())!=null,"ready to cast");
            });
            test(1880,"voluntary_withdrawal",function(c)
            {
                local a=make("orc_feral_boar_reaver",middle), foe=make("bandit_raider",hex(1,4),other);
                local rows=see(a,[foe]), ag=a.getAIAgent(), retreat=null, engage=null;
                foreach(b in ag.m.Behaviors)
                {
                    if (b.ClassName=="ai_retreat") retreat=b;
                    if (b.ClassName=="ai_engage_melee") engage=b;
                }
                c.ok(retreat!=null && engage!=null,"real competing behaviors");
                if (retreat==null || engage==null) return;
                retreat.m.Score=600; engage.m.Score=320;
                c.ok(F.holdFront(ag,a) && retreat.m.Score==0,"healthy rider holds the approach");
                retreat.m.Score=600;
                a.setHitpoints(23);
                c.ok(!F.holdFront(ag,a) && retreat.m.Score==600,"wounded unit can withdraw");
                a.setHitpoints(a.getHitpointsMax()); a.setMoraleState(::Const.MoraleState.Fleeing);
                c.ok(!F.holdFront(ag,a) && retreat.m.Score==600,"rout respected");
            });
            test(1881,"mounted_reaver_longaxe",function(c)
            {
                local a=make("orc_feral_boar_reaver",middle), t=make("bandit_raider",hex(1,4),other);
                local rec=M.newRecord("war_boar",{SkipTraits=true});
                M.putArmor(rec,M.newArmorRecord("bone_spike_boar_saddle"));
                M.attach(a,rec,{Unit="feral_boar_reaver",IsEnemyMount=true});
                a.getSkills().update();a.setActionPoints(9);
                local rows=see(a,[t]), b=a.getAIAgent().getBehavior(ids.PaleMountedCharge);
                local p=F.reaverStep(b,a,[t],{});
                c.ok(p!=null,"two steps then drag slash");
                if (p!=null)
                {
                    c.eq(p.StepTile.getDistanceTo(t.getTile()),2,"stay at reach");
                    c.ok(p.PaidAP+3<=a.getActionPoints() && !p.StepTile.hasZoneOfControlOtherThan(a.getAlliedFactions()),"safe approach");
                    c.ok(!F.reaverLane(a,p.Skill,t,p.StepTile,1,2),"one step does not enable hook");
                    local blocked=make("bandit_thug",p.StepTile);
                    c.ok(!F.reaverLane(a,p.Skill,t,p.StepTile,2,4),"occupied destination rejected");
                }
                a.setActionPoints(4);
                c.eq(F.reaverStep(b,a,[t],{}),null,"preserve attack AP");
                M.detach(a);
            });
            test(1876,"kill_snapshot",function(c)
            {
                local a=make("orc_ironscar_ravager",middle), skill=a.getSkills().getSkillByID("racial.orc_ironscar_berserk");
                local ally=make("bandit_raider",hex(5)), t=make("goblin_wolfrider",hex(2),other);
                local rows=see(a,[t]);
                c.ok(!::BGP.wasEnemyKill(a,ally),"allies at impact");
                c.ok(::BGP.wasEnemyKill(a,t),"enemy at impact");
                c.ok(F.realKiller(t),"player animal can receive credit");
                local old=skill.m.Ire;
                ally.kill(a,null,::Const.FatalityType.None,true);
                c.eq(skill.m.Ire,old,"no friendly reward");
                t.kill(a,null,::Const.FatalityType.None,true);
                c.ok(!t.isAlive() && ::BGP.wasEnemyKill(a,t),"retired enemy still credited");
                c.ok(!::BGP.wasEnemyKill(a,ally) && !::BGP.wasEnemyKill(a,null),"invalid and allied deaths excluded");
                c.eq(skill.m.Ire,old+1,"one enemy kill");
            });
            T.waitUntilIdle(function(){ done(); });
        }
    });
},::Hooks.QueueBucket.VeryLate);
