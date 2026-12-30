local S = ::PaleSovereign, F = S.FH, M = S.Mounts;
F.batCount <- function()
{
    local ids = [];
    if (this.Active == null) return 0;
    foreach (a in this.Active.BatActors)
        if (a != null && !a.isNull() && a.get().isAlive() && !a.get().isDying()) ids.push(a);
    this.Active.BatActors = ids;
    return ids.len();
};
F.summonTiles <- function( a )
{
    local list = [], tile = a.getTile(), used = {};
    for (local i=0;i<6;++i)
    {
        if (!tile.hasNextTile(i)) continue;
        local near = tile.getNextTile(i);
        for (local j=-1;j<6;++j)
        {
            if (j>=0 && !near.hasNextTile(j)) continue;
            local candidate = j == -1 ? near : near.getNextTile(j);
            if (candidate.ID in used || !this.openTile(candidate) || !S.Flight.canHoverAt(candidate)) continue;
            used[candidate.ID] <- true;
            list.push(candidate);
        }
    }
    return list;
};
F.mistAlly <- function( a, ally )
{
    return ally != null && !::MSU.isNull(ally) && ally.isAlive() && !ally.isDying() && ally.isPlacedOnMap()
        && a.getFaction() == ally.getFaction() && !S.isUndeadTarget(ally) && a.getTile().getDistanceTo(ally.getTile()) <= 3
        && (ally.getFlags().has("goblin") || ally.getSkills().hasSkill("racial.rf_goblin") || ::isKindOf(ally,"goblin"));
};
F.syncMist <- function()
{
    if (!::Tactical.isActive()) return;
    local list = ::Tactical.Entities.getAllInstancesAsArray(), sources = [];
    foreach (a in list)
        if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap() && a.getSkills().hasSkill("effects.pale_court_mist")) sources.push(a);
    foreach (ally in list)
    {
        if (ally == null || ::MSU.isNull(ally) || !ally.isAlive()) continue;
        local yes = false;
        foreach (a in sources)
            if (this.mistAlly(a,ally)) { yes = true; break; }
        local sk = ally.getSkills(), present = sk.hasSkill("effects.pale_mist_aura");
        if (yes && !present) sk.add(::new("scripts/skills/effects/pale_mist_aura_effect"));
        if (!yes && present) sk.removeByID("effects.pale_mist_aura");
        if (yes != present) ally.setDirty(true);
    }
};
F.canInvoke <- function( a, key )
{
    if (key == "court_mist") return !a.getSkills().hasSkill("effects.pale_court_mist");
    if (key != "bat_tide") return true;
    local b = this.Active;
    if (b == null || b.Completed || this.brokenObjective("brood") || b.BatUsed >= b.BatReserve || !S.Flight.isEnabled() || a.getFlags().get("FH_NoBats") == true) return false;
    local h = this.getHub(b.Hub);
    return h != null && this.operating(h,0) && this.batCount()<4 && this.optionalSeat() && this.summonTiles(a).len()>0;
};
F.invoke <- function( a, key, tile )
{
    if (!this.canInvoke(a,key)) return false;
    if (key == "dark_swarm") return S.fhSwarm(a,tile) > 0;
    if (key == "court_mist")
    {
        if (!S.fhApplyStatus(a,"pale_court_mist",2)) return false;
        if (this.Active != null) this.Active.Mist = true;
        this.syncMist();
        this.effect("mist",a.getTile(),a);
        return true;
    }
    local b = this.Active, count = 0, budget = ::Math.min(2,::Math.min(4-this.batCount(),b.BatReserve-b.BatUsed));
    foreach (t in this.rankReserves(a,this.summonTiles(a),true))
    {
        if (count >= budget || !this.optionalSeat()) break;
        if (!this.openTile(t)) continue;
        local bat = ::Tactical.spawnEntity("scripts/entity/tactical/enemies/fh_temporary_bat",t.Coords.X,t.Coords.Y);
        if (bat == null) continue;
        bat.setFaction(a.getFaction());
        bat.getSkills().onCombatStarted();
        if (!S.Flight.isAirborne(bat)) S.Flight.enterAirborne(bat,{ Instant = true, Reason = "bat_tide" });
        if (!S.Flight.isAirborne(bat)) { bat.removeFromMap(); continue; }
        bat.setActionPoints(0);
        bat.setDirty(true);
        this.effect("bats",t,a);
        b.BatActors.push(::WeakTableRef(bat));
        ++b.BatUsed;
        ++count;
    }
    return count > 0;
};
if (!("FH_Special" in ::Const.AI.Behavior.ID))
    ::MSU.AI.addBehavior("FH_Special","Pale.FHSpecial",::Const.AI.Behavior.Order.AttackDefault-1,165);
F.addBehavior <- function( a )
{
    local agent = a.getAIAgent();
    if (agent == null || ::MSU.isNull(agent)) return;
    local bid=::Const.AI.Behavior.ID.FH_Special;
    if (agent.getBehavior(bid)!=null) return;
    agent.addBehavior(::new("scripts/ai/tactical/behaviors/ai_fh_special"));
    agent.finalizeBehaviors();
};
// Evaluate only currently seen opponents. Reuse a short per-evaluation
// snapshot for order coverage, melee pressure and swarm footprints.
F.bossThreats <- function(a,opponents)
{
    local foes=[],seen={}, here=a.getTile();
    foreach(row in opponents)
    {
        local foe=M.AI.unwrap(row.Actor);
        if (!M.AI.isEntityValid(foe) || !foe.isAttackable() || a.isAlliedWith(foe) || foe.getID() in seen) continue;
        local tile=foe.getTile();
        if (!M.AI.isTileVisibleForAI(a,tile)) continue;
        seen[foe.getID()] <- true;
        local d=here.getDistanceTo(tile), prop=foe.getCurrentProperties();
        local active=!prop.IsStunned && foe.getMoraleState()!=::Const.MoraleState.Fleeing;
        foes.push({Actor=foe,Tile=tile,Dist=d,AliveTarget=!S.isUndeadTarget(foe),
            Ready=active && !foe.isTurnDone(),Danger=active,Back=M.AI.isHighValueBackliner(foe),
            Air=S.Flight.isAirborne(foe), Mounted=M.isMounted(foe)});
    }
    return foes;
};
// These multipliers refine native weapon targeting only. The tactical agent still
// owns legality, range and hit chance, including its estimate for a movement goal.
F.eliteFocus <- function(a,t,skill)
{
    local ai=M.AI;
    if (!ai.isEntityValid(a) || ai.isPlayerAlliedFaction(a) || !ai.isEntityValid(t)) return 1.0;
    local flags=a.getFlags();
    if (!flags.has("FH_TrainingGrade") && !flags.has("FH_Boss") && a.ClassName!="pale_siege_rf_man_at_arms"
        && a.ClassName!="bp_flamewing_wyvern_boss" && a.ClassName.find("pale_crusader_")!=0) return 1.0;
    if (a.isAlliedWith(t) || !ai.isTileVisibleForAI(a,t.getTile())) return 1.0;
    if (skill!=null && (!skill.isAttack() || skill.getID()==ai.SkillIDs.Web || skill.getID()=="actives.throw_net")) return 1.0;
    local hp=t.getHitpoints(), armor=t.getArmor(::Const.BodyPart.Body), prop=t.getCurrentProperties();
    local sk=t.getSkills(), ready=!t.isTurnDone() && !prop.IsStunned;
    local adjacent=a.getTile().getDistanceTo(t.getTile())==1;
    local shoot=skill==null?a.isArmedWithRangedWeapon():skill.isRanged();
    local back=ai.isHighValueBackliner(t);
    local score=1.0;
    if (sk.hasSkill("effects.pale_guard_shield")) return 0.52;
    if (t.getMoraleState()==::Const.MoraleState.Fleeing && hp>25) return 0.53;
    // A likely removal is valuable even when the opponent cannot act this round.
    if (hp<=22 && armor<90) score+=ready?0.77:0.51;
    else if (hp<=44 && armor<45) score+=ready?0.46:0.28;
    else if (t.getHitpointsPct()<0.52) score+=0.12;
    if (ready) score+=0.13;
    if (back && (shoot || adjacent || M.isMounted(a))) score+=ready?0.31:0.14;
    if (back && (sk.hasSkill("actives.bgp_necro_raise") || sk.hasSkill("actives.raise_undead")
        || sk.hasSkill("actives.orc_shaman_skull_crack") || sk.hasSkill("actives.pale_crusader_redemption"))) score+=0.18;
    if (!shoot && adjacent && t.getTile().getZoneOfControlCountOtherThan(t.getAlliedFactions())>=2) score+=0.14;
    if (a.getSkills().hasSkill("racial.orc_flayer") && this.openFlesh(t)) score+=0.26;
    if (a.ClassName=="orc_bloodfang_boss" && this.exposed(t)) score+=0.19;
    if (shoot && prop.IsRooted || !shoot && a.ClassName=="goblin_infantry_sapper" && armor>=150) score+=0.14;
    if (prop.IsStunned && hp>44 && !back) score*=0.75;
    return score;
};

// The vanilla retreat behavior also suggests voluntary withdrawals. Do not let a
// healthy shock unit abandon a ready attack or its approach on the opening turn.
F.holdFront <- function(agent,a)
{
    if (M.AI.isPlayerAlliedFaction(a) || !a.getFlags().has("FH_ProfileApplied") || a.isArmedWithRangedWeapon()
        || a.getHitpointsPct()<0.60 || a.getMoraleState()<::Const.MoraleState.Steady
        || a.getCurrentProperties().IsStunned || a.getCurrentProperties().IsRooted
        || ::Tactical.Entities.isEnemyRetreating() || ::Tactical.State.isAutoRetreat()) return false;
    local retreat=null, ready=false;
    foreach (b in agent.m.Behaviors)
    {
        if (b.m.Score<=0) continue;
        local name=b.ClassName;
        if (name=="ai_retreat") retreat=b;
        else if (name=="ai_flee" || name=="ai_break_free") return false;
        else if (name=="ai_fh_special" || name=="ai_pale_mounted_charge" || name.find("ai_attack")==0
            || name=="ai_charge" || name=="ai_engage_melee" && a.ClassName!="orc_crimson_chanter") ready=true;
    }
    if (retreat==null || !ready) return false;
    local near=0, sight=false;
    foreach (r in agent.getKnownOpponents())
    {
        local t=M.AI.unwrap(r.Actor);
        if (!M.AI.isEntityValid(t) || t.isAlliedWith(a) || !t.isAttackable() || !M.AI.isTileVisibleForAI(a,t.getTile())) continue;
        local dist=t.getTile().getDistanceTo(a.getTile());
        if (dist<=7 && t.getMoraleState()!=::Const.MoraleState.Fleeing) sight=true;
        if (dist==1 && !t.getCurrentProperties().IsStunned) ++near;
    }
    if (!sight || near>=3 && this.nearbyActors(a,2,true).len()<2) return false;
    retreat.m.Score=0;
    return true;
};

// Do not leave an explicitly scored, superior cast in the native weighted lottery.
// Retreat, emergencies, release from control and more valuable charge/attack plans take priority.
F.commitSpecial <- function(agent,a,ride)
{
    if (!("FH_Special" in ::Const.AI.Behavior.ID) || M.AI.isPlayerAlliedFaction(a)) return false;
    local special=agent.getBehavior(::Const.AI.Behavior.ID.FH_Special);
    if (special==null || a.getMoraleState()==::Const.MoraleState.Fleeing || a.getCurrentProperties().IsStunned
        || a.getCurrentProperties().IsRooted || ::Tactical.State.isAutoRetreat() || ::Tactical.Entities.isEnemyRetreating()) return false;
    if (ride!=null && ride.m.Score>0 && (ride.m.Priority=="anti_forced_landing" || ride.m.Priority=="sky_hunt")) return false;
    local staging=ride!=null && ride.m.Score>0 && (ride.m.SkillID=="move_fh_chanter" || ride.m.SkillID=="move_fh_reaver" || ride.m.SkillID=="wait_fh_heavy");
    local cast=special.m.Score>0 && special.m.Plan!=null && special.m.Plan.Score>=165;
    if (!cast && !staging) return false;
    local pick=cast && (!staging || special.m.Score>=ride.m.Score)?special:ride;
    local score=pick.m.Score, chanter=a.ClassName=="orc_crimson_chanter";
    local plan=pick==special?special.m.Plan:null;
    local hook=plan!=null && "Skill" in plan && plan.Skill.getID()=="actives.orc_reaver_hook_slash";
    local combo=plan!=null && "Hits" in plan && plan.Hits>=2 && plan.Skill.getID()=="actives.mammoth_stomp"
        && a.getActionPoints()>=9 && a.getFatigueMax()-a.getFatigue()>=40;
    foreach (b in agent.m.Behaviors)
    {
        if (b==pick || b.m.Score<=0 || b.ClassName=="ai_idle") continue;
        if (b.ClassName.find("flee")!=null || b.ClassName.find("break_free")!=null) return false;
        if (b.ClassName=="ai_retreat")
        {
            if (a.getHitpointsPct()<0.35 || a.getMoraleState()==::Const.MoraleState.Breaking) return false;
            continue;
        }
        if (b.ClassName=="ai_engage_melee") continue;
        if (combo && b.ClassName=="ai_attack_swing") continue;
        if ((chanter || staging) && b.ClassName=="ai_charge") continue;
        if (hook && (b.ClassName=="ai_attack_default" || b==ride && ride.m.Mode=="strike")) continue;
        if (b.m.Score>score) return false;
    }
    foreach (b in agent.m.Behaviors)
        if (b!=pick && b.ClassName!="ai_idle" && b.m.Score>0) b.m.Score=0;
    return true;
};

// Place reserves between a threatened leader and a visible attacker. Never use
// unexplored occupants to select a summon, and do not spawn a new guard in fire if avoidable.
F.rankReserves <- function(a,tiles,air)
{
    if (tiles.len()<2 || M.AI.isPlayerAlliedFaction(a)) return tiles;
    local agent=a.getAIAgent();
    if (agent==null || ::MSU.isNull(agent)) return tiles;
    local threats=this.bossThreats(a,agent.getKnownOpponents()), here=a.getTile(), weights={};
    foreach (tile in tiles)
    {
        local d=here.getDistanceTo(tile), pressure=0, best=0;
        foreach (f in threats)
        {
            if (!f.Danger || f.Dist>8) continue;
            local range=tile.getDistanceTo(f.Tile);
            local value=(f.Back?21:0)+(f.Ready?9:0)+(f.Mounted?9:0);
            if (range==1 && air==f.Air)
            {
                value+=41;
                ++pressure;
            }
            else if (range<=2 && air && !f.Air) value+=22;
            if (range+d==f.Dist && f.Dist<=4) value+=29;
            value+=::Math.max(0,5-range)*6;
            best=::Math.max(best,value);
        }
        weights[tile.ID] <- best+(tile.Level-here.Level)*4-d*3-::Math.max(0,pressure-1)*(air?35:18)
            -(M.AI.hasNegativeTile(null,tile,a)?180:0);
    }
    tiles.sort(@(x,y) weights[x.ID]==weights[y.ID]?x.ID<=>y.ID:weights[y.ID]<=>weights[x.ID]);
    return tiles;
};
F.orderScore <- function(a,order,foes,north)
{
    local useful=0, weight=0, urgent=0;
    local status=north?"effects.pale_fh_marshal_rally":"effects.pale_fh_vizier_decree";
    foreach(ally in order.allies(a))
    {
        if (ally.getCurrentProperties().IsStunned || ally.getSkills().hasSkill(status)) continue;
        local shaken=ally.getMoraleState()!=::Const.MoraleState.Ignore && ally.getMoraleState()<::Const.MoraleState.Steady;
        if (!north && (ally.isArmedWithRangedWeapon() || ally.getMoraleState()==::Const.MoraleState.Fleeing)) continue;
        local frontline=false, imminent=false;
        foreach(f in foes)
        {
            if (!f.Danger) continue;
            local d=ally.getTile().getDistanceTo(f.Tile);
            if (d<=2 || d<=4 && (north?f.Mounted:M.isMounted(ally))) frontline=true;
            if (d<=2 && (north?f.Ready:!ally.isTurnDone())) { imminent=true; break; }
        }
        if (!frontline && !(north && shaken)) continue;
        ++useful;
        if (north && shaken) ++urgent;
        weight+=imminent?37:19;
        if (north && ally.getHitpointsPct()<0.4) weight+=12;
    }
    if (!urgent && useful<2) return 0;
    return 102+::Math.min(152,weight)+::Math.min(75,urgent*35);
};
F.bestSkill <- function(a,opponents,foes=null)
{
    if (foes==null) foes=this.bossThreats(a,opponents);
    if (!foes.len()) return null;
    local here=a.getTile(), sk=a.getSkills(), best=null, nearest=999, engaged=0;
    foreach(f in foes) if(f.Danger)
    {
        nearest=::Math.min(nearest,f.Dist);
        if(f.Dist==1 && f.Air==S.Flight.isAirborne(a)) ++engaged;
    }
    local offer=function(skill,tile,score)
    {
        if (score<=0 || best!=null && best.Score>=score) return;
        best={Skill=skill,Target=tile,Score=score,TargetID=tile.IsOccupiedByActor?tile.getEntity().getID():-1};
    };
    foreach (key in ["fh_marshal_rally","fh_vizier_decree","court_mist","bat_tide","dark_swarm","giant_spider_bite","giant_spider_web"])
    {
        local skill=sk.getSkillByID("actives.pale_"+key);
        if (skill==null || !skill.isUsable() || !skill.isAffordable()) continue;
        if (key=="fh_marshal_rally" || key=="fh_vizier_decree")
        {
            local score=this.orderScore(a,skill,foes,key=="fh_marshal_rally");
            if (engaged>0 && a.getActionPoints()-skill.getActionPointCost()<4) score-=48;
            offer(skill,here,score);
            continue;
        }
        if (key=="court_mist")
        {
            local pressure=0;
            foreach (ally in ::Tactical.Entities.getInstancesOfFaction(a.getFaction()))
            {
                if (!this.mistAlly(a,ally) || ally.getSkills().hasSkill("effects.pale_mist_aura")) continue;
                local risk=0;
                foreach(f in foes)
                {
                    if (!f.Danger) continue;
                    local d=ally.getTile().getDistanceTo(f.Tile);
                    if (d<=2 || f.Mounted && d<=5 || f.Back && d<=6)
                        risk=::Math.max(risk,(f.Ready?35:21)+(d==1?12:0));
                }
                pressure+=risk;
                if (pressure>=160) break;
            }
            if (pressure>=55 || engaged>0 && a.getHitpointsPct()<0.45) offer(skill,here,120+::Math.min(160,pressure));
            continue;
        }
        if (key=="bat_tide")
        {
            if (nearest>7 || engaged>=2) continue;
            local count=::Math.min(this.summonTiles(a).len(),::Math.min(2,::Math.min(4-this.batCount(),this.Active.BatReserve-this.Active.BatUsed)));
            if(count>0) offer(skill,here,102+count*48+(nearest>=3?16:0)-engaged*48);
            continue;
        }
        foreach(f in foes)
        {
            if (f.Dist<skill.getMinRange() || f.Dist>skill.getMaxRange() || !skill.isUsableOn(f.Tile)) continue;
            if (key=="dark_swarm")
            {
                if (!f.AliveTarget) continue;
                local value=0;
                foreach(v in foes)
                {
                    if (!v.AliveTarget || !v.Danger || v.Tile.getDistanceTo(f.Tile)>1 ||
                        v.Actor.getSkills().hasSkill("effects.pale_arch_swarm")) continue;
                    value+=(v.Ready?61:32)+(v.Back || v.Mounted?17:0)+(v.Dist<=2?19:0);
                }
                if (value>0) offer(skill,f.Tile,74+value+(f.Ready?9:0));
            }
            else if (key=="giant_spider_bite")
            {
                local hit=M.AI.getBlow(a,skill,f.Actor);
                local poison=!f.Actor.getCurrentProperties().IsImmuneToPoison && f.AliveTarget
                    && !f.Actor.getSkills().hasSkill("effects.spider_poison");
                local kill=M.AI.getKillChance(a,skill,f.Actor);
                offer(skill,f.Tile,86+hit.Hit*(76+hit.Damage+(poison?24:0)+(f.Back?18:0))+145*kill);
            }
            else if (f.Danger && !f.Actor.getCurrentProperties().IsRooted && M.getNetBlock(f.Actor)==null)
            {
                local chance=f.Air?S.Flight.getNetHitchance(a,f.Actor,skill):100;
                if (chance<25) continue;
                local value=104+(f.Air?126:0)+(f.Mounted?44:0)+(f.Ready?35:0)+(f.Back?25:0);
                if (f.Actor.m.IsMiniboss) value+=39;
                if (f.Dist==1 && a.getActionPoints()>=8) value+=27;
                if (f.Dist==1 && f.Actor.getHitpoints()<=27) value-=68;
                offer(skill,f.Tile,value*(0.38+0.0062*chance));
            }
        }
    }
    return best;
};
F.commandPlan <- function(a,opponents)
{
    if (!this.frontLive(a) || a.getCurrentProperties().IsStunned || M.AI.isNavigating()) return null;
    local foes=this.bossThreats(a,opponents);
    if (!foes.len()) return null;
    local flags=a.getFlags(), skill=null;
    if (flags.has("FH_ProfileApplied") || a.getSkills().hasSkill("actives.pale_mount_mammoth_sweep") || flags.has("FH_KinActions"))
        skill=this.frontierAI(a,foes);
    if (!flags.has("FH_ProfileApplied") && a.getActionPoints()>=3)
    {
        local order=this.bestSkill(a,opponents,foes);
        if (order!=null && (skill==null || order.Score>skill.Score)) skill=order;
    }
    if (flags.has("FH_Close"))
    {
        local swap=this.planBossSwap(a,foes);
        if (swap!=null && (skill==null || swap.Score>skill.Score)) return swap;
    }
    if (skill==null || !flags.has("FH_Boss")) return skill;
    // Do not spend the last attack on an optional order when a legal
    // weapon strike can remove an immediate threat. Preserve multi-target kills.
    local swing=M.AI.previewSwing(a);
    if (swing!=null && !swing.isHidden() && swing.isUsable() && swing.isAffordable()
        && (!("Hits" in skill) || skill.Hits<=1)
        && (a.getActionPoints()<swing.getActionPointCost()+skill.Skill.getActionPointCost()+2*a.getCurrentProperties().AdditionalActionPointCost
            || a.getFatigueMax()-a.getFatigue()<swing.getFatigueCost()+skill.Skill.getFatigueCost()))
        foreach (f in foes)
            if (f.Danger && f.Dist<=swing.getMaxRange() && f.Actor.getHitpoints()<=85 &&
                swing.isUsableOn(f.Tile) && M.AI.getKillChance(a,swing,f.Actor)>=0.55
                && (!skill.Skill.isAttack() || skill.TargetID!=f.Actor.getID()) && skill.Score<330) return null;
    return skill;
};
