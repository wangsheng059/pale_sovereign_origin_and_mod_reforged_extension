local S = ::PaleSovereign, A = ::BGP.Autopilot;
local staffStrikeMult = 0.25;
local page = ::Autopilot.msu.ModSettings.getPage("背景与亡灵");
page.addElement(::MSU.Class.BooleanSetting("paleAutoChampion", true, "导师自动放出勇士", "第一回合召唤僵尸和骷髅，第二回合起放出饰品栏勇士并优先支配它。"));
page.addElement(::MSU.Class.BooleanSetting("paleAutoExtraSummon", false, "导师自动耗骸续召", "允许导师在每场免费召唤用完后消耗防腐尸骸续召僵尸和骷髅。"));
page.addElement(::MSU.Class.BooleanSetting("paleAutoCorpseShot", true, "自动投掷尸弹", "有防腐尸骸时向敌群投掷尸弹，优先利用战场已有的尸体。"));
page.addRangeSetting("paleAutoCorpseShotLimit", 3, 0, 20, 1, "尸弹每场允许使用次数", "自动战斗中每场最多投掷尸弹的次数，0 为不投掷。");
page.addElement(::MSU.Class.BooleanSetting("paleAutoChain", false, "自动使用缚魂锁链", "两条誓约均可自动标记合格强敌，每场一次。战后由你决定是否消耗锁链。"));

// Count Mentor's total remaining free summon charges across Skeleton & Zombie summons.
local function totalFreeSummonsLeft( _actor ) {
    local total = 0;
    foreach (sid in ["actives.pale_summon_skeleton", "actives.pale_summon_zombie"]) {
        local sk = _actor.getSkills().getSkillByID(sid);
        if (sk != null && !sk.isHidden()) {
            try { total += ::Math.max(0, sk.getFreeUses() - sk.m.FreeUsed); } catch (e) {}
        }
    }
    return total;
}

// Inspect whether Mentor faces a melee breach (<=3 tiles / ZoC) or exposed ranged fire (needs an immediate summon blocker).
local function mentorSummonCrisis( c ) {
    if ("MentorCrisis" in c.Cache)
        return c.Cache.MentorCrisis;
    local origin = c.Origin;
    local F = A.Frontline;
    local lanes = {};
    local meleeThreatTile = null;
    local meleeThreatDist = 99;
    local shooterTile = null;
    local shooterDist = 99;
    local enemies = [];
    foreach (et in c.Enemies) {
        local foe = et.getEntity();
        if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            continue;
        enemies.push(foe);
        local d = origin.getDistanceTo(et);
        // A shield skeleton on the final approach hex can prevent a charge
        // even if the rider is outside ordinary melee screening distance.
        if (d>=2 && d<=9 && !foe.isTurnDone() && S.Mounts.isMounted(foe)
            && !S.Flight.isAirborne(foe) && S.Mounts.AI.isTileVisibleForAI(c.Actor,et)
            && S.Mounts.AI.canRiderChargeTile(foe,origin,false))
        {
            foreach (plan in S.Mounts.planCharge(foe,origin))
            {
                local end=plan.Landing;
                if (plan.Brace || plan.Hazard>0 || end==null || !end.IsEmpty || !end.IsVisibleForPlayer
                    || end.getDistanceTo(origin)!=1 || S.Mounts.AI.hasNegativeTile(null,end,c.Actor)) continue;
                local seen=true;
                foreach (step in plan.Path) if (!step.IsVisibleForPlayer) { seen=false; break; }
                if (!seen) continue;
                local weight=::Math.minf(11.0,5.0+plan.Ram.Total*0.07);
                if (!(end.ID in lanes) || lanes[end.ID]<weight) lanes[end.ID] <- weight;
            }
        }
        // Pin a giant at the start of its run. A blocker one hex short
        // of the giant can itself be rammed into the summoner.
        if (d==2 && !S.Flight.isAirborne(c.Actor))
        {
            local intercept=F.frontierRushLanding(foe,origin,true);
            if (intercept!=null && !S.Mounts.AI.hasNegativeTile(null,intercept,c.Actor))
                lanes[intercept.ID] <- 9.0;
        }
        if (F.isLiveBacklineThreat(foe) && d < meleeThreatDist) {
            meleeThreatDist = d;
            meleeThreatTile = et;
        }
        if (foe.isArmedWithRangedWeapon()) {
            local w = foe.getMainhandItem();
            if (w == null || !w.isItemType(::Const.Items.ItemType.Ammo)) {
                if (d < shooterDist) { shooterDist = d; shooterTile = et; }
            }
        }
    }
    local inZoC = A.zone(c.Actor, origin) > 0;
    local meleeCrisis = lanes.len()>0 || inZoC || (meleeThreatDist <= 2) || (meleeThreatDist == 3 && meleeThreatTile != null && F.countScreenBlockersBetween(origin, c.Actor, meleeThreatTile).Blockers == 0);
    local rangedNeedCover = (shooterTile != null && shooterDist <= 8 && !F.hasRangedCoverAt(origin, c.Actor, enemies, 8));
    local aliveUndead = 0;
    foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals)) {
        if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isDying() && u.isPlacedOnMap() && u.getFlags().has("undead"))
            ++aliveUndead;
    }
    // Also release the pocket summon if Mentor is hurt (< 65% HP), goblin-poisoned, or Crusader-indicted (-20/-20) while enemies press within 4 tiles or shooters are in range, or if undead frontline collapses (<= 3).
    local isGoblinPoisoned = c.Actor.getSkills().hasSkill("effects.goblin_poison");
    local isIndicted = c.Actor.getSkills().hasSkill("effects.pale_crusader_indicted");
    local hurtUnderPressure = (c.Actor.getHitpointsPct() < 0.65 || isGoblinPoisoned || isIndicted) && (meleeThreatDist <= 4 || (shooterTile != null && shooterDist <= 8));
    local lineCollapse = (::Time.getRound() >= 4 && aliveUndead <= 3);
    local res = {
        ChargeLanes = lanes,
        MeleeCrisis = meleeCrisis,
        MeleeTile = meleeThreatTile,
        MeleeDist = meleeThreatDist,
        RangedNeedCover = rangedNeedCover,
        ShooterTile = shooterTile,
        ShooterDist = shooterDist,
        LineCollapse = lineCollapse,
        AnyCrisis = meleeCrisis || rangedNeedCover || hurtUnderPressure || lineCollapse
    };
    c.Cache.MentorCrisis <- res;
    return res;
}

local function screen(c, s, t) {
    if (c.Behavior.hasNegativeTileEffect(t, c.Actor)) return 0;
    local distance = A.nearest(c.Enemies, t);
    if (distance == 99 && ::Time.getRound() > 2 && !S.isChief(c.Actor)) return 0;
    local zones = A.zone(c.Actor, t), formationPenalty = 0.0;
    local smartChief = ::Autopilot.conf("bgpSmartFrontline") && S.isChief(c.Actor);
    if (!smartChief && S.Battle != null && !S.Battle.CompanyContact) {
        if (!("OpeningGroup" in c.Cache)) {
            local group = S.formationGroup(S.fieldBrothers());
            c.Cache.OpeningGroup <- group;
            c.Cache.OpeningThreats <- group.Anchor == null ? [] : S.formationThreats(c.Behavior.getAgent(), group);
        }
        if (c.Cache.OpeningGroup.Anchor != null)
            formationPenalty = ::Math.minf(2.5, 0.75 * S.formationLead(t, c.Cache.OpeningThreats)
                + 0.18 * t.getDistanceTo(c.Cache.OpeningGroup.Anchor));
    }
    // Gen 60: Strictly rank Front-Row tiles FIRST (no flat ceiling clamp tying front & back-row tiles!)
    // so Mentor ALWAYS deploys Lich King (`unleash_companion`) and summons into the Front Row toward the Threat Hotspot!
    if (smartChief && distance < 99) {
        local originDist = A.nearest(c.Enemies, c.Origin);
        local fwdGain = originDist - distance;
        local crisis = mentorSummonCrisis(c);
        if (!("ThreatHotspot" in c.Cache))
            c.Cache.ThreatHotspot <- A.Frontline.computeFrontlineThreatHotspot(c.Origin, c.Enemies, S.fieldBrothers());
        local hot = c.Cache.ThreatHotspot;
        local hotGain = 0;
        local openFwd = false;
        if (hot.Tile != null) {
            local tHotD = t.getDistanceTo(hot.Tile);
            hotGain = hot.DistFromOrigin - tHotD;
            if (tHotD <= 1) {
                openFwd = true;
            } else {
                for (local dir = 0; dir < 6; ++dir) {
                    if (!t.hasNextTile(dir)) continue;
                    local nt = t.getNextTile(dir);
                    if (nt.IsEmpty && ::Math.abs(nt.Level - t.Level) <= 1 && nt.getDistanceTo(hot.Tile) < tHotD) {
                        openFwd = true;
                        break;
                    }
                }
            }
        }
        local isZombie = (s.getID() == "actives.pale_summon_zombie");
        local isScourgeSum = c.Actor.getSkills().hasSkill("actives.bgp_corpse_explosion");
        // Gen 63 (7-AP Bound Fallen Knight): on Scourge attrition army, boost `distance == 1` summon placement (`+1.25`) so Fallen Knight swings immediately on spawn!
        local zomAdjB = isScourgeSum ? 1.25 : 0.65;
        local hotBonus = fwdGain * 1.65 + hotGain * 1.10 + (openFwd ? 0.55 : -0.25)
            + (isZombie && distance == 1 && zones <= 2 ? zomAdjB : 0.0);
        local crisisBonus = t.ID in crisis.ChargeLanes ? crisis.ChargeLanes[t.ID] : 0.0;
        if (crisis.MeleeTile != null && crisis.MeleeDist <= 4 && t.getDistanceTo(crisis.MeleeTile) < crisis.MeleeDist)
            crisisBonus += (crisis.MeleeCrisis ? 7.5 : 4.2);
        if (crisis.RangedNeedCover && crisis.ShooterTile != null && t.getDistanceTo(crisis.ShooterTile) < crisis.ShooterDist)
            crisisBonus += 8.0;
        local baseVal = ::Math.maxf(2.6, 4.85 + hotBonus
            + 0.13 * (t.Level - c.Origin.Level) - (t.IsBadTerrain ? 0.32 : 0.0) - 0.45 * ::Math.max(0, zones - 1));
        return baseVal + crisisBonus;
    }
    return 4.7 - formationPenalty + (distance == 99 ? 0 : 1.4 / ::Math.maxf(1.0, distance))
        + 0.13 * (t.Level - c.Origin.Level) - (t.IsBadTerrain ? 0.32 : 0) - 0.45 * ::Math.max(0, zones - 1);
}
local function summon(c, s, t) {
    local freeLeft = !s.m.Used;
    try { freeLeft = s.hasFreeUseLeft(); } catch (eHFU) {}
    if (!freeLeft && !::Autopilot.conf("paleAutoExtraSummon")) return 0;
    local value = screen(c, s, t);
    if (value <= 0) return 0;
    if (S.isChief(c.Actor)) {
        if (::Autopilot.conf("bgpSmartFrontline")) {
            local totalFree = totalFreeSummonsLeft(c.Actor);
            local crisis = mentorSummonCrisis(c);
            local rnd = ::Time.getRound();
            local skelSkill = c.Actor.getSkills().getSkillByID("actives.pale_summon_skeleton");
            local zombSkill = c.Actor.getSkills().getSkillByID("actives.pale_summon_zombie");
            local skelFree = 0, zombFree = 0;
            try { if (skelSkill != null) skelFree = ::Math.max(0, skelSkill.getFreeUses() - skelSkill.m.FreeUsed); } catch (eSF) {}
            try { if (zombSkill != null) zombFree = ::Math.max(0, zombSkill.getFreeUses() - zombSkill.m.FreeUsed); } catch (eZF) {}
            // Always reserve the LAST free summon charge for a Mentor crisis (melee breach, ranged exposure, or line collapse).
            // Gen 46: Keep the reserved crisis/arrow-shield charge specifically on pale_summon_skeleton (racial.skeleton arrow resist + tower shield)!
            if (freeLeft && totalFree <= 1) {
                if (crisis.AnyCrisis)
                    return value + 20.0;
                return 0;
            }
            if (freeLeft && !crisis.AnyCrisis && s.getID() == "actives.pale_summon_skeleton" && skelFree <= 1 && zombFree >= 1)
                return 0;
            // Round 2 pacing:
            // - Scourge: after Mentor's first 4-AP summon leaves 5 AP, yield to 5-AP Curse of Ages (up to 16.5) or 3-AP Possess (13.2).
            // - Champion (4-AP base / 3-AP Mastery 2-3 turn Possess + 3-AP Infusion): on R2 when Lich King is deployed,
            //   yield whenever casting this summon would starve remaining AP needed for Possess + Infusion (cap 11.5 < 13.0),
            //   reliably chaining Possess (3 AP) -> Infusion (3 AP) for an immediate R2-R4 16-AP Lich King!
            // Gen 46: Prioritize zombie summons first (+18) to build melee pressure while holding the last skeleton (+17) for arrow cover.
            local bonus = s.getID() == "actives.pale_summon_zombie" ? 18.0 : 17.0;
            if (freeLeft && (rnd == 2 || rnd == 3) && !crisis.AnyCrisis) {
                local curAP = c.Actor.getActionPoints();
                if (rnd == 2 && curAP <= 5)
                    return ::Math.minf(value + 5.0, 11.5);
                local pet = S.mainPet();
                if (pet != null && !c.Actor.getSkills().hasSkill("actives.bgp_corpse_explosion")) {
                    local pSk = c.Actor.getSkills().getSkillByID("actives.possess_undead");
                    local iSk = c.Actor.getSkills().getSkillByID("actives.bgp_necro_infusion");
                    local rSk = c.Actor.getSkills().getSkillByID("actives.bgp_necro_flesh_reforge");
                    local sumAP = s.getActionPointCost();
                    local canP = pSk != null && !pSk.isHidden() && pSk.isUsable() && pSk.isAffordable()
                        && !c.Actor.getSkills().hasSkill("effects.possessing_undead");
                    local canI = rnd == 2 && iSk != null && !iSk.isHidden() && iSk.isUsable() && iSk.isAffordable();
                    local canR = rnd == 3 && rSk != null && !rSk.isHidden() && rSk.isUsable() && rSk.isAffordable();
                    if (canP || canI || canR) {
                        local aliveUd = 0;
                        foreach (at2 in c.Allies) {
                            local u2 = at2.getEntity();
                            if (u2 != null && u2.getFaction() == ::Const.Faction.PlayerAnimals && u2.getFlags().has("undead"))
                                ++aliveUd;
                        }
                        foreach (at in c.Allies) {
                            local u = at.getEntity();
                            if (!S.isDeployed(pet, u)) continue;
                            local needP = canP && !u.getSkills().hasSkill("effects.possessed_undead") && pSk.isUsableOn(at);
                            local infUsed = canI && ("BGPAutoInfuseRound" in iSk.m) && iSk.m.BGPAutoInfuseRound == rnd
                                && iSk.m.BGPAutoInfuseTargets != null && (u.getID() in iSk.m.BGPAutoInfuseTargets);
                            local needI = canI && !u.getSkills().hasSkill("effects.bgp_necro_infusion")
                                && !infUsed && c.Origin.getDistanceTo(at) <= iSk.getMaxRange();
                            local needR = false;
                            if (canR && aliveUd >= 4 && !u.getSkills().hasSkill("effects.bgp_graft_bone")
                                && c.Origin.getDistanceTo(at) <= rSk.getMaxRange()) {
                                local gTile = ::BGP.Champion.findGraftTile(at);
                                if (gTile != null && !::BGP.Necro.isGuardCorpse(::BGP.Necro.getCorpse(gTile)))
                                    needR = true;
                            }
                            local needAP = ::Math.min(6, (needP ? pSk.getActionPointCost() : 0)
                                + (needI ? iSk.getActionPointCost() : 0)
                                + (needR ? rSk.getActionPointCost() : 0));
                            local blocksAid=(needP && !A.canSequence(c.Actor,s,pSk)) || (needI && !A.canSequence(c.Actor,s,iSk))
                                || (needR && !A.canSequence(c.Actor,s,rSk));
                            if (blocksAid || (needAP > 0 && curAP >= needAP && (curAP - sumAP) < needAP))
                                return ::Math.minf(value + 5.0, 11.5);
                            break;
                        }
                    }
                }
            }
            if (rnd <= 3 && freeLeft) return value + bonus;
            if (freeLeft) return value + 10.0;
        } else {
            if (::Time.getRound() <= 1 || (freeLeft && ::Time.getRound() <= 3))
                return value + 18.0;
            if (freeLeft) return value + 10.0;
        }
    } else if (freeLeft && ::Time.getRound() <= 3) {
        return value + 14.0;
    } else if (freeLeft) {
        return value + 9.0;
    }
    return value;
}
A.add("pale_summon_zombie", "Adjacent", summon);
A.add("pale_summon_skeleton", "Adjacent", summon);
A.add("unleash_companion", "Adjacent", function(c, s, t) {
    if (!S.isChief(c.Actor) || !::Autopilot.conf("paleAutoChampion") || S.mainPet() == null) return 0;
    local smart = ::Autopilot.conf("bgpSmartFrontline");
    if (!smart && ::Time.getRound() < 2) return 0;
    local value = screen(c, s, t);
    if (value>0 && smart) value=S.GuardAI.screen(c,t,mentorSummonCrisis(c),value);
    return value > 0 ? value + (smart ? 24.0 : 18.0) : 0;
});
local possess = A.Actions["actives.possess_undead"].Score;
A.Actions["actives.possess_undead"].Score = function(c, s, t) {
    if (S.isChief(c.Actor) && s.ClassName == "bgp_necro_possess_skill") {
        // Never overwrite an active Possession (especially ripping Possess off Lich King onto a fodder zombie!).
        if (c.Actor.getSkills().hasSkill("effects.possessing_undead"))
            return 0;
        local pet = S.mainPet();
        local target = t.getEntity();
        local smart = ::Autopilot.conf("bgpSmartFrontline");
        if (S.isDeployed(pet, target))
            // 13.2 * 130 = 1716: beats Raise Dead & Infusion while staying strictly BELOW Goblin24 deepVolleyZone backline_kite (1750)!
            return smart ? 13.2 : 19.0;
        if (pet != null && ::Autopilot.conf("paleAutoChampion")) {
            // While Lich King is alive on the field (or about to be unleashed in R1-2), never waste Possess on disposable summons!
            if (::Time.getRound() <= 2 && !S.isDeployed(pet))
                return 0;
            if (smart) {
                foreach (at in c.Allies) {
                    if (S.isDeployed(pet, at.getEntity()))
                        return 0;
                }
            }
        }
    }
    return possess(c, s, t);
};
// The generic wardog behavior must not deploy the mentor's coffin ahead of the opening.
S.Mod.hook("scripts/ai/autopilot_unleash_dog", function(q) {
    q.onEvaluate = @(__original) function(actor) {
        if (S.isChief(actor) && S.mainPet() != null) return 0;
        return __original(actor);
    };
});
A.add("pale_soul_strike", "Enemies", function(c, s, t) {
    local target = t.getEntity(), hit = A.weaponChance(s, t);
    local value = 2.4 + (target.getHitpoints() <= 24 ? 1.2 : 0);
    if (!target.getSkills().hasSkill("effects.pale_prey")) value += 0.35 * ::Math.min(3, A.countNear(c.Allies, t, 2));
    if (!target.getSkills().hasSkill("effects.dazed") && !target.getCurrentProperties().IsImmuneToDaze) value += 0.65;
    return value * hit * (S.isChief(c.Actor) ? staffStrikeMult : 1.0);
});
// Stock attack behaviors and Autopilot's step-and-hit also evaluate the staff independently.
S.Mod.hook("scripts/ai/tactical/behavior", function(q) {
    q.queryTargetValue = @(__original) function(actor, target, skill = null) {
        local score = __original(actor, target, skill);
        if (score > 0 && skill != null && skill.getID() == "actives.pale_soul_strike" && S.isChief(actor) && ::Autopilot.isUnderAIControl(actor))
            return score * staffStrikeMult;
        return score;
    };
});
// The staff rolls once from 12 to 20. Its splash uses the same roll, halved
// before applying each target's own resistance. Never roll during a preview.
A.weakenForecast <- function(c,enemy,splash=false)
{
    local key="pa.weak."+enemy.getID()+"."+splash;
    if (key in c.Cache) return c.Cache[key];
    local e=::Elemental, on=e.enabled(), factor=1.0, hp=enemy.getHitpoints();
    if (on)
    {
        local sheet=e.sheet(enemy), pierce=e.has(c.Actor,"perk.bgp_necro_grandmaster")?15:0;
        factor=sheet.Immune[7]?0.0:(1.0+e.bonus(c.Actor,enemy,7,"direct")*0.01)*(1.0-e.percent(sheet,7,pierce)*0.01);
        if (e.has(enemy,"perk.pale_ud_undying_flesh")) factor*=0.90;
        if (e.has(enemy,"effects.pale_crusader_light_shield")) factor*=0.85;
        if (e.has(enemy,"effects.pale_gargoyle_petrified")) factor*=0.75;
        if (e.hasLinkCandidate(enemy)) factor*=0.60;
    }
    local kills=0, sum=0;
    for (local n=12;n<=20;++n)
    {
        local loss=e.hpLoss((splash?n/2:n)*factor);
        if (loss>=hp) ++kills;
        sum+=::Math.min(loss,hp);
    }
    local result={Kill=kills/9.0,Mean=sum/9.0};
    c.Cache[key] <- result;
    return result;
};
A.add("pale_weaken", "Enemies", function(c, s, t) {
    local enemy = t.getEntity();
    local value = 2.2 + (enemy.getSkills().hasSkill("effects.pale_weaken") ? 0 : 0.8);
    if (enemy.getMoraleState() == ::Const.MoraleState.Fleeing) value *= 0.6;
    if (s.m.Scourge) value += 0.85 * (A.countNear(c.Enemies, t) - 1);
    value += 0.22 * ::Math.min(3, A.countNear(c.Allies, t, 2));

    local forecast=A.weakenForecast(c,enemy);
    local lethal=forecast.Kill*9.5;
    if (forecast.Mean<=0 && enemy.getSkills().hasSkill("effects.pale_weaken")) value*=0.35;
    if (s.m.Scourge) {
        foreach (et in c.Enemies) {
            if (et.ID==t.ID || et.getDistanceTo(t)>1) continue;
            local side=et.getEntity(), extra=A.weakenForecast(c,side,true);
            lethal+=4.0*extra.Kill;
            if (!side.isTurnDone() && !side.getSkills().hasSkill("effects.pale_weaken")
                && side.getMoraleState()!=::Const.MoraleState.Fleeing) value+=0.32;
        }
    }
    if (lethal > 0.0) {
        // A splash kill does not necessarily free the primary tile.
        local canSameTurnRaise = false;
        local raise = c.Actor.getSkills().getSkillByID("actives.bgp_necro_raise");
        if (raise != null && !raise.isHidden() && raise.isUsable() && !t.IsCorpseSpawned
            && forecast.Kill>=0.40 && !enemy.getFlags().has("PaleRaised") && !enemy.getFlags().has("PaleNoResurrection")
            && !enemy.getFlags().has("FH_Boss") && c.Origin.getDistanceTo(t)<=raise.getMaxRange()) {
            if (A.canSequence(c.Actor,s,raise)) {
                if (!s.m.Scourge && ::Autopilot.conf("bgpSmartFrontline")) {
                    local enemyHasNecro = false;
                    foreach (et in c.Enemies) {
                        if (et.getEntity().getSkills().hasSkill("actives.raise_undead")) { enemyHasNecro = true; break; }
                    }
                    local aliveUndead = 0;
                    foreach (at in c.Allies) {
                        local u = at.getEntity();
                        if (u != null && u.getFaction() == ::Const.Faction.PlayerAnimals && u.getFlags().has("undead")) ++aliveUndead;
                    }
                    if (enemyHasNecro || enemy.isArmedWithRangedWeapon() || c.Origin.getDistanceTo(t) <= 3 || aliveUndead < 3) {
                        canSameTurnRaise = true;
                        lethal+=5.0*forecast.Kill;
                    } else {
                        lethal += 1.0;
                    }
                } else {
                    canSameTurnRaise = true;
                    lethal+=5.0*forecast.Kill;
                }
            }
        }
        // Gen 48 (User Doctrine): Preserve heavily injured enemies blocking a frontline hex when fresh enemy melee are pushing behind!
        // Killing a crippled body-blocker without immediately raising it vacates the tile for a full-HP enemy killer to step onto our frontliner!
        if (!canSameTurnRaise && ::Autopilot.conf("bgpSmartFrontline")) {
            local eSkills = enemy.getSkills();
            local injCnt = 0;
            try { injCnt = eSkills.getAllSkillsOfType(::Const.SkillType.TemporaryInjury).len(); } catch (e) {}
            local eMorale = enemy.getMoraleState();
            local crippled = (injCnt >= 2)
                || (injCnt >= 1 && (eMorale == ::Const.MoraleState.Wavering || eMorale == ::Const.MoraleState.Breaking
                    || enemy.getCurrentProperties().IsStunned || eSkills.hasSkill("effects.net")));
            local mustKillThreat = eSkills.hasSkill("racial.champion")
                || enemy.isArmedWithRangedWeapon()
                || enemy.ClassName == "ghost" || enemy.ClassName == "rf_banshee"
                || eSkills.hasSkill("actives.raise_undead") || eSkills.hasSkill("actives.horror")
                || eSkills.hasSkill("actives.miasma") || c.Origin.getDistanceTo(t) <= 2;
            if (crippled && !mustKillThreat) {
                local adjPlayerFront = false;
                local adjBackliner = false;
                foreach (at in c.Allies) {
                    if (at.getDistanceTo(t) > 1) continue;
                    local ally = at.getEntity();
                    if (ally == null || ::MSU.isNull(ally)) continue;
                    if (A.Frontline.isCasterRole(ally) || A.Frontline.isRangedRole(ally))
                        adjBackliner = true;
                    else if (ally.getFaction() == ::Const.Faction.Player)
                        adjPlayerFront = true;
                }
                if (adjPlayerFront && !adjBackliner) {
                    local liveEnemies = 0;
                    local pushingBehind = 0;
                    foreach (et in c.Enemies) {
                        local fe = et.getEntity();
                        if (fe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                        ++liveEnemies;
                        if (et.ID != t.ID && et.getDistanceTo(t) <= 2 && fe.getHitpointsPct() >= 0.65
                            && A.Frontline.isDangerousMeleeEnemy(fe)
                            && et.getZoneOfControlCountOtherThan(fe.getAlliedFactions()) == 0)
                            ++pushingBehind;
                    }
                    if (liveEnemies >= 5 && pushingBehind >= 1) {
                        lethal = 0.0;
                        value *= 0.25;
                    }
                }
            }
        }
    } else if (!enemy.getSkills().hasSkill("effects.pale_prey") && enemy.getMoraleState() != ::Const.MoraleState.Fleeing) {
        // When no lethal snipe is available, prioritize marking relatively dangerous or hard-to-hit bosses/elites as Prey (+10 hit / +20% dmg for all undead).
        local st = A.Frontline.enemyLiveStats(enemy);
        local sq = A.Frontline.enemySquadThreat(enemy, null);
        if (enemy.getHitpointsMax() >= 130 || enemy.getSkills().hasSkill("racial.champion")
            || enemy.getArmor(::Const.BodyPart.Body) >= 180 || sq.MaxHit >= 55 || (sq.AvgAllyMSk - st.MDef) <= 45)
            value += 2.2;
        if ((sq.AvgAllyMSk - st.MDef) <= 38 && !st.IsExhausted)
            value += 1.0;
        if (st.CanActThisRound && st.TurnsUntil <= 3)
            value += 0.8;
    }
    // Guaranteed-hit direct-HP snipe bonus against ultra-high-MDef Geists/Banshees, Desert Devils, Executioners, and Ancient Priests!
    local isGhostSnipe = false;
    local isPrioritySnipe = false;
    if (enemy.ClassName == "ghost" || enemy.ClassName == "rf_banshee" || enemy.getSkills().hasSkill("actives.ghastly_touch")) {
        value += 5.2;
        isGhostSnipe = true;
        isPrioritySnipe = true;
    } else if (enemy.getSkills().hasSkill("actives.miasma") || enemy.getSkills().hasSkill("actives.horror")
        || enemy.getSkills().hasSkill("actives.raise_undead")) {
        value += 3.0;
        isPrioritySnipe = true;
    } else if (enemy.ClassName == "desert_devil" || enemy.ClassName == "swordmaster" || enemy.ClassName == "executioner") {
        local allowFullDevilBoost = true;
        if (s.m.Scourge && ::Autopilot.conf("bgpSmartFrontline")) {
            local auCnt = 0;
            foreach (atW in c.Allies) {
                local uW = atW.getEntity();
                if (uW != null && uW.getFaction() == ::Const.Faction.PlayerAnimals && uW.getFlags().has("undead")) ++auCnt;
            }
            if (auCnt < 6 && c.Behavior.targets(c, "Corpses").len() > 0)
                allowFullDevilBoost = false;
        }
        value += allowFullDevilBoost ? 4.5 : 3.8;
        isPrioritySnipe = true;
    }
    local total = value + lethal;
    if (::Autopilot.conf("bgpSmartFrontline")) {
        // Stay strictly below Goblin24 deepVolleyZone backline_kite (1750 = 13.46 * 130) when enemy shooters exist;
        // against pure-melee Necro18 Geists/Banshees (`enemyShooters == 0`, `aliveUndead >= 3`), allow guaranteed 100%-hit `pale_weaken` (4 AP)
        // to out-score `necro_deny` Raise Dead (~15.2) so Mentor one-shots a Geist FIRST and STILL casts `2x Raise Dead` (4 AP) in the same turn!
        local enemyShooters = 0;
        local liveEnemies = 0;
        foreach (et in c.Enemies) {
            local fe = et.getEntity();
            if (fe.getMoraleState() != ::Const.MoraleState.Fleeing) {
                ++liveEnemies;
                if (fe.isArmedWithRangedWeapon()) ++enemyShooters;
            }
        }
        local aliveUndead = 0;
        foreach (at in c.Allies) {
            local u = at.getEntity();
            if (u != null && u.getFaction() == ::Const.Faction.PlayerAnimals && u.getFlags().has("undead")) ++aliveUndead;
        }
        local ghostBurstOk = s.m.Scourge && isGhostSnipe && lethal >= 9.0 && aliveUndead >= 3 && enemyShooters <= 1;
        if (!s.m.Scourge) {
            local nearMentor = c.Origin.getDistanceTo(t) <= 2;
            local endgameMelt = ((liveEnemies <= 2 || (liveEnemies <= 3 && ::Time.getRound() >= 14)) && aliveUndead >= 4);
            local allowHigh = (lethal >= 9.0 && (isPrioritySnipe || nearMentor || enemy.getSkills().hasSkill("racial.champion")));
            local cap = ghostBurstOk ? 15.85 : (allowHigh ? 13.35 : (endgameMelt ? 12.8 : (lethal >= 9.0 ? 12.1 : 10.6)));
            if (ghostBurstOk) total += 2.2;
            else if (endgameMelt) total += 3.5;
            total = ::Math.minf(cap, total);
        } else {
            if (ghostBurstOk) total += 2.2;
            total = ::Math.minf(ghostBurstOk ? 15.85 : 13.4, total);
        }
    }
    return total;
});
A.add("pale_soul_chain", "Enemies", @(c, s, t) ::Autopilot.conf("paleAutoChain") && ::PaleSovereign.canMarkSoul() && ::PaleSovereign.canMarkEnemy(t.getEntity())
    && !(::PaleSovereign.oath() == ::PaleSovereign.Oath.Scourge && ::PaleSovereign.soulboundFull(::PaleSovereign.chainClass(t.getEntity()))) ? 8.5 + (t.getEntity().getSkills().hasSkill("racial.champion") ? 1 : 0) : 0);
A.add("pale_corpse_shot", "Enemies", function(c, s, t) {
    if (!::Autopilot.conf("paleAutoCorpseShot") || ::BGP.Necro.getCorpse(t) != null) return 0;
    local smart = ::Autopilot.conf("bgpSmartFrontline");
    if (!smart && A.countNear(c.Enemies, t) < 2) return 0;
    local maxShots = 3;
    try { maxShots = ::Autopilot.conf("paleAutoCorpseShotLimit").tointeger(); } catch (e) {}
    local usedShots = (S.Battle != null && "CorpseShots" in S.Battle) ? S.Battle.CorpseShots : 0;
    if (maxShots <= 0 || usedShots >= maxShots) return 0;
    if (smart) {
        // Dedicated archers/crossbowmen, Mentor (who must summon/cast Curse & CE), engaged melee units, and fatigued bros stick to their core roles.
        if (c.Actor.isArmedWithRangedWeapon() || S.isChief(c.Actor) || c.Engaged) return 0;
        local availFat = c.Actor.getFatigueMax() - c.Actor.getFatigue();
        if (c.Actor.getFatigue() > c.Actor.getFatigueMax() * 0.55 || availFat < s.getFatigueCost() + 14) return 0;
        if (c.Origin.getDistanceTo(t) >= ::Const.Combat.DiversionMinDist && A.countNear(c.Allies, t) != 0) return 0;

        local enemy = t.getEntity();
        // Inspect enemy cluster density & Curse of Ages status inside the 7-tile blast radius centered on t.
        local enemiesNear = 0;
        local cursedNear = 0;
        local moraleVulnNear = 0;
        foreach (et in c.Enemies) {
            if (et.getDistanceTo(t) > 1) continue;
            local foe = et.getEntity();
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || S.Flight.isAirborne(foe)) continue;
            ++enemiesNear;
            if (foe.getSkills().hasSkill("effects.bgp_curse_of_ages")) ++cursedNear;
            if (!foe.getFlags().has("undead")) ++moraleVulnNear;
        }

        // Check whether Mentor can follow up with Corpse Explosion, Curse of Ages, or full-HP Raise Dead on tile t.
        local chief = S.chief();
        local inMentorBlastRange = false;
        local inMentorRaiseRange = false;
        local mentorHasCurse = false;
        if (chief != null && !::MSU.isNull(chief) && chief.isAlive() && !chief.isDying() && chief.isPlacedOnMap()) {
            local ct = chief.getTile();
            local ce = chief.getSkills().getSkillByID("actives.bgp_corpse_explosion");
            if (ce != null && !ce.isHidden() && !chief.isTurnDone() && !chief.getCurrentProperties().IsStunned
                && ce.isUsable() && ce.isAffordable() && ct.getDistanceTo(t) <= ce.getMaxRange())
                inMentorBlastRange = true;
            local cu = chief.getSkills().getSkillByID("actives.bgp_necro_curse_of_ages");
            if (cu != null && !cu.isHidden() && !chief.isTurnDone() && !chief.getCurrentProperties().IsStunned
                && cu.isUsable() && cu.isAffordable() && ct.getDistanceTo(t) <= cu.getMaxRange())
                mentorHasCurse = true;
            local rs = chief.getSkills().getSkillByID("actives.bgp_necro_raise");
            if (rs != null && !rs.isHidden() && !chief.isTurnDone() && !chief.getCurrentProperties().IsStunned
                && rs.isUsable() && rs.isAffordable() && ct.getDistanceTo(t) <= rs.getMaxRange())
                inMentorRaiseRange = true;
        }

        // Gen 62 (`g62_corpse_val_split`): Scourge `pale_corpse_shot` spawns an embalmed `PaleShot` corpse
        // that raises at 100% full HP + 41/41 Flesh of Iron temporary armor!
        // Enable early/mid-game "Corpse Shot + Raise Full-HP Ironclad Zombie" combo on:
        //   1) Lethal (`<= 20` HP) targets in Mentor raise range (kills immediately -> empty tile -> same-round Raise!);
        //   2) Unengaged (`zoc == 0`), non-ranged, unrooted, unstunned approaching melee enemies in Rounds 1-7 when undead < 7!
        local corpses = c.Behavior.targets(c, "Corpses");
        local paleShotCorpses = 0;
        foreach (ct in corpses) {
            local cp = ::BGP.Necro.getCorpse(ct);
            if (cp != null && ("PaleShot" in cp) && cp.PaleShot)
                ++paleShotCorpses;
        }
        local aliveUndead = 0;
        foreach (at in c.Allies) {
            local u = at.getEntity();
            if (u != null && u.getFaction() == ::Const.Faction.PlayerAnimals && u.getFlags().has("undead"))
                ++aliveUndead;
        }
        local isLethalShot = enemy != null && enemy.getHitpoints() <= 20 && inMentorRaiseRange;
        local isUnengMeleeSeed = enemy != null && ::Time.getRound() <= 7 && aliveUndead < 7 && paleShotCorpses < 2
            && inMentorRaiseRange && !enemy.isArmedWithRangedWeapon() && !enemy.getFlags().has("skeleton")
            && !enemy.getCurrentProperties().IsRooted && !enemy.getCurrentProperties().IsStunned
            && A.zone(enemy, t) == 0;
        if (enemiesNear < 2 && !isLethalShot && !isUnengMeleeSeed) return 0;

        // Avoid redundant corpse stacking: skip if an existing corpse is adjacent AND already covers this cluster equally well
        // (except lethal PaleShot when the adjacent corpse is currently blocked by an actor).
        foreach (corpse in corpses) {
            if (corpse.getDistanceTo(t) <= 1) {
                local cEnemies = 0;
                local cCursed = 0;
                foreach (et in c.Enemies) {
                    if (et.getDistanceTo(corpse) > 1) continue;
                    local foe = et.getEntity();
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    ++cEnemies;
                    if (foe.getSkills().hasSkill("effects.bgp_curse_of_ages")) ++cCursed;
                }
                if (enemiesNear < cEnemies + 2 && cursedNear < cCursed + 2 && !(isLethalShot && corpse.IsOccupiedByActor))
                    return 0;
            }
        }

        // Distance & role safety: keep unshielded 1-tile melee from throwing at dist <= 2 or when they can already step-and-strike
        // in melee this turn on <4 clumps; shieldbearers (with AP left for Shieldwall) and 2-tile polearms can safely seed combos from dist >= 2.
        local myNearest = A.nearest(c.Enemies, c.Origin);
        local isShield = ::BGP.hasShield(c.Actor);
        local isPolearm = !isShield && c.Actor.getIdealRange() >= 2;
        if (isShield) {
            if (myNearest < 2) return 0;
            if (myNearest==2) {
                local wall=c.Actor.getSkills().getSkillByID("actives.shieldwall");
                if (wall==null || wall.isHidden() || !wall.isUsable() || !A.canSequence(c.Actor,s,wall)) return 0;
            }
        } else if (isPolearm) {
            if (myNearest < 2) return 0;
        } else {
            if (myNearest <= 2) return 0;
            if (myNearest == 3 && c.Actor.getActionPoints() >= 8 && enemiesNear < 4 && !isLethalShot) return 0;
        }

        local hit = A.weaponChance(s, t);
        // 1. Strongly prioritize ultra-dense 5+ enemy clusters (5-7 enemies in the 7-tile blast zone) for Curse + Corpse Explosion combos!
        if (inMentorBlastRange && enemiesNear >= 5) {
            if (cursedNear >= 2)
                return 8.0 + 0.90 * ::Math.min(7, enemiesNear) + 0.65 * ::Math.min(5, cursedNear)
                    + (moraleVulnNear >= 2 ? 0.45 : 0.0) + 0.20 * hit;
            return 7.3 + 0.90 * ::Math.min(7, enemiesNear) + (mentorHasCurse ? 0.55 : 0.0)
                + (moraleVulnNear >= 2 ? 0.45 : 0.0) + 0.20 * hit;
        }
        // 2. Lethal Corpse Shot in Mentor raise range: kills foe immediately -> empty tile -> Mentor raises 100%-HP Ironclad Zombie!
        if (isLethalShot) {
            return 8.4 + 0.60 * ::Math.min(6, enemiesNear) + 0.20 * hit;
        }
        // 3. Secondary 4-enemy clusters: solid combo setup when no 5+ clump is reachable.
        if (inMentorBlastRange && enemiesNear == 4) {
            if (cursedNear >= 2)
                return 6.0 + 0.55 * ::Math.min(4, cursedNear) + (moraleVulnNear >= 2 ? 0.35 : 0.0) + 0.20 * hit;
            if (corpses.len() < 4)
                return 5.4 + (mentorHasCurse ? 0.45 : 0.0) + (moraleVulnNear >= 2 ? 0.35 : 0.0) + 0.20 * hit;
        }
        // 4. Approaching unengaged melee seed: enemy steps off tile t on its turn -> Mentor raises 100%-HP + 41/41 Ironclad Zombie!
        if (isUnengMeleeSeed) {
            return (aliveUndead < 5 ? 6.3 : 4.7) + 0.55 * ::Math.min(3, enemiesNear)
                + (enemy.isTurnDone() ? 0.0 : 0.60) + 0.20 * hit;
        }
        // 5. Low-priority 3-enemy clusters (only when few corpses exist and no 4+ dense clump is in range).
        if (inMentorBlastRange && enemiesNear == 3 && corpses.len() < 3) {
            if (cursedNear >= 2)
                return 4.1 + 0.35 * cursedNear + 0.20 * hit;
            return 3.8 + (mentorHasCurse ? 0.25 : 0.0) + (moraleVulnNear >= 2 ? 0.20 : 0.0) + 0.20 * hit;
        }
        // 6. Fallback early corpse-seeding on 2-enemy tiles only when very few corpses (< 2) exist; penalize stationary ranged foes!
        if (corpses.len() < 2 && enemiesNear >= 2) {
            if (isShield && (::Time.getRound() > 3 && myNearest <= 4)) return 0;
            local isRangedTarget = enemy != null && enemy.isArmedWithRangedWeapon();
            return 3.0 + 0.25 * hit + 0.20 * ::Math.min(3, enemiesNear) - (isRangedTarget ? 1.20 : 0.0);
        }
        return 0;
    }
    foreach (corpse in c.Behavior.targets(c, "Corpses")) if (corpse.getDistanceTo(t) <= 1) return 0;
    if (c.Origin.getDistanceTo(t) >= ::Const.Combat.DiversionMinDist && A.countNear(c.Allies, t) != 0) return 0;
    return 1.7 + A.weaponChance(s, t) + 0.35 * ::Math.min(4, A.countNear(c.Enemies, t));
});
A.add("pale_heavy_stomp", "Enemies", function(c, s, t) {
    local canStun = !t.getEntity().getCurrentProperties().IsImmuneToStun && !t.getEntity().getCurrentProperties().IsStunned;
    return A.weaponChance(s, t) * (3.2 + (canStun ? 1.2 : 0) + (A.countNear(c.Enemies, t) > 1 ? 1.15 : 0));
});
A.add("pale_rending_pounce", "Enemies", function(c, s, t) {
    local landing = s.getLanding(c.Origin, t);
    if (landing == null || !S.isSafeChampionStep(c.Behavior, c.Actor, landing, c.Origin, ::Math.max(1, A.zone(c.Actor, c.Origin)))) return 0;
    local hits = ::Math.min(4, s.getAttackCount(c.Actor));
    return A.weaponChance(s, t) * (2.2 + hits + (c.Origin.getDistanceTo(t) == 2 ? 1.0 : 0));
});
A.add("pale_arrow_rain", "Centers", function(c, s, t) {
    local value = 0.0;
    local count = 0;
    foreach (enemy in c.Enemies) if (enemy.getDistanceTo(t) <= 1) {
        value += 1.1 + A.weaponChance(s, enemy);
        ++count;
    }
    return count >= 2 ? value : 0;
});
A.add("darkflight", "Centers", function(c, s, t) {
    if (!S.isBloodSoulbound(c.Actor) || t == null || !t.IsEmpty || c.Behavior.hasNegativeTileEffect(t, c.Actor))
        return 0;
    local d = c.Origin.getDistanceTo(t);
    if (d < 2)
        return 0;
    local dstZoC = A.zone(c.Actor, t);
    if (dstZoC > 1 || c.Actor.getHitpointsPct() < 0.60)
        return 0;
    local alliesNear = A.countNear(c.Allies, t, 3);
    if (alliesNear == 0 && ::Time.getRound() <= 2)
        return 0;
    local hasAdjRanged = false;
    foreach (et in c.Enemies) {
        if (et.getDistanceTo(t) == 1) {
            local foe = et.getEntity();
            if (foe != null && !::MSU.isNull(foe) && foe.isArmedWithRangedWeapon()) {
                hasAdjRanged = true;
                break;
            }
        }
    }
    if (!hasAdjRanged)
        return 0;
    return 3.5 + (d >= 3 ? 0.5 : 0.0) + (c.Engaged ? -0.4 : 0.3);
});

S.Mod.hook("scripts/skills/actives/pale_corpse_shot", function(q) {
    q.onUse = @(__original) function(_user, _tile) {
        local ret = __original(_user, _tile);
        if (ret && S.Battle != null)
            S.Battle.CorpseShots = ("CorpseShots" in S.Battle ? S.Battle.CorpseShots : 0) + 1;
        return ret;
    };
});

S.Mod.hook("scripts/ai/tactical/behaviors/ai_engage_ranged", function(q) {
    q.m.PossibleSkills.push("actives.pale_weaken");
});

// Keep staff attacks from pulling the mentor past the units screening him.
local function advanceMult(actor, destination, enemy) {
    local origin = actor.getTile(), target = enemy.getTile();
    local distance = destination.getDistanceTo(target);
    if (origin.ID == destination.ID || distance >= origin.getDistanceTo(target) || distance > 3) return 1.0;
    foreach (nearby in ::std.Tile.iterAdjacent(destination)) {
        if (!nearby.IsOccupiedByActor || nearby.ID == origin.ID || nearby.getDistanceTo(target) >= distance) continue;
        if (nearby.getEntity().isAlliedWith(actor)) return 1.0;
    }
    if (distance <= 2) {
        foreach (nearby in ::std.Tile.iterAdjacent(origin)) {
            if (nearby.IsOccupiedByActor && nearby.getEntity().isAlliedWith(actor)
                && nearby.getDistanceTo(target) < origin.getDistanceTo(target)) return 0.0;
        }
    }
    if (actor.getSkills().hasSkill("effects.pale_crusader_indicted"))
        return 0.05;
    return actor.getHitpointsPct() <= 0.55 ? 0.12 : 0.32;
}
S.Mod.hook("scripts/ai/autopilot_step_n_hit", function(q) {
    q.snh_scorePlan = @(__original) function(actor, enemy, skill, cost, tile) {
        local score = __original(actor, enemy, skill, cost, tile);
        return score > 0 && S.isChief(actor) ? score * advanceMult(actor, tile, enemy) : score;
    };
});
S.Mod.hook("scripts/ai/tactical/behaviors/ai_engage_melee", function(q) {
    q.evaluate = @(__original) function(actor) {
        if (this.m.Thread != null && this.m.Thread.getstatus() == "dead")
            this.m.Thread = null;
        local done;
        try { done = __original(actor); }
        catch (e) {
            // A target can disappear between native generator yields (getID), or an unreachable fortified cliff/palisade path
            // can return a null path end (IsEmpty). Always clear dead coroutines so the engine never loops on "resuming dead generator"!
            local threadDead = this.m.Thread != null && this.m.Thread.getstatus() == "dead";
            if (threadDead) {
                this.m.Thread = null;
                this.m.TargetTile = null;
                this.m.TargetActor = null;
                this.m.Score = 0;
            }
            if (threadDead && (e == "the index 'getID' does not exist"
                || e == "the index 'IsEmpty' does not exist"
                || e == "resuming dead generator"))
                return true;
            throw e;
        }
        if (done && this.m.Score > 0 && S.isChief(actor) && ::Autopilot.isUnderAIControl(actor)
            && this.m.TargetTile != null && !::MSU.isNull(this.m.TargetActor) && this.m.TargetActor.isAlive() && this.m.TargetActor.isPlacedOnMap())
            this.m.Score *= advanceMult(actor, this.m.TargetTile, this.m.TargetActor);
        return done;
    };
});
