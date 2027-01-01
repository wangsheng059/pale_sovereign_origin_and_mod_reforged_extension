// Player-only tactical estimates for the heuristic dispatcher. All reusable
// data lives in the current actor evaluation, never across a move or a shot.
local S = ::PaleSovereign, M = S.Mounts, F = S.Flight, AI = M.AI;
local P = {};
AI.PlanA <- P;

P.controls <- function( actor )
{
    if (!AI.HasPlanA || actor == null) return false;
    local cache = AI.cacheFor(actor);
    if (cache != null && "PlayerTactics" in cache) return cache.PlayerTactics;
    local fac = actor.getFaction();
    local active = (fac == ::Const.Faction.PlayerAnimals
        || (fac == ::Const.Faction.Player && AI.isUnderAutopilot(actor) && ::Autopilot.conf("bgpSmartFrontline")))
        && !F.isSoloFlyer(actor);
    if (cache != null) cache.PlayerTactics <- active;
    return active;
};

// Ordinary Autopilot walkers let their regular behavior compare weapon
// attacks. Only estimate those attacks here if a mounted-module choice
// actually needs that comparison. Pets still use the separate strike planner.
P.needsBaseline <- function( actor, role )
{
    if (role.IsMounted || role.IsLichKing || !AI.isUnderAutopilot(actor)) return true;
    if (!role.IsWalker || role.IsCavalry) return false;
    foreach (sk in actor.getSkills().m.Skills)
    {
        if (sk == null || sk.isGarbage() || !sk.isActive()) continue;
        local id = sk.getID();
        if (id != M.SlayID && id != "actives.spearwall" && !(id in AI.PullSkillIDs)) continue;
        if (!sk.isHidden() && sk.isUsable() && sk.isAffordable()) return true;
    }
    return false;
};

P.isFire <- function( tile )
{
    if (tile == null || tile.Properties == null || tile.Properties.Effect == null) return false;
    return S.groundEffectKind(tile.Properties.Effect) == "fire" || AI.getTileFireHazard(tile);
};

// Uncapped accuracy before the distance penalty. Keep prospective tiles
// consistent with Flight.getNetHitchance and its talon trophy bonus.
P.airNetAim <- function( actor, target )
{
    local props = actor.getCurrentProperties(), skills = actor.getSkills();
    local aim = ::Math.round(props.RangedSkill * props.RangedSkillMult) - target.getCurrentProperties().getRangedDefense();
    if (skills.hasSkill("accessory.gryphon_talon_trophy") || skills.hasSkill("effects.gryphon_talon_trophy")) aim += 5;
    return aim;
};

// Only exposed, usable tools count. In particular, never inspect an opponent's bag.
P.netters <- function( actor )
{
    return AI.memo(actor, "pa.netters", function()
    {
        local result = [], cache = AI.cacheFor(actor);
        if (cache == null || M.getNetBlock(actor) != null || F.isGiantNetImmune(actor)
            || actor.getCurrentProperties().IsRooted) return result;
        foreach (foe in cache.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || !AI.actsBeforeNextTurn(foe, actor)
                || foe.getCurrentProperties().IsStunned || !AI.isTileVisibleForAI(actor, foe.getTile())) continue;
            local nextRound = foe.isTurnDone();
            local skills = foe.getSkills(), best = null, reach = 0;
            foreach (id in ["actives.throw_net", AI.SkillIDs.Web, "actives.pale_giant_spider_web"])
            {
                local sk = skills.getSkillByID(id);
                if (sk == null || sk.isGarbage() || sk.isHidden() || !sk.isUsable()
                    || F.getSkillBlock(sk) != null || M.getSkillBlock(sk) != null) continue;
                // A faster rider may still hold a net after spending the turn
                // moving. Do not project cooldowns, bag items or a second step.
                if (nextRound)
                {
                    if (id != "actives.throw_net" || sk.getActionPointCost() > foe.getActionPointsMax()
                        || sk.getFatigueCost() > foe.getFatigueMax() - ::Math.max(0, foe.getFatigue() - AI.getRecovery(foe))) continue;
                }
                else if (!sk.isAffordable()) continue;
                local range = sk.getMaxRange();
                if (range > reach) { reach = range; best = sk; }
            }
            if (best == null) continue;
            local cp = foe.getCurrentProperties();
            local advance = !nextRound && !cp.IsRooted && !foe.getTile().hasZoneOfControlOtherThan(foe.getAlliedFactions())
                && foe.getActionPoints() - best.getActionPointCost() >= 2;
            local rating = P.airNetAim(foe, actor);
            result.push({ Tile = foe.getTile(), Min = best.getMinRange(), Range = reach, Step = advance, Aim = rating, Weight = nextRound ? 0.65 : 1.0 });
        }
        return result;
    });
};

P.netRisk <- function( actor, tile, aloft )
{
    local danger = 0.0;
    foreach (n in this.netters(actor))
    {
        local d = tile.getDistanceTo(n.Tile);
        if (d < n.Min || d > n.Range + (n.Step ? 1 : 0)) continue;
        local direct = d <= n.Range;
        local hit = aloft ? ::Math.max(5, ::Math.min(95, n.Aim - 10 * (::Math.min(d, n.Range) - 1))) * 0.01 : 1.0;
        danger += n.Weight * hit * (direct ? 1.0 : 0.26);
    }
    return ::Math.minf(1.65, danger);
};

// Once the hunter has sidestepped, it may still reserve the return hex
// for a net after the enemy advances. Never assume two refunded steps.
P.canReturnForNet <- function( actor, foe, net, preview )
{
    local state = M.getState(actor);
    if (state == null || !state.Riding || !F.isFlyingRider(actor) || F.hasWingInjury(actor)) return false;
    local turn = state.Turn, here = actor.getTile(), dest = preview != null ? preview.Tile : here;
    local back = preview != null ? here : turn.StartTile;
    if (turn.Steps.len() != (preview != null ? 0 : 1) || back == null || back.getDistanceTo(dest) != 1
        || back.getDistanceTo(foe.getTile()) + 1 != dest.getDistanceTo(foe.getTile())) return false;
    if (preview == null && (!back.IsEmpty || !AI.isTileVisibleForAI(actor,back) || !F.canHoverAt(back)
        || back.hasZoneOfControlOtherThan(actor.getAlliedFactions()) || AI.getTileFireHazard(back)
        || F.countSameLayerHostilesAtTile(actor,back,true) > 0)) return false;
    local spare = actor.getActionPoints() - net.getActionPointCost();
    if (preview != null) spare -= preview.AP - AI.getExpectedLightRefund(actor,state,1,preview.AP);
    local cost = AI.computeStepAP(dest,back,actor.getActionPointCosts(),actor.getLevelActionPointCost(),actor);
    local flight = F.getFlyOverCost(actor,preview != null ? 2 : 1);
    return cost > 0 && spare >= cost
        && M.getMountFatigueAvailable(actor) >= flight.MountFatigue + F.getHoverFatigue(actor);
};

// A light hunter should not spend the AP for its net flying into a
// lance. Wait once for an advancing fighter if the current hex is safe.
P.waitForAirPrey <- function( actor, air, prey, failed, preview = null )
{
    if (::BGP.Autopilot.Frontline.losesWaitWindow(actor)) return null;
    if (!F.isAirborne(actor) || prey.len() == 0 || !F.AI.isSkyHunter(actor)
        || actor.getCurrentProperties().IsRooted || actor.isWaitActionSpent()
        || !::Tactical.TurnSequenceBar.canEntityWait(actor)) return null;
    local sk = actor.getSkills().getSkillByID("actives.throw_net");
    if (sk == null || sk.isHidden() || !sk.isUsable() || !sk.isAffordable()
        || M.getSkillBlock(sk) != null || F.getSkillBlock(sk) != null) return null;
    if (AI.isUnderAutopilot(actor) && !::Autopilot.conf("nets") && !::Autopilot.conf("bgpAutoEquippedNet")) return null;
    local here = preview != null ? preview.Tile : actor.getTile(), key = "wait:" + ::Time.getRound();
    if ((failed != null && key in failed) || this.netRisk(actor, here, true) >= 0.25
        || F.countSameLayerHostilesAtTile(actor, here, true) > 0) return null;
    foreach (other in air)
    {
        if (other.isTurnDone() || !F.AI.canFlyerThreatenTile(other, here, false, true)) continue;
        // The broad reach estimate includes a hypothetical setup move. Check
        // whether an immediate charge really has a route to this occupied hex.
        // An empty preview tile cannot prove the lack of a charge corridor.
        if (preview != null || !M.isMounted(other) || M.planCharge(other, here, other.getTile()).len() > 0) return null;
    }
    foreach (foe in prey)
    {
        if (foe.isTurnDone() || foe.getCurrentProperties().IsStunned
            || foe.getActionPoints() < 2 || this.airNetAim(actor, foe) < 28) continue;
        local dist = here.getDistanceTo(foe.getTile());
        // Let a short-ranged thrower close the gap, but never wait in its current range.
        if (foe.isArmedWithRangedWeapon())
        {
            local w=foe.getMainhandItem();
            if (w==null || !w.isWeaponType(::Const.Items.WeaponType.Throwing) || dist<=w.getRangeMax()+1) continue;
        }
        if (dist <= sk.getMaxRange() || dist > sk.getMaxRange() + 6
            || foe.getCurrentProperties().IsRooted || foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
        // A light rider can refund the first two airborne steps. Use the
        // live quote, including prior movement, and reserve its hover cost.
        local gap = dist - sk.getMaxRange();
        local cost = F.getFlyOverCost(foe, gap);
        if (cost.AP > foe.getActionPoints())
        {
            if (gap < 2 || cost.AP > foe.getActionPoints() + 2 || !this.canReturnForNet(actor,foe,sk,preview)) continue;
            cost = F.getFlyOverCost(foe,gap - 1);
            if (cost.AP > foe.getActionPoints()) continue;
        }
        if (F.isFlyingRider(foe)) {
            if (cost.MountFatigue + F.getHoverFatigue(foe) > M.getMountFatigueAvailable(foe)) continue;
        } else if (cost.RiderFatigue + F.getHoverFatigue(foe) > foe.getFatigueMax() - foe.getFatigue()) continue;
        return {
            Mode = "wait", Key = key, Skill = null, SkillID = "wait_for_net", Target = null, TargetID = -1,
            TargetTile = here, StepTile = null, LandingTile = null, Plan = null, PaidAP = 0,
            Score = 1.22 * ::Const.AI.Behavior.Score.Attack, Priority = "sky_hunt"
        };
    }
    return null;
};

// A shaman can hit twice and stagger the hunter before its next activation.
// Only replace a real net wait with a legal one-step exit that preserves it.
P.coverBeforeNet <- function( behavior, actor, enemies, air, prey, net, failed )
{
    local origin = actor.getTile(), threats = [], exposed = false;
    foreach (e in enemies)
    {
        if (!AI.isEntityValid(e) || e.isAlliedWith(actor) || !AI.mayTrackCurrentOpponent(actor,e)
            || e.isTurnDone() || e.getCurrentProperties().IsStunned || e.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
        local shot = e.getSkills().getSkillByID("actives.orc_shaman_totem_gaze");
        if (shot == null || shot.isHidden() || !shot.isAffordable() || !shot.isUsable()) continue;
        local pos = e.getTile(), reach = shot.getMaxRange(), dist = pos.getDistanceTo(origin);
        if (dist > reach + 1) continue;
        if (dist <= reach && dist >= shot.getMinRange() && shot.isUsableOn(origin, pos)) exposed = true;
        threats.push({ Tile = pos, Range = reach });
    }
    if (!exposed || origin.hasZoneOfControlOtherThan(actor.getAlliedFactions())) return null;
    local spare = actor.getActionPoints() - net.getActionPointCost();
    local room = M.getMountFatigueAvailable(actor) - F.getHoverFatigue(actor);
    if (spare < 1 || room < 3) return null;
    local best = null, risk = this.netRisk(actor, origin, true);
    foreach (entry in AI.collectReachable(behavior, actor, 1, origin, spare, room))
    {
        local dest = entry.Tile, key = "move_only:net_cover:" + dest.ID;
        if ((failed != null && key in failed) || !AI.isTileVisibleForAI(actor, dest)
            || !F.canHoverAt(dest) || AI.getTileFireHazard(dest) || this.netRisk(actor,dest,true) > risk) continue;
        local clear = true;
        foreach (t in threats)
            if (t.Tile.getDistanceTo(dest) <= t.Range) { clear = false; break; }
        if (!clear || this.waitForAirPrey(actor,air,prey,failed,entry) == null) continue;
        if (best != null && best.PaidAP <= entry.AP) continue;
        best = { Mode = "move_only", Key = key, Skill = null, SkillID = "move_net_cover", Target = null,
            TargetID = -1, TargetTile = dest, StepTile = dest, LandingTile = dest, Plan = null,
            Score = ::Const.AI.Behavior.Score.Attack, Priority = "sky_hunt", PaidAP = entry.AP };
    }
    return best;
};

// Reading a future hex as an empty ground target would miss a takeoff-locked
// opponent that may still charge in the air. With the layer fixed, this
// reach estimate depends only on distance during the current evaluation.
P.airChargeRisk <- function( actor, dest )
{
    local cache = AI.cacheFor(actor);
    if (cache == null) return 0.0;
    local fighters = AI.memo(actor, "pa.fighters", function()
    {
        local list = [];
        foreach (foe in cache.Enemies)
        {
            if (foe.isTurnDone() || !F.isAirborne(foe) || !AI.isTileVisibleForAI(actor, foe.getTile())
                || foe.getActionPoints() < 4 || foe.getCurrentProperties().IsStunned || foe.getCurrentProperties().IsRooted
                || foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local state = M.getState(foe);
            local reach = state != null && state.Riding && state.Family.Charge != null
                ? M.chargeRange(state, foe) : (F.isSoloFlyer(foe) ? F.getBeastChargeRange(foe) : 0);
            if (reach > 0)
                list.push({ Actor = foe, Tile = foe.getTile(), Reach = {}, Heavy = F.getSizeValue(foe) >= 9, Direct = reach + 1 });
        }
        return list;
    });
    local danger = 0.0;
    foreach (f in fighters)
    {
        local d = f.Tile.getDistanceTo(dest);
        if (d < 2 || d > 10) continue;
        if (!(d in f.Reach)) f.Reach[d] <- F.AI.canFlyerThreatenTile(f.Actor, dest, false, true);
        if (f.Reach[d]) danger += (f.Heavy ? 1.30 : 1.0) * (d <= f.Direct ? 1.0 : 0.42);
    }
    return ::Math.minf(1.85, danger);
};

P.routePenalty <- function( actor, dest, moveFat, moveAP, canThrow = false )
{
    local risk = this.netRisk(actor, dest, true);
    local flight = AI.memo(actor, "pa.flight", function()
    {
        local loss = F.calcFullFallDamage(actor) * 0.5;
        local fragile = actor.getHitpoints() <= loss || M.getState(actor).Record.Dur <= loss;
        return { Reserve = M.getMountFatigueAvailable(actor), Hover = F.getHoverFatigue(actor),
            Price = fragile ? 1.58 : 1.02, Fragile = fragile || actor.getHitpoints() <= 70
                || actor.getHitpointsPct() < 0.50 || actor.isArmedWithRangedWeapon() };
    });
    local spare = flight.Reserve - moveFat, hover = flight.Hover;
    local penalty = risk * flight.Price;
    if (flight.Fragile)
    {
        local exposure = this.airChargeRisk(actor, dest);
        local current = AI.memo(actor, "pa.currentExposure", @() P.airChargeRisk(actor, actor.getTile()));
        if (exposure > current)
        {
            // Price the loss of the reply. A bow that still has a shot
            // after moving can approach outside the direct net radius.
            local left = actor.getActionPoints() - moveAP;
            local factor = canThrow ? 0.28 : (left < 4 ? 3.65 : 1.55);
            if (!canThrow && left >= 2 && actor.isArmedWithRangedWeapon())
            {
                local shots = AI.memo(actor, "pa.replyShots", function()
                {
                    local result = [];
                    foreach (sk in actor.getSkills().m.Skills)
                        if (sk != null && !sk.isGarbage() && sk.isActive() && sk.isRanged() && sk.isAttack()
                            && sk.isTargeted() && !sk.isHidden() && sk.isUsable() && sk.isAffordable()
                            && M.getSkillBlock(sk) == null && F.getSkillBlock(sk) == null) result.push(sk);
                    return result;
                });
                local cache = AI.cacheFor(actor);
                foreach (sk in shots)
                {
                    if (sk.getActionPointCost() > left) continue;
                    local possible = false;
                    foreach (target in cache.Enemies)
                    {
                        local tile = target.getTile();
                        if (!AI.isTileVisibleForAI(actor, tile) || !sk.isUsableOn(tile, dest)) continue;
                        possible = true;
                        break;
                    }
                    if (possible) { factor = 1.12; break; }
                }
            }
            penalty += (exposure - current) * factor;
        }
        else if (exposure < current) penalty -= (current - exposure) * 0.35;
    }
    if (this.isFire(dest))
        penalty += spare < hover || risk > 0.15 ? 2.5 : (spare < 2 * hover ? 0.65 : 0.08);
    if (spare < hover && actor.getActionPoints() - moveAP < 2) penalty += 1.55;
    else if (spare < hover + 3) penalty += 0.28;
    return penalty;
};

P.readyCharge <- function( foe, tile )
{
    return !foe.isTurnDone() && !foe.getCurrentProperties().IsStunned && !foe.getCurrentProperties().IsRooted
        && foe.getMoraleState() != ::Const.MoraleState.Fleeing && AI.canRiderChargeTile(foe, tile, false);
};

// A dive can pass a ground screen. Engaging the attacker on its own
// layer can stop that dive, while a second ground charge leaves it free.
P.coverThreat <- function( actor, foe )
{
    local cache = AI.cacheFor(actor);
    if (cache == null) return 0.0;
    return AI.memo(actor, "pa.cover:" + foe.getID(), function()
    {
        local air = F.isAirborne(foe);
        if ((!air && !M.isMounted(foe)) || foe.getCurrentProperties().IsStunned
            || foe.getCurrentProperties().IsRooted || foe.getMoraleState() == ::Const.MoraleState.Fleeing
            || !AI.isTileVisibleForAI(actor, foe.getTile()) || !AI.actsBeforeNextTurn(foe, actor)) return 0.0;
        local nextRound = foe.isTurnDone();
        local urgency = 0.0;
        foreach (entry in cache.Allies)
        {
            local ally = entry.Actor;
            if (ally.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local weak = ally.getHitpointsPct() <= 0.45;
            if (!entry.Ranged && !weak && !M.isMentor(ally)) continue;
            local dist = foe.getTile().getDistanceTo(entry.Tile);
            if (dist > 10) continue;
            if (dist == 1 && F.sameLayer(foe, ally))
            {
                if (nextRound || foe.getActionPoints() >= 3)
                    urgency = ::Math.maxf(urgency, weak ? 0.95 : 0.70);
                continue;
            }
            if (!AI.canRiderChargeTile(foe, entry.Tile, nextRound)) continue;
            if (!air && ::BGP.Autopilot.Frontline.countScreenBlockersBetween(entry.Tile, ally, foe.getTile()).Blockers > 0)
                continue;
            urgency = ::Math.maxf(urgency, weak ? 1.20 : 1.0);
            if (urgency >= 1.20) break;
        }
        return nextRound ? urgency * 0.55 : urgency;
    });
};

// Ask who can reply before this rider acts again. The shared pressure
// score already covers bracing, adjacent count, nets and polearm reach.
P.exposedLanding <- function(actor, target, dest, air)
{
    local cache=AI.cacheFor(actor);
    if (cache==null || dest==null || !AI.isTileVisibleForAI(actor,dest)) return 0.0;
    return AI.memo(actor,"pa.reply:"+dest.ID+":"+target.getID()+":"+air,function()
    {
        local danger=0.0, cover=0, pressure=0, shooters=0;
        local f=::BGP.Autopilot.Frontline;
        foreach (entry in cache.Allies)
        {
            local friend=entry.Actor;
            if (entry.Ranged || F.isAirborne(friend)!=air || friend.getCurrentProperties().IsStunned
                || friend.getMoraleState()==::Const.MoraleState.Fleeing || entry.Tile.getDistanceTo(dest)>2) continue;
            ++cover;
            if (cover>=2) break;
        }
        // Only scale back a healthy rider's aggression when it is isolated.
        local far=actor.getTile().getDistanceTo(dest)>=4;
        local weak=actor.getHitpointsPct()<0.55 || actor.getHitpoints()+actor.getArmor(::Const.BodyPart.Body)*0.3<105;
        local exposed=weak || cover==0 && far;
        // Count the struck opponent as a possible reply when it has the
        // resources for a counterattack. Tying down a shooter is different.
        if (!target.getCurrentProperties().IsStunned && target.getMoraleState()!=::Const.MoraleState.Fleeing
            && F.isAirborne(target)==air && AI.actsBeforeNextTurn(target,actor))
        {
            local melee=M.getMainhandMelee(target);
            local points=target.isTurnDone()?target.getActionPointsMax():target.getActionPoints();
            local heavy=melee!=null && melee.isItemType(::Const.Items.ItemType.TwoHanded);
            if ((melee!=null || !target.isArmedWithRangedWeapon()) && points>=(heavy?5:4))
            {
                local two=!heavy && points>=8;
                danger+=(two?0.82:(heavy?0.54:0.30))*(target.isTurnDone()?0.60:1.0)*(exposed?1.0:0.15);
                if (two && exposed) ++pressure;
            }
        }
        foreach (e in cache.Enemies)
        {
            if (!AI.isEntityValid(e) || e.getID()==target.getID() || e.getMoraleState()==::Const.MoraleState.Fleeing
                || e.getCurrentProperties().IsStunned || !AI.isTileVisibleForAI(actor,e.getTile())) continue;
            local distance=e.getTile().getDistanceTo(dest);
            if (distance>8 || !AI.actsBeforeNextTurn(e,actor)) continue;
            local soon=e.isTurnDone(), factor=soon?0.62:1.0;
            local threat=0.0, flying=F.isAirborne(e), weapon=M.getMainhandMelee(e);
            if (exposed && distance>=2 && shooters<2 && e.isArmedWithRangedWeapon() && (soon || e.getActionPoints()>=3)
                && f.canEnemyShooterThreatenTile(e,dest) && (air || !f.hasRangedCoverAt(dest,actor,[e])))
            {
                ++shooters;
                threat=distance<=5?0.53:0.32;
            }
            if (distance>=2 && flying && F.AI.canFlyerThreatenTile(e,dest,soon,air)) threat=0.72;
            else if (!air && distance>=3 && M.isMounted(e) && !flying && P.beforeReposition(e,dest,actor))
            {
                if (::BGP.Autopilot.Frontline.countScreenBlockersBetween(dest,actor,e.getTile()).Blockers==0)
                    threat=0.62;
            }
            else if (!air && !flying && distance>=2 && distance<=3 && ::BGP.Autopilot.Frontline.readyFrontierRush(e,dest))
                threat=0.60;
            if (distance<=2 && flying==air && (air || ::Math.abs(e.getTile().Level-dest.Level)<=1))
            {
                local ap=soon?e.getActionPointsMax():e.getActionPoints();
                if (weapon==null && distance==1 && ap>=4 && !e.isArmedWithRangedWeapon())
                    threat=::Math.maxf(threat,e.getHitpointsMax()>=300?0.58:0.30);
                else if (weapon!=null)
                {
                    local heavy=weapon.isItemType(::Const.Items.ItemType.TwoHanded);
                    local step=distance>weapon.getRangeMax();
                    if ((!step || !e.isEngagedInMelee() && !e.getCurrentProperties().IsRooted) && ap>=(heavy?5:4)+(step?2:0))
                        threat=::Math.maxf(threat,(heavy?0.62:0.42)*(step?0.64:1.0));
                }
            }
            if (threat>0.0)
            {
                danger+=threat*factor;
                if (!soon) ++pressure;
            }
            if (danger>=2.6) break;
        }
        if (!cover && pressure>=2) danger+=0.52;
        if (weak && !cover && pressure>0 && far) danger+=0.35;
        return ::Math.minf(3.40,danger)*(1.0-0.27*cover);
    });
};

// Compare the landing with the position the rider would actually keep.
// Failing to move can give an approaching lance a free first strike.
P.holdExposure <- function(actor)
{
    local cache=AI.cacheFor(actor);
    if (cache==null) return 0.0;
    return AI.memo(actor,"pa.holdExposure",function()
    {
        local here=actor.getTile(), air=F.isAirborne(actor), risk=0.0;
        foreach (e in cache.Enemies)
        {
            if (!AI.isEntityValid(e) || !e.isAttackable() || e.isAlliedWith(actor)
                || !AI.isTileVisibleForAI(actor,e.getTile()) || e.isTurnDone()
                || e.getCurrentProperties().IsStunned || e.getMoraleState()==::Const.MoraleState.Fleeing) continue;
            local d=here.getDistanceTo(e.getTile());
            if (d>8) continue;
            if (M.isMounted(e) && P.readyCharge(e,here) && d<=M.chargeRange(M.getState(e),e)+1)
            {
                foreach (plan in M.planCharge(e,here))
                {
                    if (plan.Brace || plan.Hazard>0) continue;
                    local seen=true;
                    foreach (step in plan.Path) if (!step.IsVisibleForPlayer) {seen=false;break;}
                    if (!seen) continue;
                    risk+=::Math.minf(1.45,0.65+plan.Ram.Total*0.014);
                    break;
                }
            }
            else if (!air && d<=3 && ::BGP.Autopilot.Frontline.readyFrontierRush(e,here)) risk+=0.64;
            else if (d>=2 && e.isArmedWithRangedWeapon() && e.getActionPoints()>=4
                && ::BGP.Autopilot.Frontline.canEnemyShooterThreatenTile(e,here)
                && (air || !::BGP.Autopilot.Frontline.hasRangedCoverAt(here,actor,[e])))
                risk+=0.38;
            if (risk>=1.65) break;
        }
        return ::Math.minf(1.65,risk);
    });
};

P.intercept <- function( actor, target, air, outcome, landing = null )
{
    if (!this.controls(actor)) return 0.0;
    local benefit=this.interceptValue(actor,target,air,outcome,landing);
    if (landing==null) return benefit;
    local replies=this.exposedLanding(actor,target,landing,air);
    if (replies<=0.0) return benefit;
    local reserve=actor.getHitpoints()+0.28*actor.getArmor(::Const.BodyPart.Body)+0.14*actor.getArmor(::Const.BodyPart.Head);
    replies=::Math.maxf(0.0,replies-this.holdExposure(actor));
    local weight=reserve<100?1.0:(reserve<165?0.70:0.36);
    if (actor.getHitpointsPct()<=0.5) weight+=0.30;
    // Charge that will actually take out a threat can still justify exposure.
    local pinned=outcome.RamDismounts?0.78:1.0;
    return benefit-replies*weight*pinned*(1.0-0.70*outcome.LethalChance);
};

// A coffin rider can inherit a skirmisher's voluntary retreat. Keep it from
// undoing a safe approach or abandoning a usable net after a completed move.
P.keepCoffinInFight <- function(agent,actor)
{
    if (actor.getFaction()!=::Const.Faction.PlayerAnimals || !this.controls(actor)
        || actor.getHitpointsPct()<0.60 || actor.getMoraleState()==::Const.MoraleState.Fleeing
        || actor.getCurrentProperties().IsStunned || actor.getCurrentProperties().IsRooted
        || ::Tactical.State.isAutoRetreat() || AI.hasNegativeTile(null,actor.getTile(),actor)) return false;
    local state=M.getState(actor);
    if (state==null || !state.Riding || !("IsCoffinPet" in state) || !state.IsCoffinPet || state.Record.Dur*2<state.Record.DurMax
        || F.hasWingInjury(actor) || F.isAirborne(actor) && F.getHoverTurnsLeft(actor)<1) return false;
    local retreat=null, attack=false;
    foreach (b in agent.m.Behaviors)
    {
        if (b.m.Score<=0.0) continue;
        if (b.ClassName=="ai_retreat") retreat=b;
        else if (b.ClassName=="ai_flee" || b.ClassName=="ai_break_free") return false;
        else if (b.ClassName=="ai_pale_mounted_charge" || b.ClassName.find("ai_attack")==0) attack=true;
    }
    if (retreat==null) return false;
    local here=actor.getTile(), danger=false, useful=false, air=F.isAirborne(actor);
    foreach (r in agent.getKnownOpponents())
    {
        local e=AI.unwrap(r.Actor);
        if (!AI.isEntityValid(e) || e.isAlliedWith(actor) || !e.isAttackable() || !AI.isTileVisibleForAI(actor,e.getTile())
            || e.getMoraleState()==::Const.MoraleState.Fleeing) continue;
        local d=here.getDistanceTo(e.getTile());
        if (d<=8) useful=true;
        if (e.getCurrentProperties().IsStunned || !AI.actsBeforeNextTurn(e,actor)) continue;
        if (d<=1 && air==F.isAirborne(e) || d<=2 && e.getSkills().hasSkill("actives.throw_net")
            || d<=4 && F.isAirborne(e) && F.AI.canFlyerThreatenTile(e,here,e.isTurnDone(),air)
            || !air && d<=4 && P.readyCharge(e,here)) danger=true;
    }
    if (!useful || danger || !attack && F.isAirborne(actor) && here.hasZoneOfControlOtherThan(actor.getAlliedFactions())) return false;
    retreat.m.Score=0.0;
    return true;
};

P.interceptValue <- function( actor, target, air, outcome, landing = null )
{
    if (!this.controls(actor)) return 0.0;
    // A legal dive onto an exposed support unit takes us out of danger
    // from aerial knockdowns. A grounded net can still pin us afterwards.
    if (!air && landing != null && F.isAirborne(actor) && !M.isMounted(target) && AI.isHighValueBackliner(target)
        && !target.getCurrentProperties().IsStunned && target.getMoraleState() != ::Const.MoraleState.Fleeing)
    {
        local pressure = 0.0;
        foreach (n in this.netters(actor))
        {
            local d = n.Tile.getDistanceTo(landing);
            if (d >= n.Min && d <= n.Range) pressure += n.Weight;
        }
        if (pressure > 0.0) return ::Math.minf(1.10, 0.52 * pressure) + 0.55 * outcome.LethalChance;
    }
    local urgency = this.coverThreat(actor, target);
    if (urgency > 0.0)
        return urgency * ((air ? 0.95 : 0.66) + 0.38 * outcome.LethalChance);
    // Passing up an aerial interception to take a weak ground target costs less
    // when the dive can immediately eliminate that target.
    if (air || !F.isAirborne(actor) || outcome.RamKills) return 0.0;
    local cache = AI.cacheFor(actor);
    if (cache == null) return 0.0;
    local risk = AI.memo(actor, "pa.unopposed", function()
    {
        local value = 0.0;
        foreach (foe in cache.Enemies)
        {
            if (!F.isAirborne(foe) || actor.getTile().getDistanceTo(foe.getTile()) < 2
                || !AI.isTileVisibleForAI(actor, foe.getTile())) continue;
            if (actor.getTile().getDistanceTo(foe.getTile()) > M.chargeRange(M.getState(actor), actor) + 1) continue;
            local urgency = P.coverThreat(actor, foe);
            if (urgency <= value) continue;
            if (AI.planBestPerLanding(actor, foe.getTile(), actor.getTile()).len() > 0) value = urgency;
        }
        return value;
    });
    return -0.68 * risk * (1.0 - outcome.LethalChance);
};

// Value the actual loss of a turn and the two separate fall damage pools.
// A nearly defeated target is worth a net if the crash can finish the rider or mount.
P.netFactor <- function( actor, foe, odds = null )
{
    if (!AI.isTileVisibleForAI(actor, foe.getTile()) || M.getNetBlock(foe) != null
        || F.isGiantNetImmune(foe) || foe.getCurrentProperties().IsRooted || foe.getSkills().hasSkill("effects.net"))
        return 0.0;
    local aloft = F.isAirborne(foe);
    if (!aloft && !M.isMounted(foe)) return 1.0;
    local state = M.getState(foe), active = !foe.isTurnDone() && !foe.getCurrentProperties().IsStunned;
    local canAct = active && foe.getActionPoints() >= 3;
    local score = canAct ? 1.0 : 0.60;
    if (this.readyCharge(foe, actor.getTile())) score += 0.35;
    if (aloft)
    {
        local full = F.calcFullFallDamage(foe);
        local mounted = state != null && state.Riding;
        if (foe.getHitpoints() <= (mounted ? full / 2 : full)) score += 0.72;
        if (mounted && state.Record.Dur <= full / 2) score += 0.50;
        local fs = F.getState(foe);
        if (fs != null && fs.MarkedTargetID != null && canAct) score += 0.20;
        local net = foe.getSkills().getSkillByID("actives.throw_net");
        if (active && net != null && !net.isHidden() && net.isUsable() && net.isAffordable()) score += 0.24;
    }
    if (canAct) score += 0.34 * this.coverThreat(actor, foe);
    // Keep scarce nets for other targets when a miss is very likely, unless
    // there is an imminent hit or a decisive fall to prevent or inflict.
    if (aloft && score < 1.30 && (odds == null ? F.getNetHitchance(actor, foe) : odds) < 28) return 0.0;
    return ::Math.minf(1.95, score);
};

// Evaluate the actual hand net from a different hex. Tiles with enemy
// control, fire, blocked aim or insufficient AP for the throw are not options.
// The move is not a promise to cast. The next evaluation reacquires the prey.
P.netStep <- function( behavior, actor, foes, failed )
{
    if (foes.len() == 0 || !this.controls(actor)) return null;
    local sk = actor.getSkills().getSkillByID("actives.throw_net");
    if (sk == null || sk.isHidden() || !sk.isUsable() || !sk.isAffordable()
        || M.getSkillBlock(sk) != null || F.getSkillBlock(sk) != null
        || actor.getCurrentProperties().IsRooted || actor.getSkills().hasSkill("effects.spearwall")
        || actor.getTile().hasZoneOfControlOtherThan(actor.getAlliedFactions())) return null;
    if (AI.isUnderAutopilot(actor) && !::Autopilot.conf("nets") && !::Autopilot.conf("bgpAutoEquippedNet")) return null;
    local air = F.isAirborne(actor), mounted = M.isMounted(actor);
    local ap = actor.getActionPoints() - sk.getActionPointCost();
    if (ap < (mounted ? 1 : 2) || (air && (!mounted || F.hasWingInjury(actor)))) return null;
    local range = sk.getMaxRange(), origin = actor.getTile(), depth = air ? 3 : 2;
    local targets = [];
    foreach (foe in foes)
    {
        if (!AI.isEntityValid(foe) || foe.isAlliedWith(actor) || !foe.isAttackable()
            || foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned
            || foe.getCurrentProperties().IsRooted || F.isGiantNetImmune(foe) || M.getNetBlock(foe) != null
            || foe.getSkills().hasSkill("effects.net")) continue;
        local tile = foe.getTile(), d = origin.getDistanceTo(tile);
        if (d > range + depth || d <= 1 || !AI.isTileVisibleForAI(actor, tile)
            || (failed != null && ("counter_net:" + tile.ID) in failed)) continue;
        local airborne=F.isAirborne(foe);
        if (!airborne)
        {
            // Match the immediate ground-net dispatch. Do not advance after
            // an enemy that cannot charge, has already acted or is pinned.
            if (foe.isTurnDone() || foe.getHitpoints()<=16 || !M.isMounted(foe) || !AI.isChargeCapable(foe)
                || M.getChargeBlock(foe)!=null || foe.isEngagedInMelee()) continue;
            local cost=M.chargeCost(M.getState(foe),foe);
            if (cost==null || foe.getActionPoints()<cost.AP) continue;
            if (d<=range && sk.isUsableOn(tile)) continue;
            if (!this.readyCharge(foe,origin) && this.coverThreat(actor,foe)<=0) continue;
        }
        local aim = airborne?this.airNetAim(actor, foe):100;
        if (aim < 28) continue;
        local threat = this.netFactor(actor, foe, aim);
        if (threat <= 0.0 || (threat < 0.96 && !F.AI.isSkyHunter(actor))) continue;
        targets.push({ Tile = tile, Aim = aim, Value = threat, Air=airborne });
    }
    if (targets.len() == 0 || AI.isSquadHolding(actor)) return null;
    local room = mounted ? M.getMountFatigueAvailable(actor) - (air ? F.getHoverFatigue(actor) : 0)
        : actor.getFatigueMax() - actor.getFatigue() - sk.getFatigueCost();
    if (room <= 0) return null;
    local best = null, bestValue = 0.0;
    foreach (entry in AI.collectReachable(behavior, actor, depth, origin, AI.getStrideAP(actor, ap), room))
    {
        local dest = entry.Tile, key = "move_only:pa_net:" + dest.ID;
        if ((failed != null && key in failed) || !AI.isTileVisibleForAI(actor, dest) || this.isFire(dest)
            || (!air && AI.hasNegativeTile(behavior,dest,actor))
            || (air && !F.canHoverAt(dest)) || F.countSameLayerHostilesAtTile(actor, dest, air) > 0) continue;
        local cost = air ? F.getFlyOverCost(actor, entry.Depth) : null;
        local stepAP = air ? cost.AP : entry.AP;
        if (stepAP > ap || (air && cost.MountFatigue > room)) continue;
        local danger = air ? this.routePenalty(actor, dest, cost.MountFatigue, stepAP, true) : 0.0;
        if (danger >= 0.70) continue;
        foreach (prey in targets)
        {
            local d = dest.getDistanceTo(prey.Tile);
            if (d < sk.getMinRange() || d > range) continue;
            local odds = prey.Air ? ::Math.min(95, prey.Aim - 10 * ::Math.max(0, d - 1)) : 100;
            if (odds < 28 || !sk.isUsableOn(prey.Tile, dest)) continue;
            local value = odds * 0.01 * prey.Value - stepAP * 0.036 - danger * 0.80;
            if (value <= bestValue) continue;
            bestValue = value;
            best = {
                Mode = "move_only", Key = key, Skill = null, SkillID = "move_pa_net", Target = null,
                TargetID = -1, TargetTile = dest, StepTile = dest, LandingTile = dest, Plan = null,
                Score = ::Const.AI.Behavior.Score.Attack * (0.88 + 1.75 * value),
                Priority = "normal", PaidAP = stepAP
            };
        }
    }
    return best;
};

// Focus archers and melee on a present threat, not just the largest mount.
// Do not reward another attack against a disabled rider over a live caster.
P.targetFactor <- function( actor, target, skill )
{
    if (skill == null || !skill.isAttack() || !AI.isEntityValid(target)
        || target.isAlliedWith(actor) || !AI.isTileVisibleForAI(actor, target.getTile())) return 1.0;
    return AI.memo(actor, "pa.threat:" + target.getID() + ":" + skill.isRanged(), function()
    {
        local props = target.getCurrentProperties();
        local active = !target.isTurnDone() && !props.IsStunned && target.getMoraleState() != ::Const.MoraleState.Fleeing;
        local value = 1.0, skills = target.getSkills();
        if (active && target.getActionPoints() >= 3)
        {
            foreach (id in ["actives.orc_shaman_skull_crack", "actives.orc_shaman_totem_gaze",
                "actives.pale_flamewing_breath","actives.pale_giant_spider_web","actives.throw_net"])
            {
                local sk = skills.getSkillByID(id);
                if (sk == null || sk.isHidden() || !sk.isUsable() || !sk.isAffordable()) continue;
                if (id == "actives.throw_net")
                {
                    if (!F.anyAirborne()) continue;
                    value += 0.14;
                }
                else value += 0.22;
                break;
            }
        }
        if (skill.isRanged()) value += 0.22 * P.coverThreat(actor, target);
        if (!M.hasPhysicalMount(target)) return value;
        local state = M.getState(target), d = state.Record.Dur;
        if (!active && (props.IsStunned || props.IsRooted) && target.getHitpointsPct() > 0.55 && d > 20)
            value -= 0.12;
        if (F.isAirborne(target))
        {
            local margin = d - (state.Record.DurMax * M.Traits.wingPct(state.Record) / 100);
            if (margin > 0 && margin <= 10) value += 0.18;
        }
        if (d <= 12 && state.Record.ArmorVal <= 10) value += 0.16;
        if (active && P.readyCharge(target, actor.getTile())) value += 0.14;
        return ::Math.minf(1.45, value);
    });
};

// Use the skill's real cone, including the wings beyond the center's range.
// Reusable hit estimates belong only to this search. The execution check
// omits the optional survey, so a moving ally cancels an unsafe cast.
P.boneCone <- function( actor, skill, center, from = null, survey = null )
{
    if (survey != null) survey.Hits = 0;
    if (center == null || !AI.isTileVisibleForAI(actor, center)) return 0.0;
    local origin = from != null ? from : actor.getTile(), air = F.isAirborne(actor), value = 0.0;
    local hits = 0;
    foreach (tile in skill.getAffectedTiles(origin, center))
    {
        if (!tile.IsOccupiedByActor) continue;
        local u = AI.unwrap(tile.getEntity());
        if (!AI.isEntityValid(u) || u.getID() == actor.getID() || F.isAirborne(u) != air) continue;
        if (u.isAlliedWith(actor))
        {
            if (!skill.isUndeadEntity(u)) return 0.0;
            continue;
        }
        if (!AI.isTileVisibleForAI(actor, tile) || !u.isAttackable()) continue;
        local id = u.getID();
        ++hits;
        if (survey != null && id in survey.Weights)
        {
            value += survey.Weights[id];
            continue;
        }
        local hit = ::Math.min(95, ::Math.max(5, skill.getHitchance(u))) * 0.01;
        local extra = !skill.isUndeadEntity(u) && !u.getSkills().hasSkill("effects.pale_weaken") ? 0.25 : 0.0;
        if (!u.isTurnDone() && !u.getCurrentProperties().IsStunned) extra += 0.20;
        if (u.getHitpoints() <= 22) extra += 0.32;
        if (AI.isHighValueBackliner(u)) extra += 0.16;
        local damage=0.98;
        if (::Elemental.enabled())
        {
            local v=::Elemental.preview(actor,u,skill,0,0,u.getArmor(::Const.BodyPart.Body),50);
            damage=::Elemental.previewValue(v,u)/46.0;
            if (damage<=0 && extra<=0) continue;
        }
        local weight = (0.50 + (damage + extra) * hit) * (u.getMoraleState() == ::Const.MoraleState.Fleeing ? 0.42 : 1.0);
        if (survey != null) survey.Weights[id] <- weight;
        value += weight;
    }
    if (survey != null) survey.Hits = hits;
    return hits > 0 ? 0.50 + value + (hits > 1 ? 0.28 : 0.0) : 0.0;
};

P.boneBreath <- function( actor, skill, enemies, failed )
{
    local origin = actor.getTile(), maxRange = skill.getMaxRange(), minRange = skill.getMinRange();
    local candidates = [], seen = {}, count = 0;
    local add = function( tile )
    {
        if (tile.ID in seen) return;
        seen[tile.ID] <- true;
        if (origin.getDistanceTo(tile) <= maxRange + 1 && AI.isTileVisibleForAI(actor, tile))
            candidates.push(tile);
    };
    foreach (foe in enemies)
    {
        if (!AI.isEntityValid(foe) || foe.isAlliedWith(actor) || !F.sameLayer(actor, foe)) continue;
        local tile = foe.getTile();
        if (origin.getDistanceTo(tile) > maxRange + 2 || !AI.isTileVisibleForAI(actor, tile)) continue;
        ++count;
        add(tile);
        for (local i = 0; i < 6; ++i)
            if (tile.hasNextTile(i) && tile.getNextTile(i).IsEmpty) add(tile.getNextTile(i));
    }
    local survey = { Hits = 0, Weights = {} }, best = null, bestValue = 0.0, hits = 0;
    local attack = ::Const.AI.Behavior.Score.Attack, prefix = "flyer_skill:" + skill.getID() + ":";
    foreach (tile in candidates)
    {
        local key = prefix + tile.ID, dist = origin.getDistanceTo(tile);
        if (dist < minRange || dist > maxRange || (failed != null && key in failed) || !skill.isUsableOn(tile)) continue;
        local value = this.boneCone(actor, skill, tile, origin, survey);
        if (value <= 0.0) continue;
        if (tile.IsOccupiedByActor) value += 0.015;
        if (value <= bestValue) continue;
        local target = tile.IsOccupiedByActor ? AI.unwrap(tile.getEntity()) : null;
        bestValue = value;
        hits = survey.Hits;
        best = {
            Mode = "flyer_skill", Key = key, Skill = skill, SkillID = skill.getID(), Target = target,
            TargetID = target != null ? target.getID() : -1, TargetTile = tile, StepTile = null, LandingTile = null,
            Plan = null, Score = attack * value, Priority = "normal", PaidAP = skill.getActionPointCost()
        };
    }

    // A single safe sidestep is worthwhile only when it adds a second
    // target. Re-evaluate after the step. Never move a stunned rider.
    local cache = AI.cacheFor(actor);
    if (hits >= 2 || count < 2 || cache == null || cache.Behavior == null
        || actor.getCurrentProperties().IsStunned || actor.getCurrentProperties().IsRooted
        || actor.getSkills().hasSkill(F.RiderStunnedAloftID) || M.getState(actor).Turn.Moved
        || origin.hasZoneOfControlOtherThan(actor.getAlliedFactions()) || AI.isSquadHolding(actor)) return best;
    local air = F.isAirborne(actor), ap = actor.getActionPoints() - skill.getActionPointCost();
    local room = M.getMountFatigueAvailable(actor) - skill.getMountFatigueCost() - (air ? F.getHoverFatigue(actor) : 0);
    if (ap < 2 || room < (air ? 3 : 1)) return best;
    local floor = bestValue + 0.40;
    foreach (entry in AI.collectReachable(cache.Behavior, actor, 1, origin, ap, room))
    {
        local dest = entry.Tile, key = "move_only:pa_breath:" + dest.ID;
        if ((failed != null && key in failed) || !AI.isTileVisibleForAI(actor, dest) || this.isFire(dest)
            || (air && !F.canHoverAt(dest)) || F.countSameLayerHostilesAtTile(actor, dest, air) > 0) continue;
        foreach (tile in candidates)
        {
            local d = dest.getDistanceTo(tile);
            if (d < minRange || d > maxRange || (failed != null && (prefix + tile.ID) in failed)) continue;
            local value = this.boneCone(actor, skill, tile, dest, survey) - entry.AP * 0.07;
            if (survey.Hits < 2 || value <= floor || !skill.isUsableOn(tile, dest)) continue;
            floor = value;
            best = {
                Mode = "move_only", Key = key, Skill = null, SkillID = "move_pa_breath", Target = null,
                TargetID = -1, TargetTile = dest, StepTile = dest, LandingTile = dest, Plan = null,
                Score = attack * value, Priority = "normal", PaidAP = entry.AP
            };
        }
    }
    return best;
};

// A healthy melee escort that has pinned a mounted flier should not give
// it a free charge by flying away on leftover AP. Forced landings and
// withdrawals at low HP or durability keep their normal priority.
P.keepAirContact <- function( actor, role, enemies )
{
    if (!this.controls(actor) || role.IsRanged || !F.isAirborne(actor) || F.hasWingInjury(actor)
        || actor.getHitpointsPct() <= 0.45 || actor.getActionPoints() > 4 || F.getHoverTurnsLeft(actor) < 1
        || !M.hasPhysicalMount(actor) || this.isFire(actor.getTile())) return false;
    local rec = M.getState(actor).Record;
    if (rec.Dur * 2 < rec.DurMax) return false;
    foreach (foe in enemies)
    {
        if (AI.isEntityValid(foe) && foe.getTile().getDistanceTo(actor.getTile()) == 1 && F.isAirborne(foe)
            && AI.isTileVisibleForAI(actor, foe.getTile()) && foe.getMoraleState() != ::Const.MoraleState.Fleeing
            && !foe.getCurrentProperties().IsRooted && !foe.getCurrentProperties().IsStunned
            && (AI.isChargeCapable(foe) || F.isSoloFlyer(foe))) return true;
    }
    return false;
};

// Estimate the next initiative cycle only when the opponent acts before
// this unit can reposition. Spent riders do not count twice.
P.beforeReposition <- function( foe, dest, actor )
{
    if (!foe.isTurnDone()) return this.readyCharge(foe, dest);
    return AI.actsBeforeNextTurn(foe, actor) && AI.canRiderChargeTile(foe, dest, true);
};

// A ground screen is not a wall against a dive. Conversely, an adjacent
// airborne unit needs both the stance change and a legal attack to matter.
P.crossLayerMelee <- function( foe, dest, actor )
{
    if (!F.isAirborne(foe) || F.isAirborne(actor) || foe.getCurrentProperties().IsStunned
        || foe.getMoraleState() == ::Const.MoraleState.Fleeing) return false;
    local nextTurn = foe.isTurnDone();
    if (nextTurn && !AI.actsBeforeNextTurn(foe, actor)) return false;
    if (F.AI.canFlyerThreatenTile(foe, dest, nextTurn)) return true;
    if (foe.getTile().getDistanceTo(dest) > 1 || F.getLandBlock(foe) != null) return false;
    local land = foe.getSkills().getSkillByID(F.LandID);
    local ap = nextTurn ? foe.getActionPointsMax() : foe.getActionPoints();
    return land != null && !land.isHidden() && ap >= land.getActionPointCost() + 3;
};

if (AI.HasPlanA)
{
    local front = ::BGP.Autopilot.Frontline;
    local reach = front.canEnemyReachBacklineTile;
    front.canEnemyReachBacklineTile = function( foe, dest, actor )
    {
        if (dest != null && P.controls(actor) && AI.isEntityValid(foe))
        {
            if (!AI.isTileVisibleForAI(actor, foe.getTile())) return false;
            if (!F.sameLayer(actor, foe)) return P.crossLayerMelee(foe, dest, actor);
            if (M.isMounted(foe) || F.isAirborne(foe))
            {
                if (P.beforeReposition(foe, dest, actor)) return true;
            }
            else if (!F.isAirborne(actor) && dest.getDistanceTo(foe.getTile())<=3
                && this.readyFrontierRush(foe,dest)) return true;
        }
        return reach.call(this, foe, dest, actor);
    };

    local assess = front.assessBacklineThreat;
    front.assessBacklineThreat = function( actor, info )
    {
        local out = assess.call(this, actor, info);
        if (!P.controls(actor) || out.ReachableCount==0) return out;
        foreach (foe in info.Enemies)
        {
            if (!AI.isEntityValid(foe) || !AI.isTileVisibleForAI(actor,foe.getTile())) continue;
            local rush=!F.isAirborne(actor) && foe.getTile().getDistanceTo(actor.getTile())<=3
                && this.readyFrontierRush(foe,actor.getTile());
            if (!rush)
            {
                if ((!M.isMounted(foe) && !F.isAirborne(foe)) || !P.beforeReposition(foe,actor.getTile(),actor)) continue;
                if (!F.isAirborne(foe) && this.countScreenBlockersBetween(actor.getTile(), actor, foe.getTile()).Blockers > 0)
                    continue;
            }
            out.UrgentHigh = true;
            out.LowThreatClose = false;
            local distance=foe.getTile().getDistanceTo(actor.getTile());
            if (out.HighTile==null || distance<out.HighDist)
            {
                out.HighTile=foe.getTile();
                out.HighDist=distance;
            }
            out.IncomingCharge <- true;
            // Broad reach includes a hypothetical move. An immediately legal
            // path warrants reserving enough time to get out of the lane.
            if (rush)
            {
                out.DirectCharge <- true;
                out.NaturalRush <- foe;
            }
            else if (M.isMounted(foe) && !foe.isTurnDone() && distance<=M.chargeRange(M.getState(foe),foe)+1)
            {
                foreach (plan in M.planCharge(foe,actor.getTile()))
                {
                    if (plan.Brace || plan.Hazard>0) continue;
                    local visible=true;
                    foreach (tile in plan.Path) if (!tile.IsVisibleForPlayer) {visible=false;break;}
                    if (visible) {out.DirectCharge <- true;break;}
                }
            }
            if ("NaturalRush" in out) break;
        }
        return out;
    };

    // A guard can occupy the actual landing hex of a charge or dive against
    // a nearby archer or caster. Respect the origin's hand control and wall budget.
    front.findChargeScreen <- function(behavior,actor,info)
    {
        if (!P.controls(actor) || M.isMounted(actor) || F.isAirborne(actor) || !::BGP.hasShield(actor)
            || actor.getHitpointsPct()<0.55 || actor.getCurrentProperties().IsRooted || actor.isEngagedInMelee()
            || actor.getActionPoints()<4 || M.Battle==null) return null;
        local threats=[];
        foreach (e in info.Enemies)
        {
            if (!AI.isEntityValid(e) || e.isAlliedWith(actor) || e.isTurnDone() || !AI.isTileVisibleForAI(actor,e.getTile())) continue;
            local sk=e.getSkills();
            if (M.isMounted(e) || sk.hasSkill("actives.mammoth_wild_charge")
                || sk.hasSkill("actives.rock_unhold_shoulder_ram")) threats.push(e);
        }
        if (threats.len()==0) return null;
        local wall=actor.getSkills().getSkillByID("actives.shieldwall");
        if (wall==null || wall.isHidden() || !wall.isUsable() || !wall.isAffordable()) return null;
        local ap=actor.getActionPoints()-wall.getActionPointCost();
        local fat=actor.getFatigueMax()-actor.getFatigue()-wall.getFatigueCost();
        if (ap<2 || fat<1) return null;
        local origin=actor.getTile(), lanes={};
        foreach (u in info.Brothers)
        {
            if (!AI.isEntityValid(u) || u.getID()==actor.getID() || !u.isAlliedWith(actor)
                || F.isAirborne(u) || origin.getDistanceTo(u.getTile())>3 || !this.isCasterRole(u) && !this.isRangedRole(u)) continue;
            local at=u.getTile();
            foreach (e in threats)
            {
                local approaches={}, count=0;
                if (!M.isMounted(e))
                {
                    local stop=this.frontierRushLanding(e,at,true);
                    if (stop==null || !actor.hasZoneOfControl()) continue;
                    // Enter contact at the start of the lane, not the end.
                    // Otherwise a mammoth can push the guard through the archer.
                    local from=e.getTile(), hex=from.getNextTile(from.getDirectionTo(stop));
                    if (!hex.IsVisibleForPlayer || !hex.IsEmpty || ::Math.abs(hex.Level-from.Level)>1) continue;
                    approaches[hex.ID] <- hex;
                    ++count;
                }
                else if (P.readyCharge(e,at) && e.getTile().getDistanceTo(at)<=M.chargeRange(M.getState(e),e)+1)
                {
                    foreach (plan in M.planCharge(e,at))
                    {
                        local hex=plan.Landing;
                        if (plan.Brace || plan.Hazard>0 || !hex.IsEmpty || !hex.IsVisibleForPlayer || hex.ID in approaches) continue;
                        local visible=true;
                        foreach (part in plan.Path) if (!part.IsVisibleForPlayer) { visible=false; break; }
                        if (!visible) continue;
                        approaches[hex.ID] <- hex;
                        ++count;
                    }
                }
                if (count==0 || count>2) continue;
                foreach (id,hex in approaches)
                {
                    if (origin.getDistanceTo(hex)>2 || AI.hasNegativeTile(behavior,hex,actor)
                        || F.countSameLayerHostilesAtTile(actor,hex,false)>1) continue;
                    if (!(id in lanes)) lanes[id] <- {Tile=hex,Value=0.0};
                    lanes[id].Value+=(this.isCasterRole(u)?1.35:1.0)*(u.getHitpointsPct()<0.55?1.30:1.0)/count;
                }
            }
        }
        if (lanes.len()==0) return null;
        local nav=::Tactical.getNavigator(), settings=this.navSettings(actor,nav), best=null;
        foreach (lane in lanes)
        {
            local dest=lane.Tile;
            if (!nav.findPath(origin,dest,settings,0)) continue;
            local cost=nav.getCostForPath(actor,settings,ap,fat);
            if (!cost.IsComplete || cost.End==null || cost.End.ID!=dest.ID || cost.Tiles>2
                || cost.ActionPointsRequired>ap || cost.FatigueRequired>fat) continue;
            local score=lane.Value*40-cost.ActionPointsRequired*1.8+2*(dest.Level-origin.Level);
            if (score>0 && (best==null || score>best.Score)) best={Tile=dest,Urgent=true,Score=score};
        }
        return best;
    };

    local netValue = front.netValueFactor;
    front.netValueFactor = function( actor, foe )
    {
        local value = netValue.call(this, actor, foe);
        if (value <= 0 || !P.controls(actor)) return value;
        return value * P.netFactor(actor, foe);
    };

    // A shield may be stowed for a single decisive net only. Bags, timing and
    // the actual item-switch cost are still checked by the caller.
    front.canScreenWithNet <- function( actor, foe )
    {
        return P.controls(actor) && F.isAirborne(foe) && !F.isGiantNetImmune(foe)
            && !actor.isEngagedInMelee() && actor.getHitpointsPct() >= 0.45
            && AI.isTileVisibleForAI(actor, foe.getTile()) && F.getNetHitchance(actor, foe) >= 45
            && (P.readyCharge(foe, actor.getTile()) || P.netFactor(actor, foe) >= 1.30);
    };
}
