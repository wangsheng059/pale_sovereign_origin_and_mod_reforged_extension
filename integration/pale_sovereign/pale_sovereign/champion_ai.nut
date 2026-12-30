local S = ::PaleSovereign;

S.isChampionAI <- function( _actor )
{
    return this.Battle != null && _actor.getFaction() == ::Const.Faction.PlayerAnimals && !_actor.isPlayerControlled()
        && this.isDeployed(this.mainPet(), _actor);
};

S.isRaisedFighter <- function( _actor )
{
    return _actor.getFaction() == ::Const.Faction.PlayerAnimals && !_actor.isPlayerControlled()
        && _actor.getSkills().hasSkill(::BGP.Necro.MinionEffect);
};

S.undeadTargetPriority <- function( _actor, _target, _champion )
{
    if (_target.getMoraleState() == ::Const.MoraleState.Fleeing)
        return 0.0;

    local smart = ::Autopilot.conf("bgpSmartFrontline");
    local priority = 0.0;
    local tSkills = _target.getSkills();
    if (this.Battle != null && tSkills.hasSkill("effects.pale_prey"))
        priority = smart ? 0.85 : 0.65;

    if (_target.getCurrentProperties().IsStunned || tSkills.hasSkill("effects.sleeping") || _target.isNonCombatant())
        return priority * 0.5;

    local chief = _champion ? this.chief() : ::BGP.Necro.getMaster(_actor);
    if (chief == null || ::MSU.isNull(chief)) chief = this.chief();
    local tile = _target.getTile();
    if (chief != null && !::MSU.isNull(chief) && chief.isAlive() && chief.isPlacedOnMap())
    {
        local chiefTile = chief.getTile();
        local distance = tile.getDistanceTo(chiefTile);
        local chiefIndicted = chief.getSkills().hasSkill("effects.pale_crusader_indicted");
        if (smart && distance == 1 && ::Math.abs(tile.Level - chiefTile.Level) <= 1)
        {
            // Strict dist==1 peel: any enemy actively standing in Mentor's ZoC gets top priority over dist==2 threats!
            local chiefHurt = chiefIndicted || chief.getHitpointsPct() <= 0.75 || chiefTile.getZoneOfControlCountOtherThan(chief.getAlliedFactions()) >= 2;
            priority = ::Math.maxf(priority, chiefHurt ? (_champion ? 3.8 : 2.6) : (_champion ? 2.8 : 2.0));
        }
        else if (smart && distance == 2 && ::Math.abs(tile.Level - chiefTile.Level) <= 1)
        {
            local threatened = chiefIndicted || chief.getHitpointsPct() <= 0.65;
            priority = ::Math.maxf(priority, threatened ? (_champion ? 1.85 : 1.45) : (_champion ? 1.30 : 1.10));
        }
        else if (smart && distance == 3 && tile.getZoneOfControlCountOtherThan(_target.getAlliedFactions()) == 0)
        {
            // Intercept unengaged melee threats closing in on Mentor before they enter strike range.
            priority = ::Math.maxf(priority, _champion ? 1.25 : 1.05);
        }
        else if (!smart && distance <= 2 && distance <= _target.getIdealRange() && ::Math.abs(tile.Level - chiefTile.Level) <= 1)
        {
            local threatened = chief.getHitpoints() * 2 <= chief.getHitpointsMax();
            priority = ::Math.maxf(priority, threatened ? (_champion ? 2.0 : 1.25) : (_champion ? 0.7 : 0.4));
        }
    }

    if (smart)
    {
        // Peel enemies adjacent to our living Bow/Crossbow backliners too.
        foreach (bro in this.fieldBrothers())
        {
            if (::BGP.Autopilot.Frontline.isRangedRole(bro) && tile.getDistanceTo(bro.getTile()) <= 1)
            {
                priority = ::Math.maxf(priority, 0.90);
                break;
            }
        }
        // Dynamic capability-based target priority (live attributes, equipped + bag weapons, perks, skills, aura, and EHP).
        local F = ::BGP.Autopilot.Frontline;
        local prof = F.getUnitDynamicProfile(_target);
        local avg = F.getEnemyFieldAverages(null);
        if (tSkills.hasSkill("actives.raise_undead") || tSkills.hasSkill("actives.horror") || tSkills.hasSkill("actives.miasma")
            || tSkills.hasSkill("actives.pale_crusader_redemption"))
            priority = ::Math.maxf(priority, 1.85);
        else if (prof.IsCaster || _target.ClassName == "rf_banshee" || _target.ClassName == "ghost" || tSkills.hasSkill("actives.ghastly_touch")
            || tSkills.hasSkill("actives.pale_crusader_sanctify") || tSkills.hasSkill("actives.pale_crusader_indictment"))
            priority = ::Math.maxf(priority, 1.50);
        else if (!prof.HasShield && (tSkills.hasSkill("effects.berserker_rage") || prof.OffenseScore >= ::Math.maxf(80.0, avg.AvgOff * 1.20)))
            priority = ::Math.maxf(priority, 1.15);
        else if (prof.IsCommandSupport)
            priority = ::Math.maxf(priority, 1.12);
        else if (_target.getFlags().has("skeleton") && !prof.HasShield && prof.MaxMeleeReach >= 2)
            priority = ::Math.maxf(priority, 0.95);
        else if (_target.isArmedWithRangedWeapon() || prof.HasProjectileRanged)
            priority = ::Math.maxf(priority, 0.85 + ::Math.minf(0.25, prof.RangedThreatScore * 0.08));
        else if (!prof.HasShield && (prof.Has2HMelee || prof.MeleeThreat >= 1.15))
            priority = ::Math.maxf(priority, 0.82);

        // Avoid killing RF_Squire ONLY while an enemy Knight is still alive (discrete Reforged buff mechanic).
        if (_target.ClassName == "rf_squire")
        {
            local hasLiveKnight = false;
            try {
                local obsMapCh = ::BGP.Autopilot.Frontline.battleState().ObsEnemies;
                foreach (fi, list in ::Tactical.Entities.getAllInstances()) {
                    if (fi == ::Const.Faction.Player || fi == ::Const.Faction.PlayerAnimals) continue;
                    foreach (e in list) {
                        if (e != null && !::MSU.isNull(e) && e.isAlive() && !e.isDying() && e.isPlacedOnMap()
                            && (e.ClassName == "knight" || e.ClassName == "rf_knight_anointed")
                            && ((!e.isHiddenToPlayer() && e.getTile().IsVisibleForPlayer) || (e.getID() in obsMapCh))) {
                            hasLiveKnight = true; break;
                        }
                    }
                    if (hasLiveKnight) break;
                }
            } catch (e) {}
            if (hasLiveKnight)
                priority *= 0.25;
        }
        // Relative squad threat & turn-order awareness: prioritize foes with high hit chance against our squad & unacted threats!
        local st = F.enemyLiveStats(_target);
        local sq = F.enemySquadThreat(_target, null);
        if (sq.MaxHit >= 55 && !st.IsExhausted)
            priority += 0.45;
        if (st.CanActThisRound && st.TurnsUntil <= 3)
            priority += 0.30;
        if (st.IsExhausted && priority < 2.0)
            priority *= 0.85;
        // Wounded & armor-stripped focus-fire bonus so undead swarm collapses single enemies fast.
        local hpPct = _target.getHitpointsPct();
        if (hpPct <= 0.50)
            priority += (0.55 - hpPct) * 0.95;
        if (_target.getArmorMax(::Const.BodyPart.Body) > 30 && _target.getArmor(::Const.BodyPart.Body) <= 10)
            priority += 0.25;
        // Gen 61 (`g61_oath_r23_tempo`): Champion Lich without Bone Armor prioritizes finishing adjacent wounded non-ghost foes to spawn its own graft corpse!
        if (_champion && chief != null && !::MSU.isNull(chief) && !chief.getSkills().hasSkill("actives.bgp_corpse_explosion")
            && !_actor.getSkills().hasSkill("effects.bgp_graft_bone"))
        {
            if (hpPct <= 0.48 && !_target.getFlags().has("ghost") && _actor.getTile().getDistanceTo(tile) <= 1)
                priority += 0.35;
        }
        return priority;
    }

    local support = tSkills.hasSkill("actives.raise_undead") || tSkills.hasSkill("actives.barbarian_drum");
    local hasProj = _target.isArmedWithRangedWeapon() || ::BGP.Autopilot.Frontline.getUnitDynamicProfile(_target).HasProjectileRanged;
    return ::Math.maxf(priority, support ? 0.65 : (hasProj ? 0.35 : 0.0));
};

S.championAttackScore <- function( _score, _actor, _target, _skill )
{
    if (_score <= 0 || _skill == null || !_skill.isAttack() || _target.isAlliedWith(_actor) || !_target.getTile().IsVisibleForEntity)
        return _score;
    if (_actor.isPlayerControlled()) return _score;
    // Permanent player-faction undead under Autopilot also prioritize marked Prey.
    if (_actor.getFaction() != ::Const.Faction.PlayerAnimals)
    {
        if (this.Battle == null || !this.isFriendlyUndead(_actor) || !_target.getSkills().hasSkill("effects.pale_prey")) return _score;
        return _score * (1.0 + 0.65 * ::Math.maxf(0.0, ::Math.minf(1.0, (_skill.getHitchance(_target) - 25) / 25.0)));
    }
    local champion = this.isChampionAI(_actor);
    if (!champion && !this.isRaisedFighter(_actor) && !this.isFormationUndead(_actor))
    {
        if (this.Battle == null || !this.isFriendlyUndead(_actor)
            || !_target.getSkills().hasSkill("effects.pale_prey")) return _score;
        return _score * (1.0 + 0.65 * ::Math.maxf(0.0, ::Math.minf(1.0, (_skill.getHitchance(_target) - 25) / 25.0)));
    }

    local smart = ::Autopilot.conf("bgpSmartFrontline");
    local hit = _skill.getHitchance(_target);
    local bonus = this.undeadTargetPriority(_actor, _target, champion);
    local isLethal = false;
    if (hit >= (smart ? 40 : 55) && (smart || _target.getHitpoints() * 2 <= _target.getHitpointsMax()))
    {
        local damage = _skill.getExpectedDamage(_target);
        if (damage.DirectDamage + damage.HitpointDamage >= _target.getHitpoints())
        {
            isLethal = true;
            bonus = ::Math.maxf(bonus, _target.getMoraleState() == ::Const.MoraleState.Fleeing ? 0.15 : (smart ? 1.05 : 0.75));
        }
    }
    // Accept a lower hit chance when the mentor is at immediate risk.
    local confidence = bonus > 1.0 ? (hit - 20) / 15.0 : (hit - 25) / 25.0;
    bonus *= ::Math.maxf(0.0, ::Math.minf(1.0, confidence));
    local tSkills = _target.getSkills();
    if (!_skill.isRanged() && _actor.getTile().getDistanceTo(_target.getTile()) == 1
        && tSkills.hasSkill("effects.riposte") && !isLethal)
        bonus -= (_actor.getHitpointsPct() < 0.45 ? 0.65 : 0.35) * (1.0 - hit / 100.0);

    local stLive = smart ? ::BGP.Autopilot.Frontline.enemyLiveStats(_target) : null;
    if (isLethal && stLive != null && stLive.CanActThisRound)
        bonus += (stLive.TurnsUntil <= 3 ? 0.35 : 0.20);
    local mult = ::Math.maxf(0.20, 1.0 + bonus);
    // Use live engine hitchance (already fuses Lich King's MSk - foe MDef + real-time surround bonus + height!)
    // instead of absolute MDef cutoffs: low-hit attackers pivot away, while high-MSk/surrounding Lich King smashes through!
    if (smart && !_skill.isRanged() && !isLethal && bonus < 2.5)
    {
        if (_skill.getID() != "actives.split_shield" && ((tSkills.hasSkill("effects.shieldwall") && hit < 55) || hit < 35))
            mult *= 0.45;
        else if (_target.getArmor(::Const.BodyPart.Body) >= 200 && _target.isArmedWithShield() && _skill.getID() != "actives.split_shield" && hit < 65)
            mult *= 0.72;
    }
    return _score * mult;
};

S.isSafeChampionStep <- function( _behavior, _actor, _tile, _origin, _zones )
{
    if (_tile == null || (_tile.IsBadTerrain && !_origin.IsBadTerrain)
        || _tile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > _zones
        || _behavior.hasNegativeTileEffect(_tile, _actor))
        return false;

    foreach (neighbor in this.area(_tile))
    {
        if (!neighbor.IsOccupiedByActor || ::Math.abs(neighbor.Level - _tile.Level) > 1)
            continue;
        local enemy = neighbor.getEntity();
        if (!enemy.isAlliedWith(_actor) && enemy.getCurrentProperties().IsAttackingOnZoneOfControlEnter)
            return false;
    }
    return true;
};

S.planChampionEngagement <- function( _behavior, _actor )
{
    local origin = _actor.getTile();
    local allies = _actor.getAlliedFactions();
    if (origin.hasZoneOfControlOtherThan(allies))
        return null;

    local attack = _behavior.getAgent().getBehavior(::Const.AI.Behavior.ID.AttackDefault);
    if (attack == null)
        return null;
    local skill = attack.selectSkill(attack.m.PossibleSkills);
    if (skill == null || !skill.isAttack() || skill.isRanged() || !skill.isTargeted())
        return null;

    local ap = _actor.getActionPoints() - skill.getActionPointCost() - _actor.getCurrentProperties().AdditionalActionPointCost;
    local fatigue = _actor.getFatigueMax() - _actor.getFatigue() - skill.getFatigueCost();
    if (ap < 2 || fatigue < 0)
        return null;

    local minRange = skill.getMinRange();
    local maxRange = skill.getMaxRange();
    local height = skill.getMaxLevelDifference();
    local hits = _behavior.queryTargetsInMeleeRange(minRange, maxRange, height);
    // When a strike is available already, keep the native action and spend the AP on it.
    foreach (enemy in hits)
        if (skill.isUsableOn(enemy.getTile()))
            return null;

    local nav = ::Tactical.getNavigator();
    local settings = nav.createSettings();
    settings.ActionPointCosts = _actor.getActionPointCosts();
    settings.FatigueCosts = _actor.getFatigueCosts();
    settings.FatigueCostFactor = 0.0;
    settings.ActionPointCostPerLevel = _actor.getLevelActionPointCost();
    settings.FatigueCostPerLevel = _actor.getLevelFatigueCost();
    settings.MaxLevelDifference = _actor.getMaxTraversibleLevels();
    settings.AllowZoneOfControlPassing = false;
    settings.ZoneOfControlCost = ::Const.AI.Behavior.ZoneOfControlAPPenalty;
    settings.AlliedFactions = allies;
    settings.Faction = _actor.getFaction();

    local best = null;
    local bestValue = 0.0;
    local candPlans = [];
    local routes = {}, followUps = {};
    local smart = ::Autopilot.conf("bgpSmartFrontline");
    local isChamp = this.isChampionAI(_actor);
    local master = ::BGP.Necro.getMaster(_actor);
    if (master == null || ::MSU.isNull(master)) master = this.chief();
    local isEternalChamp = isChamp && master != null && !::MSU.isNull(master) && !master.getSkills().hasSkill("actives.bgp_corpse_explosion");
    local form = smart && isChamp ? S.GuardAI.stage(_actor) : "";
    local isSpikedEternal = smart && isEternalChamp && form!="guard"
        && _actor.getSkills().hasSkill("effects.possessed_undead")
        && _actor.getSkills().hasSkill("effects.bgp_necro_infusion");
    // Gen 61 Oath differentiation: Champion's 16-AP Eternal-Guard Lich unlocks 2-ZoC / 3-tile assault when Possessed+Infused,
    // while Scourge's mortal 9-AP Coffin Pet stays conservative (`maxZones = 1, maxStepTiles = 2`), and disposable summons dive up to 3 ZoC.
    local maxZones = smart ? (isChamp ? (isSpikedEternal ? 2 : 1) : 3) : 1;
    local maxStepTiles = isSpikedEternal ? ::Math.min(3, ::Math.max(2, (ap / 2).tointeger())) : 2;
    local masterTile = (master != null && !::MSU.isNull(master) && master.isPlacedOnMap() && master.isAlive()) ? master.getTile() : null;
    local guard = masterTile != null
        && (smart ? masterTile.hasZoneOfControlOtherThan(master.getAlliedFactions())
                  : (master.getHitpointsPct() <= 0.5 && origin.getDistanceTo(masterTile) <= 3 && masterTile.hasZoneOfControlOtherThan(master.getAlliedFactions())));
    local skillAP = ::Math.max(1, skill.getActionPointCost());
    local guardPath = form=="guard" || form=="foot";
    local openAP = _actor.getActionPoints(), openFat = _actor.getFatigueMax()-_actor.getFatigue();
    local repeatAP=skillAP;
    if (guardPath && skillAP<=1)
    {
        // A free mastery thrust is spent once. The next thrust is not free.
        try { repeatAP=::Math.max(1,skill.getBaseValue("ActionPointCost")); }
        catch (ignored) { repeatAP=4; }
    }
    foreach (opponent in _behavior.getAgent().getKnownOpponents())
    {
        if (::MSU.isNull(opponent.Actor))
            continue;
        local enemy = opponent.Actor.get();
        if (!enemy.isAlive() || enemy.isDying() || !enemy.isAttackable() || !enemy.isPlacedOnMap()
            || enemy.isAlliedWith(_actor) || enemy.getMoraleState() == ::Const.MoraleState.Fleeing)
            continue;
        local target = enemy.getTile();
        if (!target.IsVisibleForEntity || enemy.isHiddenToPlayer() || origin.getDistanceTo(target) > maxRange + maxStepTiles
            || skill.getHitchance(enemy) < (smart && !isChamp ? 25 : 35))
            continue;

        local value = _behavior.queryTargetValue(_actor, enemy, skill);
        local eSkills = enemy.getSkills();
        local isHVT = enemy.isArmedWithRangedWeapon() || eSkills.hasSkill("actives.raise_undead")
            || eSkills.hasSkill("actives.root") || eSkills.hasSkill("actives.insect_swarm")
            || eSkills.hasSkill("actives.rally_the_troops");
        local nearMaster = masterTile != null && target.getDistanceTo(masterTile) <= 3;

        foreach (tile in _behavior.queryDestinationsInRange(target, minRange, maxRange, height))
        {
            if (!tile.IsEmpty || origin.getDistanceTo(tile) > maxStepTiles || !skill.isUsableOn(target, tile))
                continue;
            if (!(tile.ID in routes))
            {
                local cost = null;
                if (this.isSafeChampionStep(_behavior, _actor, tile, origin, maxZones) && nav.findPath(origin, tile, settings, 0))
                {
                    local path = nav.getCostForPath(_actor, settings, guardPath?openAP:ap, guardPath?openFat:fatigue);
                    if (path.IsComplete && path.End!=null && path.End.ID == tile.ID && path.Tiles <= maxStepTiles
                        && (path.Tiles <= 1 || this.isSafeChampionStep(_behavior, _actor, path.First, origin, isSpikedEternal ? 1 : 0)))
                    {
                        cost = path.ActionPointsRequired;
                        if (guardPath)
                        {
                            // Reforged may revoke the free spear attack during the move.
                            local eff=::BGP.Autopilot.Frontline.previewSkillCostsAfterMove(_actor,skill,path);
                            local spare=openAP-cost-eff.AP, spareFat=openFat-path.FatigueRequired-eff.Fat;
                            if (spare<0 || spareFat<0) cost=null;
                            else followUps[tile.ID] <- ::Math.min((spare/repeatAP).tointeger(),
                                eff.Fat<=0?2:(spareFat/eff.Fat).tointeger());
                        }
                    }
                }
                routes[tile.ID] <- cost;
            }
            if (routes[tile.ID] == null)
                continue;

            local candidate = value / (1.0 + 0.15 * routes[tile.ID]) * (tile.Level < target.Level ? 0.85 : 1.0);
            if (tile.getZoneOfControlCount(_actor.getFaction()) > 0 || tile.getZoneOfControlCount(::Const.Faction.Player) > 0)
                candidate *= 1.15;
            if (smart && !isChamp)
            {
                // Disposable summons excel at locking down enemy casters/archers, peeling for Mentor, and absorbing multi-enemy pressure;
                // 2-tile Fallen Knights (`polehammer` / `longaxe`, `maxRange >= 2`) instead prefer safe Row-2 `tileZones == 0` pockets!
                if (isHVT) candidate *= 1.60;
                if (nearMaster) candidate *= 1.50;
                local tileZones = tile.getZoneOfControlCountOtherThan(allies);
                if (maxRange >= 2 && !::BGP.hasShield(_actor))
                    candidate *= (tileZones == 0 ? 1.35 : 0.55);
                else if (tileZones >= 2)
                    candidate *= 1.25;
            }
            if (guard && masterTile != null && tile.getDistanceTo(masterTile) > origin.getDistanceTo(masterTile))
                candidate *= 0.55;
            local swingsLeft = guardPath ? followUps[tile.ID] : ::Math.max(0, (ap - routes[tile.ID]) / skillAP);
            if (guardPath)
                candidate *= S.GuardAI.stepFactor(form,_actor,tile,enemy,masterTile,swingsLeft);
            if (isChamp && smart)
                candPlans.push({ Tile = tile, Actor = enemy, Score = candidate, Swings = swingsLeft });
            if (candidate > bestValue)
            {
                bestValue = candidate;
                best = { Tile = tile, Actor = enemy };
            }
        }
    }
    if (isChamp && smart && candPlans.len() >= 2 && ::Autopilot.conf("bgpMicroRollout"))
    {
        try
        {
            if ("BGP" in ::getroottable() && "Autopilot" in ::BGP && "Frontline" in ::BGP.Autopilot
                && "evaluateMicroRollout" in ::BGP.Autopilot.Frontline)
            {
                candPlans.sort(@(a, b) b.Score <=> a.Score);
                local topSw = candPlans[0].Swings;
                local top4 = [];
                foreach (cp in candPlans)
                {
                    if (top4.len() >= 4) break;
                    if (cp.Score >= candPlans[0].Score * 0.78 && (topSw == 0 || cp.Swings >= 1))
                        top4.push(cp);
                }
                if (top4.len() >= 2)
                {
                    local F = ::BGP.Autopilot.Frontline;
                    local evs = [];
                    local sumEV = 0.0;
                    foreach (cp in top4)
                    {
                        local ev = F.evaluateMicroRollout(_actor, cp.Tile, cp.Actor, skill, ::Math.min(2, cp.Swings));
                        evs.push(ev);
                        sumEV += ev;
                    }
                    local meanEV = sumEV / top4.len().tofloat();
                    local bestTot = -99999.0;
                    for (local i = 0; i < top4.len(); ++i)
                    {
                        local roDelta = evs[i] - meanEV;
                        local tot = top4[i].Score * (1.0 + ::Math.maxf(-0.12, ::Math.minf(0.15, roDelta * 0.0085)));
                        if (tot > bestTot)
                        {
                            bestTot = tot;
                            best = { Tile = top4[i].Tile, Actor = top4[i].Actor };
                        }
                    }
                }
            }
        }
        catch (_e) {}
    }
    return best;
};

S.Mod.hook("scripts/ai/tactical/behavior", function(q)
{
    q.queryTargetValue = @(__original) function( _entity, _target, _skill = null )
    {
        // Vanilla queryTargetValue subtracts (Bravery * 0.01 * TargetPriorityBraveryMult).
        // Against MoraleState.Ignore / Bravery=999 enemies (e.g. Ifrits/sand_golem, Kraken, Schrat),
        // skeleton agents (TargetPriorityBraveryMult=0.25) lose -2.50 score and floor at 0.01,
        // collapsing ai_attack_default to 10.0 and making Barrow Guard / Lich King pace instead of attacking.
        local props = null;
        local savedBrvMult = null;
        if (_entity != null && _target != null && !::MSU.isNull(_entity) && !::MSU.isNull(_target)
            && (_entity.getFaction() == ::Const.Faction.PlayerAnimals || ::Autopilot.isUnderAIControl(_entity)))
        {
            local ignoreMorale = false;
            try
            {
                ignoreMorale = (_target.getMoraleState() == ::Const.MoraleState.Ignore)
                    || (_target.getCurrentProperties().getBravery() > 150);
            }
            catch (_e) {}
            if (ignoreMorale)
            {
                try
                {
                    local ag = this.getAgent();
                    if (ag != null)
                    {
                        props = ag.getProperties();
                        if (props != null && ("TargetPriorityBraveryMult" in props) && props.TargetPriorityBraveryMult > 0.0)
                        {
                            savedBrvMult = props.TargetPriorityBraveryMult;
                            props.TargetPriorityBraveryMult = 0.0;
                        }
                    }
                }
                catch (_e) { props = null; savedBrvMult = null; }
            }
        }
        local raw = 0.0;
        try
        {
            raw = __original(_entity, _target, _skill);
        }
        catch (_err)
        {
            if (props != null && savedBrvMult != null)
                props.TargetPriorityBraveryMult = savedBrvMult;
            throw _err;
        }
        if (props != null && savedBrvMult != null)
            props.TargetPriorityBraveryMult = savedBrvMult;
        return S.championAttackScore(raw, _entity, _target, _skill);
    };
    q.evaluate = @(__original) function( _entity )
    {
        // Melee engagement is a generator. Inspect its plan only once the engine finishes evaluating it.
        local done = __original(_entity);
        local hasBehSkill = false;
        try { hasBehSkill = (this.m.Skill != null); } catch (eSk) { hasBehSkill = false; }
        if (!done || this.getID() != ::Const.AI.Behavior.ID.EngageMelee || this.getScore() <= 0
            || (!S.isRaisedFighter(_entity) && !S.isChampionAI(_entity)) || hasBehSkill || this.m.TargetTile == null
            || this.m.IsWaitingBeforeMove || this.m.IsWaitingAfterMove)
            return done;

        local form = S.GuardAI.stage(_entity);
        // Never rewrite a cavalry approach as a short infantry shuffle.
        if (form=="rider") return done;
        local plan = S.planChampionEngagement(this, _entity);
        if (plan != null)
        {
            this.m.TargetTile = plan.Tile;
            this.m.TargetActor = plan.Actor;
            this.m.TargetDistance = 0;
            this.getAgent().getIntentions().TargetTile = plan.Tile;
        }
        else if (S.isChampionAI(_entity) && ::Autopilot.conf("bgpSmartFrontline") && this.m.TargetTile.ID != _entity.getTile().ID)
        {
            // Prevent Lich King from marching 3+ tiles (burning Shieldwall & attack AP) into an exposed multi-enemy corner pocket!
            local origin = _entity.getTile();
            local dest = this.m.TargetTile;
            local dist = origin.getDistanceTo(dest);
            local destZones = dest.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
            local adjAllies = 0;
            foreach (nb in S.area(dest))
            {
                if (nb.ID != dest.ID && nb.IsOccupiedByActor && nb.getEntity().isAlliedWith(_entity) && nb.getEntity().getID() != _entity.getID())
                    ++adjAllies;
            }
            local dist2Enemies = 0;
            foreach (op in this.getAgent().getKnownOpponents())
            {
                local opp = op.Actor;
                if (opp == null || ::MSU.isNull(opp) || !opp.isAlive() || opp.isDying() || !opp.isPlacedOnMap() || opp.isAlliedWith(_entity)) continue;
                if (opp.isHiddenToPlayer() || !opp.getTile().IsVisibleForPlayer) continue;
                if (opp.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                if (dest.getDistanceTo(opp.getTile()) == 2) ++dist2Enemies;
            }
            local masterE = ::BGP.Necro.getMaster(_entity);
            if (masterE == null || ::MSU.isNull(masterE)) masterE = S.chief();
            local isSpikedEternalE = form!="guard" && masterE != null && !::MSU.isNull(masterE) && !masterE.getSkills().hasSkill("actives.bgp_corpse_explosion")
                && _entity.getSkills().hasSkill("effects.possessed_undead") && _entity.getSkills().hasSkill("effects.bgp_necro_infusion");
            local dist3Blocked = isSpikedEternalE
                ? (destZones >= 3 || (destZones >= 2 && adjAllies == 0) || (destZones >= 1 && adjAllies == 0 && dist2Enemies >= 3))
                : (destZones >= 2 || (destZones >= 1 && adjAllies <= 1 && dist2Enemies >= 2));
            // Do not spend the entire opening walking out to meet a
            // charging formation when no same-turn attack was found.
            local outpaced=false;
            if ((form=="guard" || form=="foot") && dist>=3 && adjAllies==0 && masterE!=null
                && !::MSU.isNull(masterE) && masterE.isPlacedOnMap() && masterE.isAlive()
                && origin.getDistanceTo(masterE.getTile())<=2 && dest.getDistanceTo(masterE.getTile())>2
                && !masterE.getTile().hasZoneOfControlOtherThan(masterE.getAlliedFactions()))
            {
                foreach (op in this.getAgent().getKnownOpponents())
                {
                    local e=op.Actor;
                    if (!S.Mounts.AI.isEntityValid(e) || e.isAlliedWith(_entity) || e.isTurnDone()
                        || e.isHiddenToPlayer() || !e.getTile().IsVisibleForPlayer
                        || dest.getDistanceTo(e.getTile())>5) continue;
                    if ((S.Mounts.isMounted(e) || S.Flight.isAirborne(e)) && S.Mounts.AI.canRiderChargeTile(e,dest,false)
                        || ::BGP.Autopilot.Frontline.readyFrontierRush(e,dest)) {outpaced=true;break;}
                }
            }
            local dive = form=="guard" && dist>=2 && adjAllies==0 && destZones>0 &&
                (destZones>=2 || dist2Enemies>=1 || _entity.getHitpointsPct()<0.55)
                && (masterE==null || ::MSU.isNull(masterE) || !masterE.isPlacedOnMap() || dest.getDistanceTo(masterE.getTile())>1);
            if (outpaced || dive || (destZones >= 3 && adjAllies == 0) || (dist >= 3 && dist3Blocked))
            {
                this.m.TargetTile = null;
                this.m.TargetActor = null;
                this.m.Score = 0;
            }
        }
        return done;
    };
});
