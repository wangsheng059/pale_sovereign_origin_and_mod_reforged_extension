// Necromancer (Champion / Scourge) and unique background perk tactical action scorers.
local A = ::BGP.Autopilot;

A.add("bgp_necro_raise", "Corpses", function(c, s, t) {
    local distance = A.nearest(c.Enemies, t);
    local pressure = A.zone(c.Actor, t);
    // Huge tactical bonus for raising a corpse adjacent to an enemy archer/caster (lock in ZoC)
    // or blocking an enemy closing in on our Mentor/ranged backline!
    local shutdownBonus = 0.0;
    local backlineScreenBonus = 0.0;
    local brothers = ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
    foreach (et in c.Enemies) {
        if (et.getDistanceTo(t) > 1) continue;
        local foe = et.getEntity();
        if (shutdownBonus == 0.0 && (foe.isArmedWithRangedWeapon() || foe.getSkills().hasSkill("actives.raise_undead")
            || foe.getSkills().hasSkill("actives.root") || foe.getSkills().hasSkill("actives.insect_swarm")
            || foe.getSkills().hasSkill("actives.horror") || foe.getSkills().hasSkill("actives.hex")))
        {
            shutdownBonus = 2.4;
        }
        if (backlineScreenBonus == 0.0 && foe.getMoraleState() != ::Const.MoraleState.Fleeing)
        {
            foreach (bro in brothers)
            {
                if (::MSU.isNull(bro) || !bro.isAlive() || !bro.isPlacedOnMap()) continue;
                if ((A.Frontline.isCasterRole(bro) || A.Frontline.isRangedRole(bro)) && et.getDistanceTo(bro.getTile()) <= 3)
                {
                    backlineScreenBonus = 2.0;
                    break;
                }
            }
        }
    }
    local aliveUndead = 0;
    foreach (at in c.Allies) {
        local u = at.getEntity();
        if (u != null && u.getFaction() == ::Const.Faction.PlayerAnimals && u.getFlags().has("undead"))
            ++aliveUndead;
    }
    local enemyHasNecro = false;
    local liveEnemies = 0;
    foreach (et in c.Enemies) {
        local foe = et.getEntity();
        if (foe.getMoraleState() != ::Const.MoraleState.Fleeing) ++liveEnemies;
        if (foe.getSkills().hasSkill("actives.raise_undead")) enemyHasNecro = true;
    }
    if (liveEnemies == 0 && ::Tactical.Entities.isEnemyRetreating()) return 0;
    // Prioritize Raise Dead while building/rebuilding the undead frontline, and aggressively deny high-value corpses vs enemy Necromancers!
    local smart = ::Autopilot.conf("bgpSmartFrontline");
    local isScourge = c.Actor.getSkills().hasSkill("actives.bgp_corpse_explosion");
    local corpseObj = ::BGP.Necro.getCorpse(t);
    local cInfo = ::BGP.Necro.getInfo(corpseObj);
    local isPaleShot = corpseObj != null && ("PaleShot" in corpseObj) && corpseObj.PaleShot;
    local urgencyBonus = 0.0;
    local hotspotAdj = 0.0;
    local cVal = smart ? A.raiseCorpseValue(t, isScourge) : A.corpseValue(t);
    if (smart) {
        // Gen 62 (`g62_champ_corpse_discipline`): When Lich King is missing Graft-1 Bone Plating + Thorns (`effects.bgp_graft_bone`)
        // and only ONE non-shutdown corpse sits adjacent to Lich King, reserve it for `bgp_necro_flesh_reforge`!
        if (!isScourge && c.Actor.getSkills().hasSkill("actives.bgp_necro_flesh_reforge")
            && aliveUndead >= 3 && !enemyHasNecro && shutdownBonus == 0.0 && backlineScreenBonus == 0.0)
        {
            foreach (at in c.Allies) {
                local u = at.getEntity();
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying()) continue;
                local isChampPet = ::BGP.Champion.isGuard(u);
                if (!isChampPet) {
                    try { isChampPet = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isDeployed(::PaleSovereign.mainPet(), u); } catch (e) {}
                }
                if (isChampPet && !u.getSkills().hasSkill("effects.bgp_graft_bone")
                    && c.Origin.getDistanceTo(at) <= 6 && at.getDistanceTo(t) <= 1)
                {
                    local adjLichCorpses = 0;
                    foreach (ct2 in c.Behavior.targets(c, "Corpses")) {
                        if (at.getDistanceTo(ct2) <= 1) ++adjLichCorpses;
                    }
                    if (adjLichCorpses <= 1)
                        return 0;
                    break;
                }
            }
        }
        if (aliveUndead < 4)
            urgencyBonus = 2.2;
        else if (aliveUndead < 6 && ::Time.getRound() >= 2)
            urgencyBonus = 1.2;
        // Champion-route casters rely on Raise Dead to maintain meatshields alongside Lich King (no Curse/CE).
        if (aliveUndead < 5 && !isScourge)
            urgencyBonus += (shutdownBonus == 0.0 && !enemyHasNecro && backlineScreenBonus == 0.0) ? 0.8 : 1.0;
        if (enemyHasNecro) {
            urgencyBonus += 2.2;
            // Steal Fallen Hero / heavy-armor corpses FIRST before the enemy Necromancer raises them!
            if (cInfo != null && (cInfo.MaxHP >= 130 || cInfo.Armor >= 140))
                urgencyBonus += 1.5;
        }
        // Gen 58: Zero-sum calibrated Frontline Threat Hotspot corpse ranking — prioritizes corpses pinning elite/Champion threats
        // or relieving outnumbered/wounded brothers near the frontline hotspot WITHOUT inflating Raise Dead above Reforge/Infusion/CE!
        if (!("ThreatHotspot" in c.Cache))
            c.Cache.ThreatHotspot <- A.Frontline.computeFrontlineThreatHotspot(c.Origin, c.Enemies, brothers);
        local hot = c.Cache.ThreatHotspot;
        local adjElite = false;
        foreach (et in c.Enemies) {
            if (et.getDistanceTo(t) > 1) continue;
            local foe = et.getEntity();
            if (foe != null && !::MSU.isNull(foe) && foe.getMoraleState() != ::Const.MoraleState.Fleeing
                && (foe.getSkills().hasSkill("racial.champion") || A.Frontline.foeOffenseThreat(foe) >= 1.25)) {
                adjElite = true;
                break;
            }
        }
        if (adjElite) hotspotAdj += 0.45;
        local relievesBro = false;
        foreach (bro in brothers) {
            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || bro.isDying() || !bro.isPlacedOnMap()) continue;
            if (A.Frontline.isCasterRole(bro) || A.Frontline.isRangedRole(bro)) continue;
            local bt = bro.getTile();
            if (bt.getDistanceTo(t) <= 2
                && (bt.getZoneOfControlCountOtherThan(bro.getAlliedFactions()) >= 2 || bro.getHitpointsPct() <= 0.60)) {
                relievesBro = true;
                break;
            }
        }
        if (relievesBro) hotspotAdj += 0.40;
        if (hot.Tile != null) {
            local hd = t.getDistanceTo(hot.Tile);
            hotspotAdj += (hd <= 2 ? 0.30 : (hd <= 4 ? 0.10 : -0.35));
        }
        hotspotAdj = ::Math.maxf(-0.45, ::Math.minf(0.75, hotspotAdj));
    }
    local baseDistScore = smart
        ? (distance <= 1 ? 7.25 : distance == 2 ? 6.75 : distance <= 5 ? 5.75 : 3.2)
        : (distance <= 2 ? 7.0 : distance <= 5 ? 5.9 : 3.2);
    local score = baseDistScore + cVal * 1.6 + shutdownBonus + backlineScreenBonus + urgencyBonus + hotspotAdj
        + (c.Engaged && c.Origin.getDistanceTo(t) <= 2 ? 0.9 : 0)
        - (pressure > 2 ? 0.65 : 0) - (c.Behavior.hasNegativeTileEffect(t, c.Actor) ? 1.1 : 0);
    if (smart) {
        // Scourge: preserve heavy-plate non-PaleShot corpses sitting inside >= 3 active enemies for Curse + Corpse Explosion shrapnel!
        if (isScourge && !isPaleShot && cInfo != null && cInfo.Armor >= 135 && aliveUndead >= 4
            && !enemyHasNecro && shutdownBonus == 0.0 && backlineScreenBonus == 0.0 && c.Origin.getDistanceTo(t) <= 6)
        {
            local nearBlastE = 0;
            local nearLivingE = 0;
            foreach (et in c.Enemies) {
                local foe = et.getEntity();
                if (et.getDistanceTo(t) <= 1 && foe.getMoraleState() != ::Const.MoraleState.Fleeing) {
                    ++nearBlastE;
                    if (!foe.getFlags().has("undead")) ++nearLivingE;
                }
            }
            if (nearBlastE >= 3 && nearLivingE >= 2)
                score -= 2.2;
        }
        // Well-armored raises can hold space even when the combat hotspot is distant.
        if (!isScourge && shutdownBonus == 0.0 && !enemyHasNecro && backlineScreenBonus == 0.0
            && aliveUndead >= 5 && distance >= 3)
        {
            local remainingArmor = cInfo == null ? 0 : cInfo.Armor;
            local raisedHP = cInfo == null ? 0 : ::Math.floor(cInfo.MaxHP * ::BGP.Necro.RaisePct);
            if (!isPaleShot && remainingArmor + raisedHP < 90)
                score = ::Math.minf(11.4, score - 1.2);
        }
        // Endgame cleanup throttle (keep full-HP PaleShot raises & early/mid-late Scourge raises active!):
        if ((liveEnemies <= 2 || (liveEnemies <= 3 && ::Time.getRound() >= 14))
            && !enemyHasNecro && aliveUndead >= 4 && backlineScreenBonus == 0.0 && !isPaleShot)
        {
            score *= 0.65;
        }
    }
    // On Champion route, if Lich King / Eternal Guard is freshly revived or low-HP (<= 55%) and missing Possess or Infusion,
    // or missing Bone/Tendon graft with an adjacent corpse ready, yield below Possess (13.2) / Infusion (13.1) / Reforge (12.95)!
    if (smart && backlineScreenBonus == 0.0 && !isScourge) {
        local canPossess = false;
        local canInfuse = false;
        local canReforge = false;
        local pSk = c.Actor.getSkills().getSkillByID("actives.possess_undead");
        if (pSk != null && !pSk.isHidden() && pSk.isUsable() && pSk.isAffordable() && !c.Actor.getSkills().hasSkill("effects.possessing_undead"))
            canPossess = true;
        local iSk = c.Actor.getSkills().getSkillByID("actives.bgp_necro_infusion");
        if (iSk != null && !iSk.isHidden() && iSk.isUsable() && iSk.isAffordable())
            canInfuse = true;
        local rSk = c.Actor.getSkills().getSkillByID("actives.bgp_necro_flesh_reforge");
        if (rSk != null && !rSk.isHidden() && rSk.isUsable() && rSk.isAffordable())
            canReforge = true;
        if (canPossess || canInfuse || canReforge) {
            foreach (at in c.Allies) {
                local u = at.getEntity();
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying()) continue;
                local isChampPet = ::BGP.Champion.isGuard(u);
                if (!isChampPet) {
                    try { isChampPet = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isDeployed(::PaleSovereign.mainPet(), u); } catch (e) {}
                }
                if (isChampPet) {
                    if (u.getHitpointsPct() <= 0.55) {
                        local needP = canPossess && !u.getSkills().hasSkill("effects.possessed_undead")
                            && pSk.isUsableOn(at) && !A.canSequence(c.Actor,s,pSk);
                        local needI = canInfuse && !u.getSkills().hasSkill("effects.bgp_necro_infusion")
                            && iSk.isUsableOn(at) && !A.canSequence(c.Actor,s,iSk);
                        if (needP || needI) {
                            score = ::Math.minf(score, 12.6);
                            break;
                        }
                    }
                    if (canReforge && at.getDistanceTo(t) <= 1 && c.Origin.getDistanceTo(at) <= rSk.getMaxRange()
                        && (!u.getSkills().hasSkill("effects.bgp_graft_bone") || !u.getSkills().hasSkill("effects.bgp_graft_tendon")))
                    {
                        score = ::Math.minf(score, 11.2);
                        break;
                    }
                }
            }
        }
    }
    return score;
});
// Each component independently rolls a head hit (25%). With zero direct
// damage the second hit only profits from wear if it hits the same location.
// Use this estimate for target ranking, never to mutate the real corpse or armor.
A.blastForecast <- function(target,blast,armorEfficiency,spell=null)
{
    local props=target.getCurrentProperties(), sk=target.getSkills();
    local result={HP=0.0,Wear=0.0,Kill=0.0};
    // applyBlast sends spell hits with no weapon-use record. They bypass
    // physical wards, while the first actual attack can spend a royal guard's shield.
    if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.Flight.isAirborne(target)) return result;
    local blocked=sk.hasSkill("effects.pale_guard_shield")?1:0;
    local bones=sk.hasSkill("effects.rf_bone_platings");
    local body=target.getArmor(::Const.BodyPart.Body), head=target.getArmor(::Const.BodyPart.Head);
    local hp=target.getHitpoints(), baseMult=props.DamageReceivedTotalMult;
    local damageScale=baseMult*props.DamageReceivedRegularMult, wearScale=baseMult*props.DamageReceivedArmorMult;
    if (spell!=null)
    {
        if (spell.isUsingHitchance())
        {
            local defense=A.defenseFactors(sk);
            damageScale*=defense.HP; wearScale*=defense.Wear;
        }
        damageScale*=spell.isRanged()?props.DamageReceivedRangedMult:props.DamageReceivedMeleeMult;
    }
    local function segment(raw,armor,wear)
    {
        if (raw<=0 || armor>wear) return 0.0;
        local loss=::Math.maxf(0.0,(raw-props.DamageRegularReduction)*damageScale-wear);
        if ("Elemental" in ::getroottable() && loss>0 && loss<1 && ::Elemental.minimumDamage()) return 1.0;
        return ::Math.floor(loss+0.5);
    }
    foreach (firstHead in [false,true]) foreach (nextHead in [false,true])
    {
        local chance=(firstHead?0.25:0.75)*(nextHead?0.25:0.75);
        local armor=firstHead?head:body, other=nextHead?head:body;
        local first=blocked>0 || !firstHead && bones?0:blast.Blunt;
        local wear=::Math.minf(armor,first*wearScale);
        local loss=segment(first,armor,wear);
        if (nextHead==firstHead) other-=wear;
        if (blast.Cutting>0 && (blocked==0 || blast.Blunt>0) && loss<hp && !(bones && (firstHead || blast.Blunt<=0) && !nextHead))
        {
            local nextWear=::Math.minf(other,blast.Cutting*armorEfficiency*wearScale);
            wear+=nextWear;
            loss+=segment(blast.Cutting,other,nextWear);
        }
        result.HP+=chance*::Math.minf(hp,loss);
        result.Wear+=chance*wear;
        if (loss>=hp) result.Kill+=chance;
    }
    return result;
};

A.add("bgp_corpse_explosion", "Corpses", function(c, s, t) {
    local corpse = ::BGP.Necro.getCorpse(t);
    if (::BGP.Necro.isGuardCorpse(corpse)) return 0;
    local blast = s.getBlast(corpse, c.Actor);
    if (blast == null) return 0;
    local smart = ::Autopilot.conf("bgpSmartFrontline");
    local value = 0.0;
    local hits = 0;
    local armoredHits = 0;
    local lethalCount = 0, savesAlly=false;
    local moraleVulnerableHits = 0;
    local goblinHits = 0;
    local cursedHits = 0;
    foreach (tile in c.Enemies) {
        if (tile.getDistanceTo(t) > 1) continue;
        local enemy = tile.getEntity();
        if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.Flight.isAirborne(enemy)) continue;
        ++hits;
        if (enemy.getArmor(::Const.BodyPart.Body) >= 130) ++armoredHits;
        if (!enemy.getFlags().has("undead")) ++moraleVulnerableHits;
        if (enemy.getFlags().has("goblin")) ++goblinHits;
        if (enemy.getSkills().hasSkill("effects.bgp_curse_of_ages")) ++cursedHits;
        if (!smart) {
            value += 1.1 + ::Math.minf(1.8, (blast.Blunt + blast.Cutting * 0.45) / 35.0);
            if (enemy.getHitpoints() <= blast.Blunt * 0.65) {value+=1.6; ++lethalCount;}
            continue;
        }
        local key="blast."+enemy.getID()+"."+blast.Blunt+"."+blast.Cutting;
        if (!(key in c.Cache)) c.Cache[key] <- A.blastForecast(enemy,blast,s.m.ArmorEfficiency,s);
        local estimate=c.Cache[key], active=enemy.getMoraleState()!=::Const.MoraleState.Fleeing && !enemy.getCurrentProperties().IsStunned;
        value+=(0.8+::Math.minf(2.4,(estimate.HP+estimate.Wear*0.35)/27.0)+estimate.Kill*2.5)*(active?1.0:0.55);
        if (estimate.Kill>=0.55) {
            ++lethalCount;
            if (active && !enemy.isTurnDone() && estimate.Kill>=0.75) {
                if (tile.getDistanceTo(c.Origin)==1) savesAlly=true;
                foreach (at in c.Allies)
                    if (tile.getDistanceTo(at)==1 && at.IsOccupiedByActor && at.getEntity().getHitpointsPct()<=0.35) savesAlly=true;
            }
        }
    }
    if (smart) {
        if (hits < 2 && lethalCount == 0)
            return 0;
        local aliveUndead = 0;
        foreach (at in c.Allies) {
            local u = at.getEntity();
            if (u != null && u.getFaction() == ::Const.Faction.PlayerAnimals && u.getFlags().has("undead"))
                ++aliveUndead;
        }
        local totalCorpses = c.Behavior.targets(c, "Corpses").len();
        local enemyHasNecro = false;
        foreach (et in c.Enemies) {
            if (et.getEntity().getSkills().hasSkill("actives.raise_undead")) { enemyHasNecro = true; break; }
        }
        // A real double kill or a rescue can be worth the corpse even with a small army.
        if (lethalCount>=2 || savesAlly && lethalCount>=1)
            return ::Math.maxf(value,14.0+::Math.min(3,lethalCount)*1.7+(savesAlly?2.0:0.0));
        local ancPhalanxBlast = (moraleVulnerableHits == 0 && !enemyHasNecro && aliveUndead >= 5 && hits >= 4 && cursedHits >= 2);
        // Gen 53/64 tiered detonation thresholds:
        // - >= 5 enemies OR >= 4 Cursed/armored/thick-screen enemies (including pure-skeleton Ancient15 phalanxes!): HIGH priority detonation.
        // - Other 4-enemy clusters: moderate priority once undead frontline >= 6 or corpses plentiful.
        // - <= 3 enemies: HEAVILY DEMOTED (only fires on 2+ instant multi-kill or when nothing else useful is available).
        local cursedCombo4 = ancPhalanxBlast || (hits >= 4 && cursedHits >= 2 && (moraleVulnerableHits >= 2 || cursedHits >= 3)
            && (aliveUndead >= 5 || (aliveUndead >= 4 && (totalCorpses >= 4 || lethalCount >= 2))));
        if (lethalCount == 0 && aliveUndead < 5 && totalCorpses <= 2 && !cursedCombo4)
            return 0;
        if (goblinHits == hits && !cursedCombo4 && (aliveUndead < 6 || (lethalCount < 2 && (hits < 5 || aliveUndead < 7))))
            value *= 0.50;
        if (moraleVulnerableHits == 0) {
            if (enemyHasNecro) {
                if (aliveUndead < 6 && hits < 5 && lethalCount < 2)
                    return 0;
                if (hits >= 5 && cursedHits >= 3 && aliveUndead >= 5)
                    value += 2.6;
                else if (lethalCount >= 2 && aliveUndead >= 5)
                    value += 1.2;
                else if (hits >= 5 && aliveUndead >= 7)
                    value += 1.4;
                else {
                    if (totalCorpses <= 4 || aliveUndead < 7)
                        return 0;
                    value *= 0.40;
                }
            } else {
                // Gen 64 (`g64_ancient_pike_ce_breach`): Against pure-skeleton Ancient15 (`!enemyHasNecro`, where stripped skeleton corpses make poor frontliners),
                // unlock full >= 4-skeleton AoE Blunt + Stagger + Curse armor-strip Corpse Explosion once `aliveUndead >= 5`!
                if (hits >= 5 && aliveUndead >= 5)
                    value += 2.6;
                else if (hits >= 4 && aliveUndead >= 5 && (cursedHits >= 2 || totalCorpses >= 3 || lethalCount >= 1))
                    value += (cursedHits >= 2 ? 2.6 : 1.4);
                else if (lethalCount >= 2 && aliveUndead >= 4)
                    value += 1.2;
                else {
                    if (totalCorpses <= 4 || aliveUndead < 6)
                        return 0;
                    value *= 0.55;
                }
            }
        }
        // Protect our undead frontline: when fewer than 4 undead are alive, NEVER blow up corpses!
        local isPaleShot = ("PaleShot" in corpse) && corpse.PaleShot;
        local heavyCorpse = blast.Cutting >= 40;
        local ancReady4 = (moraleVulnerableHits == 0 && !enemyHasNecro && aliveUndead >= 5 && (hits >= 5 || totalCorpses >= 3 || lethalCount >= 1));
        if (aliveUndead < 4) {
            return 0;
        } else if (c.Engaged && aliveUndead < 6 && lethalCount == 0 && !ancPhalanxBlast) {
            value = ::Math.minf(5.0, value * 0.40);
        } else if (cursedCombo4) {
            // High-value payoff for >= 4 enemy Cursed cluster detonation!
            value += 4.8 + 0.60 * ::Math.min(5, cursedHits) + ::Math.minf(2.4, (hits - 4) * 0.85)
                + (armoredHits >= 2 ? 0.9 : 0.0) + (moraleVulnerableHits >= 3 ? 0.8 : 0.0);
        } else if (hits >= 4 && (aliveUndead >= 5 || totalCorpses >= 4) && (moraleVulnerableHits >= 2 || lethalCount >= 1 || cursedHits >= 2 || ancReady4)) {
            value += 4.0 + ::Math.minf(2.4, (hits - 4) * 0.85) + (armoredHits >= 2 ? 0.9 : 0.0)
                + (moraleVulnerableHits >= 3 ? 0.8 : 0.0) + (cursedHits >= 2 ? 1.5 : 0.0);
        } else if (hits == 4 && lethalCount < 2) {
            local cap4 = (aliveUndead >= 6 && totalCorpses >= 3) ? 9.2 : 7.6;
            value = ::Math.minf(cap4, value * 0.72);
        } else if (hits <= 3 && lethalCount < 2) {
            // Heavily demote 2-3 enemy non-multi-kill detonations strictly below Raise Dead & Weaken!
            local cap3 = (hits == 3 && cursedHits >= 2 && aliveUndead >= 7 && totalCorpses >= 5) ? 5.0 : 3.6;
            value = ::Math.minf(cap3, value * (hits == 3 && cursedHits >= 2 ? 0.42 : 0.32));
        } else if ((goblinHits == hits && aliveUndead < 6)
            || (aliveUndead < 5 && lethalCount < 2)
            || (heavyCorpse && aliveUndead < 6 && totalCorpses <= 3 && lethalCount < 2)) {
            value = ::Math.minf(5.0, value * 0.42);
        }
        // Gen 62 (`g62_corpse_val_split`): Empty PaleShot corpses have 0 shrapnel and raise a 100%-HP + 41/41 Ironclad Zombie;
        // heavy-plate non-PaleShot corpses (>= 140 armor -> Cutting >= 35) gain shrapnel bonus against >= 4 armored clusters!
        if (isPaleShot && t.IsEmpty && aliveUndead < 7 && hits < 5 && lethalCount < 2)
            value *= 0.42;
        else if (!isPaleShot && blast.Cutting >= 35 && hits >= 4 && armoredHits >= 1)
            value += ::Math.minf(1.5, blast.Cutting / 32.0);
    }
    return value;
});
A.add("bgp_necro_curse_of_ages", "Centers", function(c, s, t) {
    local smart = ::Autopilot.conf("bgpSmartFrontline");
    local alreadyCursed = 0;
    local aliveUndead = 0;
    local corpseCount = 0;
    local roundsSinceCurse = 99;
    local ceComboReady = false;
    if (smart) {
        foreach (tile in c.Enemies) {
            if (tile.getEntity().getSkills().hasSkill("effects.bgp_curse_of_ages"))
                ++alreadyCursed;
        }
        foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals)) {
            if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isDying() && u.isPlacedOnMap() && u.getFlags().has("undead"))
                ++aliveUndead;
        }
        corpseCount = c.Behavior.targets(c, "Corpses").len();
        roundsSinceCurse = ::Time.getRound() - A.Frontline.battleState().LastCurseRound;
        // Detect same-turn Curse of Ages -> Corpse Explosion combo on a corpse sitting inside an uncursed >= 5 enemy cluster!
        local corpseHere = ::BGP.Necro.getCorpse(t);
        if (!c.Engaged && aliveUndead >= 5 && corpseHere != null && !::BGP.Necro.isGuardCorpse(corpseHere)) {
            local ce = c.Actor.getSkills().getSkillByID("actives.bgp_corpse_explosion");
            if (ce != null && !ce.isHidden() && ce.isUsable() && ce.isInRange(t) && ce.onVerifyTarget(c.Origin, t)) {
                ceComboReady = A.canSequence(c.Actor,s,ce);
            }
        }
    }
    local value = 0.0;
    local hits = 0;
    local engagedHits = 0;
    local moraleVulnHits = 0;
    local enemyHasNecro = false;
    if (smart) {
        foreach (et in c.Enemies) {
            if (et.getEntity().getSkills().hasSkill("actives.raise_undead")) { enemyHasNecro = true; break; }
        }
    }
    foreach (tile in c.Enemies) {
        if (tile.getDistanceTo(t) > 1) continue;
        local enemy = tile.getEntity();
        if (enemy.getMoraleState() == ::Const.MoraleState.Fleeing || enemy.getSkills().hasSkill("effects.bgp_curse_of_ages")) continue;
        ++hits;
        if (!enemy.getFlags().has("undead")) ++moraleVulnHits;
        local w = 1.75 + ::Math.minf(0.9, enemy.getHitpointsMax() / 140.0);
        if (smart) {
            if (enemy.getSkills().hasSkill("racial.champion"))
                w += 0.75;
            if (tile.getZoneOfControlCountOtherThan(enemy.getAlliedFactions()) > 0) {
                w += 0.35;
                ++engagedHits;
            }
        }
        value += w;
    }
    if (smart) {
        if (hits < 2) return 0;
        local skelHits = 0;
        foreach (etSk in c.Enemies) {
            if (etSk.getEntity().getFlags().has("skeleton")) ++skelHits;
        }
        local skelMajority = skelHits * 2 >= c.Enemies.len();
        local isComboCurse = ceComboReady && hits >= 4 && (moraleVulnHits > 0 || (skelMajority && !enemyHasNecro && aliveUndead >= 5));
        // Keep the 2-round pacing cooldown even for combos (unless almost no enemies remain cursed < 2),
        // preventing consecutive-round Curse+CE spam from starving Raise Dead.
        if (roundsSinceCurse < 2 && !(alreadyCursed < 2 && hits >= 4))
            return 0;

        // Core rule: >= 4 uncursed enemies in the 7-tile AoE (regardless of armor class) gets high casting priority
        // (enabling Round-2 Summon 4 AP + Curse 5 AP); same-turn Curse -> CE combo on a >= 5 uncursed cluster with a corpse
        // scores strictly above Corpse Explosion so Curse lands FIRST and CE immediately triggers armor decay!
        local cap = 9.8;
        if (isComboCurse) {
            value += 6.5 + ::Math.minf(2.4, (hits - 5) * 0.9) + (engagedHits >= 2 ? 0.5 : 0.0);
            cap = 17.8;
        } else if (hits >= 4) {
            value += 4.2 + ::Math.minf(2.0, (hits - 4) * 0.9) + (engagedHits >= 2 ? 0.5 : 0.0);
            cap = 16.5;
            // Against pure-undead Necro20 when corpses exist, steal Fallen Hero / Zombie Knight corpses FIRST before Enemy Necromancer raises them!
            if (enemyHasNecro && corpseCount > 0 && moraleVulnHits == 0) {
                cap = 8.8;
            } else {
                local castBefore = A.Frontline.battleState().LastCurseRound > 0;
                if (corpseCount > 0 && ((castBefore && aliveUndead < 5) || (alreadyCursed >= 3 && aliveUndead < 5)))
                    cap = 10.5;
            }
        } else {
            value *= (alreadyCursed >= 3 ? 0.55 : 0.78);
            cap = 9.8;
        }
        // Stay below opening Lich King (~28.7), Round-1/first-R2 free Summons (~21.7-22.7), emergency reserve summon (~25), and Lich Possess (19.0).
        value = ::Math.minf(cap, value);
    }
    return value;
});
A.add("possess_undead", "Allies", function(c, s, t) {
    if (s.ClassName != "bgp_necro_possess_skill") return 0;
    // Never overwrite an active Possession on another undead.
    if (::Autopilot.conf("bgpSmartFrontline") && c.Actor.getSkills().hasSkill("effects.possessing_undead"))
        return 0;
    local distance = A.nearest(c.Enemies, t);
    local unit = t.getEntity();
    return (distance <= 1 ? 6.4 : distance <= 3 ? 5.2 : 3.3)
        + ::Math.minf(1.0, unit.getCurrentProperties().MeleeSkill / 100.0) + (unit.isTurnDone() ? 0 : 0.45);
});
A.add("bgp_necro_infusion", "Allies", function(c, s, t) {
    local unit = t.getEntity();
    // Never cast Infusion twice on the same target in the exact same round.
    if (::Autopilot.conf("bgpSmartFrontline") && "BGPAutoInfuseRound" in s.m
        && s.m.BGPAutoInfuseRound == ::Time.getRound() && s.m.BGPAutoInfuseTargets != null
        && (unit.getID() in s.m.BGPAutoInfuseTargets))
        return 0;
    local wound = 1.0 - unit.getHitpointsPct();
    local hasInf = unit.getSkills().hasSkill("effects.bgp_necro_infusion");
    local fatigue = unit.getFatigue() / ::Math.maxf(1.0, unit.getFatigueMax());
    local dist = A.nearest(c.Enemies, t);
    if (::Autopilot.conf("bgpSmartFrontline")) {
        local isGuard = ::BGP.Champion.isGuard(unit);
        local isMainPet = false;
        try { isMainPet = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isDeployed(::PaleSovereign.mainPet(), unit); } catch (e) {}
        local isPermUndeadBro = (unit.getFaction() == ::Const.Faction.Player && unit.getFlags().has("undead"));
        local aliveUndead = 0;
        foreach (at in c.Allies) {
            local u = at.getEntity();
            if (u != null && u.getFaction() == ::Const.Faction.PlayerAnimals && u.getFlags().has("undead"))
                ++aliveUndead;
        }
        local corpseCount = c.Behavior.targets(c, "Corpses").len();
        local enemyHasNecro = false;
        foreach (et in c.Enemies) {
            if (et.getEntity().getSkills().hasSkill("actives.raise_undead")) { enemyHasNecro = true; break; }
        }
        // Keep ALL Infusion scores <= 13.1 (*130 = 1703) so Mentor ALWAYS executes deepVolleyZone backline_kite (1750) first!
        if (isGuard || isMainPet) {
            if (hasInf) {
                // Gen 46 (User Doctrine): Never repeat Infusion on Lich King while the buff is still active just to heal HP
                // (Lich King auto-revives next turn if killed; save Mentor's AP/Fatigue for Raise Dead & unbuffed undead allies!).
                return 0;
            }
            if (dist > 6 && ::Time.getRound() < 2) return 0;
            // Revived or wounded Lich King (<= 60% HP) missing Infusion gets immediate priority above capped Raise Dead (12.6)!
            if (wound >= 0.40)
                return 13.1;
            // Opening R2-3 spike: always get Lich King to 16 AP first instead of throttling behind a single corpse!
            if (::Time.getRound() <= 3)
                return ::Math.minf(13.0, 12.4 + (unit.isTurnDone() ? 0.0 : 0.6));
            // Later rounds when our undead frontline is thin (< 4) and corpses are ready to raise, rebuild blockers FIRST before routine buffs!
            if (aliveUndead < 4 && corpseCount > 0)
                return 8.5;
            return ::Math.minf(13.0, 12.1 + (unit.isTurnDone() ? 0.0 : 0.7) + 1.5 * wound);
        }
        if (isPermUndeadBro) {
            local isShield = ::BGP.hasShield(unit);
            if (hasInf) {
                // Gen 46: Avoid repeating Infusion while active on permanent undead bros unless critically near death (<= 30% HP).
                if (wound < 0.70) return 0;
                return ::Math.minf(12.2, 10.5 + 3.0 * wound);
            }
            // Gen 59 (`zombie_7ap_wait_infuse`): Unlock 7-AP unshielded 2H permanent zombies (`p6`: 7 -> 11 AP + -1 move AP = instant 2-3 tile step + 6-AP 2H Hammer smash!)
            if (!isShield && unit.getActionPointsMax() <= 7 && !unit.isTurnDone() && dist >= 2 && dist <= 3 && aliveUndead >= 3) {
                return ::Math.minf(11.9, 11.4 + 1.5 * wound);
            }
            // Gen 61 (`g61_frontline_2h_infuse`): Empower unacted frontline 2H permanent undead DPS (including dist == 1 melee clash)
            // when Mentor has ample stamina headroom (>= 24 Fat left) and Lich does not immediately need Flesh Reforge.
            local mhWep = unit.getMainhandItem();
            local is2HMelee = mhWep != null && mhWep.isItemType(::Const.Items.ItemType.TwoHanded) && mhWep.isItemType(::Const.Items.ItemType.MeleeWeapon);
            local availMentorFat = c.Actor.getFatigueMax() - c.Actor.getFatigue();
            local lichGraftReady = false;
            local rfgSk = c.Actor.getSkills().getSkillByID("actives.bgp_necro_flesh_reforge");
            if (rfgSk != null && !rfgSk.isHidden() && rfgSk.isUsable() && rfgSk.isAffordable()) {
                foreach (at2 in c.Allies) {
                    local u2 = at2.getEntity();
                    if (u2 != null && !::MSU.isNull(u2) && ::BGP.Champion.isGuard(u2)
                        && c.Origin.getDistanceTo(at2) <= rfgSk.getMaxRange()
                        && (!u2.getSkills().hasSkill("effects.bgp_graft_bone") || !u2.getSkills().hasSkill("effects.bgp_graft_tendon"))
                        && ::BGP.Champion.findGraftTile(at2) != null) {
                        lichGraftReady = true;
                        break;
                    }
                }
            }
            if (!isShield && is2HMelee && !unit.isTurnDone() && dist <= 3 && aliveUndead >= 4
                && !lichGraftReady && (availMentorFat - s.getFatigueCost()) >= 24) {
                return ::Math.minf(11.88, 11.60 + 0.5 * wound);
            }
            // Wait until our undead meatshield line is healthy (>= 5, or >= 6 vs enemy Necromancer stealing corpses) before infusing permanent undead bros!
            local minScreen = enemyHasNecro ? 6 : 5;
            if (!isShield && dist <= 3 && (aliveUndead >= minScreen || corpseCount == 0)) {
                return ::Math.minf(11.8, 10.2 + (unit.isTurnDone() ? 0.0 : 0.8) + 2.0 * wound);
            }
            if (wound >= 0.45)
                return ::Math.minf(11.8, 10.4 + 2.8 * wound);
            return 0;
        }
        // Never waste Mentor AP/Fatigue infusing disposable summoned/raised zombies.
        return 0;
    }
    if (hasInf && wound < 0.35) return 0;
    return (dist <= 2 ? 2.1 : 0.25) + 4.0 * wound + fatigue;
});
A.add("bgp_necro_flesh_reforge", "Allies", function(c, s, t) {
    local graftTile = ::BGP.Champion.findGraftTile(t);
    if (graftTile == null || ::BGP.Necro.isGuardCorpse(::BGP.Necro.getCorpse(graftTile)))
        return 0;
    local unit = t.getEntity();
    local dist = A.nearest(c.Enemies, t);
    if (::Autopilot.conf("bgpSmartFrontline")) {
        local isGuard = ::BGP.Champion.isGuard(unit);
        local isMainPet = false;
        try { isMainPet = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isDeployed(::PaleSovereign.mainPet(), unit); } catch (e) {}
        local aliveUndead = 0;
        foreach (at in c.Allies) {
            local u = at.getEntity();
            if (u != null && u.getFaction() == ::Const.Faction.PlayerAnimals && u.getFlags().has("undead"))
                ++aliveUndead;
        }
        local corpseCount = c.Behavior.targets(c, "Corpses").len();
        local hasBone = unit.getSkills().hasSkill("effects.bgp_graft_bone");
        local hasTendon = unit.getSkills().hasSkill("effects.bgp_graft_tendon");
        if (hasBone && hasTendon) return 0;
        // Keep Reforge <= 13.30 (*130 = 1729 < 1750) so Mentor NEVER overrides deepVolleyZone backline_kite (1750)!
        if (isGuard || isMainPet) {
            if (aliveUndead < 3 && corpseCount <= 1)
                return 6.0;
            if (!hasBone)
                return ::Math.minf(13.30, 12.85 + (dist <= 3 ? 0.45 : 0.0));
            // Graft 2 (+2 Max AP): prioritize once undead screen is stable (>= 4) or corpses are plentiful (>= 2).
            if (aliveUndead >= 4 || corpseCount >= 2)
                return ::Math.minf(12.95, 12.45 + (dist <= 3 ? 0.50 : 0.0));
            return 7.0;
        }
        // Only graft onto high-HP elite raised undead when our undead screen is thick (>= 6) and corpses are plentiful (>= 3).
        if (aliveUndead >= 6 && corpseCount >= 3 && dist <= 3 && unit.getHitpointsMax() >= 110)
            return 6.8 + (hasBone ? 0.35 : 0.0);
        return 0;
    }
    return (dist <= 3 ? 3.4 : 1.8) + (unit.getSkills().hasSkill("effects.bgp_graft_bone") ? 0.35 : 0);
});
A.add("bgp_necro_bind", "Enemies", function(c, s, t) {
    if (!::Autopilot.conf("bgpAutoBind") || !t.IsOccupiedByActor) return 0;
    local foe=t.getEntity();
    if (foe.isAlliedWith(c.Actor) || foe.isHiddenToPlayer() || !s.canCommand(c.Actor,foe)) return 0;
    local baseValue=6.5+foe.getHitpointsMax()/200.0;
    if (!::Autopilot.conf("bgpSmartFrontline")) return baseValue;
    local urgent=!foe.isTurnDone() && !foe.getCurrentProperties().IsStunned;
    return baseValue+4.8+(urgent?2.0:0.0)+(foe.m.IsMiniboss?2.2:0.0)+(t.getDistanceTo(c.Origin)==1?1.6:0.0);
});
A.add("bgp_discerning", "Allies", function(c, s, t) {
    local talent = ::BGP.getTopTalent(t.getEntity());
    return talent == null ? 0 : 1.8 + 0.2 * talent.Stars + (A.nearest(c.Enemies, t) <= 3 ? 0.65 : 0);
});
A.add("bgp_seal_vanguard", "Allies", function(c, s, t) {
    local unit = t.getEntity(), weapon = unit.getMainhandItem();
    if (unit.isArmedWithRangedWeapon() || ::BGP.hasShield(unit) || weapon == null || unit.getSkills().hasSkill("actives.bgp_necro_raise")) return 0;
    if (!weapon.isItemType(::Const.Items.ItemType.TwoHanded) || !weapon.isItemType(::Const.Items.ItemType.MeleeWeapon)) return 0;
    return 9.2 + unit.getCurrentProperties().MeleeSkill / 120.0 + (A.nearest(c.Enemies, t) <= 3 ? 0.35 : 0);
});
A.add("bgp_seal_center", "Allies", function(c, s, t) {
    local unit = t.getEntity();
    return ::BGP.hasShield(unit) ? 9.0 + 0.12 * A.countNear(c.Allies, t) : 0;
});
A.add("bgp_seal_shadow", "Allies", function(c, s, t) {
    local unit = t.getEntity();
    if (unit.isArmedWithRangedWeapon()) return 9.0 + unit.getCurrentProperties().RangedSkill / 120.0;
    return unit.getSkills().hasSkill("perk.bgp_one_strike") || unit.getSkills().hasSkill("actives.puncture") ? 9.0 : 0;
});
A.add("bgp_feint", "Allies", function(c, s, t) {
    local relief = A.zone(c.Actor, c.Origin) - A.zone(c.Actor, t);
    if (relief <= 0 || t.getEntity().getHitpointsPct() < 0.6 || c.Behavior.hasNegativeTileEffect(t, c.Actor)) return 0;
    return c.Actor.getHitpointsPct() < 0.55 || relief >= 2 ? 3.5 + relief : 0;
});
A.add("bgp_hunting_hour", "Self", function(c, s, t) {
    local units = [c.Actor];
    units.extend(::BGP.getFriendlyBeasts());
    local value = 0.0;
    foreach (unit in units) {
        foreach (id in s.m.RemovedEffects) if (unit.getSkills().hasSkill(id)) { value += 3.3; break; }
        value += ::Math.minf(1.8, unit.getFatigue() / 28.0);
    }
    return value >= 2.0 ? value + 1.0 : 0;
});
local function devastating(c, s, t) {
    local targets = [t];
    if (s.getID() == "actives.bgp_devastating_sweep") targets.extend(s.getSweepTiles(c.Actor, t));
    local value = 0.0;
    foreach (tile in targets) {
        if (!tile.IsOccupiedByActor || tile.getEntity().isAlliedWith(c.Actor)) continue;
        value += A.weaponChance(s, tile) * (2.8 + ::Math.minf(1.0, tile.getEntity().getArmor(::Const.BodyPart.Body) / 160.0));
    }
    return value;
}
A.add("bgp_devastating_blow", "Enemies", devastating);
A.add("bgp_devastating_sweep", "Enemies", devastating);
