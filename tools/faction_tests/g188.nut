// Real Plan A evaluations on a flat arena. Keep automation settings local to these cases.
local mod=::Hooks.register("z_tmp_cavalry_test_g188","1.0.0","Plan A action and resource boundaries");
mod.hook("scripts/states/world_state",function(q)
{
    q.autosave=@(__original) function(){};
    q.saveCampaign=@(__original) function(...){};
});
mod.queue([">mod_msu",">mod_local_rules",">mod_reforged",">mod_pale_sovereign"],function()
{
    ::include("cavalry_tests/common");
    local T=::CavTest, S=::PaleSovereign, M=S.Mounts, AI=M.AI, P=AI.PlanA, F=S.Flight;
    local A=::BGP.Autopilot, Front=A.Frontline, N=::BGP.Necro, ids=::Const.AI.Behavior.ID;
    local enemy=::Const.Faction.Enemy, player=::Const.Faction.Player, pets=::Const.Faction.PlayerAnimals;
    T.registerGroup(mod,"g188",{
        Title="Plan A decisions",Kind="tactical",Scenario="scenario.pale_sovereign",
        Seed="CAVTESTG3",ArenaW=16,ArenaH=12,Affixes=false,
        OnTactical=function(ts,ar,done)
        {
            T.enableTurbo50(ts);
            local units=[], graves=[], center=::Tactical.getTileSquare(ar.X+7,ar.Y+6);
            local at=function(dir,n=1)
            {
                local pos=center;
                for(local i=0;i<n;++i) pos=pos.getNextTile(dir);
                return pos;
            };
            local spawn=function(path,place,side)
            {
                local a=T.spawnUnit("scripts/entity/tactical/"+path,side,place.SquareCoords.X,place.SquareCoords.Y);
                units.push(a);
                return a;
            };
            local caster=function(chief=false)
            {
                local a=spawn("player",center,player);
                a.setStartValuesEx([chief?"pale_necromancer_background":"bgp_necromancer_background"],false);
                if (chief)
                {
                    a.getFlags().set("PaleChief",true);
                    if (!a.getSkills().hasSkill("perk.bgp_necro_mastery"))
                        a.getSkills().add(::new("scripts/skills/perks/perk_bgp_necro_mastery"));
                }
                a.getBaseProperties().Bravery=105;a.getBaseProperties().Stamina=160;
                a.getBaseProperties().ActionPoints=12;
                foreach (name in ["bgp_necro_raise_skill","bgp_corpse_explosion_skill","pale_summon_skeleton","pale_weaken"])
                {
                    local sk=::new("scripts/skills/actives/"+name);
                    if (!a.getSkills().hasSkill(sk.getID())) a.getSkills().add(sk);
                }
                a.getSkills().onCombatStarted();a.getSkills().update();
                a.setActionPoints(a.getActionPointsMax());a.setFatigue(0);
                a.m.IsControlledByPlayer=true;
                a.enableAIControl();
                a.getAIAgent().onTurnStarted();
                return a;
            };
            local opponent=function(key,tile)
            {
                local t=spawn("enemies/"+key,tile,enemy);
                t.getSkills().onCombatStarted(); t.getSkills().update();
                t.setActionPoints(t.getActionPointsMax()); t.setFatigue(0);
                return t;
            };
            local see=function(a,targets)
            {
                T.lightArena();
                local ag=a.getAIAgent(), known=ag.getKnownOpponents();
                known.clear();
                foreach(t in targets)
                {
                    T.ensureVisible(a,t.getTile());
                    known.push({Actor=::MSU.asWeakTableRef(t),Tile=t.getTile(),TTL=6});
                }
            };
            local bury=function(a,key,tile)
            {
                local t=opponent(key,tile);graves.push(tile);
                t.kill(a,null,::Const.FatalityType.None,true);T.lightArena();
            };
            local mount=function(tile)
            {
                local t=opponent("bandit_raider",tile);
                T.equipLoadout(t,"scripts/items/weapons/pale_heavy_lance","scripts/items/shields/heater_shield",
                    "scripts/items/armor/mail_shirt",null);
                M.attach(t,M.newRecord("knight_warhorse",{SkipTraits=true}));
                M.getState(t).ChargeRound = -10;
                t.getSkills().update();t.setActionPoints(t.getActionPointsMax());t.setFatigue(0);
                return t;
            };
            local test=function(n,name,fn)
            {
                Front.resetState();
                T.caseRun(n,name,fn);
                AI.closeCache();
                foreach(a in units) if(T.isOnField(a))
                {
                    if ("_autopilot" in a.m && ::Autopilot.isUnderAIControl(a)) a.cancelAIControl();
                    M.detach(a); T.despawnUnit(a);
                }
                foreach(t in graves) if (t.Properties.has("Corpse")) N.removeCorpse(t);
                units.clear();graves.clear();
            };
            test(1882,"caster_resources_and_identity",function(c)
            {
                local a=caster(), b=a.getAIAgent().getBehavior(ids.BGP_Tactics);
                local r=a.getSkills().getSkillByID("actives.bgp_necro_raise");
                local ce=a.getSkills().getSkillByID("actives.bgp_corpse_explosion");
                c.ok(b!=null && ::Autopilot.isUnderAIControl(a),"local tactics attached");
                local cost=r.getFatigueCost()+ce.getFatigueCost();
                a.setFatigue(a.getFatigueMax()-cost+1);
                c.ok(!A.canSequence(a,r,ce),"do not promise an unaffordable follow-up");
                a.setFatigue(a.getFatigueMax()-cost);
                c.ok(A.canSequence(a,r,ce),"exact fatigue reserve");
                a.setFatigue(0);
                local props=a.getCurrentProperties(), originalTax=props.AdditionalActionPointCost;
                local combined=r.getActionPointCost()+ce.getActionPointCost();
                props.AdditionalActionPointCost=1;
                c.eq(r.getActionPointCost()+ce.getActionPointCost(),combined+2,"live AP getters include both penalties");
                a.setActionPoints(combined+1);
                c.ok(!A.canSequence(a,r,ce),"extra AP applies to both spells");
                a.setActionPoints(combined+2);
                c.ok(A.canSequence(a,r,ce),"exact modified AP reserve");
                props.AdditionalActionPointCost=originalTax;
                a.setActionPoints(a.getActionPointsMax());
                local t=at(2,2), u=at(4,2);
                bury(a,"bandit_raider",t); bury(a,"bandit_raider",u);
                local foe=opponent("bandit_thug",at(1,3));
                see(a,[foe,foe]);
                c.eq(b.makeContext(a).Enemies.len(),1,"same visible foe counted once");
                c.ok(N.getCorpse(t)!=null && N.getCorpse(u)!=null,"two raise targets");
                local stamp=b.rememberTarget(a,r,t);
                c.ok(b.stillValid(a,r,t,stamp),"initial corpse legal");
                N.removeCorpse(t);
                bury(a,"bandit_thug",t);
                c.ok(!b.stillValid(a,r,t,stamp),"corpse replaced");
                local start=a.getActionPoints();
                b.m.Skill=r; b.m.TargetTile=t; b.m.Choice=stamp;
                b.onExecute(a);
                c.eq(a.getActionPoints(),start,"no stale cast");
                c.ok((r.getID()+"@"+t.ID) in b.m.Failed && !(r.getID() in b.m.Failed),"reject only the tile");
                c.ok(b.stillValid(a,r,u,b.rememberTarget(a,r,u)),"another corpse remains legal");
                local w=a.getSkills().getSkillByID("actives.pale_weaken");
                local aimed=b.rememberTarget(a,w,foe.getTile());
                T.despawnUnit(foe);
                local other=opponent("bandit_raider",at(1,3));see(a,[other]);
                c.ok(!b.stillValid(a,w,other.getTile(),aimed),"do not inherit the previous target");
            });
            test(1883,"blast_and_armor",function(c)
            {
                local a=caster(), b=a.getAIAgent().getBehavior(ids.BGP_Tactics);
                local grave=at(2,2);
                bury(a,"unhold",grave);
                local first=opponent("bandit_thug",grave.getNextTile(2));
                local second=opponent("bandit_thug",grave.getNextTile(3));
                second.setHitpoints(9); first.setHitpoints(9);
                see(a,[first,second]);
                local sample={Blunt=48,Cutting=15}, bare=A.blastForecast(first,sample,1.5);
                c.ok(bare.Kill>0.9 && bare.HP<=9,"unarmored lethal");
                local ce=a.getSkills().getSkillByID("actives.bgp_corpse_explosion");
                local attack=A.Actions[ce.getID()], before=attack.Score(b.makeContext(a),ce,grave);
                c.ok(before>16,"use a genuine multi-kill even in a small army");
                foreach (unit in [first,second])
                {
                    T.equipLoadout(unit,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/coat_of_scales","scripts/items/helmets/full_helm");
                    unit.getSkills().update();
                }
                local armored=A.blastForecast(first,sample,1.5);
                c.ok(armored.Kill==0 && armored.Wear>0 && armored.HP==0,"armor prevents a false kill");
                c.ok(attack.Score(b.makeContext(a),ce,grave)<before,"do not pay the same for blocked damage");
                c.ok(N.getCorpse(grave)!=null && first.getHitpoints()==9,"preview is read only");
            });
            test(1884,"ground_net_approach",function(c)
            {
                local a=spawn("enemies/bandit_raider",center,pets), t=mount(at(2,3));
                T.equipLoadout(a,"scripts/items/weapons/fighting_spear","scripts/items/tools/throwing_net","scripts/items/armor/mail_shirt",null);
                a.getSkills().update();a.setActionPoints(9);a.setFatigue(0);
                local ag=a.getAIAgent();ag.onTurnStarted();
                local b=ag.getBehavior(ids.PaleMountedCharge), net=a.getSkills().getSkillByID("actives.throw_net");
                see(a,[t]);
                c.ok(P.controls(a) && !P.controls(t),"only allies");
                c.ok(P.readyCharge(t,center),"the charge is legal");
                local step=function()
                {
                    AI.openCache(b,a,[t]);local plan=P.netStep(b,a,[t],{});AI.closeCache();return plan;
                };
                local p=step();
                c.ok(p!=null && p.SkillID=="move_pa_net" && p.StepTile.getDistanceTo(t.getTile())==2,"move then throw at a grounded knight");
                local previous=F.ForceEnabled, ground=null;
                F.ForceEnabled=false;
                try { ground=AI.evaluateActor(b,a,{}); }
                catch(e){F.ForceEnabled=previous;throw e;}
                F.ForceEnabled=previous;
                c.ok(ground!=null && ground.SkillID=="move_pa_net","ground interception also dispatched without the flight module");
                a.setActionPoints(net.getActionPointCost());
                c.eq(step(),null,"reserve net AP");
                a.setActionPoints(9);t.setActionPoints(0);
                c.eq(step(),null,"do not chase a spent charge");
            });
            test(1885,"threat_reassessment",function(c)
            {
                local a=caster(), t=opponent("orc_crimson_chanter",at(2,3));
                see(a,[t]);
                local cast=Front.getUnitDynamicProfile(t);
                c.ok(cast.IsCaster && Front.unitRangedScore(t,true)>=2.5,"recognize bone curse");
                local q=opponent("bandit_raider",at(3,3));
                local old=Front.getUnitDynamicProfile(q);
                local raw=Front.estimateHitHPEquivalent(q,60.0,0.3,1.1);
                q.getSkills().add(::new("scripts/skills/perks/perk_rf_poise"));q.getSkills().update();
                local protectedProfile=Front.getUnitDynamicProfile(q);
                c.ok(protectedProfile.EffectiveEHP>old.EffectiveEHP,"poise raises effective health");
                local reduced=Front.estimateHitHPEquivalent(q,60.0,0.3,1.1);
                c.ok(reduced<raw,"poise lowers incoming damage in tile risk too");
                M.attach(q,M.newRecord("knight_warhorse",{SkipTraits=true}));
                q.getSkills().update();
                c.ok(Front.getUnitDynamicProfile(q).EffectiveEHP>protectedProfile.EffectiveEHP,"re-evaluate mount protection");
                c.ok(Front.estimateHitHPEquivalent(q,60.0,0.3,1.1)<reduced,"mount protection on the body only");
                local f=opponent("wild_tundra_mammoth",at(5,3));
                see(a,[f,t,q]);
                local mammoth=Front.getUnitDynamicProfile(f);
                c.ok(mammoth.BestMeleeHitDmg>30.0,"use the real tusk roll");
                c.ok(Front.readyFrontierRush(f,center),"three-hex charge threatens the target");
                f.setActionPoints(0);
                c.ok(!Front.readyFrontierRush(f,center),"a spent giant cannot charge");
            });
            test(1886,"mentor_charge_screen",function(c)
            {
                local a=caster(true), t=mount(at(2,4));
                see(a,[t]);
                local sk=a.getSkills().getSkillByID("actives.pale_summon_skeleton");
                local b=a.getAIAgent().getBehavior(ids.BGP_Tactics), ctx=b.makeContext(a);
                c.ok(S.isChief(a) && sk.hasFreeUseLeft(),"free skeleton");
                c.ok(P.readyCharge(t,center) && M.planCharge(t,center).len()>0,"legal route against mentor");
                local assessment=Front.assessBacklineThreat(a,{Enemies=[t],Brothers=[a]});
                c.ok("DirectCharge" in assessment && assessment.DirectCharge,"backline sees a present charge path");
                local costOfHolding=function()
                {
                    AI.openCache(b,a,[t]);local cost=P.holdExposure(a);AI.closeCache();return cost;
                };
                c.ok(costOfHolding()>0.5,"standing in a live lane is also dangerous");
                local s=A.Actions[sk.getID()];
                local front=s.Score(ctx,sk,at(2)), back=s.Score(ctx,sk,at(5));
                c.ok("MentorCrisis" in ctx.Cache && at(2).ID in ctx.Cache.MentorCrisis.ChargeLanes,"recognize the approach");
                c.ok(front>back && front>16,"prefer intercept to rear");
                t.setActionPoints(0);
                local after=b.makeContext(a);
                s.Score(after,sk,at(2));
                c.eq(after.Cache.MentorCrisis.ChargeLanes.len(),0,"ignore a rider who cannot pay");
                c.eq(costOfHolding(),0.0,"no credit for leaving an inactive lane");
            });
            test(1887,"bind_authorization",function(c)
            {
                local a=caster(), t=opponent("zombie_knight",at(2,3));
                t.setHitpoints(1);
                local sk=::new("scripts/skills/actives/bgp_necro_bind_skill");
                a.getSkills().add(sk);sk.onCombatStarted();
                a.getSkills().update();see(a,[t]);
                local b=a.getAIAgent().getBehavior(ids.BGP_Tactics), ctx=b.makeContext(a), action=A.Actions[sk.getID()];
                local original=::Autopilot.conf;
                local enabled=true;
                ::Autopilot.conf=function(k){return k=="bgpAutoBind"?enabled:original.call(::Autopilot,k);};
                try
                {
                    c.ok(sk.canCommand(a,t) && action.Score(ctx,sk,t.getTile())>10,"capture a hostile undead in reach");
                    local stamp=b.rememberTarget(a,sk,t.getTile());
                    enabled=false;
                    c.eq(action.Score(ctx,sk,t.getTile()),0,"respect the disabled option");
                    c.ok(!b.stillValid(a,sk,t.getTile(),stamp),"cancel if disabled after selection");
                    enabled=true;t.setFaction(pets);
                    c.eq(action.Score(ctx,sk,t.getTile()),0,"never recall a friendly minion");
                    c.ok(!b.stillValid(a,sk,t.getTile(),stamp),"cancel after side change");
                }
                catch(e) { ::Autopilot.conf=original; throw e; }
                ::Autopilot.conf=original;
            });
            test(1888,"blast_wards",function(c)
            {
                local a=caster(), shield=opponent("bandit_thug",at(2,2)), spirit=opponent("bandit_thug",at(4,2));
                local sk=a.getSkills().getSkillByID("actives.bgp_corpse_explosion");
                shield.getSkills().add(::new("scripts/skills/effects/pale_guard_shield"));
                local ward=::new("scripts/skills/effects/pale_ghost_ward_effect");
                spirit.getSkills().add(ward);
                local blast={Blunt=15,Cutting=8};
                c.ok(A.blastForecast(shield,blast,1.5,sk).HP==8,"guard shield only spends the first hit");
                c.ok(A.blastForecast(spirit,blast,1.5,sk).HP==23,"corpse explosion passes physical wards");
                local first=shield.getHitpoints(), second=spirit.getHitpoints(), charges=ward.getCharges();
                foreach (t in [shield,spirit])
                {
                    N.applyBlast(a,sk,t,15,1.0,::Const.Injury.BluntBody,::Const.Injury.BluntHead,::Const.Damage.DamageType.Blunt);
                    N.applyBlast(a,sk,t,8,1.5,::Const.Injury.CuttingBody,::Const.Injury.CuttingHead,::Const.Damage.DamageType.Cutting);
                }
                c.eq(first-shield.getHitpoints(),8,"actual two-hit vs guard");
                c.eq(second-spirit.getHitpoints(),23,"actual two-hit vs physical ward");
                c.eq(ward.getCharges(),charges,"ward remains available after the spell");
            });
            test(1889,"weaken_resistance",function(c)
            {
                local a=caster(), t=opponent("bandit_thug",at(3,3)), e=::Elemental;
                local s=a.getSkills().getSkillByID("actives.pale_weaken");
                t.getFlags().set("FH_Species","orc_crimson_chanter");
                see(a,[t]);
                local b=a.getAIAgent().getBehavior(ids.BGP_Tactics);
                c.ok(e.enabled() && e.percent(e.sheet(t),7)>0,"target has necromancy resistance");
                foreach (splash in [false,true])
                {
                    local hp=splash?7:13, kills=0, damage=0;
                    t.setHitpoints(hp);
                    local sample=A.weakenForecast(b.makeContext(a),t,splash);
                    c.eq(t.getHitpoints(),hp,"no preview damage");
                    for (local n=12;n<=20;++n)
                    {
                        t.setHitpoints(t.getHitpointsMax());
                        local loss=e.deal(t,a,s,7,splash?n/2:n,"direct",0,false);
                        if (loss>=hp) ++kills;
                        damage+=::Math.min(loss,hp);
                    }
                    c.eq(sample.Mean,damage/9.0,"match all nine real final HP rolls");
                    c.eq(sample.Kill,kills/9.0,"match actual kills for main or splash");
                }
            });
            test(1893,"countercharge_landing",function(c)
            {
                local a=spawn("enemies/bandit_raider",at(5,2),pets);
                T.equipLoadout(a,"scripts/items/weapons/pale_heavy_lance","scripts/items/shields/heater_shield",
                    "scripts/items/armor/mail_shirt",null);
                M.attach(a,M.newRecord("bone_warhorse",{SkipTraits=true}));
                local t=opponent("bandit_thug",at(0)), counter=mount(at(2,4));
                a.getSkills().update();a.getAIAgent().onTurnStarted();
                local b=a.getAIAgent().getBehavior(ids.PaleMountedCharge);
                see(a,[counter,t]);
                local exposure=function()
                {
                    AI.openCache(b,a,[t,counter]);
                    local risk=P.exposedLanding(a,t,center,false);
                    AI.closeCache();
                    return risk;
                };
                local both=exposure();
                counter.setActionPoints(0);
                local alone=exposure();
                c.ok(both>alone,"second lance increases exposure");
                c.ok(alone>0,"the target can still hit back");
                t.setActionPoints(0);
                c.eq(exposure(),0.0,"no remaining reply after both spend their AP");
                c.ok(!P.keepCoffinInFight(a.getAIAgent(),a),"ordinary allied mounts are not coffin pets");
            });
            test(1894,"projected_moves_and_follow_ups",function(c)
            {
                local a=spawn("enemies/bandit_raider",center,pets);
                local target=opponent("bandit_raider",at(2,3));
                T.equipLoadout(a,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/mail_shirt",null);
                T.equipLoadout(target,"scripts/items/weapons/arming_sword",null,"scripts/items/armor/coat_of_scales","scripts/items/helmets/full_helm");
                a.getSkills().update();target.getSkills().update();a.setActionPoints(9);a.setFatigue(0);
                see(a,[target]);
                local sword=a.getSkills().getSkillByID("actives.slash");
                local start=a.getTile(), def=target.getArmor(1), original=target.getHitpoints();
                local open=Front.rolloutApproach(a,start,target.getTile(),1,{},2);
                c.ok(open!=null && open.Tiles==2 && open.End.getDistanceTo(target.getTile())==1,"two legal approach steps");
                local occupied={};occupied[at(2).ID] <- 7;
                c.eq(Front.rolloutApproach(a,start,target.getTile(),1,occupied,2),null,"no walking through a projected occupant");
                local total=sword.getActionPointCost()+open.AP;
                local fat=sword.getFatigueCost()+open.Fat;
                c.eq(Front.rolloutSwings(a,sword,open,total-1,100,4),0,"no attack without move AP");
                c.eq(Front.rolloutSwings(a,sword,open,total,fat-1,4),0,"reserve attack fatigue");
                c.eq(Front.rolloutSwings(a,sword,open,total,fat,4),1,"pay for a single hit");
                local here={AP=0,Fat=0,Tiles=0,End=start};
                c.eq(Front.rolloutSwings(a,sword,here,sword.getActionPointCost()*2,100,4),2,"two legal hits on a stationary turn");
                local armored=Front.computeSkillExpectedDamage(a,sword,target,open.End);
                local stripped=Front.computeSkillExpectedDamage(a,sword,target,open.End,0.0);
                c.ok(stripped.OnHitRawHP>armored.OnHitRawHP && armored.OnHitArm>0,"projected armor alters the next strike");
                local ev=Front.evaluateMicroRollout(a,open.End,target,sword,1);
                c.ok(ev==ev && a.getTile().ID==start.ID && a.getActionPoints()==9 && target.getArmor(1)==def
                    && target.getHitpoints()==original,"no damage or movement during a rollout");
            });
            test(1895,"archer_choice_and_ammunition",function(c)
            {
                local a=spawn("player",center,player);
                a.setStartValuesEx(["militia_background"],false);
                a.getBaseProperties().RangedSkill=105;
                a.getBaseProperties().Stamina=140;
                T.equipLoadout(a,"scripts/items/weapons/war_bow","scripts/items/ammo/quiver_of_arrows",
                    "scripts/items/armor/padded_leather","scripts/items/helmets/aketon_cap");
                a.getSkills().update();a.setActionPoints(9);a.setFatigue(0);
                local t=opponent("unhold",at(2,4)), sc=a.getSkills(), dest=t.getTile();
                local aimed=sc.getSkillByID("actives.aimed_shot"), fast=sc.getSkillByID("actives.quick_shot");
                T.lightArena(); T.ensureVisible(a,dest);
                c.eq(Front.bowShots(a,fast),2,"two shots affordable");
                c.eq(Front.chooseBowShot(a,aimed,dest).getID(),fast.getID(),"prefer a real pair against a large exposed enemy");
                a.setFatigue(a.getFatigueMax()-fast.getFatigueCost()*2+1);
                c.eq(Front.bowShots(a,fast),1,"a second shot must fit fatigue");
                a.setFatigue(0);
                local arrows=a.getItems().getItemAtSlot(::Const.ItemSlot.Ammo), stock=arrows.getAmmo();
                arrows.setAmmo(1);
                c.eq(Front.chooseBowShot(a,aimed,dest).getID(),aimed.getID(),"do not budget a missing arrow");
                arrows.setAmmo(stock);
                local ally=spawn("enemies/bandit_raider",dest.getNextTile(2),pets);
                c.eq(Front.chooseBowShot(a,aimed,dest).getID(),aimed.getID(),"keep accuracy next to an ally");
            });
            local shieldGuard=function(place)
            {
                local guard=spawn("player",place,player);
                guard.setStartValuesEx(["militia_background"],false);
                T.equipLoadout(guard,"scripts/items/weapons/arming_sword","scripts/items/shields/heater_shield",
                     "scripts/items/armor/mail_shirt",null);
                guard.getSkills().update();guard.setActionPoints(guard.getActionPointsMax());guard.setFatigue(0);
                guard.m.IsControlledByPlayer=true;guard.enableAIControl();
                guard.getAIAgent().onTurnStarted();
                return guard;
            };
            test(1896,"guard_blocks_charge",function(c)
            {
                local a=caster(true), t=mount(at(2,4)), guard=shieldGuard(at(0));
                see(guard,[t]);
                local info={Brothers=[a,guard],Enemies=[t]}, b=guard.getAIAgent().getBehavior(ids.BGP_Tactics);
                local screen=Front.findChargeScreen(b,guard,info);
                c.ok(screen!=null && screen.Urgent && screen.Tile.ID==at(2).ID,"guard occupies exposed approach");
                guard.setActionPoints(guard.getSkills().getSkillByID("actives.shieldwall").getActionPointCost());
                c.eq(Front.findChargeScreen(b,guard,info),null,"do not lose shieldwall to movement");
                guard.setActionPoints(guard.getActionPointsMax());
                t.setActionPoints(0);
                c.eq(Front.findChargeScreen(b,guard,info),null,"no screen against a spent enemy");
            });
            test(1897,"guard_pins_mammoth",function(c)
            {
                local a=caster(true), t=opponent("wild_tundra_mammoth",at(2,3)), guard=shieldGuard(at(1));
                see(a,[t]);see(guard,[t]);
                local info={Brothers=[a,guard],Enemies=[t]}, b=guard.getAIAgent().getBehavior(ids.BGP_Tactics);
                local sk=t.getSkills().getSkillByID("actives.mammoth_wild_charge");
                c.ok(sk.isUsableOn(center),"mammoth starts with a legal charge");
                local risk=Front.assessBacklineThreat(a,info);
                c.ok("NaturalRush" in risk && risk.UrgentHigh && risk.DirectCharge,"mentor recognizes the threat");
                local plan=Front.findChargeScreen(b,guard,info);
                c.ok(plan!=null && plan.Tile.ID==at(2,2).ID,"intercept beside the mammoth to avoid a chain collision");
                if (plan==null) return;
                T.placeAt(guard,plan.Tile.SquareCoords.X,plan.Tile.SquareCoords.Y);
                c.ok(t.isEngagedInMelee() && !sk.isUsableOn(center),"mammoth can no longer charge the mentor");
                c.ok(!Front.readyFrontierRush(t,center),"the protected tile now scores safe");
            });
            test(1898,"intercept_rock_ram",function(c)
            {
                local a=caster(true), t=opponent("wild_rock_unhold",at(2,2));
                see(a,[t]);
                local b=a.getAIAgent().getBehavior(ids.BGP_Tactics), ctx=b.makeContext(a);
                local sk=a.getSkills().getSkillByID("actives.pale_summon_skeleton"), action=A.Actions[sk.getID()];
                c.ok(Front.readyFrontierRush(t,center),"unhold can reach the mentor in two tiles");
                local v=action.Score(ctx,sk,at(2));
                c.ok(at(2).ID in ctx.Cache.MentorCrisis.ChargeLanes && v>action.Score(ctx,sk,at(5)),"interpose the skeleton");
                local ram=t.getSkills().getSkillByID("actives.rock_unhold_shoulder_ram");
                ram.m.Until=::Time.getRound()+1;
                c.ok(!Front.readyFrontierRush(t,center),"cooldown excludes the charge");
                local other=b.makeContext(a);
                action.Score(other,sk,at(2));
                c.eq(other.Cache.MentorCrisis.ChargeLanes.len(),0,"do not reserve an inactive lane");
            });
            test(1899,"interrupted_step_and_hit",function(c)
            {
                local a=spawn("player",center,player);
                a.setStartValuesEx(["militia_background"],false);
                a.getBaseProperties().Stamina=140;
                T.equipLoadout(a,"scripts/items/weapons/pale_heavy_lance","scripts/items/shields/heater_shield",
                    "scripts/items/armor/mail_shirt",null);
                T.givePerk(a,"scripts/skills/perks/perk_pale_mounted_combat");
                M.attach(a,M.newRecord("knight_warhorse",{SkipTraits=true}));
                a.getSkills().update();a.setActionPoints(7);a.setFatigue(21);
                a.m.IsControlledByPlayer=true;a.enableAIControl();
                local ag=a.getAIAgent();ag.onTurnStarted();
                local t=opponent("unhold",at(2,3));see(a,[t]);
                local b=ag.getBehavior(ids.AP_StepNHit), sk=a.getSkills().getSkillByID("actives.pale_lance_thrust");
                c.ok(b!=null && sk!=null && sk.isAffordable() && !sk.isUsableOn(t.getTile()),"failed travel leaves a three-hex gap");
                local afterTravel=function(tile)
                {
                    b.m.TargetTile=tile;b.m.TargetActor=t;b.m.Skill=sk;
                    b.m.IsFirstExecuted=false;b.m.IsMoving=false;
                    return b.onExecute(a);
                };
                c.ok(afterTravel(at(2)) && b.m.TargetTile==null && b.m.Skill==null,"abandon an unexecuted step");
                c.eq(b.snh_scorePlan(a,t,sk,2,at(2)),0,"do not pick the same failed destination again");
                c.ok(afterTravel(at(1)) && b.m.BGPFailedSteps.Destinations.len()==2,"allow only one alternate route");
                c.eq(b.onEvaluate(a),0,"yield to other actions");
                c.ok(a.getActionPoints()==7 && a.getFatigue()==21,"rejected actions spend nothing");
                b.onTurnStarted();
                c.eq(b.m.BGPFailedSteps,null,"do not carry a failed route into the next turn");
                local dest=at(2);
                T.placeAt(a,dest.SquareCoords.X,dest.SquareCoords.Y);T.lightArena();
                c.ok(sk.isUsableOn(t.getTile()) && afterTravel(dest) && a.getActionPoints()<7,"an actual two-hex strike still fires");
            });
            T.waitUntilIdle(function(){done();});
        }
    });
},::Hooks.QueueBucket.VeryLate);
