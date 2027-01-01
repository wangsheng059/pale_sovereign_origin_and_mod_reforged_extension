// Local continuation, threat classification and safe per-attack property snapshots.
local A = ::BGP.Autopilot;
local F = A.Frontline;
F.Rollout <- { Gamma = 0.52, SNHCands = [] };
F.isHighThreat <- function( _u )
{
    if (_u == null || ::MSU.isNull(_u)) return false;
    try {
        if (_u.getSkills().hasSkill("racial.champion") || _u.getFlags().has("FH_Boss")
            || _u.getFlags().has("PaleCrusaderBoss") || _u.getSkills().hasSkill("actives.orc_scar_bone_shard")
            || _u.getSkills().hasSkill("actives.fh_skull_crush") || _u.getSkills().hasSkill("actives.rock_unhold_quake"))
            return true;
        local cn = _u.ClassName;
        if (cn == "necromancer" || cn == "rf_banshee" || cn == "ghost" || cn == "executioner"
            || cn == "desert_devil" || cn == "desert_stalker" || cn == "nomad_leader"
            || cn == "rf_zombie_hero" || cn == "rf_zombie_hero_bodyguard" || cn == "unhold"
            || cn == "knight" || cn == "rf_knight_anointed" || cn == "orc_warlord"
            || cn == "orc_berserker" || cn == "barbarian_champion" || cn == "skeleton_priest"
            || cn == "goblin_shaman" || cn == "goblin_overseer" || cn == "swordmaster"
            || cn == "hedge_knight" || cn == "assassin" || cn == "lindwurm" || cn == "schrat")
            return true;
    } catch (e) {}
    return false;
};
F.installSafeCharacterPropertiesClone <- function()
{
    if (!("Const" in ::getroottable()) || !("CharacterProperties" in ::Const))
        return;
    ::Const.CharacterProperties.getClone = function()
    {
        local ret = clone this;
        foreach (k, v in this)
        {
            if (typeof v == "array")
                ret[k] = clone v;
        }
        return ret;
    };
};
F.installSafeCharacterPropertiesClone();
if ("BGP" in ::getroottable() && "HooksMod" in ::BGP)
{
    ::BGP.HooksMod.queue(">mod_msu, >mod_modular_vanilla, >mod_reforged", function() {
        ::BGP.Autopilot.Frontline.installSafeCharacterPropertiesClone();
    }, ::Hooks.QueueBucket.VeryLate);
}

F.primaryRolloutSkill <- function( _u )
{
    local best = null;
    local bestAP = 99;
    local bestRank = -1;
    try {
        foreach (sk in _u.getSkills().m.Skills)
        {
            if (sk == null || !sk.m.IsActive || !sk.m.IsAttack || !sk.m.IsWeaponSkill || !sk.m.IsTargeted) continue;
            if (sk.m.IsAOE || sk.isHidden() || !sk.isUsable()) continue;
            local sid = sk.getID();
            if (sid == "actives.knock_back" || sid == "actives.repel" || sid == "actives.hook"
                || sid == "actives.split_shield" || sid == "actives.knock_out" || sid == "actives.strike_down")
                continue;
            local ap = sk.getActionPointCost();
            // Align dual Cleave tie-break with Rust `PRIMARY_MELEE_SSID_ORDER` (`rf_great_cleave` > `rf_heavy_cleave`).
            local rank = 0;
            if (sid == "actives.rf_great_cleave") rank = 2;
            else if (sid == "actives.rf_heavy_cleave") rank = 1;
            if (ap < bestAP || (ap == bestAP && rank > bestRank))
            {
                bestAP = ap;
                bestRank = rank;
                best = sk;
            }
        }
    } catch (e) {}
    return best;
};

// Universal secondary single-target attack skill matcher (1:1 parity with Rust `SSID_SECONDARY_ATTACK` / `kind=10: attack_alt`).
F.secondaryRolloutSkill <- function( _u )
{
    local pri = this.primaryRolloutSkill(_u);
    local priID = pri != null ? pri.getID() : "";
    local skipDedicated = {
        "actives.hand_to_hand": true,
        "actives.decapitate": true,
        "actives.aimed_shot": true,
        "actives.rf_arrow_to_the_knee": true,
        "actives.puncture": true,
        "actives.knock_out": true,
        "actives.strike_down": true,
        "actives.disarm": true,
        "actives.hook": true,
        "actives.throw_net": true,
        "actives.rf_shield_bash": true,
        "actives.split_shield": true,
        "actives.knock_back": true,
        "actives.repel": true,
        "actives.rf_pummel": true,
        "actives.rf_swordmaster_kick": true,
        "actives.rf_hook_shield": true,
        "actives.rf_swordmaster_tackle": true,
        "actives.rf_swordmaster_charge": true,
        "actives.line_breaker": true,
        "actives.rf_line_breaker": true,
        "actives.rf_line_breaker_onslaught": true,
        "actives.rf_swordmaster_push_through": true,
        "actives.rf_pocket_sand_skill": true,
        "actives.throw_dirt": true,
        "actives.fire_handgonne": true,
        "actives.fire_mortar": true,
        "actives.throw_fire_bomb": true,
        "actives.throw_daze_bomb": true,
        "actives.throw_smoke_bomb": true,
        "actives.throw_acid_flask": true,
        "actives.throw_holy_water": true,
        "actives.sling_fire_bomb": true,
        "actives.sling_daze_bomb": true,
        "actives.sling_smoke_bomb": true,
        "actives.sling_acid_flask": true,
        "actives.sling_holy_water": true,
        "actives.rf_sling_fire_bomb": true,
        "actives.rf_sling_daze_bomb": true,
        "actives.rf_sling_smoke_bomb": true,
        "actives.rf_sling_acid_flask": true,
        "actives.rf_sling_holy_water": true,
        "actives.pale_heavy_stomp": true,
        "actives.pale_crusader_sanctify": true,
        "actives.pale_crusader_holy_smite": true,
        "actives.pale_crusader_mercy": true,
        "actives.pale_corpse_shot": true,
        "actives.pale_soul_strike": true,
        "actives.pale_ghost_touch": true,
        "actives.pale_nether_step": true,
        "actives.pale_horrific_wail": true,
        "actives.pale_banshee_wail": true,
        "actives.bgp_corpse_explosion": true,
        "actives.split_man": true
    };
    // Exact 1:1 order with Rust `parse_live_skill_slots` (first usable non-primary single-target attack in `Active` order wins!)
    try {
        foreach (sk in _u.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
        {
            if (sk == null || sk.isHidden() || !sk.isAttack() || sk.isAOE() || !sk.isTargeted()) continue;
            if (!sk.isUsable() || !sk.isAffordable()) continue;
            local sid = sk.getID();
            if (sid == "" || sid == priID || (sid in skipDedicated)) continue;
            return sk;
        }
    } catch (eSec) {}
    return null;
};

// Short, deterministic continuations on the visible board. Only the
// scratch occupancy map changes. Never teleport or spend the actor's resources.
F.rolloutApproach <- function(actor,from,to,reach,blocked,maxSteps)
{
    local cost={AP=0,Fat=0,Tiles=0,End=from};
    if (from.getDistanceTo(to)<=reach) return cost;
    local ps="PaleSovereign" in ::getroottable()?::PaleSovereign:null;
    local air=ps!=null && ps.Flight.isAirborne(actor);
    local mounted=ps!=null && ps.Mounts.isMounted(actor);
    if (actor.getCurrentProperties().IsRooted || air && ps.Flight.hasWingInjury(actor)) return null;
    while (cost.Tiles<maxSteps)
    {
        local here=cost.End, distance=here.getDistanceTo(to);
        local best=null, bestCost=null;
        for (local i=0;i<6;++i)
        {
            if (!here.hasNextTile(i)) continue;
            local tile=here.getNextTile(i);
            if (!tile.IsVisibleForPlayer || tile.ID in blocked || tile.getDistanceTo(to)>=distance
                || !tile.IsEmpty && !tile.IsOccupiedByActor || !air && ::Math.abs(tile.Level-here.Level)>1
                || air && !ps.Flight.canHoverAt(tile)) continue;
            if (distance==reach+1 && !air && reach<=2 && ::Math.abs(tile.Level-to.Level)>1) continue;
            local step=this.stepMoveCostO1(actor,here,tile);
            if (bestCost==null || step.AP<bestCost.AP || step.AP==bestCost.AP && step.Fat<bestCost.Fat)
            {
                best=tile; bestCost=step;
            }
        }
        if (best==null) return null;
        ++cost.Tiles;
        cost.End=best;cost.AP+=bestCost.AP;cost.Fat+=bestCost.Fat;
        if (best.getDistanceTo(to)<=reach)
        {
            if (air && mounted)
            {
                local move=ps.Flight.getFlyOverCost(actor,cost.Tiles);
                cost.AP=move.AP;cost.Fat=move.MountFatigue;
            }
            return cost;
        }
    }
    return null;
};

// Shock is charged after success, so it affects the next action only.
F.rolloutShock <- function(actor)
{
    return actor!=null && actor.getSkills().hasSkill("effects.elem_shock") ? 2 : 0;
};

F.rolloutSwings <- function(actor,skill,move,ap,stamina,defaultCost,mountStamina=-1)
{
    if (move==null || move.AP>ap || mountStamina>=0 && move.Fat>mountStamina) return 0;
    local free=stamina-(mountStamina>=0?0:move.Fat);
    local cost=skill==null?{AP=defaultCost,Fat=0}:this.previewSkillCostsAfterMove(actor,skill,move);
    if (free<cost.Fat || ap-move.AP<cost.AP) return 0;
    if (skill==null || cost.AP<=0 || cost.AP>4 || skill.isAOE()) return 1;
    local follow=::Math.max(cost.AP,skill.getActionPointCost());
    if (follow>ap-move.AP-cost.AP || free-cost.Fat-this.rolloutShock(actor)<skill.getFatigueCost()) return 1;
    return 2;
};

F.isTemporaryAlly <- function(u)
{
    if (u.getFaction()!=::Const.Faction.PlayerAnimals || ::BGP.Champion.isGuard(u)) return false;
    local flags=u.getFlags();
    if (flags.has("PaleSummoned") || flags.has("PaleFormationSummon")) return true;
    if (u.ClassName.find("bgp_pet_")==0 || u.ClassName.find("companions_")==0) return false;
    return flags.has("bgp_necro_minion") || u.ClassName.find("bgp_undead_")==0;
};

F.evaluateMicroRollout <- function( _root, _candTile, _candTarget, _candSkill, _nRootSwings = 1 )
{
    if (_root == null || ::MSU.isNull(_root) || !_root.isAlive() || _candTile == null)
        return 0.0;
    ++this.Perf.RolloutCalls;

    local gamma = this.Rollout.Gamma;
    local actors = {};
    local simTile = {};
    local simHP = {};
    local simArm = {}, startArm={}, spent={}, recovery={}, expendable={};
    local slots={};
    try
    {
        local i=0;
        foreach (ent in ::Tactical.TurnSequenceBar.m.CurrentEntities)
        {
            local who=typeof ent=="table" && "entity" in ent?ent.entity:ent;
            if (who!=null && !::MSU.isNull(who)) slots[who.getID()] <- i++;
        }
    }
    catch(e) { slots.clear(); }
    local simMDef = {};
    local simOvw = {};
    local simDist = {};
    local simNet = {};
    local unactedSet = {};
    local surv = {};
    local valW = {};
    local liveIDs = [];
    local unacted = [];
    local nextRound = [];
    local rootID = _root.getID();

    local isEternalChampRoute = false;
    local corpseBonus = 0.0;
    try {
        foreach (bro in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
        {
            if (bro != null && !::MSU.isNull(bro) && bro.isAlive())
            {
                if (bro.getSkills().hasSkill("actives.bgp_corpse_explosion"))
                {
                    corpseBonus = 9.0;
                    break;
                }
                else if (bro.getSkills().hasSkill("actives.bgp_necro_raise"))
                {
                    isEternalChampRoute = true;
                    corpseBonus = 5.5;
                }
            }
        }
    } catch (e) {}

    foreach (fi, fList in ::Tactical.Entities.getAllInstances())
    {
        foreach (u in fList)
        {
            if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap())
                continue;
            if (u.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local isAlly = u.isAlliedWith(_root);
            local ut = (u.getID() == rootID) ? _candTile : u.getTile();
            if (ut == null || _candTile.getDistanceTo(ut) > 10)
                continue;
            if (!isAlly && (u.isHiddenToPlayer() || !ut.IsVisibleForPlayer))
                continue;

            local uid = u.getID();
            local uSkSet = u.getSkills();
            actors[uid] <- u;
            simTile[uid] <- ut;
            simHP[uid] <- ::Math.maxf(1.0, u.getHitpoints().tofloat());
            simArm[uid] <- 0.72*u.getArmor(::Const.BodyPart.Body)+0.28*u.getArmor(::Const.BodyPart.Head);
            startArm[uid] <- simArm[uid];
            spent[uid] <- 0;
            expendable[uid] <- isAlly && this.isTemporaryAlly(u);
            local md = 0.0;
            try { md = u.getCurrentProperties().getMeleeDefense().tofloat(); } catch (e) { md = 0.0; }
            simMDef[uid] <- md;
            simOvw[uid] <- uSkSet.hasSkill("effects.overwhelmed") ? 1 : 0;
            simDist[uid] <- uSkSet.hasSkill("effects.distracted");
            simNet[uid] <- uSkSet.hasSkill("effects.net") || u.getCurrentProperties().IsRooted;
            surv[uid] <- 1.0;
            liveIDs.push(uid);

            if (isAlly)
            {
                local isSummon=expendable[uid];
                local hasShield = ::BGP.hasShield(u);
                local isUndead = u.getFlags().has("undead");
                local isBannerOrCmd = u.ClassName == "standard_bearer" || u.ClassName == "rf_sergeant" || u.ClassName == "rf_marshal"
                    || uSkSet.hasSkill("actives.rally_the_troops") || uSkSet.hasSkill("actives.rf_command") || uSkSet.hasSkill("actives.rf_hold_steady");
                local isAvatar = this.isCasterRole(u) || u.getFlags().has("IsPlayerCharacter");
                if (isAvatar) valW[uid] <- 1.85;
                else if (isBannerOrCmd) valW[uid] <- 1.52;
                else if (this.isRangedRole(u)) valW[uid] <- 1.34;
                else if (::BGP.Champion.isGuard(u)) valW[uid] <- isEternalChampRoute ? 0.85 : 1.12;
                else if (isSummon) valW[uid] <- 0.38;
                else if (!hasShield && !isUndead && (uSkSet.hasSkill("perk.duelist")
                    || (uSkSet.hasSkill("perk.nimble") && uSkSet.hasSkill("perk.dodge"))
                    || u.getHitpointsMax() <= 85 || u.getArmorMax(::Const.BodyPart.Body) <= 115))
                {
                    valW[uid] <- 1.44;
                }
                else if (!hasShield && !isUndead) valW[uid] <- 1.20;
                else valW[uid] <- 1.05;
            }
            else
            {
                valW[uid] <- 0.95 + 0.34 * this.foeOffenseThreat(u);
            }

            local curIni=u.getTurnOrderInitiative();
            if (uid != rootID && !u.isTurnDone() && !u.getCurrentProperties().IsStunned && u.getActionPoints() >= 4)
            {
                unacted.push({ID=uid,Ini=curIni,Slot=uid in slots?slots[uid]:10000});
                unactedSet[uid] <- true;
            }
            local fatRec = 15;
            try { fatRec = u.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { fatRec = 15; }
            recovery[uid] <- fatRec;
            nextRound.push({ID=uid,Ini=curIni});
        }
    }

    if (liveIDs.len() <= 1)
        return 0.0;

    unacted.sort(@(a,b) a.Slot==b.Slot?b.Ini<=>a.Ini:a.Slot<=>b.Slot);
    local order = [];
    foreach (it in unacted) { if (order.len() >= 14) break; order.push(it.ID); }
    local nextStart=order.len();
    if (nextStart < 14) order.push(null);

    local applySoftHitState = function( atk, dfn, expHPRaw, expArmRaw, pHit, nSw, weight, sHP, sArm, sSurv, sOvw, sUnact )
    {
        if (nSw<=0 || pHit<=0 || expHPRaw<=0 && expArmRaw<=0)
            return 0.0;
        local uidD = dfn.getID();
        if (!(uidD in sSurv))
            return 0.0;
        local oldSurv = sSurv[uidD];
        if (oldSurv <= 0.04)
            return 0.0;
        if ((uidD in sUnact) && !atk.isAlliedWith(dfn) && atk.getSkills().hasSkill("perk.overwhelm"))
            sOvw[uidD] = ::Math.min(7, sOvw[uidD] + nSw);
        local hpDealt = ::Math.minf(sHP[uidD] + 12.0, pHit * expHPRaw * nSw);
        local armDealt = ::Math.minf(sArm[uidD], pHit * expArmRaw * nSw);
        sArm[uidD] = ::Math.maxf(0.0, sArm[uidD] - armDealt);
        sHP[uidD] -= hpDealt;

        local killThresh = ::Math.maxf(16.0, expHPRaw * 0.85);
        local newSurv = oldSurv;
        // Armor wear matters to the next striker, but cannot kill by itself.
        local landed=nSw>1?1.0-(1.0-pHit)*(1.0-pHit):pHit;
        if (hpDealt>0 && sHP[uidD]<=0.0)
            newSurv=oldSurv*(1.0-::Math.minf(0.98,landed));
        else if (hpDealt>0 && sHP[uidD]<killThresh && sHP[uidD]<expHPRaw*nSw)
            newSurv=oldSurv*(1.0-::Math.minf(0.85,landed*(1.0-sHP[uidD]/killThresh)));
        sSurv[uidD] = newSurv;

        local deltaKill = ::Math.maxf(0.0, oldSurv - newSurv);
        local dfnAlly = dfn.isAlliedWith(_root);
        local cb=(!dfnAlly && dfn.ClassName!="ghost" && dfn.ClassName!="rf_banshee"
            && !dfn.getFlags().has("PaleNoResurrection") && !dfn.getFlags().has("FH_Boss"))?corpseBonus:0.0;
        local evStep = (hpDealt * 0.55 + armDealt * 0.14 + deltaKill * (26.0 + cb)) * valW[uidD];
        if (dfnAlly && sHP[uidD] <= dfn.getHitpointsMax() * 0.25)
        {
            local isDisp=expendable[uidD];
            local isEtGuard = (::BGP.Champion.isGuard(dfn) && isEternalChampRoute);
            if (!isDisp && !isEtGuard)
                evStep *= 1.45;
        }
        return atk.isAlliedWith(_root) ? (evStep * weight) : (-evStep * weight);
    };

    // Step 0: Bellman-clean state transition `s -> s'` (`weight = 0.0` so immediate R_0 is never double-counted!)
    if (_candTarget != null && !::MSU.isNull(_candTarget) && (_candTarget.getID() in surv) && _candSkill != null && _nRootSwings > 0)
    {
        local ed0 = this.computeSkillExpectedDamage(_root, _candSkill, _candTarget, _candTile);
        spent[rootID] <- (_candSkill.getFatigueCost()+this.rolloutShock(_root))*_nRootSwings;
        applySoftHitState(_root, _candTarget, ed0.OnHitRawHP, ed0.OnHitArm, ed0.HitF, _nRootSwings, 0.0, simHP, simArm, surv, simOvw, unactedSet);
    }

    local fowAmbushEV = 0.0;
    if (this.FeatureSwitches.FoWLocalRollout && this.FeatureSwitches.FoWParticles)
    {
        local stateF = this.battleState();
        if (stateF.BeliefParticles != null)
        {
            foreach (fp in stateF.BeliefParticles)
            {
                if (fp.IsRanged || fp.Weight < 0.45) continue;
                local dFP = _candTile.getDistanceTo(fp.Tile);
                if (dFP <= fp.Reach + 1)
                {
                    local scrFP = false;
                    for (local dn = 0; dn < 6; ++dn)
                    {
                        if (!_candTile.hasNextTile(dn)) continue;
                        local nbF = _candTile.getNextTile(dn);
                        if (nbF.IsOccupiedByActor)
                        {
                            local occF = nbF.getEntity();
                            if (occF != null && occF.getID() != rootID && occF.isAlive() && occF.isAlliedWith(_root)
                                && (::BGP.hasShield(occF) || occF.getFaction() == ::Const.Faction.PlayerAnimals)
                                && nbF.getDistanceTo(fp.Tile) <= dFP)
                            {
                                scrFP = true;
                                break;
                            }
                        }
                    }
                    if (!scrFP)
                    {
                        local phFP = ::Math.maxf(0.05, ::Math.minf(0.85, (62.0 - simMDef[rootID]) * 0.01));
                        local ehpFP = 22.0 * fp.Threat;
                        local earmFP = ::Math.minf(simArm[rootID], 30.0 * fp.Threat);
                        fowAmbushEV -= (phFP * ehpFP * 0.55 + phFP * earmFP * 0.14) * valW[rootID] * gamma * fp.Weight * 0.65;
                        break;
                    }
                }
            }
        }
    }

    local selfRef = this;
    local allowDual = this.FeatureSwitches.DualTargetRollout && !this.isStepOverBudget65(_root);

    local platform="PaleSovereign" in ::getroottable()?::PaleSovereign:null;
    local armorScale=function(id) { return startArm[id]>0?::Math.maxf(0.0,simArm[id]/startArm[id]):1.0; };
    local runContinuation = null;
    runContinuation = function( startIdx, initDisc, sTile, sHP, sArm, sMDef, sSurv, sOvw, sDist, sNet, sUnact, canSplitEnemy, forcedFirstV, forcedFirstD )
    {
        local evAcc = 0.0;
        local disc = initDisc;
        local splitChecked = !canSplitEnemy;
        local blocked={};
        foreach (id,t in sTile) if (sSurv[id]>0.20) blocked[t.ID] <- id;
        for (local ordI = startIdx; ordI < order.len(); ++ordI)
        {
            if (ordI == nextStart)
            {
                // Sort after this round's projected expenditures. Recovery is
                // applied only when a unit starts its next action below.
                order.resize(nextStart);
                foreach (it in nextRound)
                    if (spent[it.ID] > 0) it.Ini = selfRef.projectedTurnOrder(actors[it.ID],spent[it.ID]);
                nextRound.sort(@(a, b) b.Ini <=> a.Ini);
                foreach (it in nextRound)
                {
                    if (order.len() >= 14) break;
                    if (sSurv[it.ID] > 0.05) order.push(it.ID);
                }
                if (ordI >= order.len()) break;
            }
            local uidU = order[ordI];
            if (forcedFirstV == null || ordI > startIdx)
                disc *= gamma;
            if (disc < 0.002)
                break;
            local su = sSurv[uidU];
            if (su <= 0.05)
                continue;
            local u = actors[uidU];
            local tu = sTile[uidU];
            local uSk = selfRef.primaryRolloutSkill(u);
            local mhU = u.getMainhandItem();
            local atkAP = uSk != null ? ::Math.max(1, uSk.getActionPointCost()) : ((mhU != null && mhU.isItemType(::Const.Items.ItemType.TwoHanded)) ? 6 : 4);
            local isRng = uSk!=null?uSk.isRanged():u.isArmedWithRangedWeapon() && mhU!=null;
            local upcoming=ordI>=nextStart;
            local ap=upcoming?u.getActionPointsMax():u.getActionPoints();
            local exhausted=::Math.max(0,u.getFatigue()+spent[uidU]-(upcoming?recovery[uidU]:0));
            local stamina=::Math.max(0,u.getFatigueMax()-exhausted);
            local mountStamina=-1;
            if (platform!=null && platform.Mounts.isMounted(u))
            {
                local mounts=platform.Mounts;
                mountStamina=::Math.max(0,mounts.getMountFatigueAvailable(u)+(upcoming?mounts.getMountFatigueRec(u):0));
            }
            local cross=platform!=null && uSk!=null && platform.Flight.canSkillTargetCrossLayer(uSk);
            local minD=uSk!=null?::Math.max(1,uSk.getMinRange()):(isRng?2:1);
            local uNetted = sNet[uidU];
            local reachU = 1;
            local maxDU = 2;
            if (isRng)
            {
                local inZocU = false;
                foreach (vid in liveIDs)
                {
                    if (sSurv[vid] <= 0.20) continue;
                    local vu = actors[vid];
                    if (!vu.isAlliedWith(u) && !vu.isArmedWithRangedWeapon() && tu.getDistanceTo(sTile[vid]) == 1
                        && selfRef.sameMeleeLayer(u,vu))
                    {
                        inZocU = true;
                        break;
                    }
                }
                if (inZocU)
                {
                    if (uidU in sUnact) delete sUnact[uidU];
                    sOvw[uidU] = 0;
                    sDist[uidU] = false;
                    continue;
                }
                reachU = uSk != null ? uSk.getMaxRange() : 6;
                maxDU=reachU+(uNetted || ap<=atkAP?0:1);
            }
            else
            {
                reachU = uSk != null ? uSk.getMaxRange() : ::Math.max(1, u.getIdealRange());
                local stepB=uNetted?0 : ::Math.max(0,(ap-atkAP)/(mountStamina>=0?1:2));
                maxDU = reachU + ::Math.min(3, stepB);
            }

            local bestV = null;
            local bestDUV = 99;
            local dualW1 = 1.0;
            if (forcedFirstV != null && ordI == startIdx)
            {
                bestV = forcedFirstV;
                bestDUV = forcedFirstD;
            }
            else
            {
                local bestVSc = -9999.0;
                local secV = null;
                local secVSc = -9999.0;
                local secDUV = 99;
                local isEnemyTurn = !u.isAlliedWith(_root);
                local isLocalFoe = isEnemyTurn && (tu.getDistanceTo(_candTile) <= maxDU + 1 || (_candTarget != null && !::MSU.isNull(_candTarget) && u.getID() == _candTarget.getID()));
                local wantSplit = !splitChecked && isLocalFoe;
                if (isLocalFoe) splitChecked = true;

                foreach (vid in liveIDs)
                {
                    if (sSurv[vid] <= 0.06) continue;
                    local v = actors[vid];
                    if (v.isAlliedWith(u)) continue;
                    local dUV = tu.getDistanceTo(sTile[vid]);
                    if (dUV>maxDU || dUV<minD || !cross && !selfRef.sameMeleeLayer(u,v)) continue;
                    if (!isRng && dUV<=reachU && ::Math.abs(tu.Level-sTile[vid].Level)>1) continue;
                    local hpRatio = sHP[vid] <= 38.0 ? 1.35 : (sHP[vid] <= v.getHitpointsMax() * 0.55 ? 1.15 : 1.0);
                    local netMult = sNet[vid] ? ((vid in sUnact) ? 1.30 : 1.16) : 1.0;
                    local scV = valW[vid] * hpRatio * netMult - ::Math.max(0, dUV - reachU) * 0.22 - sMDef[vid] * 0.008;
                    if (scV > bestVSc)
                    {
                        if (wantSplit && bestV != null) { secV = bestV; secVSc = bestVSc; secDUV = bestDUV; }
                        bestVSc = scV;
                        bestV = v;
                        bestDUV = dUV;
                    }
                    else if (wantSplit && scV > secVSc)
                    {
                        secVSc = scV;
                        secV = v;
                        secDUV = dUV;
                    }
                }

                if (wantSplit && bestV != null && secV != null && bestVSc > 0.05 && secVSc >= bestVSc * 0.80
                    && (bestV.getID() == rootID || secV.getID() == rootID || (_candTarget != null && !::MSU.isNull(_candTarget) && u.getID() == _candTarget.getID()))
                    && !selfRef.isStepOverBudget65(_root))
                {
                    local highRisk = false;
                    local tDual0 = ::Time.getExactTime();
                    local uMSk = 65.0;
                    try { uMSk = (isRng ? u.getCurrentProperties().getRangedSkill() : u.getCurrentProperties().getMeleeSkill()).tofloat(); } catch (eMS) {}
                    local baseRawHP = 22.0 * valW[uidU];
                    foreach (pairV in [{ V = bestV, D = bestDUV }, { V = secV, D = secDUV }])
                    {
                        local cv = pairV.V;
                        local cvID = cv.getID();
                        if (selfRef.isCasterRole(cv) || selfRef.isRangedRole(cv)) { highRisk = true; break; }
                        local phEst = ::Math.maxf(0.05, ::Math.minf(0.95, (uMSk - sMDef[cvID]) * 0.01));
                        local nswC=(pairV.D<=reachU && atkAP<=4 && ap>=2*atkAP)?2:1;
                        if (phEst * baseRawHP * nswC > ::Math.maxf(12.0, sHP[cvID] * 0.35))
                        {
                            highRisk = true;
                            break;
                        }
                    }
                    if (highRisk)
                    {
                        ++selfRef.Perf.DualTriggers;
                        local s1 = ::Math.maxf(0.05, bestVSc);
                        local s2 = ::Math.maxf(0.05, secVSc);
                        dualW1 = s1 / (s1 + s2);
                        local dualW2 = 1.0 - dualW1;
                        local secID = secV.getID();
                        local secondMove=selfRef.rolloutApproach(u,tu,sTile[secID],reachU,blocked,maxDU-reachU);
                        local nsw2=selfRef.rolloutSwings(u,uSk,secondMove,ap,stamina,atkAP,mountStamina);
                        if (nsw2<=0) dualW1=1.0;
                        else
                        {
                            local ph2=::Math.maxf(0.05,::Math.minf(0.95,(uMSk-sMDef[secID])*0.01));
                            local ehp2=baseRawHP, earm2=28.0*valW[uidU];
                            if (uSk!=null)
                            {
                                local alt=selfRef.computeSkillExpectedDamage(u,uSk,secV,secondMove.End,armorScale(secID));
                                ehp2=alt.OnHitRawHP;earm2=alt.OnHitArm;ph2=alt.HitF;
                            }
                            if (sOvw[uidU]>0) ph2=::Math.maxf(0.05,ph2*::Math.maxf(0.30,1.0-0.10*sOvw[uidU]));
                            local weight=dualW2*(sDist[uidU]?0.65:1.0);
                            evAcc+=applySoftHitState(u,secV,ehp2*weight,earm2*weight,ph2,nsw2,su*disc,sHP,sArm,sSurv,sOvw,sUnact);
                        }
                    }
                    selfRef.addStepNetElapsed(_root, tDual0, false);
                }
            }

            if (bestV == null && uNetted)
            {
                sNet[uidU] = false;
            }
            else if (bestV != null)
            {
                local vid = bestV.getID();
                local tv = sTile[vid];
                local move=selfRef.rolloutApproach(u,tu,tv,reachU,blocked,maxDU-reachU);
                local nswU=selfRef.rolloutSwings(u,uSk,move,ap,stamina,atkAP,mountStamina);
                if (nswU<=0)
                {
                    if (uidU in sUnact) delete sUnact[uidU];
                    sOvw[uidU]=0; sDist[uidU]=false;
                    continue;
                }
                if (move.Tiles>0)
                {
                    if (tu.ID in blocked && blocked[tu.ID]==uidU) delete blocked[tu.ID];
                    sTile[uidU]=move.End; blocked[move.End.ID] <- uidU;
                }
                if (!upcoming)
                    spent[uidU]=(mountStamina>=0?0:move.Fat)+(uSk==null?0:(uSk.getFatigueCost()+selfRef.rolloutShock(u))*nswU);
                local ehpU = 18.0;
                local earmU = 25.0;
                local phU = 0.55;
                if (uSk != null)
                {
                    try {
                        local edU=selfRef.computeSkillExpectedDamage(u,uSk,bestV,sTile[uidU],armorScale(vid));
                        ehpU = edU.OnHitRawHP;
                        earmU = edU.OnHitArm;
                        phU = edU.HitF;
                    } catch (e) {}
                }
                if (sOvw[uidU] > 0)
                    phU = ::Math.maxf(0.05, phU * ::Math.maxf(0.30, 1.0 - 0.10 * sOvw[uidU]));
                if (sDist[uidU])
                {
                    ehpU *= 0.65;
                    earmU *= 0.65;
                }
                evAcc += applySoftHitState(u, bestV, ehpU * dualW1, earmU * dualW1, phU, nswU, su * disc, sHP, sArm, sSurv, sOvw, sUnact);
            }
            if (uidU in sUnact) delete sUnact[uidU];
            sOvw[uidU] = 0;
            sDist[uidU] = false;
        }
        return evAcc;
    };

    local netEV = fowAmbushEV + runContinuation(0, 1.0, simTile, simHP, simArm, simMDef, surv, simOvw, simDist, simNet, unactedSet, allowDual, null, 99);
    return netEV;
};

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_default", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline") || !::Autopilot.conf("bgpMicroRollout"))
            return done;
        local isChampGuard = ::BGP.Champion.isGuard(_entity);
        if (!::Autopilot.isUnderAIControl(_entity) && !isChampGuard)
            return done;
        if (_entity.getFlags().has("zombie_minion"))
            return done;
        try {
            local sk = this.m.Skill;
            local curTT = this.m.TargetTile;
            if (sk == null || curTT == null || !curTT.IsOccupiedByActor || sk.m.IsAOE)
                return done;
            local isRngSk = sk.isRanged();
            local primSk = isRngSk ? sk : F.cheapestMeleeSkill(_entity);
            if (primSk == null || (!isRngSk && sk.getID() != primSk.getID()))
                return done;
            local myT = _entity.getTile();
            local minR = sk.getMinRange();
            local maxR = sk.getMaxRange() + (isRngSk ? myT.Level : 0);
            local enemies = F.collectEnemies(_entity, this.getAgent());
            local cands = [];
            foreach (foe in enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                local d = myT.getDistanceTo(ft);
                if (d < minR || d > maxR) continue;
                local usable = false;
                try { usable = sk.isUsableOn(ft, myT); } catch (e2) { usable = false; }
                if (!usable) continue;
                local tv = (isRngSk && ("scoreRangedTarget" in this))
                    ? this.scoreRangedTarget(_entity, foe, sk)
                    : (this.queryTargetValue(_entity, foe, sk) * (sk.getHitchance(foe) * 0.01));
                if (tv > 0.0)
                    cands.push({ Target = foe, Tile = ft, TV = tv });
            }
            if (cands.len() < 2)
                return done;
            cands.sort(@(a, b) b.TV <=> a.TV);
            local maxK = F.isStepOverBudget65(_entity) ? 2 : 3;
            local top3 = [];
            foreach (c in cands)
            {
                if (top3.len() >= maxK) break;
                if (c.TV >= cands[0].TV * 0.85)
                    top3.push(c);
            }
            if (top3.len() < 2)
                return done;
            local skAP = ::Math.max(1, sk.getActionPointCost());
            local nSw = ::Math.min(2, ::Math.max(1, _entity.getActionPoints() / skAP));
            local evs = [];
            local sumEV = 0.0;
            foreach (c in top3)
            {
                local ev = F.evaluateMicroRollout(_entity, myT, c.Target, sk, nSw);
                evs.push(ev);
                sumEV += ev;
            }
            local meanEV = sumEV / top3.len().tofloat();
            local useAsym = F.FeatureSwitches.AsymRiskScore;
            local tauA = ::Math.maxf(4.0, F.FeatureSwitches.AsymTau);
            local bestTile = top3[0].Tile;
            local bestTot = -99999.0;
            for (local i = 0; i < top3.len(); ++i)
            {
                local roDelta = evs[i] - meanEV;
                local tot = top3[i].TV;
                if (useAsym && top3[i].TV > 0.0)
                {
                    local zA = F.tanhApprox(roDelta / tauA);
                    tot = top3[i].TV * ::Math.exp(0.14 * ::Math.maxf(zA, 0.0) + 0.28 * ::Math.minf(zA, 0.0));
                }
                else
                {
                    tot = top3[i].TV * (1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, roDelta * 0.0055)));
                }
                if (tot > bestTot)
                {
                    bestTot = tot;
                    bestTile = top3[i].Tile;
                }
            }
            this.m.TargetTile = bestTile;
        } catch (e) {}
        return done;
    };
});

// Gen 61 Safety Guard on Reforged `ai_rf_passing_step` (generator -> MUST hook `evaluate()`):
// prevent unshielded player brothers from stepping via Passing Step / Gain Ground into >= 2 enemy ZoC or isolated 0-ally flank pockets!
if (::Hooks.hasMod("mod_reforged"))
{
    ::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_rf_passing_step", function(q) {
        q.evaluate = @(__original) function( _entity ) {
            local done = __original(_entity);
            if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline") || !::Autopilot.isUnderAIControl(_entity))
                return done;
            try {
                local dest = this.m.TargetTile;
                local sk = this.m.Skill;
                if (dest != null && sk != null && sk.getID() != "actives.rf_move_under_cover")
                {
                    local skID = sk.getID();
                    local dZoc = dest.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    local myT = _entity.getTile();
                    local curZoc = myT != null ? myT.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) : 0;
                    // Reforged's `ai_rf_passing_step` includes `actives.footwork` (3 AP, 20 Fat) in `PossibleSkills` as an offensive
                    // repositioning tool; block melee brothers from burning 20 Fat on Footwork shuffling around enemies (`dZoc >= 1`
                    // or healthy `curZoc <= 2`), reserving Footwork strictly for genuine emergency disengagement out of ZoC (`dZoc == 0`).
                    if (skID == "actives.footwork" && !F.isRangedRole(_entity) && !F.isCasterRole(_entity))
                    {
                        local emergencyFw = (curZoc >= 1 && dZoc == 0 && (_entity.getHitpointsPct() < 0.50 || (curZoc >= 3 && _entity.getHitpointsPct() < 0.75)));
                        if (!emergencyFw)
                        {
                            this.m.TargetTile = null;
                            this.m.Skill = null;
                            this.m.Score = 0;
                            return done;
                        }
                    }
                    if (!::BGP.hasShield(_entity))
                    {
                        local stepAP = ::Math.max(0, sk.getActionPointCost());
                        local stepFat = ::Math.max(0, sk.getFatigueCost());
                        local apAfter = _entity.getActionPoints() - stepAP;
                        local fatAfter = _entity.getFatigueMax() - (_entity.getFatigue() + stepFat);
                        local primSk = F.cheapestMeleeSkill(_entity);
                        local minAtkAP = primSk != null ? ::Math.max(1, primSk.getActionPointCost()) : 4;
                        local minAtkFat = primSk != null ? ::Math.max(0, primSk.getFatigueCost()) : 10;
                        local primOkDisarm = primSk != null && (!_entity.isDisarmed() || !primSk.m.IsWeaponSkill);
                        local canSwingAfter = primOkDisarm && apAfter >= minAtkAP && fatAfter >= minAtkFat;
                        local info = F.assessBattle(_entity, this.getAgent());
                        local myProf = F.getUnitDynamicProfile(_entity);
                        local exp = F.evaluateTileExposure(_entity, dest, info);
                        local curExp = myT != null ? F.evaluateTileExposure(_entity, myT, info) : exp;
                        local curAtk = curZoc + curExp.Polearms2;
                        local dstAtk = dZoc + exp.Polearms2;
                        local adjRangedFoe = false;
                        local adjHostilesAll = 0;
                        local killableMelee = false;
                        local killableRanged = false;
                        for (local dR = 0; dR < 6; ++dR)
                        {
                            if (!dest.hasNextTile(dR)) continue;
                            local ntR = dest.getNextTile(dR);
                            if (!ntR.IsOccupiedByActor || ::Math.abs(ntR.Level - dest.Level) > 1) continue;
                            local occR = ntR.getEntity();
                            if (occR != null && occR.isAlive() && !occR.isAlliedWith(_entity) && !occR.isNonCombatant()
                                && occR.getMoraleState() != ::Const.MoraleState.Fleeing)
                            {
                                ++adjHostilesAll;
                                local isRngOcc = occR.isArmedWithRangedWeapon();
                                if (isRngOcc)
                                    adjRangedFoe = true;
                                if (canSwingAfter)
                                {
                                    local hcOcc = primSk.getHitchance(occR);
                                    local eqHP = F.estimateHitHPEquivalent(occR, myProf.BestMeleeHitDmg, myProf.BestMeleeDirect, myProf.BestMeleeArmMult);
                                    if (hcOcc >= 55 && occR.getHitpoints() <= eqHP * 0.85)
                                    {
                                        if (isRngOcc) killableRanged = true;
                                        else killableMelee = true;
                                    }
                                }
                            }
                        }
                        local isEscaping = (dZoc < curZoc && dstAtk <= curAtk) || (dstAtk < curAtk && dZoc <= curZoc);
                        local hasBerserk = _entity.getSkills().hasSkill("perk.berserk");
                        local breaksPocketByKill = canSwingAfter && (
                            (killableMelee && (dZoc - 1) <= 1 && ((dstAtk - 1) <= 1 || (dstAtk - 1) <= curAtk || (hasBerserk && (dstAtk - 1) <= 2)))
                            || (killableRanged && (dstAtk <= 1 || (hasBerserk && dstAtk <= 2 && dZoc <= 2)))
                        );
                        // Forbid pointless 0-attack ZoC/polearm shuffling when remaining AP/Fat cannot execute another melee attack,
                        // and forbid unshielded 2H brothers from diving via Passing Step into >=2 enemy attackers or ranged encirclement pockets
                        // unless an immediate follow-up swing can one-shot kill an adjacent enemy and break the encirclement.
                        local noFollowUpDive = !isEscaping && myT != null && !myT.IsBadTerrain && !canSwingAfter
                            && (dZoc >= 1 || dstAtk > curAtk || dstAtk >= 2);
                        local rangedPocketDive = !isEscaping && !breaksPocketByKill && adjRangedFoe
                            && (dstAtk >= 2 || ((dstAtk + exp.ThreatDist2 >= 2 || (dstAtk >= 1 && adjHostilesAll >= 2)) && exp.AdjAllies == 0));
                        local deepZocDive = !isEscaping && !breaksPocketByKill && ((dZoc >= 3) || (dstAtk >= 3 && (dstAtk > curAtk || exp.AdjAllies == 0))
                            || (dZoc >= 2 && (dZoc > curZoc || exp.Polearms2 >= 1 || _entity.getHitpointsPct() < 0.80 || exp.AdjAllies <= 1)));
                        if (noFollowUpDive || rangedPocketDive || deepZocDive)
                        {
                            this.m.TargetTile = null;
                            this.m.Skill = null;
                            this.m.Score = 0;
                        }
                    }
                }
            } catch (e) {}
            return done;
        };
    });
}
