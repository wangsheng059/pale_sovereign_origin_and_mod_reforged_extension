// Local decisions only. Riders use the shared threat model, beasts react to nearby prey.
local S = ::PaleSovereign, F = S.Flight, M = S.Mounts, AI = M.AI, A = F.AI;

A.canPoison <- function( foe )
{
    return !foe.getCurrentProperties().IsImmuneToPoison && !foe.getSkills().hasSkill("effects.pale_wyvern_poison");
};

// Use exactly the same footprint, layer and immunity rules as the damage loop.
A.areaValue <- function( actor, skill, foe )
{
    local origin = actor.getTile(), id = skill.getID();
    local bone = id == "actives.pale_mount_bone_dragon_breath";
    local sweep = id == "actives.pale_flamewing_tail";
    local air = bone ? F.isAirborne(actor) : (!sweep && F.isAirborne(foe));
    local tiles = [];
    if (sweep)
    {
        for (local d = 0; d < 6; ++d)
            if (origin.hasNextTile(d))
                tiles.push(origin.getNextTile(d));
    }
    else
        tiles = skill.getAffectedTiles(origin, foe.getTile());

    local hits = 0;
    foreach (tile in tiles)
    {
        if (!tile.IsOccupiedByActor)
            continue;
        local unit = AI.unwrap(tile.getEntity());
        if (!AI.isEntityValid(unit) || unit.getID() == actor.getID() || F.isAirborne(unit) != air)
            continue;
        if (unit.isAlliedWith(actor))
        {
            if (bone && skill.isUndeadEntity(unit))
                continue;
            return 0;
        }
        if (AI.isTileVisibleForAI(actor, tile))
            ++hits;
    }
    return hits;
};

A.innateValue <- function( actor, skill, foe, wild )
{
    local sid = skill.getID(), skills = foe.getSkills(), val = 1.12;
    local ranged = foe.isArmedWithRangedWeapon();
    if (sid == "actives.pale_mount_bone_dragon_breath")
    {
        local hits = this.areaValue(actor, skill, foe);
        if (hits == 0) return 0.0;
        val = 1.60 + 0.85 * (hits - 1);
        if (!wild && !skill.isUndeadEntity(foe)) val += 0.22;
    }
    else if (sid == "actives.pale_bat_blood_shriek" || sid == "actives.pale_mount_bat_shriek")
    {
        if (skills.hasSkill("effects.pale_bat_shrieked") || foe.getCurrentProperties().MoraleEffectMult <= 0
            || foe.getMoraleState() == ::Const.MoraleState.Fleeing) return 0.0;
        val = 1.20 + (foe.getCurrentProperties().getBravery() < 55 ? 0.35 : 0.0);
    }
    else if (sid == "actives.pale_barrow_crows_blind")
    {
        if (skills.hasSkill("effects.pale_crow_blinded")) return 0.0;
        val = ranged ? 1.95 : 1.05;
    }
    else if (sid == "actives.pale_frost_raven_cry")
    {
        if (skills.hasSkill("effects.pale_frost_raven_chill")) return 0.0;
        val = foe.isTurnDone() ? 1.05 : 1.58;
    }
    else if (sid == "actives.pale_wyvern_spit" || sid == "actives.pale_mount_wyvern_spit"
        || sid == "actives.pale_vulture_ember" || sid == "actives.pale_mount_vulture_ember")
    {
        local spit = sid == "actives.pale_wyvern_spit" || sid == "actives.pale_mount_wyvern_spit";
        local blow = AI.getBlow(actor, skill, foe);
        if (::Elemental.enabled())
        {
            if (blow.Damage<=0 && (!spit || !this.canPoison(foe))) return 0.0;
            val=(0.15+::Math.minf(2.1,blow.Damage/23.0))*blow.Hit;
        }
        else val=0.55+0.85*blow.Hit;
        if (blow.Raw >= foe.getHitpoints()) val += blow.Hit * 1.15;
        if (spit && this.canPoison(foe))
        {
            val += 0.60 * blow.Hit;
            if (wild && F.isAirborne(actor) && F.getState(actor).NoMeleeTurns == 0 && blow.Hit >= 0.35)
                val += 1.25;
        }
        if (!spit && !F.isAirborne(foe) && !AI.getTileFireHazard(foe.getTile()) && (!::Elemental.enabled() || S.FireAI.groundValue(foe)>0))
            val += foe.getCurrentProperties().IsRooted ? 0.65 : 0.32;
    }
    if (!wild)
    {
        if (AI.isHighValueBackliner(foe)) val += 0.25;
        if (!foe.isTurnDone() && !foe.getCurrentProperties().IsStunned) val += 0.14;
        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) val *= 0.4;
    }
    return val;
};

// One local attack comparison. No equipment search or turn simulation for wild flyers.
A.beastStrike <- function( actor, skill, foe )
{
    local sid = skill.getID(), prop = foe.getCurrentProperties();
    if (sid == "actives.pale_flamewing_tail")
    {
        local hits = this.areaValue(actor, skill, foe);
        if (hits < 2) return 0.0;
        local bite = actor.getSkills().getSkillByID("actives.pale_flamewing_bite");
        local follow = bite != null && actor.getActionPoints() >= skill.getActionPointCost() + bite.getActionPointCost()
            && actor.getFatigueMax() - actor.getFatigue() >= skill.getFatigueCost() + bite.getFatigueCost();
        return 3.65 + 0.60 * (hits - 2) + (follow ? 0.75 : 0.0);
    }
    local blow = AI.getBlow(actor, skill, foe);
    local val = 0.95 + blow.Damage * blow.Hit * 0.025;
    if (blow.Raw >= foe.getHitpoints() && blow.Hit >= 0.45) val += 0.90;
    if (sid == "actives.pale_gryphon_beak")
    {
        local body = foe.getArmor(::Const.BodyPart.Body), head = foe.getArmor(::Const.BodyPart.Head);
        val += body >= 80 || head >= 70 || head + 25 < body ? 0.58 : -0.18;
        if (actor.getActionPoints() == 8) val -= 1.10;
    }
    else if (sid == "actives.pale_gryphon_claw" && F.isAirborne(foe))
        val += foe.getHitpointsPct() <= 0.65 ? 0.48 : 0.20;
    else if (sid == "actives.pale_flamewing_bite")
    {
        if (foe.getHitpointsPct()<0.55) val+=0.35;
        if (blow.Raw>=foe.getHitpoints() && blow.Hit>=0.60 && !foe.isTurnDone()) val+=0.64;
        if (AI.isHighValueBackliner(foe)) val+=0.24;
    }
    else if (sid == "actives.pale_wyvern_tail_sting")
        val += this.canPoison(foe) ? 0.66 : -0.45;
    else if (sid == "actives.pale_eagle_scratch")
        val += !prop.IsImmuneToBleeding && foe.getArmor(::Const.BodyPart.Body) < 60
            && blow.Raw >= ::Const.Combat.MinDamageToApplyBleeding ? 0.57 : -0.25;
    else if (sid == "actives.pale_bat_bite" && !prop.IsImmuneToBleeding && actor.getHitpointsPct() < 0.80)
        val += 0.65;
    return val;
};

// Include rider-independent attacks even when the rider can still use a weapon.
A.bestMountAttack <- function( actor, enemies, failed, reserve )
{
    local best = null, origin = actor.getTile();
    foreach (sid in ["actives.pale_mount_wyvern_spit", "actives.pale_mount_vulture_ember",
        "actives.pale_mount_bat_shriek", "actives.pale_mount_bone_dragon_breath"])
    {
        local skill = actor.getSkills().getSkillByID(sid);
        if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable()
            || M.getMountFatigueAvailable(actor) < reserve + skill.getMountFatigueCost() || F.getSkillBlock(skill) != null)
            continue;
        if (sid == "actives.pale_mount_bone_dragon_breath" && AI.PlanA.controls(actor))
        {
            local cone = AI.PlanA.boneBreath(actor, skill, enemies, failed);
            if (cone != null && (best == null || cone.Score > best.Score)) best = cone;
            continue;
        }
        foreach (foe in enemies)
        {
            local tile = foe.getTile(), d = origin.getDistanceTo(tile), key = "flyer_skill:" + sid + ":" + tile.ID;
            if (d < skill.getMinRange() || d > skill.getMaxRange() || (failed != null && key in failed)
                || !AI.isTileVisibleForAI(actor, tile) || !skill.isUsableOn(tile))
                continue;
            local score = ::Const.AI.Behavior.Score.Attack * this.innateValue(actor, skill, foe, false);
            if (score <= 0 || (best != null && score <= best.Score)) continue;
            best = {
                Mode = "flyer_skill", Key = key, Skill = skill, SkillID = sid,
                Target = foe, TargetID = foe.getID(), TargetTile = tile, StepTile = null, LandingTile = null,
                Plan = null, Score = score, Priority = "normal", PaidAP = skill.getActionPointCost()
            };
        }
    }
    return best;
};

// The war cry affects the center and six neighbors, including airborne allies.
A.cryWeight <- function( actor, ally, enemies )
{
    if (ally.getID() == actor.getID() || ally.getSkills().hasSkill("effects.orc_shaman_ere_we_go")
        || ally.getMoraleState() == ::Const.MoraleState.Fleeing || ally.getCurrentProperties().IsStunned)
        return 0.0;
    local distance = 99;
    foreach (foe in enemies)
        distance = ::Math.min(distance, ally.getTile().getDistanceTo(foe.getTile()));
    local value = ally.isArmedWithRangedWeapon() ? 0.30 : 1.0;
    if (F.isFlyer(ally) || M.isMounted(ally)) value += 0.45;
    if (!ally.isTurnDone()) value += 0.30;
    if (distance <= 4) value += 0.25;
    if (distance > 8) value *= 0.45;
    return value;
};

A.shamanOffense <- function( actor, skill, foe, skull )
{
    local skills = foe.getSkills(), hp = foe.getHitpoints(), active = !foe.isTurnDone() && !foe.getCurrentProperties().IsStunned;
    local value = AI.isHighValueBackliner(foe) ? 0.30 : 0.0;
    if (active) value += 0.15;
    if (skull)
    {
        local scale = skill.getID() == "actives.orc_shaman_skull_crack" ? skill.computeResolveScale(foe) : 0.75;
        local helmet = foe.getArmor(::Const.BodyPart.Head);
        local damage = ::Math.maxf(1.0, 35.0 * scale * (helmet == 0 ? 1.0 : 0.85) - helmet * 0.10);
        value += 0.60 + damage * 0.030;
        if (hp <= damage) value += 1.95;
        if (!foe.getCurrentProperties().IsImmuneToDaze && !skills.hasSkill("effects.dazed"))
            value += active ? 0.50 : 0.19;
        if (foe.getTile().getDistanceTo(actor.getTile()) == 1) value += 0.45;
    }
    else
    {
        local shot = AI.getBlow(actor, skill, foe);
        value += 0.50 + 1.55 * shot.Hit;
        if (active && !skills.hasSkill("effects.staggered")) value += 0.26 * shot.Hit;
        if (hp <= shot.Raw * 2) value += 0.70 * shot.Hit * shot.Hit;
        if (hp <= shot.Raw && skill.getID() == "actives.orc_shaman_totem_gaze")
        {
            local next = skill.findRayContinuationTarget(actor.getTile(), foe.getTile(), actor);
            if (AI.isEntityValid(next) && next.isAlliedWith(actor)) return 0.0;
            if (AI.isEntityValid(next) && AI.isTileVisibleForAI(actor, next.getTile())) value += 0.45 * shot.Hit;
        }
    }
    return foe.getMoraleState() == ::Const.MoraleState.Fleeing ? value * 0.35 : value;
};

// Stay in casting range behind the line. Never leave contact or spend the AP reserved for a spell.
A.shamanStep <- function( behavior, actor, enemies, failed, reserve )
{
    local origin = actor.getTile(), ap = actor.getActionPoints() - reserve;
    if (ap < 2 || actor.getCurrentProperties().IsRooted || actor.isEngagedInMelee() || enemies.len() == 0)
        return null;
    local allies = AI.collectAllies(actor);
    local quality = function( tile )
    {
        local closest = 99, guards = 0, pressure = 0;
        foreach (foe in enemies)
        {
            local d = tile.getDistanceTo(foe.getTile());
            closest = ::Math.min(closest, d);
            if (d <= 3 && !foe.isTurnDone()) ++pressure;
        }
        foreach (ally in allies)
            if (!F.isAirborne(ally) && tile.getDistanceTo(ally.getTile()) <= 2 && !ally.isArmedWithRangedWeapon()) ++guards;
        return -1.4 * ::Math.max(0, 5 - closest) - ::Math.max(0, closest - 6)
            - 0.5 * pressure + 0.36 * ::Math.min(2, guards) + 0.12 * (tile.Level - origin.Level);
    };
    local here = quality(origin), best = null, gain = 0.50;
    foreach (entry in AI.collectReachable(behavior, actor, 2, origin, ap, actor.getFatigueMax() - actor.getFatigue() - (reserve > 0 ? 20 : 0)))
    {
        local key = "move_only:shaman:" + entry.Tile.ID;
        if ((failed != null && key in failed) || !AI.isTileVisibleForAI(actor, entry.Tile)) continue;
        local improvement = quality(entry.Tile) - here - entry.AP * 0.08;
        if (improvement <= gain) continue;
        gain = improvement;
        best = {
            Mode = "move_only", Key = key, Skill = null, SkillID = "move_shaman_screen", Target = null,
            TargetID = -1, TargetTile = entry.Tile, StepTile = entry.Tile, LandingTile = entry.Tile, Plan = null,
            Score = ::Const.AI.Behavior.Score.Attack * 1.10, Priority = "normal", PaidAP = entry.AP
        };
    }
    return best;
};

// An equipped net can interrupt a charge or force a crash. Never spend it on an immune or pinned rider.
A.counterNet <- function( actor, enemies, failed )
{
    local skill = actor.getSkills().getSkillByID("actives.throw_net");
    if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable()
        || M.getSkillBlock(skill) != null || F.getSkillBlock(skill) != null)
        return null;
    if (AI.isUnderAutopilot(actor) && !::Autopilot.conf("nets") && !::Autopilot.conf("bgpAutoEquippedNet"))
        return null;
    local origin = actor.getTile(), best = null;
    foreach (foe in enemies)
    {
        local tile = foe.getTile(), dist = origin.getDistanceTo(tile), key = "counter_net:" + tile.ID;
        if (dist < skill.getMinRange() || dist > skill.getMaxRange() || (failed != null && key in failed)
            || !AI.isTileVisibleForAI(actor, tile) || M.getNetBlock(foe) != null || F.isGiantNetImmune(foe)
            || foe.getCurrentProperties().IsRooted || foe.getSkills().hasSkill("effects.net")
            || foe.getMoraleState() == ::Const.MoraleState.Fleeing || !skill.isUsableOn(tile)) continue;
        local air = F.isAirborne(foe);
        local ready = !foe.isTurnDone() && !foe.getCurrentProperties().IsStunned;
        if (!air && (!ready || !AI.isChargeCapable(foe) || M.getChargeBlock(foe) != null
            || foe.getActionPoints() < M.chargeCost(M.getState(foe), foe).AP)) continue;
        local hit = F.getNetHitchance(actor, foe, skill);
        if (hit < 20) continue;
        local value = air ? 1.95 : 1.28;
        if (ready) value += 0.37;
        if (air && F.getState(foe).MarkedTargetID != null) value += 0.35;
        if (air && this.isGoblinBatRider(actor)) value += 0.38;
        if (foe.getHitpoints() <= 16 && !air) continue;
        if (AI.PlanA.controls(actor)) value *= AI.PlanA.netFactor(actor, foe);
        if (value <= 0.0) continue;
        local score = ::Const.AI.Behavior.Score.Attack * value * hit * 0.01;
        if (best == null || score > best.Score)
            best = {
                Mode = "counter_net", Key = key, Skill = skill, SkillID = skill.getID(), Target = foe,
                TargetID = foe.getID(), TargetTile = tile, StepTile = null, LandingTile = null,
                Plan = null, Score = score, Priority = "normal", PaidAP = skill.getActionPointCost()
            };
    }
    return best;
};

// Raised actors can inherit the equipment without going through the original random loadout.
A.isSkyHunter <- function( actor )
{
    if (actor.getFlags().has("pale_sky_hunter_loadout")) return true;
    local name = actor.ClassName;
    return name == "goblin_sky_hunter" || name == "bgp_undead_goblin_sky_hunter" || name == "bgp_pet_goblin_sky_hunter";
};

A.isBatArcher <- function( actor )
{
    local name = actor.ClassName;
    return name == "goblin_bat_rider" || name == "bgp_undead_goblin_bat_rider" || name == "bgp_pet_goblin_bat_rider";
};

// Snapshot only visible threats. Night vision limits retaliation, not our knowledge of hidden units.
A.batExposure <- function( tile, threats )
{
    local risk = 0;
    foreach (t in threats)
    {
        local d = tile.getDistanceTo(t.Tile);
        if (d <= t.Net) risk += 44;
        if (t.Pursuit && d <= 3) risk += 12 * (4 - d);
        if (d <= t.ReturnFire) risk += 14;
    }
    return risk;
};

// Keep the next volley in range. Reserve hover fatigue and never leave formation to kite.
A.batExit <- function( behavior, actor, targets, threats, failed, room, reach )
{
    local origin = actor.getTile(), ap = actor.getActionPoints();
    if (threats.len() == 0 || ap < 2 || room < 3 || actor.getCurrentProperties().IsRooted
        || origin.hasZoneOfControlOtherThan(actor.getAlliedFactions()) || AI.isSquadHolding(actor)) return null;
    local here = this.batExposure(origin, threats), best = null, gain = 0;
    if (here == 0) return null;
    // The navigator checks the whole route before light cavalry receives its refund.
    foreach (entry in AI.collectReachable(behavior, actor, 3, origin, ap, room))
    {
        local tile = entry.Tile, key = "move_only:bat_evade:" + tile.ID;
        if ((failed != null && key in failed) || !F.canHoverAt(tile) || AI.getTileFireHazard(tile)
            || !AI.isTileVisibleForAI(actor, tile) || F.countSameLayerHostilesAtTile(actor, tile, true) > 0) continue;
        local cost = F.getFlyOverCost(actor, entry.Depth);
        if (cost.MountFatigue > room) continue;
        local improvement = here - this.batExposure(tile, threats) - 2 * entry.AP;
        if (improvement <= gain) continue;
        local inRange = false;
        foreach (foe in targets)
            if (tile.getDistanceTo(foe.getTile()) <= reach) { inRange = true; break; }
        if (!inRange) continue;
        gain = improvement;
        best = {
            Mode = "move_only", Key = key, Skill = null, SkillID = "move_bat_evade", Target = null,
            TargetID = -1, TargetTile = tile, StepTile = tile, LandingTile = tile, Plan = null,
            Score = ::Const.AI.Behavior.Score.Attack, Priority = "sky_hunt", PaidAP = entry.AP
        };
    }
    return best;
};

A.batVolley <- function( behavior, actor, role, enemies, failed, bow, room )
{
    local targets = [], threats = [], flying = F.isAirborne(actor);
    local vulnerable = flying && M.getNetBlock(actor) == null;
    foreach (foe in enemies)
    {
        if (!AI.isEntityValid(foe) || !AI.isTileVisibleForAI(actor, foe.getTile())
            || foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
        targets.push(foe);
        local props = foe.getCurrentProperties();
        if (!flying || props.IsStunned || !AI.actsBeforeNextTurn(foe, actor)) continue;
        local weapon = foe.getMainhandItem();
        local ranged = weapon != null && weapon.isItemType(::Const.Items.ItemType.RangedWeapon);
        local net = 0, pursuit = F.isAirborne(foe) && !props.IsRooted && !ranged;
        if (vulnerable)
            foreach (id in ["actives.throw_net", AI.SkillIDs.Web])
            {
                local sk = foe.getSkills().getSkillByID(id);
                if (sk != null && !sk.isHidden()) net = ::Math.max(net, sk.getMaxRange());
            }
        // Effective vision already accounts for night, headgear and night-vision immunity.
        local range = ranged ? ::Math.min(weapon.getRangeMax(), props.getVision()) : 0;
        if (net > 0 || pursuit || range > 0)
            threats.push({ Tile = foe.getTile(), Net = net, Pursuit = pursuit, ReturnFire = range });
    }
    if (targets.len() == 0) return null;
    local escape = this.batExit(behavior, actor, targets, threats, failed, room, bow.getRangeMax());
    local ap = actor.getActionPoints(), stamina = actor.getFatigueMax() - actor.getFatigue();
    local poison = actor.getSkills().hasSkill("racial.goblin_ambusher");
    local arrows = actor.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
    local best = null, bestValue = 0.0, bestAir = false;
    foreach (sk in actor.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
    {
        if (sk == null || sk.isGarbage() || !sk.isTargeted() || !sk.isAttack() || !sk.isRanged() || sk.isHidden()
            || !sk.isUsable() || !sk.isAffordable() || sk.getItem() == null || !::MSU.isEqual(sk.getItem(), bow)) continue;
        local cost = sk.getActionPointCost(), safe = escape == null || ap >= cost + escape.PaidAP;
        local pair = arrows != null && arrows.getAmmo() >= 2 && stamina >= 2 * sk.getFatigueCost()
            && ap >= 2 * cost + (escape == null ? 0 : escape.PaidAP);
        foreach (foe in targets)
        {
            local tile = foe.getTile(), air = F.isAirborne(foe), key = "bat_bow:" + sk.getID() + ":" + tile.ID;
            if ((failed != null && key in failed) || !sk.isUsableOn(tile)) continue;
            local blow = AI.getBlow(actor, sk, foe), props = foe.getCurrentProperties();
            local kill = blow.Raw >= foe.getHitpoints(), pending = !foe.isTurnDone() && !props.IsStunned;
            // Only gamble the exit on a credible finishing shot. Re-evaluate after each arrow.
            if (!safe && (!kill || blow.Hit < 0.65)) continue;
            local value = blow.Damage + (kill ? (pending ? 58.0 : 44.0) : 0.0);
            if (!kill && poison && !props.IsImmuneToPoison && !foe.getSkills().hasSkill("effects.goblin_poison"))
                value += (pending ? 22.0 : 9.0) * ::Math.minf(1.0, blow.Raw / 10.0);
            if (AI.isHighValueBackliner(foe)) value += 8.0;
            if (pending && foe.getSkills().hasSkill("actives.throw_net")) value += 9.0;
            value *= blow.Hit * (pair ? 1.55 : 1.0);
            if (value <= 0 || (bestAir && !air) || (air == bestAir && value <= bestValue)) continue;
            bestValue = value;
            bestAir = air;
            best = {
                Mode = role.IsMounted ? "archer_shot" : "flyer_skill", Key = key, Skill = sk, SkillID = sk.getID(),
                Target = foe, TargetID = foe.getID(), TargetTile = tile, StepTile = null, LandingTile = null,
                Plan = null, Score = value, Priority = "sky_hunt", PaidAP = cost
            };
        }
    }
    return best != null ? best : escape;
};

// Hunt visible flyers before considering a ground dive. Use the actual hand and bag contents.
A.skyHunt <- function( behavior, actor, role, enemies, failed, current )
{
    local specialist = this.isSkyHunter(actor);
    if (!specialist && !role.IsRanged && !actor.getSkills().hasSkill("actives.throw_net")) return null;
    local origin = actor.getTile(), items = actor.getItems(), ap = actor.getActionPoints();
    local main = items.getItemAtSlot(::Const.ItemSlot.Mainhand), off = items.getItemAtSlot(::Const.ItemSlot.Offhand);
    local flying = F.isAirborne(actor), reserve = flying ? F.getHoverFatigue(actor) : 0;
    local room = M.getMountFatigueAvailable(actor) - reserve;
    local air = [], prey = [];
    foreach (foe in enemies)
    {
        if (!AI.isEntityValid(foe) || !F.isAirborne(foe) || !AI.isTileVisibleForAI(actor, foe.getTile())
            || foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
        air.push(foe);
        if (M.getNetBlock(foe) == null && !F.isGiantNetImmune(foe) && !foe.getCurrentProperties().IsRooted
            && !foe.getSkills().hasSkill("effects.net")) prey.push(foe);
    }
    local net = this.counterNet(actor, prey, failed);
    if (net != null) return net;
    local planA = AI.PlanA.controls(actor);
    if (planA)
    {
        local step = AI.PlanA.netStep(behavior, actor, prey, failed);
        if (step != null) return step;
    }

    if (this.isBatArcher(actor) && main != null && main.isWeaponType(::Const.Items.WeaponType.Bow))
    {
        if (current != null && current.Mode == "wheel_about") return current;
        local volley = this.batVolley(behavior, actor, role, enemies, failed, main, room);
        if (volley != null) return volley;
    }

    local held = actor.getSkills().getSkillByID("actives.throw_net");
    local bagNet = null, pike = null;
    if (specialist && off == null && held == null)
        foreach (it in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (it == null || it == -1) continue;
            local id = it.getID();
            if (id == "tool.throwing_net" || id == "tool.reinforced_throwing_net") bagNet = it;
            if (id == "weapon.goblin_pike") pike = it;
        }
    local swap = function( item, cost )
    {
        local key = "swap_antiair:" + item.getInstanceID();
        if (failed != null && key in failed) return null;
        return {
            Mode = "swap_antiair", Key = key, Skill = null, SkillID = "swap_antiair", Target = null,
            TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = null, SwapItem = item,
            Plan = null, Score = ::Const.AI.Behavior.Score.Attack, Priority = "sky_hunt", PaidAP = cost
        };
    };
    // After throwing from a two-handed loadout, recover the original pike even if the sky is clear.
    if (main == null && pike != null && items.isActionAffordable([pike]))
        return swap(pike, items.getActionCost([pike]));
    if (air.len() == 0) return null;

    local active = held, swapAP = 0;
    if (bagNet != null && prey.len() > 0 && !AI.isUnderAutopilot(actor))
    {
        local pay = [bagNet];
        if (main != null && main.getBlockedSlotType() == ::Const.ItemSlot.Offhand)
        {
            if (main.getID() != "weapon.goblin_pike") return null;
            pay.push(main);
        }
        if (items.isActionAffordable(pay))
        {
            swapAP = items.getActionCost(pay);
            active = ::new("scripts/skills/actives/throw_net");
            active.setContainer(actor.getSkills());
            active.onAfterUpdate(actor.getCurrentProperties());
            // Angler modifies the equipped skill in its own onAfterUpdate. A detached probe misses it.
            if (actor.getSkills().hasSkill("perk.rf_angler") && active.getMaxRange() < 3) active.m.MaxRange = 3;
        }
    }
    local goal = null, range = 0, throwAP = 0;
    if (active != null && (held == null || (!held.isHidden() && held.isUsable()))
        && (!AI.isUnderAutopilot(actor) || ::Autopilot.conf("nets") || ::Autopilot.conf("bgpAutoEquippedNet")))
    {
        range = active.getMaxRange();
        // isUsableOn also checks AP. Apply the conditional discount to the detached probe only.
        if (held == null && bagNet != null)
        {
            local training = actor.getSkills().getSkillByID("perk.rf_offhand_training");
            if (training != null && !training.m.IsSpent && bagNet.getStaminaModifier() > training.m.StaminaModifierThreshold)
                active.m.ActionPointCost = 0;
        }
        throwAP = active.getActionPointCost() + swapAP;
        if (ap >= throwAP && actor.getFatigueMax() - actor.getFatigue() >= active.getFatigueCost() + (held == null ? 4 : 0))
        {
            foreach (foe in prey)
            {
                local tile = foe.getTile(), dist = origin.getDistanceTo(tile);
                if (failed != null && ("counter_net:" + tile.ID) in failed) continue;
                if (planA && AI.PlanA.airNetAim(actor, foe) < 20) continue;
                if (dist <= range && F.getNetHitchance(actor, foe) >= 20 && held == null && active.isUsableOn(tile)
                    && (!planA || AI.PlanA.netFactor(actor, foe) > 0.0))
                    return swap(bagNet, swapAP);
                if (dist > range && (goal == null || dist < origin.getDistanceTo(goal))) goal = tile;
            }
        }
    }
    local canMove = flying && room >= 3 && !actor.getCurrentProperties().IsRooted
        && !origin.hasZoneOfControlOtherThan(actor.getAlliedFactions()) && !AI.isSquadHolding(actor);
    // Do not dive on the frontline when a short step makes a throw possible this turn.
    if (goal != null && canMove && ap >= throwAP + 2 && (!planA || held == null))
    {
        local step = null, value = -999.0;
        foreach (entry in AI.collectReachable(behavior, actor, 3, origin, AI.getStrideAP(actor, ap - throwAP), room))
        {
            local tile = entry.Tile, d = tile.getDistanceTo(goal), key = "move_only:sky_net:" + tile.ID;
            if (d > range || d < active.getMinRange() || (failed != null && key in failed) || !F.canHoverAt(tile)
                || !AI.isTileVisibleForAI(actor, tile) || !active.isUsableOn(goal, tile)) continue;
            local cost = F.getFlyOverCost(actor, entry.Depth);
            if (ap < cost.AP + throwAP || room < cost.MountFatigue) continue;
            local v = -cost.AP - 0.25 * d - 3.0 * F.countSameLayerHostilesAtTile(actor, tile, true);
            if (v <= value) continue;
            value = v;
            step = {
                Mode = "move_only", Key = key, Skill = null, SkillID = "move_sky_net", Target = null,
                TargetID = -1, TargetTile = tile, StepTile = tile, LandingTile = tile, Plan = null,
                Score = ::Const.AI.Behavior.Score.Attack, Priority = "sky_hunt", PaidAP = cost.AP
            };
        }
        if (step != null) return step;
    }

    // Bow and two-hex pike attacks still work against giant, net-immune flyers.
    local best = null;
    if (main != null)
        foreach (sk in actor.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
        {
            if (sk == null || sk.isGarbage() || !sk.isTargeted() || !sk.isAttack() || sk.isHidden()
                || !sk.isUsable() || !sk.isAffordable() || sk.getItem() == null || !::MSU.isEqual(sk.getItem(), main)
                || sk.getID() == M.ChargeID || (!flying && !sk.isRanged())) continue;
            foreach (foe in air)
            {
                local tile = foe.getTile(), key = "sky_attack:" + sk.getID() + ":" + tile.ID;
                if ((failed != null && key in failed) || !sk.isUsableOn(tile)) continue;
                local blow = AI.getBlow(actor, sk, foe);
                local value = blow.Hit * (blow.Damage + (blow.Raw >= foe.getHitpoints() ? 24.0 : 0.0));
                if (ap >= 2 * sk.getActionPointCost() && actor.getFatigueMax() - actor.getFatigue() >= 2 * sk.getFatigueCost()) value *= 1.55;
                if (best == null || value > best.Score)
                    best = {
                        Mode = !role.IsMounted ? "flyer_skill" : (sk.isRanged() ? "archer_shot" : "strike"), Key = key, Skill = sk, SkillID = sk.getID(),
                        Target = foe, TargetID = foe.getID(), TargetTile = tile, StepTile = null, LandingTile = null,
                        Plan = null, Score = value, Priority = "sky_hunt", PaidAP = sk.getActionPointCost()
                    };
            }
        }
    if (best != null) return best;
    if (!flying)
    {
        if (!F.isFlyingRider(actor)) return null;
        local take = actor.getSkills().getSkillByID(F.TakeOffID);
        if (take != null && !F.hasWingInjury(actor) && !take.isHidden() && take.isUsable() && take.isAffordable()
            && room >= F.getTakeOffFatigue(actor) + 2 * F.getHoverFatigue(actor) && take.isUsableOn(origin)
            && (failed == null || !(("take_off:" + F.TakeOffID + ":" + origin.ID) in failed)))
            return {
                Mode = "take_off", Key = "take_off:" + F.TakeOffID + ":" + origin.ID, Skill = take, SkillID = F.TakeOffID,
                Target = null, TargetID = -1, TargetTile = origin, StepTile = null, LandingTile = origin,
                Plan = null, Score = ::Const.AI.Behavior.Score.Attack, Priority = "sky_hunt", PaidAP = take.getActionPointCost()
            };
        return null;
    }
    if (current != null && current.Target != null && F.isAirborne(current.Target) && !F.isGiantNetImmune(current.Target)
        && current.Mode != "wait" && current.Mode != "move_only") return current;
    if (!canMove) return null;
    local hunt = prey.len() > 0 && range > 0 ? prey : air;
    local reach = role.IsRanged && main != null ? main.getRangeMax() : ::Math.max(2, range);
    local far = [];
    foreach (foe in hunt)
        if (origin.getDistanceTo(foe.getTile()) > reach) far.push(foe);
    if (far.len() == 0) return null;
    if (planA && held != null && specialist)
    {
        local waitOpt = AI.PlanA.waitForAirPrey(actor, air, prey, failed);
        if (waitOpt != null)
        {
            local step = AI.PlanA.coverBeforeNet(behavior, actor, enemies, air, prey, held, failed);
            return step != null ? step : waitOpt;
        }
    }
    local approach = this.findBestAirborneApproach(behavior, actor, far, failed,
        { MustClose = false, IdealMin = 2, IdealMax = reach, ReserveMountFat = reserve });
    if (approach != null)
        foreach (foe in far)
            if (approach.TargetTile.getDistanceTo(foe.getTile()) >= 2
                && approach.TargetTile.getDistanceTo(foe.getTile()) < origin.getDistanceTo(foe.getTile())) return approach;
    return null;
};

// Compare distinct landing hexes only. Weigh nearby threats and support without simulating future turns.
A.raptorLanding <- function( actor, plans, forced )
{
    local gryphon = actor.getSkills().hasSkill("actives.pale_gryphon_claw");
    if (plans.len() < 2 || (!gryphon && !actor.getSkills().hasSkill(F.EagleMarkID))) return plans[0];
    local best = plans[0], high = -9999.0, seen = {};
    foreach (pl in plans)
    {
        local tile = pl.Landing;
        if (tile.ID in seen) continue;
        seen[tile.ID] <- true;
        local air = pl.ChargeMode == "air";
        local crowd = F.countSameLayerHostilesAtTile(actor, tile, air);
        local danger = pl.Hazard * 2.1 + ::Math.max(0, crowd - 1) * (gryphon ? 0.55 : 0.85);
        if (!air && AI.getTileFireHazard(tile)) danger += 2.0;
        local value = (pl.Brace ? pl.Braced.Total : pl.Ram.Total) * 0.030 + 0.18 * pl.PincerTier;
        if (!air) value += (tile.Level - pl.TargetTile.Level) * 0.20;
        for (local d = 0; d < 6; ++d)
        {
            if (!tile.hasNextTile(d)) continue;
            local n = tile.getNextTile(d);
            if (!n.IsOccupiedByActor || !AI.isTileVisibleForAI(actor, n)) continue;
            local u = n.getEntity();
            if (u.getID() == actor.getID() || F.isAirborne(u) != air) continue;
            if (u.isAlliedWith(actor)) value += 0.12;
            else if (!u.isTurnDone() && !u.getCurrentProperties().IsStunned) danger += 0.16;
        }
        value -= danger * (forced ? 0.7 : 1.0);
        if (value > high) { high = value; best = pl; }
    }
    return best;
};

// Prefer marks that an ally can exploit before the eagle has to come down.
A.markSupport <- function( actor, foe )
{
    local support = 0.0, tile = foe.getTile();
    foreach (ally in AI.collectAllies(actor))
    {
        if (ally.isTurnDone() || ally.getCurrentProperties().IsStunned || ally.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
        local d = ally.getTile().getDistanceTo(tile);
        if (d > 10) continue;
        local useful = 0.0;
        foreach (sk in ally.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
        {
            if (sk == null || sk.isGarbage()) continue;
            local net = sk.getID() == "actives.throw_net" || sk.getID() == AI.SkillIDs.Web;
            if (!net && (!sk.isTargeted() || !sk.isAttack() || !sk.isRanged())) continue;
            if (net && (!F.isAirborne(foe) || M.getNetBlock(foe) != null || foe.getCurrentProperties().IsRooted)) continue;
            if (d < sk.getMinRange() || d > sk.getMaxRange() || sk.isHidden() || !sk.isUsable() || !sk.isAffordable()) continue;
            if (!AI.isTileVisibleForAI(ally, tile) || !sk.isUsableOn(tile)) continue;
            useful = ::Math.maxf(useful, net ? 0.85 : 0.53);
        }
        support += useful;
        if (support >= 1.4) return 1.4;
    }
    return support;
};

// Empty aim points burn ground units. Occupied aim points select their own layer.
A.flameCone <- function( actor, skill, origin, center )
{
    local air = center.IsOccupiedByActor && F.isAirborne(center.getEntity());
    local value = 0.0;
    foreach (tile in skill.getAffectedTiles(origin, center))
    {
        if (!tile.IsOccupiedByActor) continue;
        local u = AI.unwrap(tile.getEntity());
        if (!AI.isEntityValid(u) || u.getID() == actor.getID() || F.isAirborne(u) != air) continue;
        if (!u.isAlliedWith(actor) && !AI.isTileVisibleForAI(actor,tile)) continue;
        if (::Elemental.enabled())
        {
            local preview=::Elemental.preview(actor,u,skill,0,0,u.getArmor(::Const.BodyPart.Body),62);
            local hit=::Math.max(5,::Math.min(95,skill.getHitchance(u)))*0.01;
            local points=::Elemental.previewValue(preview,u)*hit;
            if (!air && !AI.getTileFireHazard(tile)) points+=S.FireAI.groundValue(u);
            if (points<=0) continue;
            if (u.isAlliedWith(actor)) return 0.0;
            local danger=!u.getCurrentProperties().IsStunned && u.getMoraleState()!=::Const.MoraleState.Fleeing;
            local ready=danger && !u.isTurnDone();
            // A lethal hit denies the whole next action. Do not count overkill as lost value twice.
            if (preview.HP>=u.getHitpoints())
                points+=hit*(::Math.maxf(0.0,::Math.minf(60.0,preview.HP)-u.getHitpoints())+(ready?30:19));
            value+=points/27.0*(danger?1.0:0.62);
            if (ready) value+=0.16;
            if (danger && AI.isHighValueBackliner(u)) value+=0.21;
            continue;
        }
        if (u.isAlliedWith(actor)) return 0.0;
        if (u.getCurrentProperties().IsImmuneToFire) continue;
        local actionable=!u.getCurrentProperties().IsStunned && u.getMoraleState()!=::Const.MoraleState.Fleeing;
        value += actionable?1.0:0.52;
        if (actionable && !u.isTurnDone()) value+=0.16;
        if (actionable && AI.isHighValueBackliner(u)) value+=0.14;
        if (u.getHitpoints() <= 35) value += 0.32;
        if (!air && !AI.getTileFireHazard(tile)) value += u.getCurrentProperties().IsRooted ? 0.30 : 0.10;
    }
    return value;
};

A.flamewingBreath <- function( behavior, actor, skill, enemies, failed )
{
    local origin = actor.getTile(), best = null, maxR = skill.getMaxRange();
    local centers = {}, ap = actor.getActionPoints() - skill.getActionPointCost();
    foreach (foe in enemies)
    {
        local tile = foe.getTile();
        if (origin.getDistanceTo(tile) > maxR + 3 || !AI.isTileVisibleForAI(actor, tile)) continue;
        centers[tile.ID] <- tile;
        if (F.isAirborne(foe)) continue;
        for (local d = 0; d < 6; ++d)
        {
            if (!tile.hasNextTile(d)) continue;
            local n = tile.getNextTile(d);
            if (n.IsEmpty && AI.isTileVisibleForAI(actor, n)) centers[n.ID] <- n;
        }
    }
    local options = [{ Tile = origin, AP = 0 }];
    if (centers.len() > 0 && ap >= 2 && !actor.getCurrentProperties().IsRooted && !origin.hasZoneOfControlOtherThan(actor.getAlliedFactions()))
        options.extend(AI.collectReachable(behavior, actor, 2, origin, ap, actor.getFatigueMax() - actor.getFatigue() - skill.getFatigueCost()));
    foreach (step in options)
    {
        local from = step.Tile, moving = step.AP > 0;
        if (moving && (!F.canHoverAt(from) || !AI.isTileVisibleForAI(actor, from))) continue;
        local pressure=moving?F.countSameLayerHostilesAtTile(actor,from,true):0;
        if (moving && pressure>=2) continue;
        foreach (center in centers)
        {
            local dist = from.getDistanceTo(center);
            if (dist < skill.getMinRange() || dist > maxR || (center.IsOccupiedByActor && center.getEntity().isAlliedWith(actor))) continue;
            local key = moving ? "move_only:flamewing:" + from.ID : "flyer_skill:" + skill.getID() + ":" + center.ID;
            if (failed != null && key in failed) continue;
            local value = this.flameCone(actor, skill, from, center);
            if (value <= 0.0 || !skill.isUsableOn(center, from)) continue;
            // Move only for a new shot or an extra victim. Re-evaluate the cone on arrival.
            local score = ::Const.AI.Behavior.Score.Attack * (1.60 + 1.08 * value - step.AP * 0.17 - pressure * 0.52);
            if (best != null && score <= best.Score) continue;
            local target = !moving && center.IsOccupiedByActor ? center.getEntity() : null;
            best = {
                Mode = moving ? "move_only" : "flyer_skill", Key = key, Skill = moving ? null : skill,
                SkillID = moving ? "move_flamewing" : skill.getID(), Target = target, TargetID = target == null ? -1 : target.getID(),
                TargetTile = moving ? from : center, StepTile = moving ? from : null, LandingTile = moving ? from : null,
                Plan = null, Score = score, Priority = "normal", PaidAP = moving ? step.AP : skill.getActionPointCost()
            };
        }
    }
    return best;
};
