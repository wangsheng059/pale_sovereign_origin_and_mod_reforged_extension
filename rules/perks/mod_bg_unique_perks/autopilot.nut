local A = ::BGP.Autopilot <- {
    Actions = {},
    function add( id, targets, score )
    {
        this.Actions["actives." + id] <- { Targets = targets, Score = score };
    },
    function zone( actor, tile )
    {
        return tile.getZoneOfControlCountOtherThan(actor.getAlliedFactions());
    },
    function nearest( tiles, tile )
    {
        local distance = 99;
        foreach (other in tiles) distance = ::Math.min(distance, tile.getDistanceTo(other));
        return distance;
    },
    function countNear( tiles, center, range = 1 )
    {
        local count = 0;
        foreach (tile in tiles) if (tile.getDistanceTo(center) <= range) ++count;
        return count;
    },
    function corpseValue( tile )
    {
        local info = ::BGP.Necro.getInfo(::BGP.Necro.getCorpse(tile));
        return info == null ? 0 : ::Math.minf(1.8, info.MaxHP / 140.0 + info.Armor / 600.0);
    },
    function isPaleShotCorpse( tile )
    {
        local corpse = ::BGP.Necro.getCorpse(tile);
        return corpse != null && ("PaleShot" in corpse) && corpse.PaleShot;
    },
    function raiseCorpseValue( tile, isScourge )
    {
        local corpse = ::BGP.Necro.getCorpse(tile);
        if (corpse == null) return 0.0;
        if (("PaleShot" in corpse) && corpse.PaleShot)
            return isScourge ? 2.35 : 1.85;
        local info = ::BGP.Necro.getInfo(corpse);
        if (info == null) return 0.0;
        // Ordinary corpses now raise at 25% HP & 25% Armor cap; Scourge adds 41/41 Flesh of Iron temporary armor.
        return isScourge
            ? ::Math.minf(1.30, 0.45 + (info.MaxHP * 0.25) / 50.0 + (info.Armor * 0.25) / 200.0)
            : ::Math.minf(1.35, 0.35 + (info.MaxHP * 0.25) / 55.0 + (info.Armor * 0.25) / 190.0);
    },
    function weaponChance( s, t )
    {
        return ::Math.maxf(0.05, s.getHitchance(t.getEntity()) * 0.01);
    }
};

::MSU.AI.addBehavior("BGP_Tactics", "BGP.Tactics", 42, 200);
::MSU.AI.addBehavior("BGP_Frontline", "BGP.Frontline", 43, 200);
local page = ::Autopilot.msu.ModSettings.addPage("背景与亡灵");
page.addElement(::MSU.Class.BooleanSetting("bgpAutoBind", false, "自动收服敌方亡灵", "有空位时用驱役亡灵收服合格的濒死敌人。我方仆从始终由你决定是否收回。"));
page.addElement(::MSU.Class.BooleanSetting("bgpSmartFrontline", true, "远程评估等待与盾卫前顶", "战斗前期敌人无远程或远程弱于我方时原地等待，敌人进入 2 格内或同回合移动后即可攻击时再接敌，并优先由盾卫顶上举盾。"));
page.addElement(::MSU.Class.BooleanSetting("bgpAutoEquippedNet", true, "自动投掷已手持投网", "开启智能前线时，即使关闭自动掏网，已直接装备在副手的投网仍会择机投向精锐或高威胁敌人。"));
page.addElement(::MSU.Class.BooleanSetting("bgpMicroRollout", true, "启用多步跨回合战局推演", "对近距离候选走位与集火目标做跨回合衰减连续推演（γ=0.52）；本地启动 rollout_server.py 协处理器时自动升级为深层蒙特卡洛推演，未启动时零延迟走内置推演。"));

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
        // Champion: scale distant non-urgent 25%-HP raises (`aliveUndead >= 5` & `distance >= 3`) below Lich Reforge (12.95..13.30) & 2H Infusion (11.88)!
        if (!isScourge && shutdownBonus == 0.0 && !enemyHasNecro && backlineScreenBonus == 0.0
            && aliveUndead >= 5 && distance >= 3)
        {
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
                        local needP = canPossess && !u.getSkills().hasSkill("effects.possessed_undead");
                        local needI = canInfuse && !u.getSkills().hasSkill("effects.bgp_necro_infusion")
                            && c.Origin.getDistanceTo(at) <= iSk.getMaxRange();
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
A.add("bgp_corpse_explosion", "Corpses", function(c, s, t) {
    local corpse = ::BGP.Necro.getCorpse(t);
    if (::BGP.Necro.isGuardCorpse(corpse)) return 0;
    local blast = s.getBlast(corpse, c.Actor);
    if (blast == null) return 0;
    local smart = ::Autopilot.conf("bgpSmartFrontline");
    local value = 0.0;
    local hits = 0;
    local armoredHits = 0;
    local lethalCount = 0;
    local moraleVulnerableHits = 0;
    local goblinHits = 0;
    local cursedHits = 0;
    foreach (tile in c.Enemies) {
        if (tile.getDistanceTo(t) > 1) continue;
        local enemy = tile.getEntity();
        ++hits;
        if (enemy.getArmor(::Const.BodyPart.Body) >= 130) ++armoredHits;
        if (!enemy.getFlags().has("undead")) ++moraleVulnerableHits;
        if (enemy.getFlags().has("goblin")) ++goblinHits;
        if (enemy.getSkills().hasSkill("effects.bgp_curse_of_ages")) ++cursedHits;
        value += 1.1 + ::Math.minf(1.8, (blast.Blunt + blast.Cutting * 0.45) / 35.0);
        if (enemy.getHitpoints() <= blast.Blunt * 0.65) {
            value += 1.6;
            ++lethalCount;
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
        // Gen 53 tiered detonation thresholds (verified on 480-battle Train + Holdout Scourge suite):
        // - >= 5 enemies OR >= 4 Cursed/armored/thick-screen enemies: HIGH priority detonation (unlocks Plains 4-man Noble clusters!).
        // - Other 4-enemy clusters: moderate priority once undead frontline >= 6 or corpses plentiful.
        // - <= 3 enemies: HEAVILY DEMOTED (only fires on 2+ instant multi-kill or when nothing else useful is available).
        local cursedCombo4 = (hits >= 4 && cursedHits >= 2 && (moraleVulnerableHits >= 2 || cursedHits >= 3)
            && (aliveUndead >= 5 || (aliveUndead >= 4 && (totalCorpses >= 4 || lethalCount >= 2))));
        if (lethalCount == 0 && aliveUndead < 5 && totalCorpses <= 2 && !cursedCombo4)
            return 0;
        if (goblinHits == hits && !cursedCombo4 && (aliveUndead < 6 || (lethalCount < 2 && (hits < 5 || aliveUndead < 7))))
            value *= 0.50;
        if (moraleVulnerableHits == 0) {
            local enemyHasNecro = false;
            foreach (et in c.Enemies) {
                if (et.getEntity().getSkills().hasSkill("actives.raise_undead")) { enemyHasNecro = true; break; }
            }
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
                // Gen 63 (`g63_s4_ancient_breaker`): Against pure-skeleton Ancient15 (`!enemyHasNecro`, where 25%-HP raises are weak),
                // unlock >= 4-skeleton AoE Blunt + Stagger + Curse armor-strip Corpse Explosion once `aliveUndead >= 5`!
                if (hits >= 5 && aliveUndead >= 5)
                    value += 2.6;
                else if (hits >= 4 && aliveUndead >= 5 && (cursedHits >= 2 || totalCorpses >= 3 || lethalCount >= 1))
                    value += (cursedHits >= 2 ? 2.4 : 1.4);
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
        if (aliveUndead < 4) {
            return 0;
        } else if (c.Engaged && aliveUndead < 6 && lethalCount == 0) {
            value = ::Math.minf(5.0, value * 0.40);
        } else if (cursedCombo4) {
            // High-value payoff for >= 4 enemy Cursed cluster detonation!
            value += 4.8 + 0.60 * ::Math.min(5, cursedHits) + ::Math.minf(2.4, (hits - 4) * 0.85)
                + (armoredHits >= 2 ? 0.9 : 0.0) + (moraleVulnerableHits >= 3 ? 0.8 : 0.0);
        } else if (hits >= 4 && (aliveUndead >= 5 || totalCorpses >= 4) && (moraleVulnerableHits >= 2 || lethalCount >= 1 || cursedHits >= 2)) {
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
                local apNeed = s.getActionPointCost() + ce.getActionPointCost();
                local fatNeed = s.getFatigueCost() + ce.getFatigueCost();
                if (c.Actor.getActionPoints() >= apNeed && (c.Actor.getFatigueMax() - c.Actor.getFatigue()) >= fatNeed)
                    ceComboReady = true;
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
A.add("bgp_necro_bind", "Enemies", @(c, s, t) ::Autopilot.conf("bgpAutoBind") ? 6.5 + t.getEntity().getHitpointsMax() / 200.0 : 0);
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

// Tactical ranged assessment, hold-line gating, and shieldbearer vanguard helpers for Autopilot.
local F = A.Frontline <- {
    State = null,
    EnemyCasterSkills = [
        "actives.raise_undead", "actives.horror", "actives.miasma",
        "actives.insect_swarm", "actives.root", "actives.hex", "actives.sleep"
    ],

    function resetState()
    {
        local barTag = "";
        try { if (::Tactical.TurnSequenceBar != null) barTag = "" + ::Tactical.TurnSequenceBar; } catch (e) {}
        this.State = {
            TurnBarTag = barTag,
            Round = -1,
            LastMinDist = 99,
            StallRounds = 0,
            HillBaitRounds = 0,
            HillCampStall = false,
            LastOffenseRound = 0,
            LastCurseRound = -99,
            StallBroken = false,
            MeleeJoined = false,
            OpeningPlan = null,
            AssessCache = null,
            UnitProfileRound = -1,
            UnitProfileCache = {},
            EnemyFieldAvg = null,
            InitialEnemyRef = null
        };
    },

    function battleState()
    {
        local round = ::Time.getRound();
        local barTag = "";
        try { if (::Tactical.TurnSequenceBar != null) barTag = "" + ::Tactical.TurnSequenceBar; } catch (e) {}
        if (this.State == null || round < this.State.Round || (round == 1 && this.State.Round > 1)
            || (barTag != "" && this.State.TurnBarTag != "" && barTag != this.State.TurnBarTag))
            this.resetState();
        if (barTag != "" && this.State.TurnBarTag == "")
            this.State.TurnBarTag = barTag;
        return this.State;
    },

    function navSettings( _entity, _navigator )
    {
        local s = _navigator.createSettings();
        s.ActionPointCosts = _entity.getActionPointCosts();
        s.FatigueCosts = _entity.getFatigueCosts();
        s.FatigueCostFactor = 1.0;
        s.ActionPointCostPerLevel = _entity.getLevelActionPointCost();
        s.FatigueCostPerLevel = _entity.getLevelFatigueCost();
        s.MaxLevelDifference = _entity.getMaxTraversibleLevels();
        s.AllowZoneOfControlPassing = false;
        s.ZoneOfControlCost = ::Const.AI.Behavior.ZoneOfControlAPPenalty;
        s.AlliedFactions = _entity.getAlliedFactions();
        s.Faction = _entity.getFaction();
        return s;
    },

    // Estimate visible enemy offensive danger (weapons, skills, perks, Shieldwall state) for hotspot targeting.
    function foeOffenseThreat( _foe )
    {
        if (_foe == null || ::MSU.isNull(_foe)) return 0.5;
        local cp = _foe.getCurrentProperties();
        local bestDmg = (cp.getRegularDamageAverage() > 0 ? cp.getRegularDamageAverage().tofloat() : 35.0);
        local mh = _foe.getMainhandItem();
        local is2H = false;
        if (mh != null)
        {
            try {
                local avgW = (mh.getDamageMin() + mh.getDamageMax()) * 0.5;
                if (avgW > bestDmg) bestDmg = avgW;
                is2H = mh.isItemType(::Const.Items.ItemType.TwoHanded) && !::BGP.hasShield(_foe);
            } catch (e) {}
        }
        local isRanged = _foe.isArmedWithRangedWeapon();
        local skVal = ::Math.max(cp.getMeleeSkill(), isRanged ? cp.getRangedSkill() : 0);
        local thr = (bestDmg / 55.0) * (skVal / 68.0);
        if (is2H) thr *= 1.28;
        if (isRanged) thr *= 1.24;
        local fs = _foe.getSkills();
        if (fs.hasSkill("perk.berserk") || fs.hasSkill("perk.killing_frenzy")) thr *= 1.14;
        if (fs.hasSkill("effects.shieldwall") && ::BGP.hasShield(_foe)) thr *= 0.58;
        return ::Math.maxf(0.35, ::Math.minf(2.40, thr));
    },

    // Gen 58: Identify the frontline's highest-threat enemy hotspot with continuous frontline-distance decay
    // so distant map-edge enemies never outweigh the active spearhead / frontline breach pressuring our brothers!
    function computeFrontlineThreatHotspot( _originTile, _enemyTiles, _brothers = null )
    {
        local bros = _brothers != null ? _brothers : ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
        local frontBros = [];
        local vips = [];
        foreach (b in bros)
        {
            if (b == null || ::MSU.isNull(b) || !b.isAlive() || b.isDying() || !b.isPlacedOnMap()) continue;
            if (this.isCasterRole(b) || this.isRangedRole(b)) vips.push(b);
            else frontBros.push(b);
        }
        local bestTile = null;
        local bestScore = -1.0;
        if (_enemyTiles != null)
        {
            foreach (et in _enemyTiles)
            {
                if (et == null || !et.IsOccupiedByActor) continue;
                local foe = et.getEntity();
                if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying()) continue;
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing && bestTile != null) continue;
                local offThr = this.foeOffenseThreat(foe) + (foe.getSkills().hasSkill("racial.champion") ? 0.75 : 0.0);
                local clump = 0.0;
                foreach (et2 in _enemyTiles)
                {
                    if (et2 != null && et2.ID != et.ID && et2.getDistanceTo(et) <= 2)
                        clump += 0.40;
                }
                local pressure = 0.0;
                local minFbDist = 99;
                foreach (fb in frontBros)
                {
                    local bt = fb.getTile();
                    local d = et.getDistanceTo(bt);
                    if (d < minFbDist) minFbDist = d;
                    if (d <= 2)
                    {
                        local bz = bt.getZoneOfControlCountOtherThan(fb.getAlliedFactions());
                        pressure += 1.2 + ::Math.max(0, bz - 1) * 1.25 + (1.0 - fb.getHitpointsPct()) * 2.0;
                    }
                }
                local minVipDist = 99;
                foreach (vp in vips)
                {
                    local d = et.getDistanceTo(vp.getTile());
                    if (d < minVipDist) minVipDist = d;
                }
                if (minVipDist <= 5)
                    pressure += (6 - minVipDist) * 1.5;
                local origD = _originTile != null ? _originTile.getDistanceTo(et) : minFbDist;
                local effD = ::Math.min(minFbDist, ::Math.max(1, origD - 2));
                local proxMult = 6.0 / (2.5 + effD * 1.05);
                local sc = (offThr * 1.5 + clump + pressure) * proxMult;
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) sc *= 0.25;
                if (sc > bestScore)
                {
                    bestScore = sc;
                    bestTile = et;
                }
            }
        }
        return {
            Tile = bestTile,
            Score = bestScore,
            DistFromOrigin = (_originTile != null && bestTile != null) ? _originTile.getDistanceTo(bestTile) : 99
        };
    },

    function isRangedRole( _actor )
    {
        // If a former ranged brother switched to a melee weapon after running completely out of all ranged ammo, treat them as melee!
        local curMain = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (curMain != null && !curMain.isItemType(::Const.Items.ItemType.RangedWeapon) && !this.hasAnyRangedAmmoLeft(_actor))
            return false;
        if ("_autopilot" in _actor.m && _actor.m._autopilot.ranged && !_actor.m._autopilot.throwing)
            return true;
        return _actor.isArmedWithRangedWeapon() && !("_autopilot" in _actor.m && _actor.m._autopilot.throwing);
    },

    function isCasterRole( _actor )
    {
        local skills = _actor.getSkills();
        return skills.hasSkill("actives.bgp_necro_raise") || skills.hasSkill("actives.raise_undead")
            || skills.hasSkill("actives.pale_summon_zombie") || skills.hasSkill("actives.pale_summon_skeleton")
            || skills.hasSkill("actives.horror") || skills.hasSkill("actives.miasma")
            || skills.hasSkill("actives.root") || skills.hasSkill("actives.insect_swarm");
    },

    function hasUsableRangedAmmo( _actor, _weapon )
    {
        if (_weapon == null)
            return false;
        local maxAmmo = 0;
        local curAmmo = 0;
        try { maxAmmo = _weapon.getAmmoMax(); curAmmo = _weapon.getAmmo(); } catch (e) { maxAmmo = 0; curAmmo = 0; }
        if (maxAmmo > 0)
            return curAmmo > 0;
        // Loaded crossbow / handgonne still has 1 chambered shot even when quiver hits 0.
        local loaded = false;
        try { if ("isLoaded" in _weapon) loaded = _weapon.isLoaded(); } catch (e) {}
        if (loaded)
            return true;
        local isBow = false, isCrossbow = false, isFirearm = false;
        try {
            isBow = _weapon.isWeaponType(::Const.Items.WeaponType.Bow);
            isCrossbow = _weapon.isWeaponType(::Const.Items.WeaponType.Crossbow);
            isFirearm = _weapon.isWeaponType(::Const.Items.WeaponType.Firearm);
        } catch (e) {}
        // Slings / staves that do not consume ammo quivers have infinite ammo.
        if (!isBow && !isCrossbow && !isFirearm)
            return true;
        local wantType = null;
        try {
            if (isBow) wantType = ::Const.Items.AmmoType.Arrows;
            else if (isCrossbow) wantType = ::Const.Items.AmmoType.Bolts;
            else if (isFirearm) wantType = ::Const.Items.AmmoType.Powder;
        } catch (e) { wantType = null; }
        // Bow/crossbow/handgonne uses separate ammo slot; check ammo slot & matching backpack quivers.
        local items = _actor.getItems();
        local ammoItem = items.getItemAtSlot(::Const.ItemSlot.Ammo);
        if (ammoItem != null)
        {
            local a = 0;
            local aType = null;
            try { a = ammoItem.getAmmo(); aType = ammoItem.getAmmoType(); } catch (e) { a = 0; }
            if (a > 0 && (wantType == null || aType == null || aType == wantType))
                return true;
        }
        foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (bi == null || bi.getSlotType() != ::Const.ItemSlot.Ammo) continue;
            local ba = 0;
            local bType = null;
            try { ba = bi.getAmmo(); bType = bi.getAmmoType(); } catch (e) { ba = 0; }
            if (ba > 0 && (wantType == null || bType == null || bType == wantType))
                return true;
        }
        return false;
    },

    // Return true if _actor still has ANY usable ranged weapon ammo anywhere (equipped weapon, chamber, ammo slot, or backpack quivers/throwing bundles).
    function hasAnyRangedAmmoLeft( _actor )
    {
        local items = _actor.getItems();
        local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (curMain != null && curMain.isItemType(::Const.Items.ItemType.RangedWeapon) && this.hasUsableRangedAmmo(_actor, curMain))
            return true;
        foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (bi != null && bi.isItemType(::Const.Items.ItemType.RangedWeapon) && this.hasUsableRangedAmmo(_actor, bi))
                return true;
        }
        return false;
    },

    // Late-battle out-of-ammo melee join: when an archer/crossbowman has 0 ranged ammo left anywhere,
    // has a backup melee weapon and healthy HP (>= 45%), and enemies are wounded/routing/late-battle, switch to melee and help surround!
    function shouldOutOfAmmoJoinMelee( _actor, _info )
    {
        if (this.isCasterRole(_actor) || _actor.getHitpointsPct() < 0.45)
            return false;
        if (this.hasAnyRangedAmmoLeft(_actor))
            return false;
        local curMain = _actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
        local hasMelee = (curMain != null && !curMain.isItemType(::Const.Items.ItemType.RangedWeapon))
            || (this.findBestBagMeleeWeapon(_actor) != null);
        if (!hasMelee)
            return false;
        if (::Tactical.Entities.isEnemyRetreating())
            return true;
        local activeEnemies = 0;
        local fleeingEnemies = 0;
        local woundedOrStripped = 0;
        local engagedEnemies = 0;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            {
                ++fleeingEnemies;
                continue;
            }
            ++activeEnemies;
            local maxArm = foe.getArmorMax(::Const.BodyPart.Body);
            local stripped = maxArm >= 40 && foe.getArmor(::Const.BodyPart.Body) <= maxArm * 0.25;
            if (foe.getHitpointsPct() <= 0.70 || stripped
                || foe.getCurrentProperties().IsStunned || foe.getSkills().hasSkill("effects.net"))
                ++woundedOrStripped;
            if (foe.getTile().getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                ++engagedEnemies;
        }
        if (activeEnemies == 0 || fleeingEnemies >= activeEnemies)
            return true;
        local rnd = ::Time.getRound();
        if (rnd >= 5 && (woundedOrStripped * 2 >= activeEnemies || activeEnemies <= 5 || (engagedEnemies >= 2 && woundedOrStripped >= 2)))
            return true;
        if (rnd >= 8 && woundedOrStripped >= 1)
            return true;
        return false;
    },

    // Safely extract raw weapon item parameters (including inherited prototype `m` fields on named/modded items).
    function inspectWeaponRaw( _w )
    {
        local res = {
            IsMelee = false,
            IsRanged = false,
            Is2H = false,
            IsThrowing = false,
            IsBow = false,
            IsCrossbowOrGun = false,
            DmgMin = 0,
            DmgMax = 0,
            AvgDmg = 0.0,
            ArmorMult = 1.0,
            DirectMult = 0.25,
            RangeMax = 1,
            AccBonus = 0
        };
        if (_w == null)
            return res;
        try { res.IsMelee = _w.isItemType(::Const.Items.ItemType.MeleeWeapon); } catch (e) {}
        try { res.IsRanged = _w.isItemType(::Const.Items.ItemType.RangedWeapon); } catch (e) {}
        try { res.Is2H = _w.isItemType(::Const.Items.ItemType.TwoHanded); } catch (e) {}
        try { res.IsThrowing = _w.isWeaponType(::Const.Items.WeaponType.Throwing) || (res.IsRanged && _w.isItemType(::Const.Items.ItemType.Ammo)); } catch (e) {}
        try { res.IsBow = _w.isWeaponType(::Const.Items.WeaponType.Bow); } catch (e) {}
        try { res.IsCrossbowOrGun = _w.isWeaponType(::Const.Items.WeaponType.Crossbow) || _w.isWeaponType(::Const.Items.WeaponType.Firearm); } catch (e) {}
        try { res.DmgMin = _w.m.RegularDamage; res.DmgMax = _w.m.RegularDamageMax; } catch (e) {}
        if (res.DmgMax <= 0)
        {
            try { res.DmgMin = _w.getDamageMin(); res.DmgMax = _w.getDamageMax(); } catch (e) {}
        }
        res.AvgDmg = (res.DmgMin + res.DmgMax) * 0.5;
        try { res.ArmorMult = _w.m.ArmorDamageMult; } catch (e) {}
        try { res.DirectMult = _w.m.DirectDamageMult; } catch (e) {}
        try { res.RangeMax = _w.getRangeMax(); } catch (e) { try { res.RangeMax = _w.m.RangeMax; } catch (e2) {} }
        try { res.AccBonus = _w.m.AdditionalAccuracy; } catch (e) {}
        return res;
    },

    // Build and cache a live, transparent capability profile for any visible unit (friend or foe) from publicly visible
    // TacticalTooltip information: live Attributes, StatusEffects & TemporaryInjuries, Perks, ActiveSkills, EquippedItems, and BagItems.
    function getUnitDynamicProfile( _unit )
    {
        local emptyProf = {
            Alive = false,
            CombatPower = 0.0,
            EffectiveEHP = 1.0,
            OffenseScore = 0.0,
            MeleeThreat = 0.0,
            RangedThreatScore = 0.0,
            KitScore = 0.0,
            BestMeleeHitDmg = 35.0,
            BestMeleeDirect = 0.25,
            BestMeleeArmMult = 1.0,
            BestRangedHitDmg = 35.0,
            BestRangedDirect = 0.30,
            BestRangedArmMult = 0.85,
            PrimaryMeleeAP = 4,
            MaxMeleeReach = 1,
            Has2HMelee = false,
            HasShield = false,
            HasBagShield = false,
            HasNet = false,
            HasTacticalPot = false,
            HasQuickSwap = false,
            HasProjectileRanged = false,
            IsCaster = false,
            IsCommandSupport = false,
            InjuryCount = 0
        };
        if (_unit == null || ::MSU.isNull(_unit) || !_unit.isAlive() || _unit.isDying() || !_unit.isPlacedOnMap())
            return emptyProf;
        local morale = _unit.getMoraleState();
        if (morale == ::Const.MoraleState.Fleeing)
            return emptyProf;

        local state = this.battleState();
        local curRnd = ::Time.getRound();
        if (!("UnitProfileRound" in state) || state.UnitProfileRound != curRnd)
        {
            state.UnitProfileRound <- curRnd;
            state.UnitProfileCache <- {};
            state.EnemyFieldAvg <- null;
        }
        local items = _unit.getItems();
        local mh = items != null ? items.getItemAtSlot(::Const.ItemSlot.Mainhand) : null;
        local oh = items != null ? items.getItemAtSlot(::Const.ItemSlot.Offhand) : null;
        local hp = _unit.getHitpoints();
        local bodyArm = _unit.getArmor(::Const.BodyPart.Body);
        local headArm = _unit.getArmor(::Const.BodyPart.Head);
        local ap = _unit.getActionPoints();
        local fat = _unit.getFatigue();
        local uKey = curRnd + ":" + _unit.getID() + ":" + hp + ":" + bodyArm + ":" + headArm
            + ":" + ap + ":" + fat + ":" + morale
            + ":" + (mh != null ? mh.getID() : "-") + ":" + (oh != null ? oh.getID() : "-");
        if ("UnitProfileCache" in state && (uKey in state.UnitProfileCache))
            return state.UnitProfileCache[uKey];

        local skills = _unit.getSkills();
        local cp = _unit.getCurrentProperties();
        local msk = 50, rsk = 40, mdef = 0, rdef = 0, brav = 45;
        local dmgTotMult = 1.0, meleeMult = 1.0, rangedMult = 1.0, armDmgMult = 1.0;
        local dirAdd = 0.0, dirMeleeAdd = 0.0, dirRangedAdd = 0.0, dirMult = 1.0;
        local recvMult = 1.0;
        local stunned = false, rooted = false;
        local propDmgMin = 0, propDmgMax = 0;
        try {
            msk = cp.getMeleeSkill();
            rsk = cp.getRangedSkill();
            mdef = cp.getMeleeDefense();
            rdef = cp.getRangedDefense();
            brav = cp.getBravery();
            stunned = cp.IsStunned;
            rooted = cp.IsRooted;
            dmgTotMult = cp.DamageTotalMult * cp.DamageRegularMult;
            meleeMult = cp.MeleeDamageMult * dmgTotMult;
            rangedMult = cp.RangedDamageMult * dmgTotMult;
            armDmgMult = cp.DamageArmorMult;
            dirAdd = cp.DamageDirectAdd;
            try { dirMeleeAdd = cp.DamageDirectMeleeAdd; } catch (e2) {}
            try { dirRangedAdd = cp.DamageDirectRangedAdd; } catch (e2) {}
            dirMult = cp.DamageDirectMult;
            recvMult = ::Math.maxf(0.22, cp.DamageReceivedTotalMult * cp.DamageReceivedRegularMult);
            propDmgMin = cp.DamageRegularMin;
            propDmgMax = cp.DamageRegularMax;
        } catch (e) {}

        local hasQuickSwap = skills.hasSkill("perk.quick_hands") || skills.hasSkill("perk.rf_hybridization");
        local hasBerserk = skills.hasSkill("perk.berserk");
        local hasDuelist = skills.hasSkill("perk.duelist");
        local hasVA = skills.hasSkill("perk.rf_vigorous_assault");
        local hasBF = skills.hasSkill("perk.battle_forged");
        local hasUnderdog = skills.hasSkill("perk.underdog");
        local hasNineLives = skills.hasSkill("perk.nine_lives");
        local hasShield = ::BGP.hasShield(_unit);
        local hasBagShield = false;
        local hasNet = skills.hasSkill("actives.throw_net");
        local hasTacticalPot = false;
        local injCnt = 0;
        try { injCnt = skills.getAllSkillsOfType(::Const.SkillType.TemporaryInjury).len(); } catch (e) {}

        local function isTacticalToolID( _id ) {
            if (_id == null) return { Net = false, Pot = false };
            local isN = (_id == "tool.throwing_net" || _id == "tool.reinforced_throwing_net");
            local isP = (_id.find("bomb") != null || _id.find("flask") != null || _id.find("pot") != null);
            return { Net = isN, Pot = isP };
        };
        if (oh != null)
        {
            local tid = null;
            try { tid = oh.getID(); } catch (e) {}
            local tc = isTacticalToolID(tid);
            if (tc.Net) hasNet = true;
            if (tc.Pot) hasTacticalPot = true;
        }

        // Evaluate equipped Mainhand + all Backpack items (weapons, throwing bundles, shields, nets, bombs/pots).
        local mhInfo = this.inspectWeaponRaw(mh);
        local bestMeleeDmg = 0.0;
        local bestMeleeDirect = 0.25;
        local bestMeleeArmMult = 1.0;
        local primaryMeleeAP = 4;
        local maxMeleeReach = ::Math.max(1, _unit.getIdealRange());
        local has2HMelee = false;
        local meleeFromBagOnly = false;

        if (mh != null && mhInfo.IsMelee)
        {
            local eqAvg = (propDmgMax > 0) ? ((propDmgMin + propDmgMax) * 0.5 * meleeMult) : (mhInfo.AvgDmg * meleeMult);
            if (!mhInfo.Is2H && oh == null && propDmgMax <= mhInfo.DmgMax)
                eqAvg *= 1.25;
            bestMeleeDmg = ::Math.maxf(20.0, eqAvg);
            bestMeleeDirect = ::Math.maxf(0.0, ::Math.minf(1.0, (mhInfo.DirectMult + dirAdd + dirMeleeAdd) * dirMult));
            bestMeleeArmMult = ::Math.maxf(0.4, mhInfo.ArmorMult * armDmgMult);
            primaryMeleeAP = mhInfo.Is2H ? 6 : 4;
            if (mhInfo.RangeMax > maxMeleeReach) maxMeleeReach = mhInfo.RangeMax;
            if (mhInfo.Is2H) has2HMelee = true;
        }
        else if (mh == null)
        {
            // Unarmed / natural monster attack (Unhold, Lindwurm, Ghoul, Direwolf, Geist, etc.) reads directly from CurrentProperties!
            local natAvg = (propDmgMin + propDmgMax) * 0.5 * meleeMult;
            if (natAvg > 5.0)
            {
                bestMeleeDmg = natAvg;
                bestMeleeDirect = ::Math.maxf(0.15, ::Math.minf(1.0, (0.30 + dirAdd + dirMeleeAdd) * dirMult));
                bestMeleeArmMult = ::Math.maxf(0.5, armDmgMult);
                primaryMeleeAP = (_unit.getActionPointsMax() >= 8 && natAvg < 65.0) ? 4 : 6;
            }
        }

        local mainRangedScore = 0.0;
        local bagRangedScore = 0.0;
        local bestRangedHitDmg = 35.0;
        local bestRangedDirect = 0.30;
        local bestRangedArmMult = 0.85;
        local hasMainProj = false;
        local hasBagProj = false;

        local self = this;
        local function scoreRangedWeapon( _rw, _rwInfo, _inBag ) {
            if (_rw == null || !_rwInfo.IsRanged || !self.hasUsableRangedAmmo(_unit, _rw))
                return 0.0;
            local rawAvg = (_inBag || propDmgMax <= 0)
                ? (_rwInfo.AvgDmg * rangedMult)
                : ((propDmgMin + propDmgMax) * 0.5 * rangedMult);
            if (rawAvg <= 1.0) rawAvg = 35.0;
            local dPen = ::Math.maxf(0.10, ::Math.minf(1.0, (_rwInfo.DirectMult + dirAdd + dirRangedAdd + (_rwInfo.IsThrowing && hasDuelist ? 0.25 : 0.0)) * dirMult));
            if (!_inBag || rawAvg > bestRangedHitDmg)
            {
                bestRangedHitDmg = rawAvg;
                bestRangedDirect = dPen;
                bestRangedArmMult = ::Math.maxf(0.4, _rwInfo.ArmorMult * armDmgMult);
            }
            local effAcc = rsk + _rwInfo.AccBonus;
            local accFactor = ::Math.maxf(0.45, ::Math.minf(1.26, (effAcc - 25.0) / 50.0));
            local dmgFactor = ::Math.maxf(0.55, ::Math.minf(1.28, (rawAvg * (0.65 + 0.55 * dPen)) / 62.0));
            local baseR = _rwInfo.IsThrowing ? 0.95 : (_rwInfo.IsCrossbowOrGun ? 2.35 : 2.15);
            if (!_rwInfo.IsThrowing && _rwInfo.IsBow && ap >= 8)
                baseR += 0.15;
            local sc = baseR * accFactor * dmgFactor;
            if (_inBag)
                sc *= hasQuickSwap ? 0.85 : 0.52;
            return sc;
        };

        if (mh != null && mhInfo.IsRanged)
        {
            mainRangedScore = scoreRangedWeapon(mh, mhInfo, false);
            if (mainRangedScore > 0.05) hasMainProj = true;
        }

        if (items != null)
        {
            foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
            {
                if (bi == null) continue;
                local bid = null;
                try { bid = bi.getID(); } catch (e) {}
                local tc = isTacticalToolID(bid);
                if (tc.Net) hasNet = true;
                if (tc.Pot) hasTacticalPot = true;
                local isSh = false;
                try { isSh = bi.isItemType(::Const.Items.ItemType.Shield); } catch (e) {}
                if (isSh) hasBagShield = true;

                local bwInfo = this.inspectWeaponRaw(bi);
                if (bwInfo.IsMelee)
                {
                    local swapMult = hasQuickSwap ? 0.92 : 0.74;
                    local bDmg = bwInfo.AvgDmg * meleeMult * (!bwInfo.Is2H ? (hasDuelist ? 1.25 : 1.15) : 1.0) * swapMult;
                    if (bDmg > bestMeleeDmg)
                    {
                        bestMeleeDmg = bDmg;
                        bestMeleeDirect = ::Math.maxf(0.0, ::Math.minf(1.0, (bwInfo.DirectMult + (hasDuelist && !bwInfo.Is2H ? 0.25 : 0.0) + dirAdd + dirMeleeAdd) * dirMult));
                        bestMeleeArmMult = ::Math.maxf(0.4, bwInfo.ArmorMult * armDmgMult);
                        primaryMeleeAP = bwInfo.Is2H ? 6 : 4;
                        meleeFromBagOnly = !(mh != null && mhInfo.IsMelee);
                    }
                    if (bwInfo.Is2H && hasQuickSwap) has2HMelee = true;
                    if (bwInfo.RangeMax > maxMeleeReach && hasQuickSwap) maxMeleeReach = bwInfo.RangeMax;
                }
                if (bwInfo.IsRanged)
                {
                    local brs = scoreRangedWeapon(bi, bwInfo, true);
                    if (brs > bagRangedScore) bagRangedScore = brs;
                    if (brs > 0.05) hasBagProj = true;
                }
            }
        }
        if (bestMeleeDmg <= 1.0)
            bestMeleeDmg = 28.0 * meleeMult;

        local rangedThreat = ::Math.maxf(mainRangedScore, bagRangedScore);
        if (mainRangedScore > 0.5 && bagRangedScore > 0.5 && hasQuickSwap)
            rangedThreat += 0.25;

        // Status, fatigue, injury, and morale condition multipliers.
        local maxFat = ::Math.max(1, _unit.getFatigueMax());
        local remFat = ::Math.max(0, maxFat - fat);
        local isExhausted = (maxFat >= 50 && fat >= 25 && (remFat <= 18 || fat.tofloat() / maxFat.tofloat() >= 0.85));
        local condMult = 1.0;
        if (stunned) condMult *= 0.45;
        if (rooted || skills.hasSkill("effects.net")) condMult *= 0.78;
        if (isExhausted) condMult *= 0.80;
        if (injCnt > 0) condMult *= ::Math.maxf(0.68, 1.0 - 0.09 * injCnt);
        if (morale == ::Const.MoraleState.Confident) condMult *= 1.12;
        else if (morale > ::Const.MoraleState.Confident) condMult *= 1.04;
        else if (morale == ::Const.MoraleState.Wavering) condMult *= 0.78;
        else if (morale == ::Const.MoraleState.Breaking) condMult *= 0.52;
        if (skills.hasSkill("effects.possessed_undead") || skills.hasSkill("effects.bgp_necro_infusion"))
            condMult *= 1.22;

        rangedThreat *= condMult;

        // Effective Survivability (live HP + live Head/Body armor with Battle Forged / Nimble / Indomitable / MDef / Nine Lives).
        local nmbMult = 1.0;
        local nmb = skills.getSkillByID("perk.nimble");
        if (nmb != null)
        {
            try { nmbMult = ::Math.maxf(0.38, ::Math.minf(1.0, nmb.getChance())); } catch (e) { nmbMult = 0.50; }
        }
        local effHP = hp.tofloat() / ::Math.maxf(0.22, recvMult * nmbMult);
        local bfMit = hasBF ? ::Math.maxf(0.38, 1.0 - 0.0005 * (bodyArm + headArm)) : 1.0;
        local effArm = (bodyArm * 0.68 + headArm * 0.32) / bfMit;
        local evadeMult = 1.0 + ::Math.maxf(-0.12, ::Math.minf(0.85, mdef * 0.013))
            + (hasUnderdog ? 0.08 : 0.0)
            + (hasNineLives ? 0.12 : 0.0)
            + (skills.hasSkill("effects.riposte") ? 0.10 : 0.0);
        local effectiveEHP = ::Math.maxf(25.0, (effHP + effArm * 0.82) * evadeMult * (stunned ? 0.55 : 1.0));

        // Dynamic Offensive & Tactical Kit Score (V1.5.0 7-AP aware swing count + active Shieldwall offense discount).
        local maxAP = _unit.getActionPointsMax();
        local canDoubleSwing = (primaryMeleeAP <= 4 && maxAP >= primaryMeleeAP * 2);
        local canStepAndSwing = (maxAP >= primaryMeleeAP + 2);
        local swings = canDoubleSwing ? (isExhausted ? 1.0 : 1.72)
            : (canStepAndSwing ? (isExhausted ? 0.72 : 1.05) : (isExhausted ? 0.62 : 0.85));
        if (hasBerserk) swings += 0.20;
        if (hasVA) swings += 0.12;
        if (ap >= 12) swings += 0.45;
        local mskFactor = ::Math.maxf(0.28, ::Math.minf(1.45, (msk - 18.0) / 58.0));
        local penFactor = 0.65 + 0.55 * bestMeleeDirect + 0.18 * ::Math.maxf(-0.25, ::Math.minf(0.60, bestMeleeArmMult - 1.0));
        local swOffMult = skills.hasSkill("effects.shieldwall") ? 0.62 : 1.0;
        local meleeOff = bestMeleeDmg * swings * mskFactor * penFactor * (meleeFromBagOnly ? 0.72 : 1.0) * swOffMult * condMult;
        local rangedOff = rangedThreat * 30.0;

        local isCaster = false;
        foreach (sid in this.EnemyCasterSkills)
        {
            if (skills.hasSkill(sid)) { isCaster = true; break; }
        }
        if (!isCaster && (skills.hasSkill("actives.bgp_necro_raise") || skills.hasSkill("actives.pale_summon_zombie")
            || skills.hasSkill("actives.pale_summon_skeleton") || skills.hasSkill("actives.bgp_corpse_explosion")))
            isCaster = true;

        local isCommandSupport = skills.hasSkill("actives.rally_the_troops") || skills.hasSkill("actives.barbarian_drum")
            || skills.hasSkill("actives.warcry") || skills.hasSkill("actives.rf_command")
            || skills.hasSkill("actives.rf_hold_steady") || skills.hasSkill("perk.captain")
            || skills.hasSkill("perk.rf_inspiring_presence") || skills.hasSkill("effects.rf_faction_banner");

        local kitScore = 0.0;
        if (isCaster) kitScore += 46.0;
        if (skills.hasSkill("actives.ghastly_touch")) kitScore += 38.0;
        if (isCommandSupport) kitScore += 22.0;
        if (hasNet) kitScore += 15.0;
        if (hasTacticalPot) kitScore += 12.0;
        if (skills.hasSkill("actives.charge") || skills.hasSkill("actives.line_breaker") || skills.hasSkill("actives.rf_pummel"))
            kitScore += 14.0;
        if (skills.hasSkill("actives.hook") || skills.hasSkill("actives.repel") || skills.hasSkill("actives.strike_down") || skills.hasSkill("actives.knock_out"))
            kitScore += 10.0;
        if (skills.hasSkill("actives.footwork") || skills.hasSkill("actives.rf_move_under_cover") || skills.hasSkill("actives.rotation"))
            kitScore += 9.0;
        if (skills.hasSkill("actives.taunt") || skills.hasSkill("actives.adrenaline"))
            kitScore += 7.0;
        if (maxMeleeReach >= 2)
            kitScore += 10.0;
        kitScore *= condMult;

        local offenseScore = ::Math.maxf(meleeOff, rangedOff) + kitScore;
        local meleeThreat = meleeOff / 52.0;
        local combatPower = ::Math.maxf(0.18, (effectiveEHP / 215.0) * 0.38 + (offenseScore / 78.0) * 0.62);

        local prof = {
            Alive = true,
            CombatPower = combatPower,
            EffectiveEHP = effectiveEHP,
            OffenseScore = offenseScore,
            MeleeThreat = meleeThreat,
            RangedThreatScore = rangedThreat,
            KitScore = kitScore,
            BestMeleeHitDmg = bestMeleeDmg,
            BestMeleeDirect = bestMeleeDirect,
            BestMeleeArmMult = bestMeleeArmMult,
            BestRangedHitDmg = bestRangedHitDmg,
            BestRangedDirect = bestRangedDirect,
            BestRangedArmMult = bestRangedArmMult,
            PrimaryMeleeAP = primaryMeleeAP,
            MaxMeleeReach = maxMeleeReach,
            Has2HMelee = has2HMelee,
            HasShield = hasShield,
            HasBagShield = hasBagShield,
            HasNet = hasNet,
            HasTacticalPot = hasTacticalPot,
            HasQuickSwap = hasQuickSwap,
            HasProjectileRanged = (hasMainProj || (hasBagProj && hasQuickSwap)),
            IsCaster = isCaster,
            IsCommandSupport = isCommandSupport,
            InjuryCount = injCnt
        };
        if ("UnitProfileCache" in state)
            state.UnitProfileCache[uKey] <- prof;
        return prof;
    },

    function unitRangedScore( _actor, _isEnemy )
    {
        if (::MSU.isNull(_actor) || !_actor.isAlive() || _actor.isDying() || !_actor.isPlacedOnMap())
            return 0.0;
        if (_actor.getMoraleState() == ::Const.MoraleState.Fleeing)
            return 0.0;
        local skills = _actor.getSkills();
        local prof = this.getUnitDynamicProfile(_actor);
        if (_isEnemy)
        {
            foreach (sid in this.EnemyCasterSkills)
            {
                if (skills.hasSkill(sid))
                    return ::Math.maxf(2.5, prof.RangedThreatScore);
            }
        }
        local score = prof.RangedThreatScore;
        if (!_isEnemy && score < 1.0)
        {
            // Only true ranged spells count; pale_corpse_shot is shared by all Scourge melee bros and must not inflate ranged score.
            if (skills.hasSkill("actives.pale_weaken") || skills.hasSkill("actives.pale_arrow_rain"))
                score = 1.0;
        }
        return score;
    },

    function collectEnemies( _actor, _agent )
    {
        local seen = {};
        local enemies = [];
        local all = ::Tactical.Entities.getAllInstances();
        foreach (factionIdx, list in all)
        {
            if (list.len() == 0 || factionIdx == _actor.getFaction() || _actor.isAlliedWith(factionIdx))
                continue;
            foreach (e in list)
            {
                if (::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap() || !e.isAttackable())
                    continue;
                if (e.isHiddenToPlayer() || !e.getTile().IsVisibleForPlayer)
                    continue;
                local id = e.getID();
                if (!(id in seen))
                {
                    seen[id] <- true;
                    enemies.push(e);
                }
            }
        }
        if (_agent != null)
        {
            foreach (entry in _agent.getKnownOpponents())
            {
                local e = entry.Actor;
                if (::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap() || !e.isAttackable())
                    continue;
                if (e.isAlliedWith(_actor) || e.isHiddenToPlayer() || !e.getTile().IsVisibleForPlayer)
                    continue;
                local id = e.getID();
                if (!(id in seen))
                {
                    seen[id] <- true;
                    enemies.push(e);
                }
            }
        }
        return enemies;
    },

    function assessBattle( _actor, _agent )
    {
        local state = this.battleState();
        local round = ::Time.getRound();
        // Gen 36 per-action O(1) cache: avoids recomputing full Brothers x Enemies scans 10-15x during one actor's evaluation!
        local cKey = null;
        if (state.Round == round && _actor != null && !::MSU.isNull(_actor) && _actor.isPlacedOnMap())
        {
            local cTile = _actor.getTile();
            local hCnt = 0;
            local pCnt = 0;
            try { hCnt = ::Tactical.Entities.getHostilesNum(); } catch (e) {}
            try { pCnt = ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player).len(); } catch (e) {}
            cKey = round + ":" + _actor.getID() + ":" + _actor.getActionPoints() + ":" + cTile.ID + ":" + hCnt + ":" + pCnt + ":" + (_agent != null ? 1 : 0);
            if (state.AssessCache != null && state.AssessCache.Key == cKey)
                return state.AssessCache.Info;
        }
        local enemies = this.collectEnemies(_actor, _agent);
        local brothers = [];
        local allAllies = [];
        local all = ::Tactical.Entities.getAllInstances();
        foreach (factionIdx, list in all)
        {
            if (list.len() == 0 || (factionIdx != _actor.getFaction() && !_actor.isAlliedWith(factionIdx)))
                continue;
            foreach (ally in list)
            {
                if (::MSU.isNull(ally) || !ally.isAlive() || ally.isDying() || !ally.isPlacedOnMap())
                    continue;
                allAllies.push(ally);
                if (factionIdx == ::Const.Faction.Player)
                    brothers.push(ally);
            }
        }

        local playerRanged = 0.0;
        local playerProjectileRanged = 0.0;
        foreach (ally in allAllies)
        {
            local aProf = this.getUnitDynamicProfile(ally);
            local prs = this.unitRangedScore(ally, false);
            playerRanged += prs;
            if (ally.isArmedWithRangedWeapon() || aProf.HasProjectileRanged)
                playerProjectileRanged += aProf.RangedThreatScore;
        }

        local enemyRanged = 0.0;
        local enemyProjectileRanged = 0.0;
        foreach (foe in enemies)
        {
            local eProf = this.getUnitDynamicProfile(foe);
            local rs = this.unitRangedScore(foe, true);
            enemyRanged += rs;
            if (foe.isArmedWithRangedWeapon() || eProf.HasProjectileRanged)
                enemyProjectileRanged += eProf.RangedThreatScore;
        }

        local frontlineMinDist = 99;
        local engagedBrothers = 0;
        local maxBroZoc = 0;
        local activeEnemies = 0;
        local enemyChargers = 0;
        local enemyUrgentCasters = 0;
        local enemyMiasmaPriests = 0;
        local enemyStrongMelee = 0;
        local allyInHazard = false;
        foreach (ally in allAllies)
        {
            local at = ally.getTile();
            if (at != null && at.Properties.Effect != null && at.Properties.Effect.IsPositive == false
                && (ally.getFaction() == ::Const.Faction.Player || ::BGP.Champion.isGuard(ally)))
            {
                allyInHazard = true;
                break;
            }
        }
        foreach (foe in enemies)
        {
            if (foe.getMoraleState() != ::Const.MoraleState.Fleeing)
            {
                ++activeEnemies;
                local fs = foe.getSkills();
                local ft = foe.getTile();
                local minBroDist = 99;
                foreach (bro in brothers)
                {
                    local bd = ft.getDistanceTo(bro.getTile());
                    if (bd < minBroDist) minBroDist = bd;
                }
                local minAllyDist = minBroDist;
                if (minAllyDist > 7)
                {
                    foreach (ally in allAllies)
                    {
                        local ad = ft.getDistanceTo(ally.getTile());
                        if (ad < minAllyDist) minAllyDist = ad;
                    }
                }
                // Gen 63 (#2): Only count unengaged, unstunned chargers within realistic threat proximity (<= 7 hexes of brothers).
                if (fs.hasSkill("actives.charge")
                    && !foe.getCurrentProperties().IsStunned
                    && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0
                    && minBroDist <= 7)
                {
                    ++enemyChargers;
                }
                if (fs.hasSkill("actives.raise_undead") || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma"))
                    ++enemyUrgentCasters;
                // Gen 63 (#1): Gate Ancient Priest Miasma/Horror push by actual spell reach (<= 7 hexes to any ally or an ally already in hazard)
                // so a distant Priest at 9-14 hexes never forces a Round-1 sprint into an Ancient Legion Shieldwall + Pike phalanx.
                if ((fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma"))
                    && (minAllyDist <= 7 || allyInHazard))
                {
                    ++enemyMiasmaPriests;
                }
                if (this.isDangerousMeleeEnemy(foe))
                {
                    local fProf = this.getUnitDynamicProfile(foe);
                    if (fProf.MeleeThreat >= 1.10 || fProf.EffectiveEHP >= 190.0 || fProf.Has2HMelee)
                        ++enemyStrongMelee;
                }
            }
        }
        local engagedBrothers = 0;
        local maxBroZoc = 0;
        local enemyPolearmInRange = false;
        foreach (bro in brothers)
        {
            local bt = bro.getTile();
            local bZoc = bt.getZoneOfControlCountOtherThan(bro.getAlliedFactions());
            if (bZoc > 0)
            {
                ++engagedBrothers;
                if (bZoc > maxBroZoc) maxBroZoc = bZoc;
            }
            foreach (foe in enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                    continue;
                local ft = foe.getTile();
                local d = bt.getDistanceTo(ft);
                if (d < frontlineMinDist)
                    frontlineMinDist = d;
                if (d <= 2 && foe.getIdealRange() >= 2 && !foe.isArmedWithRangedWeapon()
                    && !foe.getCurrentProperties().IsStunned && ::Math.abs(bt.Level - ft.Level) <= 1)
                    enemyPolearmInRange = true;
            }
        }

        // Hold-line is an early-battle opener only: once real melee has joined (including enemy 2-tile Pikes poking our line from dist 2
        // OR our Lich King / >= 2 undead vanguard blockers actively clashing within 3-4 hexes of our human line against >= 3 close enemies!)
        // Sticky melee contact latch: once frontline brothers join combat (`engagedBrothers`) or an enemy Reach-2 polearm strikes in range,
        // never re-enter hold mode (do NOT trigger on disposable summons clashing ahead of our ridge against Ancient/Necro!).
        local round = ::Time.getRound();
        local rangedAdvPre = (enemyRanged <= 0.01 || enemyRanged < playerRanged) && enemyMiasmaPriests == 0 && enemyChargers < 3;
        if (engagedBrothers >= 2
            || enemyPolearmInRange
            || (engagedBrothers >= 1 && (round >= 3 || maxBroZoc >= 2 || !rangedAdvPre))
            || ::Tactical.Entities.isEnemyRetreating()
            || (enemies.len() > 0 && activeEnemies == 0))
        {
            state.MeleeJoined = true;
        }
        // Gen 63 (#6B): Dynamic scout-clearance reset. If 1-2 fast vanguard scouts (e.g. zombie hounds / direwolves) died early (Rounds 1-5)
        // while the main enemy body (>= 4 active enemies) is still >= 4 hexes away and zero allies remain in ZoC, re-anchor HoldLine & CompanyContact!
        else if (state.MeleeJoined && round <= 5 && engagedBrothers == 0 && frontlineMinDist >= 4 && activeEnemies >= 4
            && !state.StallBroken && !::Tactical.Entities.isEnemyRetreating())
        {
            local anyUndeadEngaged = false;
            foreach (ally in allAllies)
            {
                if (ally.getFaction() == ::Const.Faction.PlayerAnimals && ally.getFlags().has("undead")
                    && ally.getTile().getZoneOfControlCountOtherThan(ally.getAlliedFactions()) > 0)
                {
                    anyUndeadEngaged = true;
                    break;
                }
            }
            if (!anyUndeadEngaged)
            {
                state.MeleeJoined = false;
                try {
                    if (("PaleSovereign" in ::getroottable()) && ::PaleSovereign.Battle != null)
                        ::PaleSovereign.Battle.CompanyContact = false;
                } catch (e) {}
            }
        }

        // Stall-breaker: if enemies refuse to close distance for 2 consecutive rounds while no brother is engaged (e.g. lone backline Necromancer), break hold.
        // Also track whether melee enemies stubbornly camp on high ground above our frontline for 2 rounds so uphill bait escalates to flanking/climbing.
        local enemyCampingHighGround = false;
        if (engagedBrothers == 0 && activeEnemies > 0 && brothers.len() > 0)
        {
            foreach (foe in enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                local ft = foe.getTile();
                local nearBroDist = 99;
                local nearBroLvl = ft.Level;
                foreach (bro in brothers)
                {
                    if (this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                    local bt = bro.getTile();
                    local d = ft.getDistanceTo(bt);
                    if (d < nearBroDist) { nearBroDist = d; nearBroLvl = bt.Level; }
                }
                if (nearBroDist <= 5 && ft.Level > nearBroLvl)
                {
                    enemyCampingHighGround = true;
                    break;
                }
            }
        }
        if (round > state.Round)
        {
            if (state.Round >= 1 && activeEnemies > 0 && engagedBrothers == 0)
            {
                if (frontlineMinDist >= state.LastMinDist && state.LastOffenseRound < round - 1)
                    ++state.StallRounds;
                else if (frontlineMinDist <= 2 && round >= 3)
                    ++state.StallRounds;
                else
                    state.StallRounds = 0;
                if (state.StallRounds >= 2 || (round >= 3 && frontlineMinDist <= 2))
                    state.StallBroken = true;
            }
            else if (engagedBrothers > 0)
            {
                state.StallRounds = 0;
            }
            if (state.Round >= 1 && engagedBrothers == 0 && enemyCampingHighGround && frontlineMinDist >= state.LastMinDist)
            {
                ++state.HillBaitRounds;
                if (state.HillBaitRounds >= 2)
                    state.HillCampStall = true;
            }
            else if (engagedBrothers > 0 || !enemyCampingHighGround || frontlineMinDist < state.LastMinDist)
            {
                state.HillBaitRounds = 0;
            }
            state.LastMinDist = frontlineMinDist;
            state.Round = round;
        }

        local totalHostilesEarly = enemies.len();
        try { totalHostilesEarly = ::Math.max(totalHostilesEarly, ::Tactical.Entities.getHostilesNum()); } catch (e) {}
        local heavyFogUnknown = (round <= 3 && totalHostilesEarly >= 8 && enemies.len() * 100 < totalHostilesEarly * 55);
        local rangedAdvantage = !heavyFogUnknown && (enemyRanged <= 0.01 || enemyRanged < playerRanged);
        // Only long-range AoE/CC punishers (Ancient Priests within 7 hexes) force immediate Round-1/2 charges;
        // enemy Necromancers behind slow Zombies do NOT force our melee brothers to charge into Zombies and gift first strike!
        local casterPush = (enemyMiasmaPriests > 0);
        local noEnemyRanged = (!heavyFogUnknown && enemyProjectileRanged <= 0.01 && enemyMiasmaPriests == 0 && enemyChargers < 3
            && !state.StallBroken && !::Tactical.Entities.isEnemyRetreating() && activeEnemies > 0);
        // Gen 52 + Gen 63: HoldLine applies past Round 1 ONLY against confirmed pure melee-only camps (`noEnemyRanged`),
        // or on Round 1 when we see the enemy line (`!heavyFogUnknown`) and hold ranged advantage.
        local holdLine = (noEnemyRanged || (round == 1 && rangedAdvantage))
            && !(round >= 3 && frontlineMinDist <= 2)
            && enemyChargers < 3 && !casterPush && !state.StallBroken && !state.MeleeJoined && activeEnemies > 0;
        // Distinguish pure light-melee archer swarms (e.g. Goblins: rush to silence bows) from hybrid heavy-ranged + elite-melee armies
        // (e.g. Nomads with Executioners/Desert Devils, Noble/Southern armies: advance cohesively behind Shieldwalls instead of scatter-sprinting!).
        local lightMeleeVolleyRush = (enemyProjectileRanged >= 10.0 && enemyStrongMelee <= 4);
        local hybridRangedHeavyMelee = (enemyProjectileRanged >= 5.0 && enemyStrongMelee >= 5);

        // Gen 59 (`morale_regime_v2`): Two-Sided Morale & Weighted Dynamic Battle Regime (PRESSURE / EVEN / FAVORABLE / CRUSHING).
        // Accounts for both enemy morale collapse (`enemyCollapseRatio`) and player fragile morale (`allyFragileMorale`),
        // discounts disposable summons (`0.60x` power, `0.45` headcount), and shifts power toward live offensive lethality (`0.38 EHP + 0.62 Offense`).
        local enemyPower = 0.0;
        local eConf = 0, eWav = 0, eBrk = 0, eFlee = 0;
        foreach (foe in enemies)
        {
            local em = foe.getMoraleState();
            if (em == ::Const.MoraleState.Fleeing)
            {
                ++eFlee;
                continue;
            }
            if (em == ::Const.MoraleState.Confident) ++eConf;
            else if (em == ::Const.MoraleState.Wavering) ++eWav;
            else if (em == ::Const.MoraleState.Breaking) ++eBrk;
            enemyPower += this.getUnitDynamicProfile(foe).CombatPower;
        }
        local enemyCollapseRatio = (eWav * 0.55 + eBrk * 1.0 + eFlee * 0.85) / ::Math.max(1, enemies.len()).tofloat();

        local allyPower = 0.0;
        local effAllies = 0.0;
        local summonCount = 0;
        local hasNecroMentor = false;
        local pConf = 0, pFearless = 0, pWav = 0, pBrk = 0, pFlee = 0;
        foreach (bro in brothers)
        {
            local bm = bro.getMoraleState();
            if (bm == ::Const.MoraleState.Fleeing) ++pFlee;
            else if (bm == ::Const.MoraleState.Breaking) ++pBrk;
            else if (bm == ::Const.MoraleState.Wavering) ++pWav;
            else if (bm == ::Const.MoraleState.Confident) ++pConf;
            else if (bm > ::Const.MoraleState.Confident) ++pFearless;
            if (bro.getSkills().hasSkill("actives.bgp_necro_raise"))
                hasNecroMentor = true;
        }
        foreach (ally in allAllies)
        {
            if (ally.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local cp = this.getUnitDynamicProfile(ally).CombatPower;
            local isCore = (ally.getFaction() == ::Const.Faction.Player) || ::BGP.Champion.isGuard(ally);
            if (!isCore)
            {
                try {
                    isCore = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isDeployed(::PaleSovereign.mainPet(), ally);
                } catch (e) {}
            }
            if (isCore)
            {
                allyPower += cp;
                effAllies += 1.0;
            }
            else
            {
                ++summonCount;
                allyPower += cp * 0.60;
                effAllies += 0.45;
            }
        }
        if (round <= 2 && hasNecroMentor && summonCount < 4)
            allyPower += (4 - summonCount) * 0.45;

        local nBros = ::Math.max(1, brothers.len()).tofloat();
        local allyFragileMorale = (pWav * 0.60 + pBrk * 1.10 + pFlee * 1.20) / nBros;
        local allyConfRatio = (pConf * 1.0 + pFearless * 0.35) / nBros;
        local rawPressure = enemyPower / ::Math.maxf(0.5, allyPower);
        local moraleTilt = ::Math.maxf(0.58, ::Math.minf(1.45,
            1.0 + allyFragileMorale * 0.35 - enemyCollapseRatio * 0.38 - allyConfRatio * 0.08
            + (eConf.tofloat() / ::Math.max(1, activeEnemies).tofloat()) * 0.10));
        local pressureIndex = rawPressure * moraleTilt;

        local isRetreating = ::Tactical.Entities.isEnemyRetreating();
        // Gen 63 (#5): Fog-of-War Concealment Guard in Rounds 1-2.
        // Compare visible `enemies.len()` against `getHostilesNum()` so seeing only 1-11 vanguard scouts while 6+ main-body enemies
        // remain hidden in Fog of War never triggers a false-positive `isCrushing` / `isFavorable` Round-1 charge!
        local totalHostiles = enemies.len();
        try { totalHostiles = ::Math.max(totalHostiles, ::Tactical.Entities.getHostilesNum()); } catch (e) {}
        local unseenHostiles = ::Math.max(0, totalHostiles - enemies.len());
        local fogConcealed = !isRetreating && round <= 2 && totalHostiles >= 6 && unseenHostiles >= 3
            && enemies.len() < totalHostiles * 0.80;
        local isPressure = !isRetreating && (
            pressureIndex >= 1.28
            || (activeEnemies >= 7 && activeEnemies >= effAllies * 1.45 && pressureIndex >= 1.08)
            || (allyFragileMorale >= 0.42 && (pBrk + pFlee) >= 2 && enemyCollapseRatio < 0.35)
        );
        local isCrushing = !isPressure && !fogConcealed && !((pBrk + pFlee) >= 2 && activeEnemies >= 3) && (
            isRetreating
            || pressureIndex <= 0.56
            || (enemyCollapseRatio >= 0.55 && pressureIndex <= 0.78 && allyFragileMorale < 0.25)
            || (activeEnemies <= 4 && pressureIndex <= 0.70 && effAllies >= activeEnemies * 1.60)
            || (activeEnemies <= 3 && effAllies >= activeEnemies * 1.85)
        );
        local isFavorable = !isPressure && !isCrushing && !fogConcealed && !(allyFragileMorale >= 0.38 && enemyCollapseRatio < 0.30) && (
            pressureIndex <= 0.86
            || (enemyCollapseRatio >= 0.40 && pressureIndex <= 0.98)
            || (activeEnemies <= 5 && effAllies >= activeEnemies + 2.2 && pressureIndex <= 0.96)
        );
        local regime = isPressure ? "PRESSURE" : (isCrushing ? "CRUSHING" : (isFavorable ? "FAVORABLE" : "EVEN"));
        if (isCrushing)
        {
            holdLine = false;
            noEnemyRanged = false;
        }

        // Gen 41: Compute and cache company-level Round-1 opening terrain plan (SEIZE_FORWARD / FALLBACK_REAR / NONE)
        // once from initial spawn geometry so the squad acts coherently instead of waiting at the foot of a slope.
        if (state.OpeningPlan == null && round == 1 && engagedBrothers == 0 && activeEnemies > 0 && brothers.len() > 0)
        {
            state.OpeningPlan = this.evaluateOpeningTerrainPlan(
                brothers, enemies, rangedAdvantage, playerRanged, enemyProjectileRanged,
                enemyMiasmaPriests, lightMeleeVolleyRush, isCrushing
            );
        }
        local openingPlan = (round <= 2 && !state.MeleeJoined && engagedBrothers == 0 && !state.StallBroken)
            ? state.OpeningPlan : null;

        local resInfo = {
            Enemies = enemies,
            Brothers = brothers,
            ActiveEnemies = activeEnemies,
            EffAllies = effAllies,
            HasNecroMentor = hasNecroMentor,
            EnemyCollapseRatio = enemyCollapseRatio,
            AllyFragileMorale = allyFragileMorale,
            PlayerRanged = playerRanged,
            PlayerProjectileRanged = playerProjectileRanged,
            EnemyRanged = enemyRanged,
            EnemyProjectileRanged = enemyProjectileRanged,
            EnemyChargers = enemyChargers,
            EnemyUrgentCasters = enemyUrgentCasters,
            EnemyMiasmaPriests = enemyMiasmaPriests,
            EnemyStrongMelee = enemyStrongMelee,
            LightMeleeVolleyRush = lightMeleeVolleyRush,
            HybridRangedHeavyMelee = hybridRangedHeavyMelee,
            PressureIndex = pressureIndex,
            Regime = regime,
            IsPressure = isPressure,
            IsFavorable = (isFavorable || isCrushing),
            IsCrushing = isCrushing,
            FrontlineMinDist = frontlineMinDist,
            EngagedBrothers = engagedBrothers,
            RangedAdvantage = rangedAdvantage,
            HoldLine = holdLine,
            NoEnemyRanged = noEnemyRanged,
            StallBroken = state.StallBroken,
            HillCampStall = state.HillCampStall,
            OpeningPlan = openingPlan
        };
        if (cKey != null)
            state.AssessCache = { Key = cKey, Info = resInfo };
        return resInfo;
    },

    function nearestActiveEnemyDist( _actor, _enemies )
    {
        local origin = _actor.getTile();
        local best = 99;
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned)
                continue;
            local d = origin.getDistanceTo(foe.getTile());
            if (d < best)
                best = d;
        }
        return best;
    },

    function cheapestMeleeSkill( _actor, _ignoreAffordable = false )
    {
        local best = null;
        foreach (s in _actor.getSkills().m.Skills)
        {
            if (s == null || !s.m.IsActive || !s.m.IsAttack || !s.m.IsTargeted || s.m.IsRanged)
                continue;
            if (!s.m.IsWeaponSkill && s.getID() != "actives.hand_to_hand")
                continue;
            if (s.isHidden() || !s.isUsable() || (!_ignoreAffordable && !s.isAffordable()))
                continue;
            if (best == null || s.getActionPointCost() < best.getActionPointCost()
                || (s.getActionPointCost() == best.getActionPointCost() && s.getFatigueCost() < best.getFatigueCost()))
                best = s;
        }
        return best;
    },

    // Compute exact post-movement AP and Fatigue costs of _skill after executing _moveCost across all installed mods:
    // starts from live getActionPointCost()/getFatigueCost() (covering all static/current-state modifiers across all mods)
    // and simulates Reforged's 4 movement-dependent perks (Spear Mastery expiry, Vigorous Assault, Opportunist, Vanquisher).
    function previewSkillCostsAfterMove( _actor, _skill, _moveCost )
    {
        local effAP = _skill.getActionPointCost();
        local effFat = _skill.getFatigueCost();
        local bonus = false;
        if (_moveCost == null || _moveCost.Tiles <= 0)
            return { AP = effAP, Fat = effFat, Bonus = false };

        local skills = _actor.getSkills();
        local spearExpired = false;

        // 1. Reforged Spear Mastery (reverse trap): 0 AP / 0.5x Fat expires if total tiles moved exceeds allowed limit
        // (1 tile for 1H spears, 0 tiles for 2H spears); if it stays active after a 1-tile 1H move, flag Bonus = true.
        local sp = skills.getSkillByID("perk.mastery.spear");
        if (sp != null)
        {
            try {
                if (!sp.m.IsSpent && sp.isSkillValid(_skill))
                {
                    if (sp.m.TilesMoved + _moveCost.Tiles > sp.getMaxTilesAllowed())
                    {
                        spearExpired = true;
                        local baseAP = 4;
                        try {
                            baseAP = _skill.getBaseValue("ActionPointCost");
                        } catch (e2) {
                            local w = _skill.getItem();
                            baseAP = (w != null && !::MSU.isNull(w) && w.isItemType(::Const.Items.ItemType.TwoHanded)) ? 6 : 4;
                        }
                        effAP = ::Math.max(0, baseAP + _actor.getCurrentProperties().AdditionalActionPointCost);
                        effFat = ::Math.ceil(effFat / ::Math.maxf(0.1, sp.m.FatigueCostMultMult)).tointeger();
                    }
                    else
                    {
                        bonus = true;
                    }
                }
            } catch (e) {}
        }

        // 2. Reforged Vigorous Assault: every BonusEveryXTiles (2) moved grants -1 AP (min 1) & -10% Fat on next attack.
        // Note: Autopilot keeps IsControlledByPlayer == true, so Reforged does not pre-discount live ActionPointCost.
        local va = skills.getSkillByID("perk.rf_vigorous_assault");
        if (va != null)
        {
            try {
                if (va.isSkillValid(_skill))
                {
                    local step = ::Math.max(1, va.m.BonusEveryXTiles);
                    local curStacks = (va.m.NumTilesMoved / step).tointeger();
                    local newStacks = ((va.m.NumTilesMoved + _moveCost.Tiles) / step).tointeger();
                    local apDrop = spearExpired ? newStacks : (newStacks - curStacks);
                    if (apDrop > 0)
                    {
                        if (effAP > 1)
                            effAP = ::Math.max(1, effAP - apDrop);
                        bonus = true;
                    }
                    if (newStacks > curStacks)
                    {
                        local curMult = ::Math.maxf(0.0, 1.0 - 0.1 * curStacks);
                        local newMult = ::Math.maxf(0.0, 1.0 - 0.1 * newStacks);
                        effFat = curMult > 0.01 ? ::Math.floor(effFat * newMult / curMult).tointeger() : 0;
                        bonus = true;
                    }
                }
            } catch (e) {}
        }

        // 3. Reforged Opportunist: stepping onto an unused enemy corpse primes 0 AP & reduced Fat for next Throwing attack.
        local opp = skills.getSkillByID("perk.rf_opportunist");
        if (opp != null && _moveCost.End != null)
        {
            try {
                if (!opp.m.IsPrimed && opp.isSkillValid(_skill) && opp.canProcOntile(_moveCost.End))
                {
                    effAP = 0;
                    effFat = ::Math.floor(effFat * opp.m.FatigueCostMult).tointeger();
                    bonus = true;
                }
            } catch (e) {}
        }

        // 4. Reforged Vanquisher: stepping onto a tile where this actor killed an enemy this turn halves next skill AP (>1).
        local vanq = skills.getSkillByID("perk.rf_vanquisher");
        if (vanq != null && _moveCost.End != null)
        {
            try {
                if (!vanq.m.IsSpent && !vanq.m.IsInEffect && vanq.isTileValid(_moveCost.End))
                {
                    if (effAP > 1)
                        effAP = (effAP / 2).tointeger();
                    bonus = true;
                }
            } catch (e) {}
        }

        return { AP = effAP, Fat = effFat, Bonus = bonus };
    },

    function hasAdjacentTarget( _actor, _skill, _enemies )
    {
        local origin = _actor.getTile();
        foreach (foe in _enemies)
        {
            local ft = foe.getTile();
            if (origin.getDistanceTo(ft) <= _skill.getMaxRange() && _skill.isUsableOn(ft, origin))
                return true;
        }
        return false;
    },

    function isDangerousMeleeEnemy( _foe )
    {
        if (::MSU.isNull(_foe) || !_foe.isAlive() || _foe.isDying())
            return false;
        if (_foe.getMoraleState() == ::Const.MoraleState.Fleeing || _foe.getCurrentProperties().IsStunned)
            return false;
        // Pure ranged archers and enemy casters do not warrant wasting AP/fatigue on Shieldwall when we can kill them.
        if (_foe.isArmedWithRangedWeapon())
        {
            local w = _foe.getMainhandItem();
            if (w != null && !w.isItemType(::Const.Items.ItemType.Ammo))
                return false;
        }
        local tSkills = _foe.getSkills();
        if (tSkills.hasSkill("actives.raise_undead") || tSkills.hasSkill("actives.root") || tSkills.hasSkill("actives.hex"))
            return false;
        return true;
    },

    function countDangerousMeleeAdjacent( _actor, _enemies )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            local ft = foe.getTile();
            if (origin.getDistanceTo(ft) == 1 && ::Math.abs(origin.Level - ft.Level) <= 1)
                ++n;
        }
        return n;
    },

    function countDangerousMeleeWithin( _actor, _enemies, _range )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            if (origin.getDistanceTo(foe.getTile()) <= _range)
                ++n;
        }
        return n;
    },

    // Gen 63 (#2): Local Spearwall helpers so distant Orc Young on the far flank never disable Spearwall against Orc Warriors/Berserkers!
    function countNonChargerDangerousMeleeWithin( _actor, _enemies, _range )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe) || foe.getSkills().hasSkill("actives.charge"))
                continue;
            if (origin.getDistanceTo(foe.getTile()) <= _range)
                ++n;
        }
        return n;
    },

    function countLocalUnengagedChargers( _actor, _enemies, _range )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned)
                continue;
            if (!foe.getSkills().hasSkill("actives.charge"))
                continue;
            local ft = foe.getTile();
            if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                continue;
            if (origin.getDistanceTo(ft) <= _range)
                ++n;
        }
        return n;
    },

    // Gen 63 (#4): Check whether an enemy shooter `_foe` can genuinely reach `_targetTile` on its turn this round
    // (`maxRange + sameTurnMoveSteps + elevationBonus + _extraSteps`), filtering out distant map-edge crossbows/archers!
    function canEnemyShooterThreatenTile( _foe, _targetTile, _extraSteps = 0 )
    {
        if (_foe == null || _targetTile == null || !_foe.isArmedWithRangedWeapon())
            return false;
        if (_foe.getMoraleState() == ::Const.MoraleState.Fleeing || _foe.getCurrentProperties().IsStunned)
            return false;
        local ft = _foe.getTile();
        if (ft == null || ft.getZoneOfControlCountOtherThan(_foe.getAlliedFactions()) > 0)
            return false;
        local w = _foe.getMainhandItem();
        if (w == null || !this.hasUsableRangedAmmo(_foe, w))
            return false;
        local wInfo = this.inspectWeaponRaw(w);
        local maxR = ::Math.max(2, wInfo.RangeMax);
        local shotAP = 4;
        local foundSk = false;
        foreach (s in _foe.getSkills().m.Skills)
        {
            if (s != null && s.m.IsActive && s.m.IsAttack && s.m.IsRanged && !s.isHidden())
            {
                local sr = s.getMaxRange();
                if (sr > maxR) maxR = sr;
                local sap = s.getActionPointCost();
                if (!foundSk || sap < shotAP) { shotAP = sap; foundSk = true; }
            }
        }
        local unloaded = false;
        try { if (wInfo.IsCrossbowOrGun && ("isLoaded" in w) && !w.isLoaded()) unloaded = true; } catch (e) {}
        if (unloaded)
            shotAP += 4;
        local moveSteps = _foe.getCurrentProperties().IsRooted ? 0 : ::Math.max(0, ((_foe.getActionPoints() - shotAP) / 2).tointeger());
        local elevBonus = (maxR >= 4 && !wInfo.IsCrossbowOrGun) ? ::Math.max(0, ft.Level - _targetTile.Level) : 0;
        return ft.getDistanceTo(_targetTile) <= (maxR + moveSteps + elevBonus + _extraSteps);
    },

    function nearestDangerousMeleeDist( _actor, _enemies )
    {
        local origin = _actor.getTile();
        local best = 99;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            local d = origin.getDistanceTo(foe.getTile());
            if (d < best)
                best = d;
        }
        return best;
    },

    // Check whether a shieldbearer is currently adjacent to a live enemy engaged in melee with Mentor (dist <= 1)
    // and can immediately strike that enemy (so the shieldbearer attacks directly to save Mentor instead of raising Shieldwall).
    function isPeelingMentorMelee( _actor, _info )
    {
        if (!::BGP.hasShield(_actor) || _actor.getHitpointsPct() < 0.40)
            return false;
        local chief = null;
        foreach (bro in _info.Brothers)
        {
            if (this.isCasterRole(bro)) { chief = bro; break; }
        }
        if (chief == null)
            return false;
        local chiefTile = chief.getTile();
        if (chiefTile.getZoneOfControlCountOtherThan(chief.getAlliedFactions()) <= 0)
            return false;
        local atk = this.cheapestMeleeSkill(_actor);
        if (atk == null)
            return false;
        local myTile = _actor.getTile();
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local ft = foe.getTile();
            if (chiefTile.getDistanceTo(ft) <= 1 && ::Math.abs(chiefTile.Level - ft.Level) <= 1
                && myTile.getDistanceTo(ft) <= atk.getMaxRange() && atk.isUsableOn(ft, myTile))
            {
                return true;
            }
        }
        return false;
    },

    // Check whether an engaged shieldbearer should strike before raising Shieldwall.
    // Gen 42: Mathematical Expected-Damage-Saved evaluator for actives.shieldwall.
    // Accounts for:
    //   1) Enemy target selection: enemies attack the lowest-MDef / softest ally in their weapon reach (so if a lower-MDef ally
    //      or Skeleton/OrcYoung stands inside an adjacent enemy's reach, pTarget on our high-MDef shieldbearer drops sharply!).
    //   2) True 5%-95% hit-chance floor/ceiling: if enemy hit chance is ALREADY 5% without Shieldwall, Shieldwall saves 0 damage!
    //   3) Expected swings (AP/fatigue/1H vs 2H/incoming 1-step melee/ranged shooters) x weapon average damage.
    // Convert raw pre-armor weapon hit damage into armor-aware HP-equivalent threat against _actor's live Head/Body armor,
    // Battle Forged, Nimble, and Indomitable/damage-received multipliers (prevents full-armor BF brothers from misreading
    // absorbed armor hits as immediate lethal HP loss while escalating sharply once armor is chipped down!).
    function estimateHitHPEquivalent( _actor, _rawDmg, _directMult, _armMult )
    {
        if (_actor == null || ::MSU.isNull(_actor) || _rawDmg <= 0.0)
            return 0.0;
        local bodyArm = _actor.getArmor(::Const.BodyPart.Body);
        local headArm = _actor.getArmor(::Const.BodyPart.Head);
        local effArm = bodyArm * 0.72 + headArm * 0.28;
        local skills = _actor.getSkills();
        local bfMult = skills.hasSkill("perk.battle_forged")
            ? ::Math.maxf(0.38, 1.0 - 0.0005 * (bodyArm + headArm))
            : 1.0;
        local nmbMult = 1.0;
        local nmb = skills.getSkillByID("perk.nimble");
        if (nmb != null)
        {
            try { nmbMult = ::Math.maxf(0.38, ::Math.minf(1.0, nmb.getChance())); } catch (e) { nmbMult = 0.50; }
        }
        local recvMult = 1.0;
        try {
            local cp = _actor.getCurrentProperties();
            recvMult = ::Math.maxf(0.25, cp.DamageReceivedTotalMult * cp.DamageReceivedRegularMult);
        } catch (e) {}

        local rawArmImpact = _rawDmg * ::Math.maxf(0.4, _armMult) * bfMult * recvMult;
        local armHit = ::Math.minf(effArm, rawArmImpact);
        local remArm = ::Math.maxf(0.0, effArm - armHit);
        local brokeFrac = (effArm <= 0.0) ? 1.0 : ::Math.maxf(0.0, 1.0 - effArm / ::Math.maxf(1.0, rawArmImpact));
        local overflowHP = _rawDmg * brokeFrac;
        local throughHP = (brokeFrac < 1.0) ? ::Math.maxf(0.0, _rawDmg * _directMult - remArm * 0.10) : 0.0;
        local realHPLoss = ::Math.minf(_rawDmg, throughHP + overflowHP) * nmbMult * recvMult;
        local armWeight = (effArm >= 140.0) ? 0.22 : (effArm >= 70.0 ? 0.28 : 0.35);
        return realHPLoss + armHit * armWeight;
    },

    function evaluateShieldwallEV( _actor, _sw, _info )
    {
        local empty = { DmgNoSW = 0.0, DmgSaved = 0.0, FocusedThreats = 0, RangedDmgSaved = 0.0 };
        if (_actor == null || _sw == null || _info == null || _info.Enemies.len() == 0)
            return empty;

        local myTile = _actor.getTile();
        local myID = _actor.getID();
        local myInit = 0;
        try { myInit = _actor.getInitiative(); } catch (e) {}
        local myArm = _actor.getArmor(::Const.BodyPart.Body) + _actor.getArmor(::Const.BodyPart.Head) * 0.5;
        local myHP = _actor.getHitpointsPct();

        // Compute true Shieldwall MDef/RDef bonus (base 15, Shield Expert ~19, +5 per adjacent allied Shieldwall).
        local adjSW = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local nt = myTile.getNextTile(d);
            if (!nt.IsOccupiedByActor) continue;
            local occ = nt.getEntity();
            if (occ != null && occ.getID() != myID && occ.isAlive() && occ.isAlliedWith(_actor)
                && occ.getSkills().hasSkill("effects.shieldwall"))
                ++adjSW;
        }
        local swBonus = (_actor.getSkills().hasSkill("perk.shield_expert") ? 19 : 15) + adjSW * 5;

        // Collect all live allied units (Player + PlayerAnimals summons) for enemy target-preference comparison.
        local allAllies = [];
        foreach (fac in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals])
        {
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(fac))
            {
                if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap())
                    allAllies.push(a);
            }
        }
        local unshieldedAllies = 0;
        foreach (a in allAllies)
            if (a.getID() != myID && !::BGP.hasShield(a)) ++unshieldedAllies;

        // Effective damage mitigation multiplier on _actor (Battle Forged heavy armor / Nimble reduce effective threat slightly).
        local mitMult = 1.0;
        if (_actor.getSkills().hasSkill("perk.battle_forged") && _actor.getArmor(::Const.BodyPart.Body) >= 150)
            mitMult = 0.78;
        else if (_actor.getSkills().hasSkill("perk.nimble") && _actor.getHitpointsPct() > 0.50)
            mitMult = 0.72;

        local dmgNoSW = 0.0;
        local dmgSaved = 0.0;
        local rangedSaved = 0.0;
        local focusedThreats = 0;

        foreach (foe in _info.Enemies)
        {
            if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || !foe.isPlacedOnMap())
                continue;
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned)
                continue;

            local st = this.enemyLiveStats(foe);
            local actsBeforeNext = st.CanActThisRound;
            if (!actsBeforeNext)
            {
                local foeInit = 0;
                try { foeInit = foe.getInitiative(); } catch (e) {}
                if (foeInit > myInit)
                    actsBeforeNext = true;
            }
            if (!actsBeforeNext)
                continue;

            local ft = foe.getTile();
            local dist = myTile.getDistanceTo(ft);
            local isRangedFoe = foe.isArmedWithRangedWeapon();
            local foeZoc = ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions());

            // Estimate foe's armor-aware HP-equivalent hit threat & expected swings from live dynamic profile.
            local foeProf = this.getUnitDynamicProfile(foe);
            local hitEqDmg = isRangedFoe
                ? this.estimateHitHPEquivalent(_actor, foeProf.BestRangedHitDmg, foeProf.BestRangedDirect, foeProf.BestRangedArmMult)
                : this.estimateHitHPEquivalent(_actor, foeProf.BestMeleeHitDmg, foeProf.BestMeleeDirect, foeProf.BestMeleeArmMult);
            local is2H = foeProf.Has2HMelee || foeProf.PrimaryMeleeAP >= 6;
            local atkAP = foeProf.PrimaryMeleeAP;
            if (isRangedFoe)
            {
                try {
                    local rw = foe.getMainhandItem();
                    is2H = rw != null && (rw.isWeaponType(::Const.Items.WeaponType.Crossbow) || rw.isWeaponType(::Const.Items.WeaponType.Firearm));
                } catch (e) {}
            }

            if (isRangedFoe)
            {
                if (foeZoc > 0 || dist > 8) continue;
                local hitNoSW = this.enemyEffectiveHitOn(foe, _actor);
                local hitWithSW = ::Math.max(5, hitNoSW - swBonus);
                local deltaHit = (hitNoSW - hitWithSW) / 100.0;
                if (deltaHit <= 0.0) continue;
                local pTgt = (unshieldedAllies >= 2) ? 0.14 : (unshieldedAllies == 1 ? 0.30 : 0.65);
                if (_actor.getCurrentProperties().IsRooted || dist <= 4) pTgt = ::Math.minf(0.80, pTgt + 0.18);
                local shots = is2H ? 1.0 : 1.25;
                local raw = pTgt * shots * hitEqDmg;
                dmgNoSW += raw * (hitNoSW / 100.0);
                local sv = raw * deltaHit;
                dmgSaved += sv;
                rangedSaved += sv;
                continue;
            }

            if (!this.isDangerousMeleeEnemy(foe))
                continue;

            local foeReach = ::Math.max(1, foe.getIdealRange());
            if (dist > foeReach + 1) continue;
            if (dist == foeReach + 1 && foeZoc > 0) continue; // Pinned enemy 1 step away cannot step to us.
            if (dist <= foeReach && ::Math.abs(ft.Level - myTile.Level) > 1) continue;

            local hitNoSW = this.enemyEffectiveHitOn(foe, _actor);
            local hitWithSW = ::Math.max(5, hitNoSW - swBonus);
            local deltaHit = (hitNoSW - hitWithSW) / 100.0;

            // Compare attractiveness of _actor vs all OTHER allied units inside foe's immediate reach!
            // Battle Brothers enemy AI strongly prefers attacking the lowest-MDef / softest target in range.
            local attrMe = hitNoSW + (1.0 - myHP) * 25.0 + (myArm <= 50 ? 18.0 : 0.0) - 10.0;
            local bestOtherAttr = -999.0;
            local comparableOthers = 0;
            local checkReach = (dist <= foeReach) ? foeReach : (foeReach + 1);
            foreach (ally in allAllies)
            {
                if (ally.getID() == myID) continue;
                local at = ally.getTile();
                local ad = ft.getDistanceTo(at);
                if (ad > checkReach || ::Math.abs(ft.Level - at.Level) > 1) continue;
                // An enemy already adjacent to another ally strongly prefers standing still (2 swings) over stepping to us (1 swing)!
                local reachBonus = (dist > foeReach && ad <= foeReach) ? 22.0 : 0.0;
                local oHit = this.enemyEffectiveHitOn(foe, ally);
                local oArm = ally.getArmor(::Const.BodyPart.Body) + ally.getArmor(::Const.BodyPart.Head) * 0.5;
                local oSoft = (this.isCasterRole(ally) || this.isRangedRole(ally)) ? 15.0 : 0.0;
                local oShield = ::BGP.hasShield(ally) ? -10.0 : 0.0;
                local oAttr = oHit + (1.0 - ally.getHitpointsPct()) * 25.0 + (oArm <= 50 ? 18.0 : 0.0) + oSoft + oShield + reachBonus;
                if (oAttr > bestOtherAttr) bestOtherAttr = oAttr;
                if (oAttr >= attrMe - 8.0) ++comparableOthers;
            }

            local pTgt = 1.0;
            if (bestOtherAttr > -900.0)
            {
                local diff = bestOtherAttr - attrMe;
                if (diff >= 28.0) pTgt = 0.12;
                else if (diff >= 14.0) pTgt = 0.28;
                else if (diff >= -8.0) pTgt = 1.0 / (1.0 + comparableOthers);
                else pTgt = 0.85;
            }

            local swings = 1.0;
            if (dist <= foeReach)
            {
                if (atkAP <= 4 && !st.IsExhausted && (!st.CanActThisRound || st.AP >= 8))
                    swings = 2.0;
                else if (st.IsExhausted)
                    swings = 0.65;
            }
            else
            {
                // Incoming unengaged enemy 1 step away can only step + swing once (and may pick another tile).
                swings = st.IsExhausted ? 0.45 : 0.85;
                pTgt *= 0.75;
            }

            local raw = pTgt * swings * hitEqDmg;
            dmgNoSW += raw * (hitNoSW / 100.0);
            local sv = raw * deltaHit;
            dmgSaved += sv;
            if (dist <= foeReach && pTgt >= 0.45 && deltaHit >= 0.08)
                ++focusedThreats;
        }

        return {
            DmgNoSW = dmgNoSW,
            DmgSaved = dmgSaved,
            FocusedThreats = focusedThreats,
            RangedDmgSaved = rangedSaved
        };
    },

    // Gen 42: Estimate expected incoming melee/polearm damage at candidate tile _tile for an unshielded frontliner _actor,
    // explicitly modeling Battle Brothers enemy target selection (lowest-MDef / softest ally in each enemy's reach):
    //   - AggroPullCount: enemies currently hitting a higher-MDef tank whose aggro would jump onto _actor (pTarget >= 0.70)!
    //   - SafeDecoyCount: enemies already locked onto a much softer summon/ally (pTarget <= 0.20) -> safe free surround!
    function estimateTileAggroRisk( _actor, _tile, _info, _ignoreFoeID = -1 )
    {
        local res = { ExpectedDmg = 0.0, AggroPullCount = 0, SafeDecoyCount = 0 };
        if (_actor == null || _tile == null || _info == null || _info.Enemies.len() == 0)
            return res;

        local myID = _actor.getID();
        local myInit = 0;
        try { myInit = _actor.getInitiative(); } catch (e) {}
        local myArm = _actor.getArmor(::Const.BodyPart.Body) + _actor.getArmor(::Const.BodyPart.Head) * 0.5;
        local myHP = _actor.getHitpointsPct();
        local myShield = ::BGP.hasShield(_actor) ? -10.0 : 0.0;

        local allAllies = [];
        foreach (fac in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals])
        {
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(fac))
            {
                if (a != null && !::MSU.isNull(a) && a.isAlive() && !a.isDying() && a.isPlacedOnMap() && a.getID() != myID)
                    allAllies.push(a);
            }
        }

        local mitMult = 1.0;
        if (_actor.getSkills().hasSkill("perk.battle_forged") && _actor.getArmor(::Const.BodyPart.Body) >= 150)
            mitMult = 0.78;
        else if (_actor.getSkills().hasSkill("perk.nimble") && myHP > 0.50)
            mitMult = 0.72;

        foreach (foe in _info.Enemies)
        {
            if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying() || !foe.isPlacedOnMap()) continue;
            if (foe.getID() == _ignoreFoeID) continue;
            if (!this.isDangerousMeleeEnemy(foe)) continue;

            local ft = foe.getTile();
            local foeReach = ::Math.max(1, foe.getIdealRange());
            local dist = _tile.getDistanceTo(ft);
            if (dist > foeReach || ::Math.abs(ft.Level - _tile.Level) > 1) continue;

            local st = this.enemyLiveStats(foe);
            local actsBeforeNext = st.CanActThisRound;
            if (!actsBeforeNext)
            {
                local foeInit = 0;
                try { foeInit = foe.getInitiative(); } catch (e) {}
                if (foeInit > myInit) actsBeforeNext = true;
            }
            // Gen 45: Even if an enemy already acted in Phase 1 and has lower Initiative (e.g. Phase-2 Duelist stepping into ZoC),
            // stepping adjacent still incurs next-round retaliation at 0.65x weight instead of registering 0.0 risk!
            local turnWeight = actsBeforeNext ? 1.0 : 0.65;

            local hitMe = this.enemyEffectiveHitOn(foe, _actor, _tile);
            local attrMe = hitMe + (1.0 - myHP) * 25.0 + (myArm <= 50 ? 18.0 : 0.0) + myShield;

            local bestOtherAttr = -999.0;
            local comparableOthers = 0;
            local hasTankInReach = false;
            foreach (ally in allAllies)
            {
                local at = ally.getTile();
                if (ft.getDistanceTo(at) > foeReach || ::Math.abs(ft.Level - at.Level) > 1) continue;
                local oHit = this.enemyEffectiveHitOn(foe, ally);
                local oArm = ally.getArmor(::Const.BodyPart.Body) + ally.getArmor(::Const.BodyPart.Head) * 0.5;
                local oSoft = (this.isCasterRole(ally) || this.isRangedRole(ally)) ? 15.0 : 0.0;
                local oIsShield = ::BGP.hasShield(ally);
                if (oIsShield) hasTankInReach = true;
                local oAttr = oHit + (1.0 - ally.getHitpointsPct()) * 25.0 + (oArm <= 50 ? 18.0 : 0.0) + oSoft + (oIsShield ? -10.0 : 0.0);
                if (oAttr > bestOtherAttr) bestOtherAttr = oAttr;
                if (oAttr >= attrMe - 8.0) ++comparableOthers;
            }

            local pTgt = 1.0;
            if (bestOtherAttr > -900.0)
            {
                local diff = bestOtherAttr - attrMe;
                if (diff >= 24.0)
                {
                    pTgt = 0.14;
                    ++res.SafeDecoyCount;
                }
                else if (diff >= 12.0)
                    pTgt = 0.30;
                else if (diff >= -8.0)
                    pTgt = 1.0 / (1.0 + comparableOthers);
                else
                {
                    pTgt = 0.85;
                    if (hasTankInReach) ++res.AggroPullCount;
                }
            }

            local foeProf = this.getUnitDynamicProfile(foe);
            local hitEqDmg = this.estimateHitHPEquivalent(_actor, foeProf.BestMeleeHitDmg, foeProf.BestMeleeDirect, foeProf.BestMeleeArmMult);
            local atkAP = foeProf.PrimaryMeleeAP;
            local swings = (atkAP <= 4 && !st.IsExhausted && (!st.CanActThisRound || st.AP >= 8)) ? 2.0 : (st.IsExhausted ? 0.65 : 1.0);
            res.ExpectedDmg += turnWeight * pTgt * swings * hitEqDmg * (hitMe / 100.0);
        }
        return res;
    },

    function shouldShieldbearerAttackFirst( _actor, _sw, _enemies, _zone )
    {
        if (_zone < 1 || _actor.getHitpointsPct() < 0.48)
            return false;
        local atk = this.cheapestMeleeSkill(_actor);
        if (atk == null)
            return false;
        local apLeft = _actor.getActionPoints() - atk.getActionPointCost() - _sw.getActionPointCost();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local fatLeft = availFat - atk.getFatigueCost() - _sw.getFatigueCost();
        if (apLeft < 0 || fatLeft < 0)
            return false;
        // Reserve Rotation fatigue when standing beside a wounded engaged unshielded ally.
        local rot = _actor.getSkills().getSkillByID("actives.rotation");
        local reserveRotFat = 0;
        if (rot != null && !rot.isHidden() && rot.isUsable())
        {
            local myT = _actor.getTile();
            for (local d = 0; d < 6; ++d)
            {
                if (!myT.hasNextTile(d)) continue;
                local nt = myT.getNextTile(d);
                if (!nt.IsOccupiedByActor) continue;
                local a = nt.getEntity();
                if (a != null && a.getFaction() == ::Const.Faction.Player && a.isAlive() && !::BGP.hasShield(a)
                    && a.getHitpointsPct() <= 0.65 && nt.getZoneOfControlCountOtherThan(a.getAlliedFactions()) > 0)
                {
                    reserveRotFat = rot.getFatigueCost();
                    break;
                }
            }
        }
        if (reserveRotFat > 0 && fatLeft < reserveRotFat)
            return false;

        local origin = _actor.getTile();
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local ft = foe.getTile();
            if (origin.getDistanceTo(ft) > atk.getMaxRange() || !atk.isUsableOn(ft, origin))
                continue;
            local hit = 0;
            local expectedHP = 0.0;
            try {
                hit = atk.getHitchance(foe);
                local dmg = atk.getExpectedDamage(foe);
                expectedHP = dmg.HitpointDamage + dmg.DirectDamage;
            } catch (e) {}

            if (expectedHP >= foe.getHitpoints() && hit >= 40)
                return true;
            if (!foe.getSkills().hasSkill("effects.riposte"))
            {
                if (_zone == 1 && hit >= 48 && fatLeft >= 16)
                    return true;
                if (_zone <= 2 && hit >= 58 && fatLeft >= 14)
                    return true;
            }
        }
        return false;
    },

    function findSameTurnStrikePlan( _actor, _enemies )
    {
        local skill = this.cheapestMeleeSkill(_actor, true);
        if (skill == null)
            return null;
        local myTile = _actor.getTile();
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local atkAP = skill.getActionPointCost();
        local atkFat = skill.getFatigueCost();
        local minRange = skill.getMinRange();
        local maxRange = skill.getMaxRange();

        // Already in strike range without moving.
        if (ap >= atkAP && availFat >= atkFat)
        {
            foreach (foe in _enemies)
            {
                if (skill.isUsableOn(foe.getTile(), myTile))
                    return { Tile = myTile, Enemy = foe, Skill = skill, APAfter = ap, EffAP = atkAP };
            }
        }
        // Allow up to +2 AP optimistic move budget when movement-discount perks (Vigorous Assault / Vanquisher) exist.
        local skills = _actor.getSkills();
        local hasMoveDiscount = skills.hasSkill("perk.rf_vigorous_assault") || skills.hasSkill("perk.rf_vanquisher");
        local optimisticMinAP = hasMoveDiscount ? ::Math.max(1, atkAP - 2) : atkAP;
        local moveAPBudget = ap - optimisticMinAP;
        if (moveAPBudget < 2 || _actor.getCurrentProperties().IsRooted)
            return null;

        local maxSteps = ::Math.max(1, (moveAPBudget / 2).tointeger()) + 1;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local bestPlan = null;
        local bestScore = -9999.0;

        foreach (foe in _enemies)
        {
            local ft = foe.getTile();
            if (myTile.getDistanceTo(ft) > maxRange + maxSteps)
                continue;
            local ring = this.tilesInRange(ft, minRange, maxRange);
            foreach (dest in ring)
            {
                if (!dest.IsEmpty || dest.ID == myTile.ID)
                    continue;
                // Avoid stepping into ZoC for 2-tile weapons.
                if (maxRange >= 2 && dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
                    continue;
                if (!skill.isUsableOn(ft, dest))
                    continue;
                if (!navigator.findPath(myTile, dest, settings, 0))
                    continue;
                local cost = navigator.getCostForPath(_actor, settings, ap, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID)
                    continue;
                local eff = this.previewSkillCostsAfterMove(_actor, skill, cost);
                local apAfter = ap - cost.ActionPointsRequired;
                if (apAfter < eff.AP || availFat - cost.FatigueRequired < eff.Fat)
                    continue;
                local score = 10.0 + (eff.Bonus ? 2.5 : 0.0) + (dest.Level - ft.Level) * 2.0 - cost.ActionPointsRequired * 0.35
                    - (dest.IsBadTerrain ? 1.5 : 0.0) - (dest.Properties.Effect != null && dest.Properties.Effect.IsPositive == false ? 6.0 : 0.0);
                if (score > bestScore)
                {
                    bestScore = score;
                    bestPlan = { Tile = dest, Enemy = foe, Skill = skill, APAfter = apAfter, EffAP = eff.AP };
                }
            }
        }
        return bestPlan;
    },

    function tilesInRange( _center, _minRange, _maxRange )
    {
        local visited = {};
        visited[_center.ID] <- 0;
        local queue = [_center];
        local out = [];
        for (local i = 0; i < queue.len(); ++i)
        {
            local cur = queue[i];
            local d = visited[cur.ID];
            if (d >= _minRange)
                out.push(cur);
            if (d >= _maxRange)
                continue;
            for (local dir = 0; dir < 6; ++dir)
            {
                if (!cur.hasNextTile(dir))
                    continue;
                local nxt = cur.getNextTile(dir);
                if (!(nxt.ID in visited))
                {
                    visited[nxt.ID] <- d + 1;
                    queue.push(nxt);
                }
            }
        }
        return out;
    },

    // Check if any live melee enemy is breaching within 2 tiles of our Mentor or a ranged backliner.
    function hasBacklineBreach( _info )
    {
        foreach (bro in _info.Brothers)
        {
            if (!this.isCasterRole(bro) && !this.isRangedRole(bro)) continue;
            local bt = bro.getTile();
            foreach (foe in _info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                if (bt.getDistanceTo(foe.getTile()) <= 2)
                    return true;
            }
        }
        return false;
    },

    // Against melee-only enemies with NO ranged weapons (no bows/crossbows/slings/javelins) and NO Miasma/Horror priests,
    // never walk an unengaged melee brother into enemy melee strike range (dist == 1, or dist == 2 of an unengaged enemy)
    // without enough AP left to strike first! Let the enemy spend their AP closing in so WE strike first.
    function isGivingMeleeFirstStrike( _actor, _destTile, _info, _apAfter, _effAtkAP )
    {
        if (!_info.NoEnemyRanged || _destTile == null)
            return false;
        // Gen 63: Strictly an opening pre-clash rule (Rounds 1-3 before melee joins) so 7-AP 2H brothers never stall in mid-game!
        if (::Time.getRound() > 3 || _info.EngagedBrothers > 0 || this.battleState().MeleeJoined)
            return false;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        local myTile = _actor.getTile();
        if (_destTile.ID == myTile.ID || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return false;
        local reqAP = _effAtkAP != null ? _effAtkAP : 4;
        if (_effAtkAP == null)
        {
            local atk = this.cheapestMeleeSkill(_actor, true);
            if (atk != null) reqAP = atk.getActionPointCost();
        }
        if (_apAfter >= reqAP)
            return false;

        // Allow peeling any enemy threatening Mentor or a ranged backliner (<= 2 tiles), locking down enemy casters, or chasing fleeing enemies.
        local dangerousAdj = false;
        local steppingIntoUnengaged2 = false;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local ft = foe.getTile();
            local nd = _destTile.getDistanceTo(ft);
            if (nd <= 1 && ::Math.abs(_destTile.Level - ft.Level) <= 1)
            {
                local fs = foe.getSkills();
                if (fs.hasSkill("actives.raise_undead") || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
                    || fs.hasSkill("actives.hex") || fs.hasSkill("actives.root") || fs.hasSkill("actives.sleep"))
                    return false;
                local foePinned = ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0;
                foreach (bro in _info.Brothers)
                {
                    if (!this.isCasterRole(bro) && !this.isRangedRole(bro)) continue;
                    local bd = ft.getDistanceTo(bro.getTile());
                    if (bd <= 1 || (bd == 2 && (!foePinned || this.isCasterRole(bro))))
                        return false;
                }
                if (this.isDangerousMeleeEnemy(foe))
                    dangerousAdj = true;
            }
            else if (nd == 2 && this.isDangerousMeleeEnemy(foe)
                && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0
                && nd < myTile.getDistanceTo(ft))
            {
                steppingIntoUnengaged2 = true;
            }
        }
        return dangerousAdj || steppingIntoUnengaged2;
    },

    function shouldActorHold( _actor, _agent )
    {
        local info = this.assessBattle(_actor, _agent);
        if (!info.HoldLine)
            return { Hold = false, Info = info, StrikePlan = null };
        if (_actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return { Hold = false, Info = info, StrikePlan = null };
        if (this.hasBacklineBreach(info))
            return { Hold = false, Info = info, StrikePlan = null };
        if (!this.isRangedRole(_actor) && !this.isCasterRole(_actor))
        {
            // Per-brother first-strike check: only break Hold for brothers who can ACTUALLY strike this turn (or shieldbearers raising Spearwall),
            // instead of globally releasing the whole squad to charge into Zombies when one enemy touches dist 2!
            // Gen 41.2: Never break Hold on R1-R2 for a flat-ground wing lunge that protrudes ahead of our high-ground anchor,
            // or for walking DOWN off high ground against an unengaged non-lethal enemy!
            local plan = this.findSameTurnStrikePlan(_actor, info.Enemies);
            if (plan != null && !this.isBadOpeningProtrusionOrDescent(_actor, plan.Tile, plan.Enemy, info))
                return { Hold = false, Info = info, StrikePlan = plan };
            if (::BGP.hasShield(_actor) && !_actor.getSkills().hasSkill("effects.spearwall"))
            {
                local spw = _actor.getSkills().getSkillByID("actives.spearwall");
                if (spw != null && !spw.isHidden() && spw.isUsable() && spw.isAffordable()
                    && this.countNonChargerDangerousMeleeWithin(_actor, info.Enemies, 3) >= 2
                    && this.countLocalUnengagedChargers(_actor, info.Enemies, 5) <= 1)
                    return { Hold = false, Info = info, StrikePlan = null };
            }
            return { Hold = true, Info = info, StrikePlan = null };
        }
        if (info.EngagedBrothers > 0 || info.FrontlineMinDist <= 2)
            return { Hold = false, Info = info, StrikePlan = null };
        return { Hold = true, Info = info, StrikePlan = null };
    },

    function hasUnactedShieldAlly( _actor, _info )
    {
        // Gen 52: Restrict Phase-1 opener yield strictly to Round 1 when our summoner Mentor still has Round-1 summons/Lich
        // to deploy first (never freeze Round 2+ Billmen/Greatswords behind unacted shieldbearers!).
        if (::Time.getRound() != 1 || _info.EngagedBrothers > 0)
            return false;
        local myTile = _actor.getTile();
        foreach (foe in _info.Enemies)
        {
            if (myTile.getDistanceTo(foe.getTile()) <= 2)
                return false;
        }
        foreach (ally in _info.Brothers)
        {
            if (ally.getID() == _actor.getID() || ally.isTurnDone() || ally.getActionPoints() < 4)
                continue;
            if (this.isCasterRole(ally) && ally.getTile().getDistanceTo(myTile) <= 6)
            {
                local sk = ally.getSkills();
                foreach (sid in ["actives.unleash_companion", "actives.pale_summon_skeleton", "actives.pale_summon_zombie"])
                {
                    local s = sk.getSkillByID(sid);
                    if (s != null && !s.isHidden() && s.isUsable() && s.isAffordable())
                        return true;
                }
            }
        }
        return false;
    },

    function isFragileMelee( _actor )
    {
        if (::BGP.hasShield(_actor))
            return false;
        local skills = _actor.getSkills();
        // High-HP bruisers / Berserker Rage units (e.g. 250-HP Orc Berserkers) are NOT fragile low-HP glass cannons while healthy.
        if (_actor.getHitpointsPct() > 0.45 && (_actor.getHitpointsMax() >= 150 || skills.hasSkill("effects.berserker_rage")))
            return false;
        local hasDefPerk = skills.hasSkill("perk.battle_forged") || skills.hasSkill("perk.nimble");
        local mdef = _actor.getCurrentProperties().getMeleeDefense();
        local bodyArm = _actor.getArmor(::Const.BodyPart.Body);
        return mdef < 20 || !hasDefPerk || bodyArm < 80 || _actor.getHitpointsPct() <= 0.50;
    },

    // Read live effective enemy combat attributes, real-time fatigue headroom, and current-round turn order / remaining AP.
    function enemyLiveStats( _foe )
    {
        local msk = 50, mdef = 0, rsk = 40, rdef = 0, curFat = 0, maxFat = 100;
        local turnDone = false, ap = 9, turnsUntil = 99;
        local stunned = false, fleeing = false;
        try {
            local p = _foe.getCurrentProperties();
            msk = p.getMeleeSkill();
            mdef = p.getMeleeDefense();
            rsk = p.getRangedSkill();
            rdef = p.getRangedDefense();
            stunned = p.IsStunned;
        } catch (e) {}
        try {
            curFat = _foe.getFatigue();
            maxFat = _foe.getFatigueMax();
        } catch (e) {}
        try {
            turnDone = _foe.isTurnDone();
            ap = _foe.getActionPoints();
            fleeing = (_foe.getMoraleState() == ::Const.MoraleState.Fleeing);
            if (!turnDone)
                turnsUntil = ::Tactical.TurnSequenceBar.getTurnsUntilActive(_foe.getID());
        } catch (e) {}
        local remFat = ::Math.max(0, maxFat - curFat);
        local fatPct = maxFat > 0 ? (curFat.tofloat() / maxFat.tofloat()) : 0.0;
        // Requiring curFat >= 25 cleanly excludes zero-fatigue undead (Ancient Dead / Zombies) who never stam out.
        local isExhausted = (maxFat >= 50 && curFat >= 25 && (remFat <= 18 || fatPct >= 0.85));
        local canActThisRound = (!turnDone && ap >= 4 && !stunned && !fleeing);
        return {
            MSk = msk,
            MDef = mdef,
            RSk = rsk,
            RDef = rdef,
            CurFat = curFat,
            MaxFat = maxFat,
            RemFat = remFat,
            FatPct = fatPct,
            IsExhausted = isExhausted,
            TurnDone = turnDone,
            AP = ap,
            TurnsUntil = turnsUntil,
            CanActThisRound = canActThisRound
        };
    },

    // Compute relative effective hit chance (5-95%) of _foe hitting _defender, factoring live skill-vs-defense delta,
    // real-time surround bonus (checking Underdog / Backstabber), and elevation difference.
    function enemyEffectiveHitOn( _foe, _defender, _atTile = null )
    {
        if (_foe == null || _defender == null || ::MSU.isNull(_foe) || ::MSU.isNull(_defender))
            return 50;
        local ft = _foe.getTile();
        local dt = _atTile != null ? _atTile : _defender.getTile();
        local fp = _foe.getCurrentProperties();
        local dp = _defender.getCurrentProperties();
        local hBonus = (ft != null && dt != null) ? (ft.Level - dt.Level) * 10 : 0;
        if (_foe.isArmedWithRangedWeapon())
        {
            local w = _foe.getMainhandItem();
            if (w == null || !w.isItemType(::Const.Items.ItemType.Ammo))
                return ::Math.max(5, ::Math.min(95, fp.getRangedSkill() - dp.getRangedDefense() + hBonus));
        }
        local surround = 0;
        if (dt != null && !_defender.getSkills().hasSkill("perk.underdog"))
        {
            local adjHostiles = 0;
            local foeAlreadyAdj = false;
            for (local d = 0; d < 6; ++d)
            {
                if (!dt.hasNextTile(d)) continue;
                local nt = dt.getNextTile(d);
                if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - dt.Level) > 1) continue;
                local occ = nt.getEntity();
                if (occ != null && !::MSU.isNull(occ) && occ.isAlive() && !occ.isDying() && !occ.isAlliedWith(_defender)
                    && occ.getMoraleState() != ::Const.MoraleState.Fleeing && !occ.getCurrentProperties().IsStunned)
                {
                    ++adjHostiles;
                    if (occ.getID() == _foe.getID()) foeAlreadyAdj = true;
                }
            }
            if (!foeAlreadyAdj) ++adjHostiles;
            local perSurr = _foe.getSkills().hasSkill("perk.backstabber") ? 10 : 5;
            surround = ::Math.max(0, adjHostiles - 1) * perSurr;
        }
        return ::Math.max(5, ::Math.min(95, fp.getMeleeSkill() - dp.getMeleeDefense() + surround + hBonus));
    },

    // Evaluate an enemy's relative threat against the player squad it is ACTUALLY threatening (plus company average melee skill).
    function enemySquadThreat( _foe, _info = null )
    {
        local bros = (_info != null && "Brothers" in _info) ? _info.Brothers : ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
        local ft = _foe.getTile();
        local isRangedFoe = _foe.isArmedWithRangedWeapon();
        local maxReach = isRangedFoe ? 8 : ::Math.max(2, _foe.getIdealRange() + 1);
        local maxHit = 0;
        local nearestBro = null;
        local nearestDist = 99;
        local mskSum = 0;
        local mskCnt = 0;
        foreach (bro in bros)
        {
            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || bro.isDying() || !bro.isPlacedOnMap()) continue;
            if (!this.isCasterRole(bro) && !this.isRangedRole(bro))
            {
                try { mskSum += bro.getCurrentProperties().getMeleeSkill(); ++mskCnt; } catch (e) {}
            }
            local d = ft.getDistanceTo(bro.getTile());
            if (d < nearestDist) { nearestDist = d; nearestBro = bro; }
            if (d <= maxReach)
            {
                local h = this.enemyEffectiveHitOn(_foe, bro);
                if (this.isCasterRole(bro) || this.isRangedRole(bro) || bro.getHitpointsPct() <= 0.50)
                    h = ::Math.min(95, h + 10);
                if (h > maxHit) maxHit = h;
            }
        }
        if (maxHit == 0 && nearestBro != null)
            maxHit = this.enemyEffectiveHitOn(_foe, nearestBro);
        local avgAllyMSk = mskCnt > 0 ? (mskSum / mskCnt) : 72;
        return { MaxHit = maxHit, AvgAllyMSk = avgAllyMSk };
    },

    // Check how many dangerous melee/reach enemies can actually attack _actor BEFORE _actor's next turn starts
    // (either still able to act this round, OR faster Initiative next round with non-trivial hit chance).
    function hasThreatBeforeNextTurn( _actor, _enemies )
    {
        local myTile = _actor.getTile();
        local myFatRec = 15;
        try { myFatRec = _actor.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { myFatRec = 15; }
        local myNextIni = _actor.getInitiative() + ::Math.min(_actor.getFatigue(), myFatRec);
        local count = 0;
        local maxHit = 0;
        local urgentThisRound = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            local canReach = (d == 1 && ::Math.abs(myTile.Level - ft.Level) <= 1)
                || (d == 2 && foe.getIdealRange() >= 2 && ::Math.abs(myTile.Level - ft.Level) <= 1);
            if (!canReach) continue;
            local st = this.enemyLiveStats(foe);
            local actsBeforeNext = st.CanActThisRound;
            if (!actsBeforeNext)
            {
                local eFatRec = 15;
                try { eFatRec = foe.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { eFatRec = 15; }
                local eNextIni = foe.getInitiative() + ::Math.min(foe.getFatigue(), eFatRec);
                if (eNextIni >= myNextIni - 2 || foe.getSkills().hasSkill("effects.adrenaline"))
                    actsBeforeNext = true;
            }
            if (!actsBeforeNext) continue;
            local effHit = this.enemyEffectiveHitOn(foe, _actor);
            if (effHit >= 18 || this.isHeavyMeleeThreat(foe, _actor))
            {
                ++count;
                if (st.CanActThisRound) ++urgentThisRound;
                if (effHit > maxHit) maxHit = effHit;
            }
        }
        return { Count = count, MaxHit = maxHit, UrgentThisRound = urgentThisRound };
    },

    // Identify brothers whose equipped weapon excels at stripping heavy armor (Hammers, 2H Maces, Heavy Crossbows, Throwing Axes).
    function isArmorShredder( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor))
            return false;
        local w = _actor.getMainhandItem();
        if (w == null)
            return false;
        try {
            if (w.isWeaponType(::Const.Items.WeaponType.Hammer))
                return true;
            if (w.isWeaponType(::Const.Items.WeaponType.Mace) && w.isItemType(::Const.Items.ItemType.TwoHanded))
                return true;
            if (w.isWeaponType(::Const.Items.WeaponType.Axe) && (w.isItemType(::Const.Items.ItemType.TwoHanded) || w.isWeaponType(::Const.Items.WeaponType.Throwing)))
                return true;
            if (w.isWeaponType(::Const.Items.WeaponType.Crossbow) || w.isWeaponType(::Const.Items.WeaponType.Firearm))
                return true;
        } catch (e) {}
        local sk = _actor.getSkills();
        return sk.hasSkill("actives.smite") || sk.hasSkill("actives.shatter") || sk.hasSkill("actives.destroy_armor") || sk.hasSkill("actives.crush_armor");
    },

    // Identify melee brothers whose damage scales massively AFTER armor is stripped (Cleavers, Swords, Spears, Daggers, Polearms).
    function isFleshBurstWeapon( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        if (this.isArmorShredder(_actor))
            return false;
        local w = _actor.getMainhandItem();
        if (w == null)
            return false;
        try {
            return w.isWeaponType(::Const.Items.WeaponType.Cleaver)
                || w.isWeaponType(::Const.Items.WeaponType.Sword)
                || w.isWeaponType(::Const.Items.WeaponType.Spear)
                || w.isWeaponType(::Const.Items.WeaponType.Dagger)
                || w.isWeaponType(::Const.Items.WeaponType.Polearm);
        } catch (e) {}
        return false;
    },

    // Detect whether stepping onto _destTile puts a melee brother at elevation disadvantage below an uphill melee/polearm enemy
    // (or inside an unengaged uphill 2-tile polearm's reach), which locks enemies ON their high ground instead of luring them down.
    function isUphillMeleeTrap( _destTile, _actor, _info )
    {
        local emptyRes = { IsTrap = false, PolearmTrap = false, UphillCount = 0 };
        if (_destTile == null || _actor == null || _info == null)
            return emptyRes;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return emptyRes;
        // Anti-stall & endgame overrides: push hills if enemies camped for >=2 rounds, stall broke, enemy out-shoots us
        // (enemies with ranged superiority on a hill will NEVER walk down — standing at the foot with 8 AP eats free volleys!),
        // or cleaning up <=3 holdouts.
        if (_info.HillCampStall || _info.StallBroken || _info.IsCrushing
            || (_info.IsFavorable && _info.ActiveEnemies <= 5) || ::Time.getRound() >= 9
            || _info.EnemyProjectileRanged > _info.PlayerRanged + 2.0
            || _info.ActiveEnemies <= 3 || ::Tactical.Entities.isEnemyRetreating())
            return emptyRes;

        local chiefTile = null;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }

        local uphillCount = 0;
        local polearmTrap = false;
        for (local d = 0; d < 6; ++d)
        {
            if (!_destTile.hasNextTile(d)) continue;
            local adj = _destTile.getNextTile(d);
            if (!adj.IsOccupiedByActor || adj.Level <= _destTile.Level || ::Math.abs(adj.Level - _destTile.Level) > 1)
                continue;
            local occ = adj.getEntity();
            if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying() || occ.isAlliedWith(_actor))
                continue;
            if (occ.getMoraleState() == ::Const.MoraleState.Fleeing || occ.getCurrentProperties().IsStunned)
                continue;
            // Pinning pure ranged units or hostile casters on high ground is desirable; only avoid locking MELEE/POLEARM enemies onto high ground!
            if (occ.isArmedWithRangedWeapon()) continue;
            local os = occ.getSkills();
            if (os.hasSkill("actives.raise_undead") || os.hasSkill("actives.horror") || os.hasSkill("actives.miasma")
                || os.hasSkill("actives.hex") || os.hasSkill("actives.root") || os.hasSkill("actives.sleep"))
                continue;
            if (!this.isDangerousMeleeEnemy(occ)) continue;
            // Always allow peeling an uphill enemy breaching our Mentor, or finishing a critically dying foe.
            if (chiefTile != null && adj.getDistanceTo(chiefTile) <= 2)
                continue;
            if (occ.getHitpoints() <= 24)
                continue;
            ++uphillCount;
        }

        // Also detect stepping within 2 tiles below an unengaged uphill polearm/reach-2 enemy (should stay 3 tiles away!).
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe) || foe.isArmedWithRangedWeapon() || foe.getIdealRange() < 2)
                continue;
            local ft = foe.getTile();
            if (ft.Level <= _destTile.Level || ::Math.abs(ft.Level - _destTile.Level) > 1)
                continue;
            if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                continue;
            if (_destTile.getDistanceTo(ft) <= 2)
            {
                polearmTrap = true;
                break;
            }
        }

        return {
            IsTrap = uphillCount > 0,
            PolearmTrap = polearmTrap,
            UphillCount = uphillCount
        };
    },

    // Reforged `turn_sequence_bar.canEntityWait` returns `!isWaitActionSpent()` even when `_actor` is the LAST entity in `CurrentEntities`
    // (where Waiting changes zero turn order in the current round while still inflicting `0.75x` Next-Round Initiative and `onWaitTurn()` resets!).
    // Require at least one other alive, non-done entity after `_actor` in `CurrentEntities`.
    function canMeaningfullyWait( _actor )
    {
        if (_actor == null || !::Tactical.TurnSequenceBar.canEntityWait(_actor))
            return false;
        try {
            local bar = ::Tactical.TurnSequenceBar;
            if (bar != null && ("m" in bar) && ("CurrentEntities" in bar.m) && bar.m.CurrentEntities != null)
            {
                local myID = _actor.getID();
                local foundMe = false;
                foreach (e in bar.m.CurrentEntities)
                {
                    if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap())
                        continue;
                    if (e.getID() == myID)
                    {
                        foundMe = true;
                        continue;
                    }
                    if (foundMe && !e.isTurnDone())
                        return true;
                }
                if (foundMe)
                    return false;
            }
        } catch (e) {}
        return true;
    },

    // Compute how many nearby (`d <= 4`) dangerous melee enemies `_actor` currently outspeeds in Next Round Phase 1
    // who would OVERTAKE `_actor` if `_actor` spends Wait (`0.75x` `InitiativeAfterWaitMult`, bypassed by `perk.relentless`).
    function computeWaitCrossoverThreats( _actor, _info )
    {
        if (_actor == null || _info == null || _actor.getSkills().hasSkill("perk.relentless"))
            return 0;
        local myInit = 0.0;
        try { myInit = _actor.getInitiative().tofloat(); } catch (e) { return 0; }
        local myNextWait = myInit * 0.75;
        local myTile = _actor.getTile();
        local crossovers = 0;
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe) || foe.isArmedWithRangedWeapon())
                continue;
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned)
                continue;
            if (myTile.getDistanceTo(foe.getTile()) > 4)
                continue;
            local eInit = 0.0;
            try { eInit = foe.getInitiative().tofloat(); } catch (e) { continue; }
            if (foe.isWaitActionSpent() && !foe.getSkills().hasSkill("perk.relentless"))
                eInit *= 0.75;
            if (myNextWait < eInit && eInit < myInit)
                ++crossovers;
        }
        return crossovers;
    },

    // Inspect live TurnSequenceBar.m.CurrentEntities (with safe fallback) to see BOTH:
    //   1) Phase-1 units (`!isWaitActionSpent()`) whose stances expire before Phase 2, AND
    //   2) Earlier Phase-2 waiters (`isWaitActionSpent()`) who STILL act BEFORE our post-Wait FIFO slot!
    function inspectTurnBar( _actor, _info )
    {
        local myTile = _actor.getTile();
        local myID = _actor.getID();
        local phase1Enemies = [];
        local phase1Allies = [];
        local preSlotWaitEnemies = [];
        local phase1Set = {};
        local totalAfterMe = 0;
        local usedBar = false;

        try {
            local bar = ::Tactical.TurnSequenceBar;
            if (bar != null && ("m" in bar) && ("CurrentEntities" in bar.m) && bar.m.CurrentEntities != null)
            {
                local list = bar.m.CurrentEntities;
                local foundMe = false;
                foreach (e in list)
                {
                    if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap())
                        continue;
                    if (e.getID() == myID)
                    {
                        foundMe = true;
                        continue;
                    }
                    if (!foundMe || e.isTurnDone()) continue;
                    ++totalAfterMe;
                    if (e.getMoraleState() == ::Const.MoraleState.Fleeing || e.getCurrentProperties().IsStunned)
                        continue;
                    if (e.isWaitActionSpent())
                    {
                        if (!e.isAlliedWith(_actor) && !e.isHiddenToPlayer() && e.getTile().IsVisibleForPlayer)
                            preSlotWaitEnemies.push(e);
                        continue;
                    }
                    if (e.isAlliedWith(_actor))
                        phase1Allies.push(e);
                    else if (!e.isHiddenToPlayer() && e.getTile().IsVisibleForPlayer)
                        phase1Enemies.push(e);
                    phase1Set[e.getID()] <- true;
                }
                usedBar = foundMe;
            }
        } catch (e) { usedBar = false; }

        if (!usedBar)
        {
            foreach (foe in _info.Enemies)
            {
                if (foe.isTurnDone()) continue;
                ++totalAfterMe;
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getCurrentProperties().IsStunned) continue;
                if (foe.isWaitActionSpent())
                {
                    preSlotWaitEnemies.push(foe);
                    continue;
                }
                phase1Enemies.push(foe);
                phase1Set[foe.getID()] <- true;
            }
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() == myID || bro.isTurnDone()) continue;
                ++totalAfterMe;
                if (bro.isWaitActionSpent()) continue;
                if (bro.getMoraleState() == ::Const.MoraleState.Fleeing || bro.getCurrentProperties().IsStunned) continue;
                phase1Allies.push(bro);
                phase1Set[bro.getID()] <- true;
            }
        }

        local phase1Shooters = 0;
        local shootersBeforeSlot = 0;
        local phase1MeleeNear = 0;
        local phase1MeleeUphill = 0;
        local phase1MeleeAdj = 0;
        foreach (foe in phase1Enemies)
        {
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (foe.isArmedWithRangedWeapon())
            {
                // Gen 63 (#4): Only count ShootersBeforeSlot if the shooter can genuinely reach `myTile` this turn,
                // while Phase1Shooters allows +5 hexes so R1 Ranged-Bait still holds melee back out of bow/bolt reach!
                if (this.canEnemyShooterThreatenTile(foe, myTile, 5))
                    ++phase1Shooters;
                if (this.canEnemyShooterThreatenTile(foe, myTile, 0))
                    ++shootersBeforeSlot;
            }
            if (this.isDangerousMeleeEnemy(foe))
            {
                if (d == 1 && ::Math.abs(myTile.Level - ft.Level) <= 1)
                    ++phase1MeleeAdj;
                else if (d == 2 && foe.getIdealRange() >= 2 && ::Math.abs(myTile.Level - ft.Level) <= 1)
                    ++phase1MeleeAdj;
                if (d >= 2 && d <= 4 && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                    ++phase1MeleeNear;
                if (d >= 2 && d <= 5 && ft.Level > myTile.Level && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                    ++phase1MeleeUphill;
            }
        }
        foreach (foe in preSlotWaitEnemies)
        {
            if (this.canEnemyShooterThreatenTile(foe, myTile, 0))
                ++shootersBeforeSlot;
        }

        local phase1ShieldAllies = 0;
        local rnd = ::Time.getRound();
        foreach (ally in phase1Allies)
        {
            if (ally.getActionPoints() < 4 || ally.getCurrentProperties().IsRooted) continue;
            local dist = ally.getTile().getDistanceTo(myTile);
            if (dist > 6) continue;
            if (::BGP.hasShield(ally) && ally.getTile().getZoneOfControlCountOtherThan(ally.getAlliedFactions()) == 0)
            {
                ++phase1ShieldAllies;
            }
            else if (rnd == 1 && this.isCasterRole(ally))
            {
                local sk = ally.getSkills();
                foreach (sid in ["actives.unleash_companion", "actives.pale_summon_skeleton", "actives.pale_summon_zombie"])
                {
                    local s = sk.getSkillByID(sid);
                    if (s != null && !s.isHidden() && s.isUsable() && s.isAffordable())
                    {
                        ++phase1ShieldAllies;
                        break;
                    }
                }
            }
        }

        return {
            Phase1Enemies = phase1Enemies,
            Phase1Allies = phase1Allies,
            PreSlotWaitEnemies = preSlotWaitEnemies,
            Phase1Set = phase1Set,
            Phase1Shooters = phase1Shooters,
            ShootersBeforeSlot = shootersBeforeSlot,
            Phase1MeleeNear = phase1MeleeNear,
            Phase1MeleeUphill = phase1MeleeUphill,
            Phase1MeleeAdj = phase1MeleeAdj,
            Phase1ShieldAllies = phase1ShieldAllies,
            TotalAfterMe = totalAfterMe,
            HasAnyoneLeftInPhase1 = (phase1Enemies.len() + phase1Allies.len()) > 0
        };
    },

    // Check whether _actor can execute a likely lethal kill right now (never delay an immediate kill!).
    function canKillActiveTargetNow( _actor, _info )
    {
        local myTile = _actor.getTile();
        if (this.isRangedRole(_actor))
        {
            local bestRng = null;
            foreach (s in _actor.getSkills().m.Skills)
            {
                if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = foe.getTile();
                    local d = myTile.getDistanceTo(ft);
                    if (d < s.getMinRange() || d > s.getMaxRange() + ::Math.max(0, myTile.Level - ft.Level) || !s.isUsableOn(ft, myTile)) continue;
                    try {
                        local hit = s.getHitchance(foe);
                        local dmg = s.getExpectedDamage(foe);
                        if (hit >= 45 && dmg.HitpointDamage + dmg.DirectDamage >= foe.getHitpoints())
                            return true;
                    } catch (e) {}
                }
            }
            return false;
        }
        local atk = this.cheapestMeleeSkill(_actor);
        if (atk == null) return false;
        local minR = atk.getMinRange();
        local maxR = atk.getMaxRange();
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < minR || d > maxR || !atk.isUsableOn(ft, myTile)) continue;
            try {
                local hit = atk.getHitchance(foe);
                local dmg = atk.getExpectedDamage(foe);
                if (hit >= 45 && dmg.HitpointDamage + dmg.DirectDamage >= foe.getHitpoints())
                    return true;
            } catch (e) {}
        }
        return false;
    },

    // Find a safe uphill-bait stand-off tile: stay dist >= 2 from uphill 1-tile melee enemies and dist >= 3 from uphill 2-tile polearms,
    // retaining Shieldwall AP/Fatigue on Shieldbearers so uphill enemies descend off high ground instead of getting pinned with +10% elevation bonus!
    function findUphillBaitTile( _behavior, _actor, _info )
    {
        if (_info == null || _info.HillCampStall || _info.StallBroken || _info.IsCrushing
            || (_info.IsFavorable && _info.ActiveEnemies <= 5) || ::Time.getRound() >= 9
            || _info.EnemyProjectileRanged > _info.PlayerRanged + 2.0
            || _info.ActiveEnemies <= 3 || ::Tactical.Entities.isEnemyRetreating())
            return null;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        if (this.hasBacklineBreach(_info))
            return null;

        local isShield = ::BGP.hasShield(_actor);
        // Gather nearby unengaged uphill melee/polearm enemies (within 6 tiles and higher than our elevation).
        local uphillFoes = [];
        local hasFlatReachableTarget = false;
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe) || foe.isArmedWithRangedWeapon()) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (ft.Level <= myTile.Level && d <= 3)
            {
                hasFlatReachableTarget = true;
            }
            if (ft.Level > myTile.Level && d <= 6 && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
            {
                uphillFoes.push(foe);
            }
        }
        // If there is already a reachable equal/lower-elevation melee target, engage that target normally instead of baiting!
        if (uphillFoes.len() == 0 || hasFlatReachableTarget)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reserveAP = 0;
        local reserveFat = 0;
        if (isShield)
        {
            local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !sw.isHidden() && sw.isUsable())
            {
                reserveAP = sw.getActionPointCost();
                reserveFat = sw.getFatigueCost();
            }
        }
        local moveAPBudget = isShield ? (ap - reserveAP) : ::Math.min(ap, 4);

        // Helper check: is tile _t safely on or outside the uphill stand-off perimeter (dist >= 2 vs 1-tile, dist >= 3 vs polearm)?
        local function checkPerimeter( _t ) {
            local onExactRing = false;
            local nearestUphill = 99;
            foreach (foe in uphillFoes)
            {
                local ft = foe.getTile();
                if (ft.Level <= _t.Level) continue; // Matched or exceeded enemy's hill — even better!
                local reqDist = foe.getIdealRange() >= 2 ? 3 : 2;
                local d = _t.getDistanceTo(ft);
                if (d < reqDist)
                    return { Safe = false, Exact = false, Nearest = d };
                if (d == reqDist)
                    onExactRing = true;
                if (d < nearestUphill)
                    nearestUphill = d;
            }
            return { Safe = true, Exact = onExactRing, Nearest = nearestUphill };
        };

        local curCheck = checkPerimeter(myTile);
        local chiefTile = null;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }

        // If we are ALREADY standing safely on the exact dist-2 / dist-3 bait perimeter (not in bad terrain/hazard), hold right here!
        if (curCheck.Safe && curCheck.Exact && !myTile.IsBadTerrain && !_behavior.hasNegativeTileEffect(myTile, _actor))
        {
            return {
                Tile = myTile,
                HoldHere = true,
                NeedsShieldwall = isShield && (_info.EnemyProjectileRanged >= 2.0 || curCheck.Nearest <= 3)
            };
        }

        if (moveAPBudget < 2)
        {
            if (curCheck.Safe && curCheck.Nearest <= 4)
                return { Tile = myTile, HoldHere = true, NeedsShieldwall = isShield && _info.EnemyProjectileRanged >= 2.0 };
            return null;
        }

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, 2);
        local bestTile = null;
        local bestScore = -999.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;

            local chk = checkPerimeter(dest);
            if (!chk.Safe) continue;
            // Must either step onto the exact bait ring, climb to match hill elevation, or get closer to the ring.
            local climbs = dest.Level > myTile.Level;
            if (!chk.Exact && !climbs && chk.Nearest >= curCheck.Nearest)
                continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, moveAPBudget, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > 2 || cost.ActionPointsRequired > moveAPBudget)
                continue;
            if (isShield && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                continue;

            local exp = this.evaluateTileExposure(_actor, dest, _info);
            if (!isShield && exp.AdjAllies == 0 && exp.NearAllies2 < 2)
                continue;

            local distGain = chk.Nearest < 99 ? (curCheck.Nearest - chk.Nearest) : 2;
            local sc = (chk.Exact ? 26.0 : 12.0)
                + distGain * 8.0
                + (dest.Level - myTile.Level) * 14.0
                + ::Math.min(2, exp.AdjAllies) * 9.0
                + ::Math.min(2, exp.AdjShieldAllies) * (isShield ? 7.0 : 10.0)
                + ::Math.min(3, exp.NearAllies2) * 3.0
                + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, isShield ? "tank" : "dps") * 0.65
                - cost.ActionPointsRequired * 0.6;
            if (!isShield && this.hasRangedCoverAt(dest, _actor, _info.Enemies, 8))
                sc += 10.0;
            if (isShield && chiefTile != null && dest.getDistanceTo(chiefTile) <= 4)
                sc += 5.0;
            if (sc > bestScore) { bestScore = sc; bestTile = dest; }
        }

        if (bestTile != null)
            return { Tile = bestTile, HoldHere = false, NeedsShieldwall = isShield && (_info.EnemyProjectileRanged >= 2.0 || curCheck.Nearest <= 4) };
        if (curCheck.Safe && curCheck.Nearest <= 4)
            return { Tile = myTile, HoldHere = true, NeedsShieldwall = isShield && _info.EnemyProjectileRanged >= 2.0 };
        return null;
    },

    // Unified Initiative & Turn-Order Tactical Wait evaluator (Phase 1 -> Phase 2 coordination):
    //   1) wait_tank_opener: R1-R3 unshielded melee yields Phase 1 to unacted Shieldbearers / R1 Mentor summoner.
    //   2) wait_uphill_or_firststrike: Shieldbearers (after enemy shooters acted) and non-striking melee wait for slower/uphill enemies to descend & burn AP first.
    //   3) wait_surround_focus / wait_combo_inzoc: fast DPS waits for slower tanks/summons to build surround OR armor-shredders (Hammer/2H Mace/Xbow) to strip armor first, then piles on in Phase 2!
    //   4) wait_buff_expire: wait out an unacted enemy's expiring Shieldwall / Riposte / Spearwall before striking.
    //   5) wait_ranged_range: fast ranged bro with no enemy currently in weapon range waits for slower Phase-1 enemies to step into range.
    function evaluateTacticalWait( _actor, _info, _agent )
    {
        if (_actor == null || _info == null || _info.Enemies.len() == 0)
            return null;
        if (!::Autopilot.isUnderAIControl(_actor) || !::Autopilot.conf("bgpSmartFrontline"))
            return null;
        if (this.isCasterRole(_actor))
            return null;
        if (!this.canMeaningfullyWait(_actor))
            return null;
        // Gen 57: Never spend Wait mid-turn after spending AP (preserves Reforged Tempo, Vigorous Assault, Combo, and Reach!),
        // and never wipe `perk.rf_decisive` stacks once combat starts on Round 2+!
        if (_actor.getActionPoints() < _actor.getActionPointsMax() || _actor.getActionPoints() < 4
            || _actor.getCurrentProperties().IsStunned
            || _actor.getMoraleState() == ::Const.MoraleState.Fleeing)
            return null;
        if (::Time.getRound() >= 2 && _actor.getSkills().hasSkill("perk.rf_decisive"))
            return null;
        // Never delay endgame cleanup, routing chases, CRUSHING/FAVORABLE mop-up, or urgent backline rescues/wounded retreats.
        if (::Tactical.Entities.isEnemyRetreating() || _info.IsCrushing
            || (_info.IsFavorable && _info.ActiveEnemies <= 4) || _info.ActiveEnemies <= 2 || ::Time.getRound() >= 10)
            return null;
        if (this.hasBacklineBreach(_info) || this.shouldWoundedRetreat(_actor, _info))
            return null;
        // Never wait when already holding Shieldwall/Spearwall/Indomitable active, or when `perk.rf_exploit_opening` has a live counter-window!
        if (_actor.getSkills().hasSkill("effects.shieldwall") || _actor.getSkills().hasSkill("effects.spearwall")
            || _actor.getSkills().hasSkill("effects.indomitable"))
            return null;
        local expOpenSk = _actor.getSkills().getSkillByID("perk.rf_exploit_opening");
        if (expOpenSk != null && !expOpenSk.isHidden())
            return null;

        local tb = this.inspectTurnBar(_actor, _info);
        if (!tb.HasAnyoneLeftInPhase1 || tb.TotalAfterMe <= 0)
            return null;
        // Never pass up a likely immediate lethal kill!
        if (this.canKillActiveTargetNow(_actor, _info))
            return null;

        local myTile = _actor.getTile();
        local myZocCnt = myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
        local inZoC = myZocCnt > 0;
        local isShield = ::BGP.hasShield(_actor);
        local isRanged = this.isRangedRole(_actor);
        local rnd = ::Time.getRound();

        // --- Mode 3 (Gen 63 #12B): Safe 1v1 In-ZoC Armor-Crack -> Flesh-Cleave Turn-Order Combo Wait ---
        // Strictly when EVERY enemy in reach has ALREADY acted (`foe.isTurnDone()`), `bodyArmor >= 180`, `hpPct >= 0.75`, `myZocCnt == 1`,
        // `crossover == 0`, and an unacted Phase-1 allied Hammer/Mace (`#4`/`#6`) is ALREADY in melee range to crack armor first!
        if (false && myZocCnt == 1 && !isShield && !isRanged && _actor.getHitpointsPct() >= 0.75
            && this.computeWaitCrossoverThreats(_actor, _info) == 0)
        {
            local mhW = _actor.getMainhandItem();
            local isFleshCarver = mhW != null && (mhW.isWeaponType(::Const.Items.WeaponType.Cleaver)
                || mhW.isWeaponType(::Const.Items.WeaponType.Sword)
                || mhW.isWeaponType(::Const.Items.WeaponType.Spear));
            if (isFleshCarver)
            {
                local myReach = _actor.getIdealRange();
                local reachFoes = [];
                local allHeavyDone = true;
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = foe.getTile();
                    if (myTile.getDistanceTo(ft) <= myReach && ::Math.abs(myTile.Level - ft.Level) <= 1)
                    {
                        reachFoes.push(foe);
                        if (!foe.isTurnDone() || foe.getArmor(::Const.BodyPart.Body) < 180)
                        {
                            allHeavyDone = false;
                            break;
                        }
                    }
                }
                if (reachFoes.len() > 0 && allHeavyDone)
                {
                    local hasPhase1Cracker = false;
                    foreach (ally in tb.Phase1Allies)
                    {
                        if (ally.getID() == _actor.getID() || ally.getActionPoints() < 6) continue;
                        local aw = ally.getMainhandItem();
                        if (aw == null || !(aw.isWeaponType(::Const.Items.WeaponType.Hammer) || aw.isWeaponType(::Const.Items.WeaponType.Mace)))
                            continue;
                        local aTile = ally.getTile();
                        local aReach = ally.getIdealRange();
                        foreach (rf in reachFoes)
                        {
                            local rft = rf.getTile();
                            if (aTile.getDistanceTo(rft) <= aReach && ::Math.abs(aTile.Level - rft.Level) <= 1)
                            {
                                hasPhase1Cracker = true;
                                break;
                            }
                        }
                        if (hasPhase1Cracker) break;
                    }
                    if (hasPhase1Cracker)
                        return { Reason = "wait_combo_inzoc", Score = 530.0, SuppressMove = true, SuppressAttack = true };
                }
            }
        }

        // --- Mode 4 (Gen 57): Safe `inZoC == 0` 2-Tile Polearm Stance-Expiry Wait ---
        // When an unengaged 2-tile Polearm (`!inZoC`) ONLY has `Shieldwall` / `Indomitable` targets within 1-turn reach,
        // at least one adjacent/2-tile target is pinned in allied ZoC and still in Phase 1 (`tb.Phase1Set`, so its stance expires before Phase 2!),
        // zero unacted/pre-slot shooters threaten `myTile` without cover, and waiting costs ZERO Next-Round Initiative crossovers (`crossover == 0`):
        if (!inZoC && !isShield && !isRanged && rnd >= 2 && _actor.getIdealRange() >= 2
            && (tb.ShootersBeforeSlot == 0 || this.hasRangedCoverAt(myTile, _actor, _info.Enemies, 8))
            && this.computeWaitCrossoverThreats(_actor, _info) == 0
            && (!_actor.getSkills().hasSkill("actives.reap") || this.findBestReapPlan(null, _actor, _info) == null))
        {
            local atkP = this.cheapestMeleeSkill(_actor);
            if (atkP != null)
            {
                local minRP = atkP.getMinRange();
                local maxRP = atkP.getMaxRange();
                local hasPinnedExpiring = false;
                local hasOpenReachable = false;
                local inReachCnt = 0;
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = foe.getTile();
                    local d = myTile.getDistanceTo(ft);
                    if (d > maxRP + 1) continue;
                    local fs = foe.getSkills();
                    local holdsStance = fs.hasSkill("effects.shieldwall") || fs.hasSkill("effects.indomitable");
                    if (!holdsStance)
                    {
                        hasOpenReachable = true;
                        break;
                    }
                    if (d >= minRP && d <= maxRP && atkP.isUsableOn(ft, myTile))
                    {
                        ++inReachCnt;
                        if ((foe.getID() in tb.Phase1Set) && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                            hasPinnedExpiring = true;
                    }
                }
                if (inReachCnt > 0 && hasPinnedExpiring && !hasOpenReachable)
                    return { Reason = "wait_polearm_stance_expire", Score = 535.0, SuppressMove = true, SuppressAttack = true };
            }
        }

        // --- Mode 5: Round 1 Phase 1 Ranged waiting when NO active enemy is inside weapon firing range yet ---
        // Gen 52 (`ranged_hold_fire_lane = 0.0`, `r1_even_wait = 1.0`): Wait ONLY on Round 1 Phase 1!
        // From Phase 2 of Round 1 and Round 2+, let Vanilla `ai_engage_ranged` step forward into Crossbow/Bow range and shoot!
        if (isRanged)
        {
            if (rnd != 1 || inZoC || tb.Phase1Enemies.len() == 0)
                return null;
            if (this.nearestLiveBacklineThreatDist(_actor, _info.Enemies) <= 3)
                return null;
            local hasAnyTargetInRange = false;
            foreach (s in _actor.getSkills().m.Skills)
            {
                if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
                local maxR = s.getMaxRange();
                local minR = s.getMinRange();
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = foe.getTile();
                    local d = myTile.getDistanceTo(ft);
                    if (d >= minR && d <= maxR + ::Math.max(0, myTile.Level - ft.Level) && s.isUsableOn(ft, myTile))
                    {
                        hasAnyTargetInRange = true;
                        break;
                    }
                }
                if (hasAnyTargetInRange) break;
            }
            if (!hasAnyTargetInRange)
                return { Reason = "wait_ranged_range", Score = 460.0, SuppressMove = true, SuppressAttack = false };
            return null;
        }

        // --- Mode 1: Round 1 Phase 1 Coordinated Opener Wait (`r1_even_wait = 1.0`) & Gen 53 Outnumbered R2 Tank-First Sync ---
        if (!isShield && !inZoC && rnd == 1 && _info.EngagedBrothers == 0 && _info.EnemyMiasmaPriests == 0)
        {
            local enemyDist2 = false;
            foreach (foe in _info.Enemies)
                if (myTile.getDistanceTo(foe.getTile()) <= 2) { enemyDist2 = true; break; }
            if (!enemyDist2 && (_info.OpeningPlan == null || _info.OpeningPlan.Mode == "NONE"))
                return { Reason = "wait_tank_opener", Score = 510.0, SuppressMove = true, SuppressAttack = false };
        }
        // Gen 54.1 (`outnum_tank_sync`): When outnumbered (<= 70% enemy headcount, e.g. 9v20) on Round 2 Phase 1 before our human frontline engages,
        // unshielded 1-tile frontliners without a same-turn strike yield Phase 1 if an unacted Shieldbearer or Lich King stands within 4 tiles!
        if (!isShield && _actor.getIdealRange() == 1 && !inZoC && rnd == 2 && _info.EngagedBrothers == 0 && _info.EnemyMiasmaPriests == 0
            && _info.Brothers.len() <= _info.ActiveEnemies * 0.70)
        {
            local minFoeD = 99;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local d = myTile.getDistanceTo(foe.getTile());
                if (d < minFoeD) minFoeD = d;
            }
            if (minFoeD >= 3 && this.findSameTurnStrikePlan(_actor, _info.Enemies) == null)
            {
                local hasUnactedTank = (tb.Phase1ShieldAllies > 0);
                if (!hasUnactedTank)
                {
                    foreach (ally in _info.Brothers)
                    {
                        if (ally.getID() != _actor.getID() && !ally.isTurnDone() && ::BGP.hasShield(ally) && myTile.getDistanceTo(ally.getTile()) <= 4)
                        {
                            hasUnactedTank = true;
                            break;
                        }
                    }
                }
                if (!hasUnactedTank)
                {
                    foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
                    {
                        if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isDying() && u.isPlacedOnMap() && !u.isTurnDone()
                            && u.getHitpointsMax() >= 150 && myTile.getDistanceTo(u.getTile()) <= 4)
                        {
                            hasUnactedTank = true;
                            break;
                        }
                    }
                }
                if (hasUnactedTank)
                    return { Reason = "wait_outnum_tank_sync", Score = 508.0, SuppressMove = true, SuppressAttack = false };
            }
        }

        // --- Mode 2: Uphill & Pure-Melee First-Strike Bait Wait (with Pre-Slot Shooter & Self Next-Round Crossover Checks!) ---
        if (!inZoC && !_info.HillCampStall && !_info.StallBroken)
        {
            local flatOpenerWait = (rnd == 1 && _info.EnemyMiasmaPriests == 0 && _info.EngagedBrothers == 0
                && (_info.OpeningPlan == null || _info.OpeningPlan.Mode == "NONE"));
            if (isShield && tb.ShootersBeforeSlot == 0 && (tb.Phase1MeleeUphill > 0 || flatOpenerWait))
            {
                local strikeNow = this.findSameTurnStrikePlan(_actor, _info.Enemies);
                local hasPinnedStrike = false;
                if (strikeNow != null && strikeNow.Enemy != null && strikeNow.Enemy.getTile().getZoneOfControlCountOtherThan(strikeNow.Enemy.getAlliedFactions()) > 0)
                    hasPinnedStrike = true;
                if (!hasPinnedStrike && !_info.LightMeleeVolleyRush)
                    return { Reason = "wait_shield_read", Score = 520.0, SuppressMove = true, SuppressAttack = false };
            }

            // Unshielded melee waits past Round 1 against uphill enemies, pure melee-only camps (`NoEnemyRanged`),
            // or Gen 59 (`zombie_7ap_wait_infuse`) when a 7-AP 2H frontliner (`apMax - atkAP < 2`, e.g. `p6` 2H Hammer Zombie)
            // has unacted Phase-1 melee enemies 2-3 tiles away who can step into `dist 1` and eat an immediate Phase-2 6-AP smash!
            local atk7 = !isShield ? this.cheapestMeleeSkill(_actor) : null;
            local is7APNoStepStrike = !isShield && atk7 != null
                && (_actor.getActionPointsMax() - atk7.getActionPointCost() < 2)
                && (_actor.getActionPoints() - atk7.getActionPointCost() < 2)
                && tb.Phase1MeleeNear > 0
                && (tb.ShootersBeforeSlot <= 1 || _actor.getArmor(::Const.BodyPart.Body) >= 140);
            if (!isShield && (tb.Phase1MeleeUphill > 0 || (_info.NoEnemyRanged && tb.Phase1MeleeNear > 0) || is7APNoStepStrike))
            {
                local crossCnt = (rnd >= 2) ? this.computeWaitCrossoverThreats(_actor, _info) : 0;
                local safeNextOrder = is7APNoStepStrike ? (crossCnt == 0) : ((crossCnt == 0) || (crossCnt == 1 && _actor.getHitpointsPct() >= 0.72));
                local exposedToVolley = (_info.LightMeleeVolleyRush || tb.ShootersBeforeSlot >= 2)
                    && !this.hasRangedCoverAt(myTile, _actor, _info.Enemies, 8);
                if (safeNextOrder && !exposedToVolley && this.findSameTurnStrikePlan(_actor, _info.Enemies) == null)
                    return { Reason = "wait_firststrike_bait", Score = 515.0, SuppressMove = true, SuppressAttack = false };
            }
        }

        return null;
    },

    // Compute cached per-round live field averages (EffectiveEHP & OffenseScore) across all visible active enemies
    // so elite / glass-cannon / heavy-melee thresholds adapt dynamically to early, mid, and endgame compositions.
    function getEnemyFieldAverages( _info = null )
    {
        local state = this.battleState();
        local curRnd = ::Time.getRound();
        local hCnt = 0;
        try { hCnt = ::Tactical.Entities.getHostilesNum(); } catch (e) {}
        if ("EnemyFieldAvg" in state && state.EnemyFieldAvg != null
            && state.EnemyFieldAvg.Round == curRnd && state.EnemyFieldAvg.Hostiles == hCnt)
        {
            return state.EnemyFieldAvg;
        }
        local list = null;
        if (_info != null && "Enemies" in _info)
        {
            list = _info.Enemies;
        }
        else
        {
            list = [];
            foreach (fi, fList in ::Tactical.Entities.getAllInstances())
            {
                if (fList.len() == 0 || fi == ::Const.Faction.Player || fi == ::Const.Faction.PlayerAnimals)
                    continue;
                foreach (e in fList)
                {
                    if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap()) continue;
                    if (e.isHiddenToPlayer() || !e.getTile().IsVisibleForPlayer) continue;
                    list.push(e);
                }
            }
        }
        local sumEHP = 0.0, sumOff = 0.0, cnt = 0;
        foreach (e in list)
        {
            if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || e.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local ep = this.getUnitDynamicProfile(e);
            if (!ep.Alive) continue;
            sumEHP += ep.EffectiveEHP;
            sumOff += ep.OffenseScore;
            ++cnt;
        }
        local liveEHP = cnt > 0 ? ::Math.maxf(90.0, sumEHP / cnt) : 220.0;
        local liveOff = cnt > 0 ? ::Math.maxf(35.0, sumOff / cnt) : 62.0;
        // Anchor battle reference on the largest observed roster (usually Round 1) so late-round survivor bias
        // (when weak trash mobs die first leaving only elites) never misclassifies surviving heavy elites as "below average"!
        if (!("InitialEnemyRef" in state) || state.InitialEnemyRef == null || cnt > state.InitialEnemyRef.Count)
        {
            state.InitialEnemyRef <- { Count = cnt, AvgEHP = liveEHP, AvgOff = liveOff };
        }
        local ref = state.InitialEnemyRef;
        local blendEHP = (ref != null && ref.Count > 0) ? (ref.AvgEHP * 0.72 + liveEHP * 0.28) : liveEHP;
        local blendOff = (ref != null && ref.Count > 0) ? (ref.AvgOff * 0.72 + liveOff * 0.28) : liveOff;
        local res = {
            Round = curRnd,
            Hostiles = hCnt,
            Count = cnt,
            AvgEHP = blendEHP,
            AvgOff = blendOff
        };
        state.EnemyFieldAvg <- res;
        return res;
    },

    // Continuous enemy elite threat rating computed dynamically from live visible stats, perks, status effects,
    // equipped + backpack weapons, relative hit/evasion vs our squad, and field-relative survivability/offense.
    function enemyEliteScore( _foe, _info = null )
    {
        if (!this.isDangerousMeleeEnemy(_foe))
            return 0.0;
        local prof = this.getUnitDynamicProfile(_foe);
        if (!prof.Alive)
            return 0.0;
        local avg = this.getEnemyFieldAverages(_info);
        local skills = _foe.getSkills();
        local st = this.enemyLiveStats(_foe);
        local sq = this.enemySquadThreat(_foe, _info);

        local score = 0.0;
        if (skills.hasSkill("racial.champion"))
            score += 2.2;
        local offRatio = prof.OffenseScore / avg.AvgOff;
        if (offRatio >= 1.15)
            score += ::Math.minf(1.55, (offRatio - 0.90) * 1.35);
        if (prof.Has2HMelee && prof.MaxMeleeReach <= 1)
            score += 0.85;
        else if (prof.Has2HMelee)
            score += 0.45;
        if (prof.MeleeThreat >= 1.45)
            score += ::Math.minf(1.20, (prof.MeleeThreat - 1.15) * 1.10);
        if (skills.hasSkill("actives.charge") || skills.hasSkill("actives.line_breaker")
            || skills.hasSkill("actives.warcry") || skills.hasSkill("actives.adrenaline")
            || skills.hasSkill("effects.berserker_rage"))
            score += 0.75;

        // Relative offensive threat (foe.MSk - ally.MDef + surround) & relative evasiveness (our avg MSk - foe.MDef) + turn order.
        if (sq.MaxHit >= 65) score += 0.95;
        else if (sq.MaxHit >= 48) score += 0.50;
        else if (sq.MaxHit <= 22) score -= 0.35;
        if (sq.AvgAllyMSk - st.MDef <= 45) score += 0.45;
        if (st.CanActThisRound && st.TurnsUntil <= 3) score += 0.30;
        if (st.IsExhausted) score -= 0.45;

        // Continuous effective survivability contribution relative to the active enemy lineup.
        local ehpRatio = prof.EffectiveEHP / avg.AvgEHP;
        if (ehpRatio >= 1.22)
            score += ::Math.minf(1.75, (ehpRatio - 1.0) * 1.35);
        else if (ehpRatio <= 0.68 && !prof.HasShield)
            score -= 0.25;

        return ::Math.maxf(0.0, score);
    },

    // Identify fragile high-threat / glass-cannon / vulnerable targets dynamically from live EHP, shield status, and offensive/kit power.
    function isFragileHighThreat( _foe, _info = null )
    {
        if (::MSU.isNull(_foe) || !_foe.isAlive() || _foe.isDying() || _foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            return false;
        local skills = _foe.getSkills();
        if (skills.hasSkill("effects.net") || _foe.getCurrentProperties().IsStunned)
            return true;
        local prof = this.getUnitDynamicProfile(_foe);
        if (prof.IsCaster || skills.hasSkill("actives.ghastly_touch") || _foe.ClassName == "ghost" || _foe.ClassName == "rf_banshee")
            return true;
        if (skills.hasSkill("effects.berserker_rage"))
            return true;
        local avg = this.getEnemyFieldAverages(_info);
        if (!prof.HasShield)
        {
            if (_foe.getHitpointsPct() <= 0.55 || prof.EffectiveEHP <= 145.0 || _foe.getArmor(::Const.BodyPart.Body) <= 45)
                return true;
            if (prof.EffectiveEHP <= avg.AvgEHP * 0.92
                && (prof.OffenseScore >= avg.AvgOff * 0.82 || prof.HasProjectileRanged || prof.Has2HMelee || prof.IsCommandSupport))
                return true;
        }
        return false;
    },

    // Count friendly melee/shield/undead allies standing physically between _tile and _threatTile (providing ZoC screen).
    function countScreenBlockersBetween( _tile, _actor, _threatTile )
    {
        local dist = _tile.getDistanceTo(_threatTile);
        local blockers = 0;
        local strongBlockers = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d)) continue;
            local nt = _tile.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - _tile.Level) > 1) continue;
            local occ = nt.getEntity();
            if (occ.getID() == _actor.getID() || !occ.isAlive() || !occ.isAlliedWith(_actor)) continue;
            if (this.isCasterRole(occ) || this.isRangedRole(occ)) continue;
            if (nt.getDistanceTo(_threatTile) < dist)
            {
                ++blockers;
                if (::BGP.hasShield(occ) || occ.getFaction() == ::Const.Faction.PlayerAnimals)
                    ++strongBlockers;
            }
        }
        return { Blockers = blockers, Strong = strongBlockers };
    },

    // Unified terrain & elevation tactical scorer: rewards high ground (+10% MAtk/MDef/RAtk per level),
    // penalizes fighting uphill or stepping off high ground, avoids bad terrain (swamp/deep snow),
    // and rewards natural flank protection (trees/rocks/cliffs limiting surround slots).
    function scoreTerrainAdvantage( _actor, _tile, _originTile, _enemies, _role = "melee" )
    {
        if (_tile == null)
            return 0.0;
        local score = 0.0;
        local myLvl = _tile.Level;
        local isRangedOrCaster = (_role == "ranged" || _role == "caster");
        local isTank = (_role == "tank");
        local isFragile = (_role == "dps" && this.isFragileMelee(_actor));

        // 1. Elevation delta against nearby live enemies (within 4 tiles, or nearest enemy if farther).
        local enemyLvlSum = 0.0;
        local enemyCnt = 0;
        local nearestDist = 99;
        local nearestLvl = myLvl;
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = _tile.getDistanceTo(ft);
            if (d < nearestDist) { nearestDist = d; nearestLvl = ft.Level; }
            if (d <= 4)
            {
                enemyLvlSum += ft.Level;
                ++enemyCnt;
            }
        }
        local refLvl = enemyCnt > 0 ? (enemyLvlSum / enemyCnt) : nearestLvl.tofloat();
        local dLvl = myLvl - refLvl;
        if (isRangedOrCaster)
        {
            // Gen 56 Asymmetric elevation mechanics: +10% hit (capped) + +1 range/level uphill vs linear -10%/level downhill!
            if (dLvl > 0.0)
                score += (_role == "ranged") ? (12.0 + ::Math.minf(3.0, dLvl) * 4.5) : (dLvl * 14.0);
            else if (dLvl < 0.0)
                score += dLvl * (_role == "ranged" ? 16.0 : 10.0);
            if (_originTile != null && myLvl < _originTile.Level && nearestDist <= (_role == "ranged" ? 8 : 5))
                score -= (_originTile.Level - myLvl) * (_role == "ranged" ? 16.0 : 8.0);
        }
        else
        {
            // Gen 56 Melee & 2-tile Polearm elevation mechanics: uphill hit bonus caps at +10% (+1 level),
            // and climbing > MaxLevelDifference (default 1) within strike distance makes melee/polearm unable to attack!
            local maxMeleeLvlDiff = 1;
            local mSk = this.cheapestMeleeSkill(_actor);
            if (mSk != null) { try { maxMeleeLvlDiff = mSk.getMaxLevelDifference(); } catch (e) {} }
            if (dLvl > 0.0)
            {
                score += ::Math.minf(maxMeleeLvlDiff.tofloat(), dLvl) * 13.0;
                if (nearestDist <= 2 && ::Math.abs(myLvl - nearestLvl) > maxMeleeLvlDiff)
                    score -= 22.0;
            }
            else if (dLvl < 0.0)
            {
                score += dLvl * (isFragile ? 18.0 : 14.0);
            }
            if (_originTile != null && myLvl < _originTile.Level && nearestDist <= 5)
                score -= (_originTile.Level - myLvl) * 10.0;
        }

        // 2. Bad terrain (Swamp -25% MAtk/MDef, Deep Snow, etc.) & movement AP cost preference.
        if (_tile.IsBadTerrain)
        {
            if (_originTile == null || !_originTile.IsBadTerrain)
                score -= isTank ? 14.0 : 16.0;
            else
                score -= 6.0;
        }
        else if (_originTile != null && _originTile.IsBadTerrain)
        {
            // Strong incentive to step OUT of Swamp / bad terrain onto firm ground!
            score += 10.0;
        }
        try {
            local moveAP = _actor.getActionPointCosts()[_tile.Type];
            if (moveAP >= 3)
                score -= (moveAP - 2) * 2.5;
        } catch (e) {}

        // 3. Natural chokepoint / flank protection (impassable tiles or cliff edges |dLevel| > 1)
        // plus forcing incoming enemies to attack from lower elevation or bad terrain.
        local blockedSides = 0;
        local openExits = 0;
        local hostileBadApproaches = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d))
            {
                ++blockedSides;
                continue;
            }
            local nt = _tile.getNextTile(d);
            if ((!nt.IsEmpty && !nt.IsOccupiedByActor) || ::Math.abs(nt.Level - myLvl) > 1)
            {
                ++blockedSides;
            }
            else
            {
                if (nt.IsEmpty) ++openExits;
                if (nt.Level < myLvl || nt.IsBadTerrain)
                {
                    if (nearestDist <= 5 && enemyCnt > 0)
                        ++hostileBadApproaches;
                }
            }
        }
        if (isTank)
            score += ::Math.min(3, blockedSides) * 5.5 + ::Math.min(3, hostileBadApproaches) * 4.5;
        else if (!isRangedOrCaster)
            score += ::Math.min(3, blockedSides) * 4.0 + ::Math.min(2, hostileBadApproaches) * 3.5;
        else
        {
            score += ::Math.min(2, blockedSides) * 3.0;
            if (openExits == 0)
                score -= 12.0; // Never trap Mentor/ranged in a dead-end corner!
        }

        return score;
    },

    // Check whether an enemy Elite is already pinned by a friendly shieldbearer or undead tank
    // while weaker non-elite enemies are still alive (so fragile 1-tile DPS shouldn't steal Elite aggro off the tank).
    function isElitePinnedByTank( _actor, _foe, _info )
    {
        if (_foe == null || _foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            return false;
        if (_foe.getSkills().hasSkill("effects.net") || _foe.getCurrentProperties().IsStunned)
            return false;
        if (_foe.getHitpointsPct() <= 0.45)
            return false;
        if (this.enemyEliteScore(_foe, _info) < 1.5)
            return false;

        // Check if other weaker non-elite active enemies still exist on the field.
        local otherWeakAlive = false;
        local chiefTile = null;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }
        local ft = _foe.getTile();
        if (chiefTile != null && ft.getDistanceTo(chiefTile) <= 2)
            return false; // Always peel an elite threatening Mentor!
        foreach (e in _info.Enemies)
        {
            if (e.getID() == _foe.getID() || e.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            if (this.enemyEliteScore(e, _info) < 1.5) { otherWeakAlive = true; break; }
        }
        if (!otherWeakAlive)
            return false;

        // Check if a friendly shieldbearer or undead tank is already pinning this Elite.
        for (local d = 0; d < 6; ++d)
        {
            if (!ft.hasNextTile(d)) continue;
            local nt = ft.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - ft.Level) > 1) continue;
            local occ = nt.getEntity();
            if (occ.getID() == _actor.getID() || !occ.isAlive() || !occ.isAlliedWith(_actor)) continue;
            if (::BGP.hasShield(occ) || occ.getFaction() == ::Const.Faction.PlayerAnimals)
                return true;
        }
        return false;
    },

    // Check whether ANY enemy adjacent to _tile is a full-HP Elite already pinned by our shieldbearer/undead tank.
    function hasAdjacentPinnedElite( _actor, _tile, _info )
    {
        if (_tile == null)
            return false;
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d)) continue;
            local nt = _tile.getNextTile(d);
            if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - _tile.Level) > 1) continue;
            local occ = nt.getEntity();
            if (occ.isAlive() && !occ.isAlliedWith(_actor) && this.isElitePinnedByTank(_actor, occ, _info))
                return true;
        }
        return false;
    },

    // Gen 39 Regime-aware wounded retreat:
    //   - PRESSURE (win-first): only critically wounded unshielded melee (<= 30% HP) pull back; Shieldbearers NEVER retreat and hold the line!
    //   - FAVORABLE (survival-first): raise unshielded threshold to <= 44% HP (or armor broken <= 25 & HP <= 58%) AND allow critically wounded
    //     unarmored Shieldbearers (<= 35% HP, armor <= 35, free of ZoC) to rotate behind healthy allies when 3+ healthy fighters can finish cleanup!
    function shouldWoundedRetreat( _actor, _info )
    {
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return false;
        local isShield = ::BGP.hasShield(_actor);
        local isFav = (_info != null && ("IsFavorable" in _info) && _info.IsFavorable);
        local hpPct = _actor.getHitpointsPct();
        local bodyArm = _actor.getArmor(::Const.BodyPart.Body);

        if (isShield)
        {
            if (!isFav)
                return false;
            if (hpPct > 0.35 || bodyArm > 35)
                return false;
        }
        else
        {
            local thresh = isFav ? 0.44 : 0.30;
            local brokenArmorWounded = isFav && bodyArm <= 25 && hpPct <= 0.58;
            if (hpPct > thresh && !brokenArmorWounded)
                return false;
            if (!isFav && _actor.getSkills().hasSkill("perk.battle_forged") && bodyArm >= 100
                && (_actor.getFlags().has("undead") || (hpPct > 0.22 && _actor.getMoraleState() > ::Const.MoraleState.Wavering)))
                return false;
            if (isFav && _actor.getSkills().hasSkill("perk.battle_forged") && bodyArm >= 140 && hpPct > 0.30)
                return false;
            // Gen 40: A 2-tile polearm standing safely free of ZoC behind our frontline only retreats if an unengaged melee threat is within 2 tiles!
            if (_actor.getIdealRange() >= 2 && _actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) == 0)
            {
                local closeThreat = false;
                local myT = _actor.getTile();
                foreach (foe in _info.Enemies)
                {
                    if (!this.isDangerousMeleeEnemy(foe)) continue;
                    local ft = foe.getTile();
                    if (myT.getDistanceTo(ft) <= 2 && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                    {
                        closeThreat = true;
                        break;
                    }
                }
                if (!closeThreat)
                    return false;
            }
        }
        if (!isFav && ::Time.getRound() >= 14)
            return false;
        local activeEnemies = 0;
        foreach (foe in _info.Enemies)
            if (foe.getMoraleState() != ::Const.MoraleState.Fleeing) ++activeEnemies;
        if (activeEnemies <= (isFav ? 1 : 2))
            return false;
        local otherFighters = 0;
        foreach (bro in _info.Brothers)
            if (bro.getID() != _actor.getID() && bro.getHitpointsPct() > (isFav ? 0.50 : 0.28) && !this.isCasterRole(bro)) ++otherFighters;
        if (otherFighters < (isShield ? 3 : 2))
            return false;
        return true;
    },

    // Critically wounded unshielded melee bro (<= 28% HP) who is currently free (zoc == 0) retreats behind healthy allies!
    function findWoundedRetreatTile( _behavior, _actor, _info )
    {
        if (!this.shouldWoundedRetreat(_actor, _info))
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local curDist = this.nearestDangerousMeleeDist(_actor, _info.Enemies);
        if (curDist > 4)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap < 2) return null;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, ap >= 4 ? 2 : 1);
        local bestTile = null;
        local bestScore = 0.0;

        local nearestThreatTile = null;
        local ndBest = 99;
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local d = myTile.getDistanceTo(foe.getTile());
            if (d < ndBest) { ndBest = d; nearestThreatTile = foe.getTile(); }
        }

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, ap, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID) continue;

            local minD = this.nearestDangerousMeleeDistAt(dest, _info.Enemies);
            if (minD <= curDist && minD <= 2) continue;
            local scr = nearestThreatTile != null ? this.countScreenBlockersBetween(dest, _actor, nearestThreatTile) : { Blockers = 0, Strong = 0 };
            local score = (minD - curDist) * 10.0 + scr.Blockers * 14.0 + scr.Strong * 6.0
                + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, "ranged") * 0.4
                - cost.ActionPointsRequired * 0.6;
            if (score > bestScore) { bestScore = score; bestTile = dest; }
        }
        return bestTile;
    },

    function nearestDangerousMeleeDistAt( _tile, _enemies )
    {
        local best = 99;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local d = _tile.getDistanceTo(foe.getTile());
            if (d < best) best = d;
        }
        return best;
    },

    // Compute rotation-invariant distance metrics from _tile to all non-fleeing enemies.
    function enemyDistMetricsAt( _tile, _enemies )
    {
        local sum = 0.0;
        local cnt = 0;
        local minD = 99;
        local minMeleeD = 99;
        local nearestFoeLvl = _tile.Level;
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = _tile.getDistanceTo(ft);
            sum += d;
            ++cnt;
            if (d < minD) { minD = d; nearestFoeLvl = ft.Level; }
            if (this.isDangerousMeleeEnemy(foe) && d < minMeleeD)
                minMeleeD = d;
        }
        return {
            Avg = cnt > 0 ? (sum / cnt) : 99.0,
            Min = minD,
            MinMelee = minMeleeD,
            NearestLvl = nearestFoeLvl
        };
    },

    // Check whether _tile has at least one walkable adjacent tile within 1 level step (not sealed behind sheer cliffs).
    function isClimbableElevationTile( _tile )
    {
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d)) continue;
            local nt = _tile.getNextTile(d);
            if ((nt.IsEmpty || nt.IsOccupiedByActor) && ::Math.abs(nt.Level - _tile.Level) <= 1)
                return true;
        }
        return false;
    },

    // Gen 41: Company-level Round-1 opening terrain planner.
    // Scans 1-2 hexes ahead and 1-2 hexes behind the initial squad formation to choose coherently between:
    //   - "SEIZE_FORWARD": claim reachable high ground 1-2 tiles ahead before enemies take it;
    //   - "FALLBACK_REAR": pull the entire company back 1-2 tiles onto rear high ground (prioritizing archers/casters)
    //                      when enemy ranged is absent/weaker (or 1-tile ridge step in even-ranged mirrors);
    //   - "NONE": flat ground or we already hold the elevation advantage.
    function evaluateOpeningTerrainPlan( _brothers, _enemies, _rangedAdvantage, _playerRanged, _enemyProjectileRanged,
        _enemyMiasmaPriests, _lightMeleeVolleyRush, _isCrushing )
    {
        local nonePlan = {
            Mode = "NONE",
            SquadBaseLvl = 0.0,
            SquadAvgDist = 99.0,
            FrontAvgDist = 99.0,
            FwdMinAvgDist = 99.0,
            TargetLvl = 0,
            MaxFallbackSteps = 0,
            RearAnchorDist = 99.0,
            FwdCount = 0,
            RearCount = 0,
            FwdTiles = [],
            FwdTileIDs = {},
            RearTileIDs = {}
        };
        if (_brothers.len() == 0 || _enemies.len() == 0)
            return nonePlan;

        local lvlSum = 0.0;
        local avgDistSum = 0.0;
        local frontAvgDist = 99.0;
        local hasMeleeBro = false;
        local hasProjectileRanged = false;
        local broMetrics = [];
        foreach (bro in _brothers)
        {
            local bt = bro.getTile();
            local m = this.enemyDistMetricsAt(bt, _enemies);
            local isProjRng = this.isRangedRole(bro);
            local isRng = isProjRng || this.isCasterRole(bro);
            if (isProjRng) hasProjectileRanged = true;
            if (!isRng)
            {
                hasMeleeBro = true;
                if (m.Avg < frontAvgDist) frontAvgDist = m.Avg;
            }
            lvlSum += bt.Level;
            avgDistSum += m.Avg;
            broMetrics.push({ Bro = bro, Tile = bt, Metrics = m, IsRanged = isRng, IsProjRanged = isProjRng });
        }
        local squadBaseLvl = lvlSum / _brothers.len();
        local squadAvgDist = avgDistSum / _brothers.len();
        if (!hasMeleeBro)
            frontAvgDist = squadAvgDist;

        // Collect deduplicated candidate empty tiles within 1-2 hexes of any brother.
        local seenTiles = {};
        local fwdTiles = [];
        local fwdTileIDs = {};
        local rearTileIDs = {};
        local fwdScore = 0.0;
        local rearScore = 0.0;
        local fwdCount = 0;
        local rearCount = 0;
        local rearDist1Count = 0;
        local rearArcherCount = 0;
        local fwdMaxLvl = 0;
        local rearMaxLvl = 0;
        local fwdMinAvgDist = 99.0;
        local rearDistSum = 0.0;

        foreach (bm in broMetrics)
        {
            local bt = bm.Tile;
            local nearTiles = this.tilesInRange(bt, 1, 2);
            foreach (t in nearTiles)
            {
                if (t.ID in seenTiles) continue;
                seenTiles[t.ID] <- true;
                if (!t.IsEmpty || t.IsBadTerrain) continue;
                if (t.Level <= squadBaseLvl + 0.25) continue;
                if (!this.isClimbableElevationTile(t)) continue;

                // Measure closest brother distance (overall, melee, and ranged) & closest climbable brother elevation.
                local minBroDist = 99;
                local minRangedDist = 99;
                local minBroLvl = 99;
                local bestBroAvg = squadAvgDist;
                local bestBroMin = 99;
                foreach (bm2 in broMetrics)
                {
                    local d = bm2.Tile.getDistanceTo(t);
                    if (d < minBroDist)
                    {
                        minBroDist = d;
                        minBroLvl = bm2.Tile.Level;
                        bestBroAvg = bm2.Metrics.Avg;
                        bestBroMin = bm2.Metrics.Min;
                    }
                    if (bm2.IsProjRanged && d < minRangedDist)
                        minRangedDist = d;
                }
                if (minBroDist > 2) continue;
                if (t.Level <= minBroLvl) continue; // Only count tiles that actually elevate a nearby brother!
                if (minBroDist == 1 && ::Math.abs(t.Level - minBroLvl) > 1) continue;

                local tm = this.enemyDistMetricsAt(t, _enemies);
                local deltaFwd = bestBroAvg - tm.Avg;
                local elevGain = t.Level - squadBaseLvl;

                // Forward high ground: 1-2 hexes toward the enemy, reachable before enemies already sit on it.
                if (deltaFwd > 0.35 && tm.MinMelee >= 3 && tm.Min >= minBroDist + 1)
                {
                    fwdTiles.push(t);
                    fwdTileIDs[t.ID] <- t.Level;
                    ++fwdCount;
                    if (t.Level > fwdMaxLvl) fwdMaxLvl = t.Level;
                    if (tm.Avg < fwdMinAvgDist) fwdMinAvgDist = tm.Avg;
                    local contestW = (tm.Min <= 8) ? 1.30 : 1.05;
                    local stepW = (minBroDist == 1) ? 1.15 : 0.90;
                    fwdScore += elevGain * contestW * stepW;
                }
                // Rear high ground: 1-2 hexes behind our line (farther from enemies AND not closer to any flanker).
                else if (deltaFwd < -0.35 && tm.Min >= bestBroMin)
                {
                    rearTileIDs[t.ID] <- t.Level;
                    ++rearCount;
                    if (minBroDist == 1) ++rearDist1Count;
                    if (t.Level > rearMaxLvl) rearMaxLvl = t.Level;
                    rearDistSum += tm.Avg;
                    local archerBonus = (minRangedDist <= 2) ? 1.35 : 1.0;
                    if (minRangedDist <= 2) ++rearArcherCount;
                    local stepW = (minBroDist == 1) ? 1.15 : 0.90;
                    rearScore += elevGain * archerBonus * stepW;
                }
            }
        }

        // Eligibility for whole-squad rear fallback:
        //   - Full 1-2 tile rear fallback ONLY when enemy is visible (`!heavyFogFb`) and genuinely has NO ranged or weaker ranged than us!
        //   - Never fallback-turtle in even-ranged standoffs or heavy Fog of War where retreating surrenders center map control!
        local totalHostilesFb = _enemies.len();
        try { totalHostilesFb = ::Math.max(totalHostilesFb, ::Tactical.Entities.getHostilesNum()); } catch (e) {}
        local heavyFogFb = (totalHostilesFb >= 8 && _enemies.len() * 100 < totalHostilesFb * 55);
        local hasEternalChamp = false;
        foreach (brC in _brothers)
        {
            if (brC.getSkills().hasSkill("perk.bgp_pale_champion"))
            {
                hasEternalChamp = true;
                break;
            }
        }
        local skelEnemiesFb = 0;
        foreach (efFb in _enemies)
        {
            if (efFb.getFlags().has("skeleton"))
                ++skelEnemiesFb;
        }
        local champSkelNoFb = hasEternalChamp && skelEnemiesFb * 2 >= _enemies.len();
        local canFallbackFull = !heavyFogFb && !champSkelNoFb && !_isCrushing && _enemyMiasmaPriests == 0 && !_lightMeleeVolleyRush
            && (_enemyProjectileRanged <= 0.01 || (_rangedAdvantage && _playerRanged > _enemyProjectileRanged + 1.5));
        local canFallbackStep1 = false;

        local smallBand = _brothers.len() <= 6;
        local hasValidFwd = fwdCount >= (smallBand ? 1 : 2) || (fwdCount >= 1 && fwdMaxLvl >= squadBaseLvl + 1.5);
        // Require a genuine rear ridge (>=2 elevated tiles) OR a rear elevated perch behind an actual projectile archer (never pull a whole melee squad back for 1 stray bump behind Mentor!).
        local hasValidRear = (canFallbackFull && (rearCount >= 2 || (hasProjectileRanged && rearArcherCount >= 1)))
            || canFallbackStep1;

        if (!hasValidFwd && !hasValidRear)
            return nonePlan;

        local chosenMode = "NONE";
        if (hasValidFwd && !hasValidRear)
            chosenMode = "SEIZE_FORWARD";
        else if (!hasValidFwd && hasValidRear)
            chosenMode = "FALLBACK_REAR";
        else
        {
            // Both forward and rear ridges exist: prefer seizing forward high ground to deny it to the enemy
            // unless rear ridge is substantially higher/wider (especially behind our archers).
            if (fwdScore >= rearScore * 0.85 || fwdMaxLvl > rearMaxLvl)
                chosenMode = "SEIZE_FORWARD";
            else
                chosenMode = "FALLBACK_REAR";
        }

        return {
            Mode = chosenMode,
            SquadBaseLvl = squadBaseLvl,
            SquadAvgDist = squadAvgDist,
            FrontAvgDist = frontAvgDist,
            FwdMinAvgDist = fwdMinAvgDist < 99.0 ? fwdMinAvgDist : (frontAvgDist - 1.0),
            TargetLvl = chosenMode == "SEIZE_FORWARD" ? fwdMaxLvl : rearMaxLvl,
            MaxFallbackSteps = canFallbackFull ? 2 : 1,
            RearAnchorDist = rearCount > 0 ? (rearDistSum / rearCount) : (squadAvgDist + 1.5),
            FwdCount = fwdCount,
            RearCount = rearCount,
            FwdTiles = fwdTiles,
            FwdTileIDs = fwdTileIDs,
            RearTileIDs = rearTileIDs
        };
    },

    // Gen 41.2: Summarize our current high-ground frontline anchor (brothers holding elevated ground or claimed R1 FwdTiles).
    function getHighGroundAnchorInfo( _info )
    {
        local res = { HasAnchor = false, AnchorLvl = 0, BaseLvl = 0, FrontAvgDist = 99.0, AnchorTiles = [] };
        if (_info == null || _info.Brothers.len() == 0 || _info.Enemies.len() == 0)
            return res;
        local minBroLvl = 99;
        local maxMeleeLvl = -99;
        foreach (bro in _info.Brothers)
        {
            local bt = bro.getTile();
            if (bt.Level < minBroLvl) minBroLvl = bt.Level;
            if (!this.isRangedRole(bro) && !this.isCasterRole(bro) && bt.Level > maxMeleeLvl)
                maxMeleeLvl = bt.Level;
        }
        res.BaseLvl = minBroLvl < 99 ? minBroLvl : 0;
        local plan = _info.OpeningPlan;
        local refBase = (plan != null && plan.Mode == "SEIZE_FORWARD") ? plan.SquadBaseLvl : res.BaseLvl.tofloat();
        if (maxMeleeLvl > refBase + 0.25)
        {
            res.HasAnchor = true;
            res.AnchorLvl = maxMeleeLvl;
            foreach (bro in _info.Brothers)
            {
                if (this.isRangedRole(bro) || this.isCasterRole(bro)) continue;
                local bt = bro.getTile();
                if (bt.Level > refBase + 0.25)
                {
                    res.AnchorTiles.push(bt);
                    local m = this.enemyDistMetricsAt(bt, _info.Enemies);
                    if (m.Avg < res.FrontAvgDist) res.FrontAvgDist = m.Avg;
                }
            }
        }
        if (plan != null && plan.Mode == "SEIZE_FORWARD" && ::Time.getRound() <= 2 && plan.FwdTiles.len() > 0)
        {
            res.HasAnchor = true;
            if (plan.TargetLvl > res.AnchorLvl) res.AnchorLvl = plan.TargetLvl;
            foreach (ft in plan.FwdTiles)
            {
                res.AnchorTiles.push(ft);
                local m = this.enemyDistMetricsAt(ft, _info.Enemies);
                if (m.Avg < res.FrontAvgDist) res.FrontAvgDist = m.Avg;
            }
        }
        return res;
    },

    // Gen 41.2: Enforce High-Ground Point & Refused-Flank discipline on Rounds 1-2 while HoldLine is active
    // (strictly gated by _info.HoldLine so it NEVER blocks Orc charger brawls, Noble mirrors, or active melee once joined!):
    //   1) Forbid elevated brothers from walking DOWN off high ground to chase unengaged non-lethal enemies while holding line.
    //   2) Forbid flat-ground wing brothers from lunging forward to protrude ahead of/equal to our high-ground anchor
    //      against unengaged enemies (which otherwise pulls enemy aggro off our high ground onto flat ground!).
    function isBadOpeningProtrusionOrDescent( _actor, _destTile, _targetFoe, _info )
    {
        if (_actor == null || _destTile == null || _info == null)
            return false;
        local rnd = ::Time.getRound();
        if (rnd > 2)
            return false;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        // Strict HoldLine gate: guarantees RangedAdvantage && EnemyChargers < 3 && EnemyMiasmaPriests == 0 && !MeleeJoined && !StallBroken && !IsCrushing!
        if (!_info.HoldLine)
            return false;
        if (_info.ActiveEnemies <= 2 || ::Tactical.Entities.isEnemyRetreating() || this.hasBacklineBreach(_info))
            return false;

        local myTile = _actor.getTile();
        if (_destTile.ID == myTile.ID || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return false;

        // Always allow chasing fleeing enemies, executing dying enemies (<= 25 HP), killing enemy casters,
        // or rescuing an adjacent wounded (<= 50% HP) / surrounded (zoc >= 2) ally!
        local foeEngaged = false;
        if (_targetFoe != null && !::MSU.isNull(_targetFoe) && _targetFoe.isAlive() && _targetFoe.isPlacedOnMap())
        {
            if (_targetFoe.getMoraleState() == ::Const.MoraleState.Fleeing || _targetFoe.getHitpoints() <= 25)
                return false;
            local fs = _targetFoe.getSkills();
            if (fs.hasSkill("actives.raise_undead") || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
                || fs.hasSkill("actives.hex") || fs.hasSkill("actives.root"))
                return false;
            local ft = _targetFoe.getTile();
            foeEngaged = ft.getZoneOfControlCountOtherThan(_targetFoe.getAlliedFactions()) > 0;
            for (local d = 0; d < 6; ++d)
            {
                if (!ft.hasNextTile(d)) continue;
                local nt = ft.getNextTile(d);
                if (!nt.IsOccupiedByActor) continue;
                local occ = nt.getEntity();
                if (occ != null && occ.isAlive() && occ.isAlliedWith(_actor) && occ.getID() != _actor.getID())
                {
                    if (occ.getHitpointsPct() <= 0.50 || nt.getZoneOfControlCountOtherThan(occ.getAlliedFactions()) >= 2)
                        return false;
                }
            }
        }

        // Case 1 (Rounds 1-2 HoldLine): Do not step DOWN off high ground we currently hold while enemy walks into us!
        if (_destTile.Level < myTile.Level && !foeEngaged)
        {
            local minEnemyLvl = 99;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                if (myTile.getDistanceTo(ft) <= 6 && ft.Level < minEnemyLvl)
                    minEnemyLvl = ft.Level;
            }
            if (minEnemyLvl < myTile.Level)
                return true;
        }

        // Case 2 (Rounds 1-2 HoldLine): Do not protrude a flat-ground wing brother ahead of / level with our high-ground anchor
        // to engage an unengaged enemy on flat ground, and Gen 63 (#6A) never lunge forward into an isolated solo StrikePlan
        // (`adjAllies == 0` or protruding > 1.25 hexes ahead of our unengaged melee line) to chase a single vanguard scout!
        if (!foeEngaged)
        {
            local anchor = this.getHighGroundAnchorInfo(_info);
            if (anchor.HasAnchor && myTile.Level < anchor.AnchorLvl && _destTile.Level < anchor.AnchorLvl)
            {
                local dm = this.enemyDistMetricsAt(_destTile, _info.Enemies);
                local cm = this.enemyDistMetricsAt(myTile, _info.Enemies);
                if (dm.Avg < cm.Avg - 0.15 && dm.Avg < anchor.FrontAvgDist + 0.75)
                    return true;
            }
            if (_info.EngagedBrothers == 0 && _info.ActiveEnemies >= 4 && _actor.getIdealRange() == 1)
            {
                local adjAlliesDest = 0;
                for (local d0 = 0; d0 < 6; ++d0)
                {
                    if (!_destTile.hasNextTile(d0)) continue;
                    local nt0 = _destTile.getNextTile(d0);
                    if (!nt0.IsOccupiedByActor || ::Math.abs(nt0.Level - _destTile.Level) > 1) continue;
                    local occ0 = nt0.getEntity();
                    if (occ0 != null && occ0.getID() != _actor.getID() && occ0.isAlive() && occ0.isAlliedWith(_actor))
                        ++adjAlliesDest;
                }
                if (adjAlliesDest == 0 && _info.Brothers.len() >= 3)
                    return true;
                local frontMeleeAvg = 99.0;
                foreach (bro in _info.Brothers)
                {
                    if (bro.getID() == _actor.getID() || this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                    local bm = this.enemyDistMetricsAt(bro.getTile(), _info.Enemies);
                    if (bm.Avg < frontMeleeAvg) frontMeleeAvg = bm.Avg;
                }
                local dm2 = this.enemyDistMetricsAt(_destTile, _info.Enemies);
                if (frontMeleeAvg < 90.0 && dm2.Avg < frontMeleeAvg - 1.25)
                    return true;
            }
        }
        return false;
    },

    // Gen 41: Per-brother execution of the Round 1-2 Opening Terrain Plan ("SEIZE_FORWARD" or "FALLBACK_REAR").
    function findOpeningTerrainTile( _behavior, _actor, _info, _canWait )
    {
        if (_info == null || _info.OpeningPlan == null || _info.OpeningPlan.Mode == "NONE")
            return null;
        if (::Time.getRound() > 2 || _info.EngagedBrothers > 0 || _info.StallBroken)
            return null;
        if (_actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        if (_behavior.hasNegativeTileEffect(myTile, _actor))
            return null;

        local plan = _info.OpeningPlan;
        local mode = plan.Mode;
        local isShield = ::BGP.hasShield(_actor);
        local isCaster = this.isCasterRole(_actor);
        local isRanged = this.isRangedRole(_actor);
        local isPolearm = (!isShield && !isCaster && !isRanged && _actor.getIdealRange() >= 2);
        local role = isShield ? "tank" : (isCaster ? "caster" : (isRanged ? "ranged" : "dps"));

        local curMetrics = this.enemyDistMetricsAt(myTile, _info.Enemies);
        if (mode == "SEIZE_FORWARD")
        {
            if (curMetrics.MinMelee <= 2)
                return null;
            if ((isRanged || isCaster) && curMetrics.MinMelee <= 3)
                return null;
            if (!isRanged && !isCaster && this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
                return null;
        }
        else
        {
            // In FALLBACK_REAR, a slow unengaged frontliner (zoc == 0) whose enemies closed to dist 2
            // MUST still be allowed to step 1-2 tiles BACK to rejoin the retreating squad (instead of charging forward alone!).
            if (curMetrics.MinMelee <= 1)
                return null;
            if ((isRanged || isCaster) && curMetrics.MinMelee <= 2)
                return null;
            if (!isRanged && !isCaster && ::Time.getRound() >= 2 && this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
                return null;
        }

        // If already standing on high ground at or above the target elevation, hold it cleanly!
        if (mode == "SEIZE_FORWARD" && myTile.Level >= plan.TargetLvl && myTile.Level > plan.SquadBaseLvl + 0.25)
            return null;
        if (mode == "FALLBACK_REAR" && myTile.Level >= plan.TargetLvl && myTile.Level > plan.SquadBaseLvl + 0.25
            && curMetrics.Avg >= plan.SquadAvgDist + 0.35)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reserveAP = 0;
        local reserveFat = 0;
        if (isShield && (_info.EnemyProjectileRanged >= 3.0 || curMetrics.MinMelee <= 5))
        {
            local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !sw.isHidden() && sw.isUsable())
            {
                reserveAP = sw.getActionPointCost();
                reserveFat = sw.getFatigueCost();
            }
        }
        local maxMoveAP = ::Math.min(ap - reserveAP, isCaster ? 5 : 6);
        // If an archer already has a live shot from myTile, still allow a 1-tile hill climb that keeps enough AP to shoot!
        if (isRanged && maxMoveAP > 3)
        {
            local cheapestShot = 99;
            foreach (s in _actor.getSkills().m.Skills)
            {
                if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
                local sc = s.getActionPointCost();
                if (sc < cheapestShot) cheapestShot = sc;
            }
            if (cheapestShot < 99 && ap - cheapestShot >= 3)
                maxMoveAP = ::Math.min(maxMoveAP, ap - cheapestShot);
        }
        if (maxMoveAP < 2)
            return null;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local maxSteps = (mode == "FALLBACK_REAR") ? plan.MaxFallbackSteps : 2;
        if (maxMoveAP < 4) maxSteps = 1;
        local candidates = this.tilesInRange(myTile, 1, maxSteps);

        // Precompute whether any brother already climbed onto elevated ground (for frontline bridging in SEIZE_FORWARD)
        // and whether an unacted 1-tile frontliner stands near the hill (so 2-tile polearms don't steal front-lip tiles).
        local elevatedAllies = [];
        local unactedFrontliners = [];
        local unactedRearAllyBlocking = false;
        local curAdjElevatedAlly = false;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            local bt = bro.getTile();
            local bd = myTile.getDistanceTo(bt);
            local broRng = this.isRangedRole(bro) || this.isCasterRole(bro);
            if (bt.Level > plan.SquadBaseLvl + 0.25)
            {
                local eaAdj = 0;
                for (local d = 0; d < 6; ++d)
                {
                    if (!bt.hasNextTile(d)) continue;
                    local nt = bt.getNextTile(d);
                    if (nt.IsOccupiedByActor && nt.getEntity().isAlive() && nt.getEntity().isAlliedWith(_actor))
                        ++eaAdj;
                }
                elevatedAllies.push({ Bro = bro, Tile = bt, IsRanged = broRng, AdjAllies = eaAdj });
                if (bd <= 1) curAdjElevatedAlly = true;
            }
            if (!broRng && !bro.isTurnDone() && (::BGP.hasShield(bro) || bro.getIdealRange() <= 1))
                unactedFrontliners.push(bt);
            if (mode == "FALLBACK_REAR" && !bro.isTurnDone() && bd <= 2)
            {
                local bm = this.enemyDistMetricsAt(bt, _info.Enemies);
                if (bm.Avg > curMetrics.Avg + 0.35)
                    unactedRearAllyBlocking = true;
            }
        }

        // Check if any enemy polearm is within 3 tiles (to prevent unshielded melee stepping into R1-R2 polearm range).
        local hasEnemyPolearmNear = false;
        foreach (foe in _info.Enemies)
        {
            if (this.isDangerousMeleeEnemy(foe) && foe.getIdealRange() >= 2 && myTile.getDistanceTo(foe.getTile()) <= 5)
            {
                hasEnemyPolearmNear = true;
                break;
            }
        }

        local bestTile = null;
        local bestScore = 0.0;
        local bestClimbs = false;
        local broCount = _info.Brothers.len();

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;

            local dm = this.enemyDistMetricsAt(dest, _info.Enemies);
            local deltaFwd = curMetrics.Avg - dm.Avg;
            local climbs = dest.Level > myTile.Level;

            // Count ALL allied brothers nearby (works for tiny 3-bro early-game bands as well as 20-bro armies!).
            local nearAny2 = 0;
            local nearAny3 = 0;
            local adjAllies = 0;
            local adjElevated = 0;
            local adjIsolatedElevated = 0;
            local adjElevatedBackliner = 0;
            local openExits = 0;
            for (local d = 0; d < 6; ++d)
            {
                if (!dest.hasNextTile(d)) continue;
                local nt = dest.getNextTile(d);
                if (nt.IsEmpty && ::Math.abs(nt.Level - dest.Level) <= 1) ++openExits;
                if (nt.IsOccupiedByActor && ::Math.abs(nt.Level - dest.Level) <= 1)
                {
                    local occ = nt.getEntity();
                    if (occ.getID() != _actor.getID() && occ.isAlive() && occ.isAlliedWith(_actor))
                        ++adjAllies;
                }
            }
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() == _actor.getID()) continue;
                local bd = dest.getDistanceTo(bro.getTile());
                if (bd <= 2) ++nearAny2;
                if (bd <= 3) ++nearAny3;
            }
            foreach (ea in elevatedAllies)
            {
                local ed = dest.getDistanceTo(ea.Tile);
                if (ed <= 1)
                {
                    ++adjElevated;
                    if (ea.AdjAllies == 0) ++adjIsolatedElevated;
                    if (ea.IsRanged) ++adjElevatedBackliner;
                }
            }
            if ((isRanged || isCaster) && openExits == 0) continue;

            if (mode == "SEIZE_FORWARD")
            {
                // Safety: never walk into enemy melee strike range or uphill traps during opening ridge grab.
                if (isRanged || isCaster)
                {
                    if (!climbs) continue;
                    if (dm.MinMelee < 5) continue;
                    if (dm.Avg < plan.FrontAvgDist - 0.10) continue; // Archers/Mentor never step AHEAD of our melee line!
                }
                else if (isShield)
                {
                    if (dm.MinMelee < 3) continue;
                }
                else
                {
                    local minSafeD = (climbs && dest.Level > dm.NearestLvl && !hasEnemyPolearmNear) ? 3 : 4;
                    if (dm.MinMelee < minSafeD) continue;
                    if (isPolearm && dm.Avg < plan.FrontAvgDist - 0.15)
                    {
                        // Yield front-lip hill tiles to any unacted 1-tile frontliner within 2 tiles of dest so Row-2 polearms stay behind Row 1!
                        local frontClaim = false;
                        foreach (ft in unactedFrontliners)
                            if (ft.getDistanceTo(dest) <= 2) { frontClaim = true; break; }
                        if (frontClaim) continue;
                    }
                }
                local upTrap = this.isUphillMeleeTrap(dest, _actor, _info);
                if (upTrap.IsTrap || upTrap.PolearmTrap) continue;

                // Must either directly climb onto high ground OR (sturdy melee only) bridge up 1 tile to support an ISOLATED elevated climber!
                local isBridge = (!isRanged && !isCaster && !climbs && !curAdjElevatedAlly
                    && (isShield || !this.isFragileMelee(_actor))
                    && dest.Level >= myTile.Level && deltaFwd > 0.35 && adjIsolatedElevated >= 1 && plan.FwdCount >= 2);
                if (!climbs && !isBridge) continue;
                if (climbs && deltaFwd < -0.50 && !isRanged && !isCaster) continue; // Don't retreat when plan is SEIZE_FORWARD.
                if (broCount > 2 && nearAny2 == 0) continue;

                if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxSteps || cost.ActionPointsRequired > maxMoveAP)
                    continue;
                if (isShield && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                    continue;

                local sc = 0.0;
                if (climbs)
                {
                    sc = (dest.Level - myTile.Level) * 34.0
                        + ((dest.ID in plan.FwdTileIDs) ? 16.0 : 4.0)
                        + ::Math.min(2, adjAllies) * 7.0
                        + ::Math.min(2, adjElevated) * 6.0
                        + (deltaFwd > 0.35 ? 8.0 : 0.0)
                        + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role) * 0.45
                        - cost.ActionPointsRequired * 0.8;
                }
                else
                {
                    // Cohesion bridge: step up 1 tile to anchor flank beside an ally who climbed onto the ridge.
                    sc = 14.0 + ::Math.min(2, adjElevated) * 10.0 + ::Math.min(2, adjAllies) * 6.0
                        + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role) * 0.35
                        - cost.ActionPointsRequired * 1.0;
                }
                if (sc > bestScore) { bestScore = sc; bestTile = dest; bestClimbs = climbs; }
            }
            else if (mode == "FALLBACK_REAR")
            {
                // Never step DOWN off high ground or step toward the enemy during rear fallback.
                if (dest.Level < myTile.Level) continue;
                if (deltaFwd > -0.30 && !climbs) continue;
                if (dm.Min < curMetrics.Min) continue; // Never back up into a flanker!
                // Cap retreat depth to 1-2 tiles behind initial squad line so company never runs to map edge.
                if (dm.Avg > plan.SquadAvgDist + plan.MaxFallbackSteps + 0.85 && !climbs) continue;
                if (broCount > 2 && ((isRanged || isCaster) ? (nearAny3 == 0) : (nearAny2 == 0))) continue;

                if (isRanged || isCaster)
                {
                    // Archers/Casters strongly prioritize climbing onto the rear ridge (or shifting 1 step back with the squad).
                    if (!climbs && myTile.Level > plan.SquadBaseLvl + 0.25) continue;
                }
                else
                {
                    // Melee/Shields step back onto the rear high ground OR onto the cohesive front lip screening elevated archers!
                    if (curMetrics.Avg >= plan.RearAnchorDist - 0.15 && !climbs) continue;
                }

                if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxSteps || cost.ActionPointsRequired > maxMoveAP)
                    continue;
                if (isShield && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                    continue;

                local sc = 0.0;
                if (climbs)
                {
                    sc = (dest.Level - myTile.Level) * 36.0
                        + ((dest.ID in plan.RearTileIDs) ? 14.0 : 6.0)
                        + ::Math.min(2, adjAllies) * 6.0
                        + ::Math.min(2, adjElevated) * 6.0
                        + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role) * 0.45
                        - cost.ActionPointsRequired * 0.7;
                    if (isRanged || isCaster)
                        sc += 12.0 + ::Math.min(2, openExits) * 2.5;
                    else
                        sc += ::Math.min(2, adjElevatedBackliner) * 8.0;
                }
                else
                {
                    // Cohesive line shift back to match rear ridge (keeps frontliners screening elevated archers instead of stranded downhill!).
                    local backDist = dm.Avg - curMetrics.Avg;
                    sc = 14.0 + ::Math.minf(2.0, backDist) * 7.0
                        + ::Math.min(2, adjElevatedBackliner) * 12.0
                        + ::Math.min(2, adjElevated) * 8.0
                        + ::Math.min(2, adjAllies) * 6.5
                        + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role) * 0.35
                        - cost.ActionPointsRequired * 0.9;
                }
                if (sc > bestScore) { bestScore = sc; bestTile = dest; bestClimbs = climbs; }
            }
        }

        if (bestTile != null)
            return { Tile = bestTile, WaitForRear = false, Climbs = bestClimbs, Score = bestClimbs ? 680.0 : 590.0 };

        // Gen 41.2: Refused-Flank Wing Tuck during SEIZE_FORWARD (strictly when HoldLine is active — no enemy ranged superiority or Orc charger rush!):
        // If this brother is a flat-ground front-row wing brother NOT directly adjacent to the forward high-ground shoulder
        // (or protruding as close to the enemy as the hill), tuck 1 tile back/inward behind our high-ground point so enemies
        // funnel straight uphill into our high-ground brothers instead of swarming an exposed flat wing!
        if (mode == "SEIZE_FORWARD" && ::Time.getRound() == 1
            && _info.HoldLine
            && !isRanged && !isCaster && !isPolearm
            && myTile.Level <= plan.SquadBaseLvl + 0.25
            && curMetrics.Avg <= plan.FrontAvgDist + 0.55)
        {
            local minDistToHill = 99;
            foreach (ht in plan.FwdTiles)
            {
                local hd = myTile.getDistanceTo(ht);
                if (hd < minDistToHill) minDistToHill = hd;
            }
            if (minDistToHill >= 2 || curMetrics.Avg <= plan.FwdMinAvgDist + 0.45)
            {
                local tuckCands = this.tilesInRange(myTile, 1, 1);
                local bestTuck = null;
                local bestTuckScore = 0.0;
                foreach (dest in tuckCands)
                {
                    if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
                    if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
                    if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
                    if (dest.Level < myTile.Level) continue;
                    local dm = this.enemyDistMetricsAt(dest, _info.Enemies);
                    if (dm.Avg <= curMetrics.Avg + 0.35 || dm.Min < curMetrics.Min) continue;
                    if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                    local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
                    if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles != 1 || cost.ActionPointsRequired > maxMoveAP)
                        continue;
                    if (isShield && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                        continue;

                    local adjA = 0;
                    for (local d = 0; d < 6; ++d)
                    {
                        if (!dest.hasNextTile(d)) continue;
                        local nt = dest.getNextTile(d);
                        if (nt.IsOccupiedByActor && ::Math.abs(nt.Level - dest.Level) <= 1)
                        {
                            local occ = nt.getEntity();
                            if (occ.getID() != _actor.getID() && occ.isAlive() && occ.isAlliedWith(_actor))
                                ++adjA;
                        }
                    }
                    if (broCount > 2 && adjA == 0) continue;
                    local destDistToHill = 99;
                    foreach (ht in plan.FwdTiles)
                    {
                        local hd = dest.getDistanceTo(ht);
                        if (hd < destDistToHill) destDistToHill = hd;
                    }
                    local inwardGain = (minDistToHill < 99 && destDistToHill < 99) ? (minDistToHill - destDistToHill) : 0;
                    local sc = 12.0 + (dm.Avg - curMetrics.Avg) * 6.0
                        + inwardGain * 14.0
                        + ::Math.min(3, adjA) * 8.0
                        + (dest.Level - myTile.Level) * 20.0
                        - cost.ActionPointsRequired * 0.8;
                    if (sc > bestTuckScore) { bestTuckScore = sc; bestTuck = dest; }
                }
                if (bestTuck != null)
                    return { Tile = bestTuck, WaitForRear = false, Climbs = false, Score = 585.0 };
            }
        }

        // In FALLBACK_REAR, if a fast Row-1 melee bro is temporarily blocked by an unacted Row-2 ally behind them,
        // wait in Phase 1 so Row 2 vacates onto the rear hill first, then step back cleanly in Phase 2!
        if (mode == "FALLBACK_REAR" && !isRanged && !isCaster && _canWait && ap >= 4
            && unactedRearAllyBlocking && myTile.Level <= plan.SquadBaseLvl + 0.25)
        {
            return { Tile = null, WaitForRear = true, Climbs = false, Score = 565.0 };
        }
        return null;
    },

    // Gen 43: Round-1 Phase-1 Ranged-Bait Doctrine.
    // When enemies won't proactively charge us (EnemyChargers < 3, EngagedBrothers == 0) AND enemy ranged firepower
    // significantly exceeds ours (EnemyProjectileRanged >= 4.0 && EnemyProjectileRanged > PlayerRanged + 2.0),
    // unshielded melee wait in Phase 1 (shieldbearers first step ~2 tiles forward then wait) so enemy shooters spend
    // their Round-1 shots at max distance / onto shields before our melee charges together in Phase 2.
    function isRangedBaitPhase1Active( _info, _actor )
    {
        if (_info == null || _actor == null || ::Time.getRound() != 1)
            return false;
        if (_info.HoldLine || _info.IsCrushing || _info.EngagedBrothers > 0 || _info.StallBroken)
            return false;
        if (_info.EnemyMiasmaPriests > 0 || _info.EnemyChargers >= 3)
            return false;
        if (_info.EnemyProjectileRanged < 4.0 || _info.EnemyProjectileRanged <= _info.PlayerProjectileRanged + 2.0)
            return false;
        if (_actor.getActionPoints() < 4 || !::Tactical.TurnSequenceBar.canEntityWait(_actor))
            return false;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return false;
        if (this.nearestDangerousMeleeDistAt(myTile, _info.Enemies) <= 3)
            return false;
        if (this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
            return false;
        local tb = this.inspectTurnBar(_actor, _info);
        return tb.Phase1Shooters > 0;
    },

    // Controlled ~2-tile forward bait step for Shieldbearers in Round 1 Phase 1 (spending <= 4 AP, keeping >= 4 AP
    // so after Waiting in Phase 1 they still advance 2 more tiles in Phase 2 with the full-speed melee wave).
    function findRangedBaitStepTile( _behavior, _actor, _info )
    {
        if (!::BGP.hasShield(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        local ap = _actor.getActionPoints();
        local maxMoveAP = ::Math.min(4, ap - 4);
        if (maxMoveAP < 2)
            return null;
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local curMetrics = this.enemyDistMetricsAt(myTile, _info.Enemies);
        if (curMetrics.MinMelee <= 4)
            return null;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, 2);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || dest.IsBadTerrain) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (dest.Level < myTile.Level) continue;
            local dm = this.enemyDistMetricsAt(dest, _info.Enemies);
            if (dm.MinMelee <= 2) continue;
            if (dm.Avg >= curMetrics.Avg - 0.35 && dest.Level <= myTile.Level) continue;
            local uphill = this.isUphillMeleeTrap(dest, _actor, _info);
            if (uphill.IsTrap || uphill.PolearmTrap) continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > 2 || cost.ActionPointsRequired > maxMoveAP)
                continue;

            local exp = this.evaluateTileExposure(_actor, dest, _info);
            local fwdGain = curMetrics.Avg - dm.Avg;
            local sc = fwdGain * 14.0
                + (cost.Tiles == 2 ? 8.0 : 2.0)
                + (dest.Level - myTile.Level) * 24.0
                + ::Math.min(2, exp.AdjShieldAllies) * 7.0
                + ::Math.min(3, exp.NearAllies2) * 3.0
                + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, "tank") * 0.45
                - cost.ActionPointsRequired * 0.4;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    // Proactive terrain repositioning when holding/waiting (climb high ground within 1-2 tiles, leave Swamp/bad terrain,
    // or anchor beside chokepoints/shieldbearers instead of sitting idle on poor ground).
    // Gen 44 + Gen 63 (#11): Check whether a ranged actor currently has ANY worthwhile (>= 20% hit, non-ghost) usable & affordable shot from their current tile,
    // so 5%-hitchance Geists/Banshees or heavily obstructed Shieldwall skeletons never trap archers/crossbows in place!
    function hasRangedShotAvailable( _actor, _enemies )
    {
        if (_actor == null || _enemies == null || _enemies.len() == 0)
            return false;
        local myTile = _actor.getTile();
        foreach (s in _actor.getSkills().m.Skills)
        {
            if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
            local minR = s.getMinRange();
            local maxR = s.getMaxRange();
            foreach (foe in _enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                if (foe.getFlags().has("ghost") || foe.ClassName == "ghost" || foe.ClassName == "rf_banshee") continue;
                local ft = foe.getTile();
                local d = myTile.getDistanceTo(ft);
                if (d < minR || d > maxR || !s.isUsableOn(ft, myTile)) continue;
                return true;
            }
        }
        return false;
    },

    // Gen 44: Universal safe melee approach / flank-unblock fallback (score 18: strictly below all attacks/Waits/EngageMelee,
    // strictly above Idle(1)) so melee units whose EngageMelee target was vetoed or who got traffic-jammed behind allies
    // step 1-2 safe tiles forward or around the flank instead of freezing at 9/9 AP Idle(1)!
    function findSafeApproachFallbackTile( _behavior, _actor, _info )
    {
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap < 4 || availFat < 6)
            return null;
        local atk = this.cheapestMeleeSkill(_actor, true);
        if (atk != null && atk.isAffordable() && this.hasAdjacentTarget(_actor, atk, _info.Enemies))
            return null;

        local isShield = ::BGP.hasShield(_actor);
        local isReach2 = (!isShield && _actor.getIdealRange() >= 2);
        local swAP = 0;
        if (isShield)
        {
            local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !sw.isHidden() && sw.isUsable())
                swAP = sw.getActionPointCost();
        }

        // Compute current distance to nearest live enemy AND nearest enemy that still has an open adjacent melee slot (flank anchor).
        local curMinDist = 99;
        local curOpenDist = 99;
        local openEnemyTiles = [];
        local liveEnemyTiles = [];
        foreach (foe in _info.Enemies)
        {
            if (_info.ActiveEnemies > 0 && foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            liveEnemyTiles.push(ft);
            local d = myTile.getDistanceTo(ft);
            if (d < curMinDist) curMinDist = d;
            local hasOpen = false;
            for (local dir = 0; dir < 6; ++dir)
            {
                if (!ft.hasNextTile(dir)) continue;
                local nt = ft.getNextTile(dir);
                if (nt.IsEmpty && ::Math.abs(nt.Level - ft.Level) <= 1)
                {
                    hasOpen = true;
                    break;
                }
            }
            if (hasOpen)
            {
                openEnemyTiles.push(ft);
                if (d < curOpenDist) curOpenDist = d;
            }
        }
        if (liveEnemyTiles.len() == 0)
            return null;

        local maxMoveAP = ::Math.min(ap, 6);
        local maxSteps = maxMoveAP >= 4 ? 2 : 1;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxSteps);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            local dZoc = dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
            if (isReach2 && dZoc > 0) continue;

            local newMinDist = 99;
            foreach (ft in liveEnemyTiles)
            {
                local d = dest.getDistanceTo(ft);
                if (d < newMinDist) newMinDist = d;
            }
            local newOpenDist = 99;
            foreach (ft in openEnemyTiles)
            {
                local d = dest.getDistanceTo(ft);
                if (d < newOpenDist) newOpenDist = d;
            }
            local closerMain = (newMinDist < curMinDist);
            local closerFlank = (openEnemyTiles.len() > 0 && newOpenDist < curOpenDist && newMinDist <= curMinDist + 1);
            if (!closerMain && !closerFlank) continue;

            if (this.isBadOpeningProtrusionOrDescent(_actor, dest, null, _info)) continue;
            local uphill = this.isUphillMeleeTrap(dest, _actor, _info);
            if (uphill.IsTrap || (uphill.PolearmTrap && (isShield || dZoc > 0))) continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxSteps || cost.ActionPointsRequired > maxMoveAP)
                continue;

            local apLeft = ap - cost.ActionPointsRequired;
            local exp = this.evaluateTileExposure(_actor, dest, _info);
            if (!isShield)
            {
                // Gen 45: safe_approach is a staging/flank-unblock fallback — NEVER walk unshielded melee into ZoC on R1-R2
                // or into 2+ enemy ZoC on any round (prevents R1 2H Mace suicide dives into dZoc=2)!
                if (::Time.getRound() <= 2 && dZoc > 0) continue;
                if (dZoc >= 2) continue;
                local effAP = null;
                if (atk != null)
                    effAP = this.previewSkillCostsAfterMove(_actor, atk, cost).AP;
                if (this.isSuicidalDiveV2(_actor, dest, _info, apLeft, effAP)) continue;
                if (this.isGivingMeleeFirstStrike(_actor, dest, _info, apLeft, effAP)) continue;
                if (dZoc == 1)
                {
                    local apprAggro = this.estimateTileAggroRisk(_actor, dest, _info, -1);
                    if (apprAggro.ExpectedDmg >= _actor.getHitpoints() * 0.45) continue;
                }
            }
            else
            {
                if (::Time.getRound() <= 2 && dZoc >= 2) continue;
                if (::Time.getRound() <= 2 && dZoc == 1 && apLeft < swAP) continue;
                if (exp.AdjEnemies >= 3 && (exp.AdjAllies == 0 || apLeft < swAP)) continue;
                if (exp.AdjEnemies >= 2 && exp.AdjAllies == 0 && exp.NearAllies2 == 0) continue;
            }
            // Gen 46: Never block a non-ZoC (dZoc == 0) flanker/Champion from walking across open ground to rejoin the fight!
            if (dZoc > 0 && exp.AdjAllies == 0 && exp.NearAllies2 == 0 && _info.Brothers.len() >= 3) continue;

            local sc = 10.0;
            if (closerMain) sc += (curMinDist - newMinDist) * 12.0;
            if (closerFlank) sc += (curOpenDist - newOpenDist) * 14.0;
            if (dZoc == 0) sc += 6.0;
            else if (dZoc == 1 && (isShield || (atk != null && apLeft >= atk.getActionPointCost()))) sc += 10.0;
            else sc -= dZoc * 8.0;
            sc += ::Math.min(2, exp.AdjAllies) * 5.0 + ::Math.min(2, exp.AdjShieldAllies) * 4.0
                + (dest.Level - myTile.Level) * 8.0
                - (dest.IsBadTerrain ? 10.0 : 0.0)
                - cost.ActionPointsRequired * 0.6;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    function findTacticalTerrainTile( _behavior, _actor, _info )
    {
        if (_actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local isShield = ::BGP.hasShield(_actor);
        local isCaster = this.isCasterRole(_actor);
        local isRanged = this.isRangedRole(_actor);
        local role = isShield ? "tank" : (isCaster ? "caster" : (isRanged ? "ranged" : "dps"));
        local curDist = this.nearestDangerousMeleeDist(_actor, _info.Enemies);
        local maxCheckDist = ::Time.getRound() <= 2 ? 14 : 8;
        if (curDist > maxCheckDist || curDist <= 1)
            return null;
        if (isCaster && curDist <= 3)
            return null; // Backline kite handles close threats for Mentor.
        // Gen 40: Never waste a turn climbing a minor bump via terrain_anchor during CRUSHING blitzes or when a same-turn melee strike is available!
        if (_info.IsCrushing)
            return null;
        if (!isCaster && !isRanged && this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reserveAP = 0;
        if (isShield && (_info.EnemyProjectileRanged >= 3.0 || curDist <= 5))
        {
            local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !sw.isHidden() && sw.isUsable())
                reserveAP = sw.getActionPointCost();
        }
        else if (isCaster)
        {
            reserveAP = 4; // Keep enough AP for Mentor summon/weaken/raise after stepping onto high ground.
        }
        else if (isRanged)
        {
            // Gen 44: Keep enough AP to actually shoot after stepping onto high ground instead of ping-ponging at 2 AP Idle!
            local cheapestShot = 99;
            foreach (s in _actor.getSkills().m.Skills)
            {
                if (!s.isAttack() || !s.isRanged() || s.isHidden() || !s.isUsable() || !s.isAffordable()) continue;
                local sc = s.getActionPointCost();
                if (sc < cheapestShot) cheapestShot = sc;
            }
            if (cheapestShot < 99 && (this.hasRangedShotAvailable(_actor, _info.Enemies) || curDist <= 9))
                reserveAP = cheapestShot;
        }
        local maxMoveAP = ::Math.min(ap - reserveAP, isCaster ? 3 : (isRanged ? 4 : 6));
        if (maxMoveAP < 2)
            return null;

        local curScore = this.scoreTerrainAdvantage(_actor, myTile, null, _info.Enemies, role);
        local maxNearbyEnemyLvl = -99;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            if (myTile.getDistanceTo(ft) <= 6 && ft.Level > maxNearbyEnemyLvl)
                maxNearbyEnemyLvl = ft.Level;
        }
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local maxRange = (!isCaster && maxMoveAP >= 4) ? 2 : 1;
        local candidates = this.tilesInRange(myTile, 1, maxRange);
        local bestTile = null;
        local bestGain = 10.0; // Require clear meaningful terrain improvement (e.g. +1 elevation or leaving bad terrain).
        local bestHighPriority = false;
        local broCount = _info.Brothers.len();

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID || _behavior.hasNegativeTileEffect(dest, _actor)) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            local newDist = this.nearestDangerousMeleeDistAt(dest, _info.Enemies);
            // Never step closer into enemy range while repositioning as a fragile, ranged, or caster bro.
            if (isCaster && newDist < 4) continue;
            if ((isRanged || !isShield) && newDist <= 2) continue;
            if (!isShield && newDist < curDist && curDist <= 4) continue;
            // Don't retreat farther away from the fight just to climb an even higher ridge once we already hold high ground above enemies.
            if (!isCaster && !isRanged && maxNearbyEnemyLvl > -99 && myTile.Level >= maxNearbyEnemyLvl + 1 && newDist > curDist) continue;
            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > maxMoveAP) continue;

            local exp = this.evaluateTileExposure(_actor, dest, _info);
            local nearAny2 = exp.NearAllies2;
            if (nearAny2 == 0 && broCount > 1)
            {
                foreach (bro in _info.Brothers)
                {
                    if (bro.getID() != _actor.getID() && dest.getDistanceTo(bro.getTile()) <= 2)
                        ++nearAny2;
                }
            }
            if (broCount > 2 && nearAny2 == 0) continue; // Stay connected to the company line!
            if (isCaster && broCount >= 4 && nearAny2 < 2) continue;
            local highPriority = (dest.Level > myTile.Level) || (myTile.IsBadTerrain && !dest.IsBadTerrain);
            if (isCaster && !highPriority) continue;
            local destScore = this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, role);
            local gain = destScore - curScore + ::Math.min(2, exp.AdjAllies) * 2.5 - cost.ActionPointsRequired * 0.8;
            if (gain > bestGain)
            {
                bestGain = gain;
                bestTile = dest;
                bestHighPriority = highPriority;
            }
        }
        if (bestTile == null)
            return null;
        return { Tile = bestTile, HighPriority = bestHighPriority, Gain = bestGain };
    },

    // Evaluate immediate and next-turn surround exposure at a candidate tile (including 2-tile polearms like Noble Halberdiers / Ancient Polearms).
    function evaluateTileExposure( _actor, _tile, _info )
    {
        local adjEnemies = 0;
        local adjElites = 0;
        local threatDist2 = 0;
        local polearms2 = 0;
        local adjAllies = 0;
        local adjShieldAllies = 0;
        local nearAllies2 = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!_tile.hasNextTile(d)) continue;
            local adj = _tile.getNextTile(d);
            if (!adj.IsOccupiedByActor || ::Math.abs(adj.Level - _tile.Level) > 1) continue;
            local occ = adj.getEntity();
            if (occ.getID() == _actor.getID() || !occ.isAlive()) continue;
            if (occ.isAlliedWith(_actor))
            {
                ++adjAllies;
                if (::BGP.hasShield(occ) || occ.getFaction() == ::Const.Faction.PlayerAnimals)
                    ++adjShieldAllies;
            }
            else if (this.isDangerousMeleeEnemy(occ))
            {
                ++adjEnemies;
                if (this.enemyEliteScore(occ, _info) >= 1.5)
                    ++adjElites;
            }
        }
        foreach (foe in _info.Enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe)) continue;
            local ft = foe.getTile();
            if (_tile.getDistanceTo(ft) == 2)
            {
                if (foe.getIdealRange() >= 2 && ::Math.abs(ft.Level - _tile.Level) <= 1)
                    ++polearms2;
                else if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                    ++threatDist2;
            }
        }
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            local d = _tile.getDistanceTo(bro.getTile());
            if (d <= 2 && !this.isCasterRole(bro) && !this.isRangedRole(bro))
                ++nearAllies2;
        }
        return {
            AdjEnemies = adjEnemies,
            AdjElites = adjElites,
            ThreatDist2 = threatDist2,
            Polearms2 = polearms2,
            PotentialSurround = adjEnemies + ::Math.min(3, threatDist2 + polearms2),
            AdjAllies = adjAllies,
            AdjShieldAllies = adjShieldAllies,
            NearAllies2 = nearAllies2
        };
    },

    // Gen 62 (`mentor_pre_summon_step`): R1-R2 safe 1-tile Mentor step toward the Frontline Threat Hotspot BEFORE summoning
    // when forward summon hexes are blocked (`!fwdEmpty && curHd >= 4`) OR on hilly maps (`isHillyMap && EnemyChargers < 2 && curHd >= 6`),
    // strictly preserving full cast AP (`ap - stepAP >= reqCastAP`) and >= 4-tile melee safety!
    function findMentorPreSummonStepTile( _behavior, _actor, _info )
    {
        if (_actor == null || _info == null || ::Time.getRound() > 2 || _actor.getHitpointsPct() < 0.80)
            return null;
        if (!("PaleSovereign" in ::getroottable()) || !::PaleSovereign.isChief(_actor))
            return null;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;

        local unlSk = _actor.getSkills().getSkillByID("actives.unleash_companion");
        local pet = ::PaleSovereign.mainPet();
        local needUnl = unlSk != null && !unlSk.isHidden() && unlSk.isUsable() && unlSk.isAffordable()
            && pet != null && ::Autopilot.conf("paleAutoChampion") && !::PaleSovereign.isDeployed(pet);
        local totalFree = 0;
        foreach (sid in ["actives.pale_summon_skeleton", "actives.pale_summon_zombie"])
        {
            local sk = _actor.getSkills().getSkillByID(sid);
            if (sk != null && !sk.isHidden())
            {
                try { totalFree += ::Math.max(0, sk.getFreeUses() - sk.m.FreeUsed); } catch (e) {}
            }
        }
        local hasFreeSum = totalFree > 1;
        local rnd = ::Time.getRound();
        if (!needUnl && !(hasFreeSum && rnd <= 2))
            return null;

        local reqCastAP = (needUnl ? unlSk.getActionPointCost() : 0)
            + ((hasFreeSum && rnd == 1) ? 4 : (rnd == 2 ? 6 : 4));
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap - 2 < reqCastAP || availFat < 28)
            return null;

        local enemyTiles = [];
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() != ::Const.MoraleState.Fleeing)
                enemyTiles.push(foe.getTile());
        }
        if (enemyTiles.len() == 0)
            return null;

        local hot = this.computeFrontlineThreatHotspot(myTile, enemyTiles, _info.Brothers);
        if (hot == null || hot.Tile == null)
            return null;
        local curHd = myTile.getDistanceTo(hot.Tile);
        local fwdEmpty = false;
        for (local d0 = 0; d0 < 6; ++d0)
        {
            if (!myTile.hasNextTile(d0)) continue;
            local nt0 = myTile.getNextTile(d0);
            if (nt0.IsEmpty && ::Math.abs(nt0.Level - myTile.Level) <= 1 && nt0.getDistanceTo(hot.Tile) < curHd)
            {
                fwdEmpty = true;
                break;
            }
        }

        local barTag = "" + ::Tactical.TurnSequenceBar;
        if (!("BGP_MapBarTag" in this) || this.BGP_MapBarTag != barTag)
        {
            this.BGP_MapBarTag <- barTag;
            local hilly = false;
            local mapSz = ::Tactical.getMapSize();
            for (local mx = 0; mx < mapSz.X && !hilly; ++mx)
            {
                for (local my = 0; my < mapSz.Y; ++my)
                {
                    local mt = ::Tactical.getTileSquare(mx, my);
                    if (mt != null && mt.Level >= 2) { hilly = true; break; }
                }
            }
            this.BGP_IsHillyMap <- hilly;
        }
        local isHillyMap = this.BGP_IsHillyMap;
        local hasOrcChargers = _info.EnemyChargers >= 2;
        if (!((!fwdEmpty && curHd >= 4) || (isHillyMap && !hasOrcChargers && curHd >= 6)))
            return null;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local bestTile = null;
        local bestScore = -999.0;
        local reqEmptyAdj = needUnl ? 2 : 1;

        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local nb = myTile.getNextTile(d);
            if (!nb.IsEmpty || ::Math.abs(nb.Level - myTile.Level) > 1) continue;
            if (_behavior.hasNegativeTileEffect(nb, _actor)) continue;
            if (nb.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            local nbHd = nb.getDistanceTo(hot.Tile);
            if (nbHd >= curHd) continue;
            local nbMeleeDist = 99;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.isArmedWithRangedWeapon()) continue;
                local fd = nb.getDistanceTo(foe.getTile());
                if (fd < nbMeleeDist) nbMeleeDist = fd;
            }
            if (nbMeleeDist < 4) continue;
            local emptyAdj = 0;
            for (local d2 = 0; d2 < 6; ++d2)
            {
                if (!nb.hasNextTile(d2)) continue;
                local nb2 = nb.getNextTile(d2);
                if (nb2.IsEmpty) ++emptyAdj;
            }
            if (emptyAdj < reqEmptyAdj) continue;
            if (!navigator.findPath(myTile, nb, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, 2, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != nb.ID || cost.Tiles != 1) continue;
            if (cost.ActionPointsRequired > 2 || ap - cost.ActionPointsRequired < reqCastAP) continue;

            local sc = (curHd - nbHd) * 10.0 + emptyAdj * 2.0 + nb.Level * 2.0;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = nb;
            }
        }
        return bestTile;
    },

    function findShieldInterceptTile( _behavior, _actor, _info )
    {
        local myTile = _actor.getTile();
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        // Gen 42: High-HP offensive shield bruisers (e.g. 8-AP Orc Warriors) with no fragile backline to screen
        // should NOT crawl 2 tiles/turn reserving 4 AP for 0-ZoC Shieldwall when enemies are >= 4 tiles away!
        local hasFragileBackline = false;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            if (this.isCasterRole(bro) || this.isRangedRole(bro)) { hasFragileBackline = true; break; }
        }
        if (_actor.getHitpointsMax() >= 150 && !hasFragileBackline && this.nearestDangerousMeleeDist(_actor, _info.Enemies) >= 4)
            return null;
        local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
        local reserveAP = (sw != null && !sw.isHidden() && sw.isUsable()) ? sw.getActionPointCost() : 0;
        local reserveFat = (sw != null && !sw.isHidden() && sw.isUsable()) ? sw.getFatigueCost() : 0;
        local moveAPBudget = ap - reserveAP;
        if (moveAPBudget < 2)
            return null;

        // Limit vanguard step radius to at most 2 tiles so shieldbearers never dive solo out of formation.
        local maxSteps = ::Math.min(2, ::Math.max(1, (moveAPBudget / 2).tointeger()));
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);

        // Identify fragile allies & Mentor we want to screen.
        local squishies = [];
        local chiefTile = null;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            if (this.isCasterRole(bro)) chiefTile = bro.getTile();
            if (!::BGP.hasShield(bro) || this.isRangedRole(bro) || this.isCasterRole(bro))
                squishies.push(bro.getTile());
        }

        local seen = {};
        local bestTile = null;
        local bestScore = 0.0;
        local bestUrgent = false;
        local largeBattle = _info.Enemies.len() >= 12;

        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing)
                continue;
            local ft = foe.getTile();
            local foeElite = this.enemyEliteScore(foe, _info);
            local foeNearChief = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 3);
            local foeBreachChief = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 2 && this.isDangerousMeleeEnemy(foe));
            // Always preserve Shieldwall AP/Fat in large battles except for emergency Mentor peels;
            // allow early low-tier single-elite intercepts (<10 enemies) to pin Marauders in snow.
            local isCrushMove = (_info != null && ("IsCrushing" in _info) && _info.IsCrushing && _actor.getHitpointsPct() >= 0.50);
            local allowFullMove = (isCrushMove || foeNearChief || (!largeBattle && foeElite >= 1.5)) && _actor.getHitpointsPct() >= (foeBreachChief ? 0.45 : (isCrushMove ? 0.50 : 0.65));
            local effAP = allowFullMove ? ::Math.max(moveAPBudget, ::Math.min(ap, (foeBreachChief || isCrushMove) ? 7 : 6)) : moveAPBudget;
            local maxTileCap = (foeBreachChief || isCrushMove) ? 3 : 2;
            local effSteps = ::Math.min(maxTileCap, ::Math.max(maxSteps, (effAP / 2).tointeger()));
            if (myTile.getDistanceTo(ft) > effSteps + 1)
                continue;
            for (local dir = 0; dir < 6; ++dir)
            {
                if (!ft.hasNextTile(dir))
                    continue;
                local dest = ft.getNextTile(dir);
                if (!dest.IsEmpty || dest.ID == myTile.ID || (dest.ID in seen))
                    continue;
                seen[dest.ID] <- true;
                if (::Math.abs(dest.Level - ft.Level) > 1)
                    continue;
                if (_behavior.hasNegativeTileEffect(dest, _actor))
                    continue;
                if (!navigator.findPath(myTile, dest, settings, 0))
                    continue;
                local cost = navigator.getCostForPath(_actor, settings, ap, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxTileCap)
                    continue;
                local canSWAfter = (ap - cost.ActionPointsRequired >= reserveAP)
                    && (reserveFat <= 0 || availFat - cost.FatigueRequired >= reserveFat);
                if (!canSWAfter && !allowFullMove)
                    continue;

                // Evaluate enemy exposure, elite pinning, and allied line cohesion.
                local adjEnemies = 0;
                local unengagedEnemies = 0;
                local unengagedEliteSum = 0.0;
                local alreadyOnSoftAlly = 0;
                local pinsChiefThreat = false;
                local adjAllies = 0;
                local adjShieldAllies = 0;
                local myMDefTank = _actor.getCurrentProperties().getMeleeDefense();
                local hasBashOrRot = _actor.getSkills().hasSkill("actives.rf_shield_bash") || _actor.getSkills().hasSkill("actives.rotation");
                for (local d2 = 0; d2 < 6; ++d2)
                {
                    if (!dest.hasNextTile(d2))
                        continue;
                    local adj = dest.getNextTile(d2);
                    if (!adj.IsOccupiedByActor || ::Math.abs(adj.Level - dest.Level) > 1)
                        continue;
                    local occ = adj.getEntity();
                    if (occ.getID() == _actor.getID() || !occ.isAlive())
                        continue;
                    if (!occ.isAlliedWith(_actor) && occ.getMoraleState() != ::Const.MoraleState.Fleeing)
                    {
                        ++adjEnemies;
                        local isUneng = adj.getZoneOfControlCountOtherThan(occ.getAlliedFactions()) == 0;
                        if (isUneng)
                        {
                            ++unengagedEnemies;
                            unengagedEliteSum += this.enemyEliteScore(occ, _info);
                        }
                        else if (!hasBashOrRot)
                        {
                            // Gen 42: Check if this enemy is ALREADY adjacent to a lower-MDef ally — hugging them as a high-MDef tank
                            // will NOT pull enemy aggro away from that softer ally!
                            for (local d3 = 0; d3 < 6; ++d3)
                            {
                                if (!adj.hasNextTile(d3)) continue;
                                local a3 = adj.getNextTile(d3);
                                if (!a3.IsOccupiedByActor || ::Math.abs(a3.Level - adj.Level) > 1) continue;
                                local o3 = a3.getEntity();
                                if (o3 != null && o3.getID() != _actor.getID() && o3.isAlive() && o3.isAlliedWith(_actor)
                                    && o3.getCurrentProperties().getMeleeDefense() + 12 < myMDefTank)
                                {
                                    ++alreadyOnSoftAlly;
                                    break;
                                }
                            }
                        }
                        if (chiefTile != null && adj.getDistanceTo(chiefTile) <= 3
                            && (adj.getDistanceTo(chiefTile) <= 2 || dest.getDistanceTo(chiefTile) < adj.getDistanceTo(chiefTile)))
                            pinsChiefThreat = true;
                    }
                    else if (occ.isAlliedWith(_actor))
                    {
                        ++adjAllies;
                        if (::BGP.hasShield(occ))
                            ++adjShieldAllies;
                    }
                }

                // Gen 39 Regime-aware Shieldbearer discipline:
                //   - PRESSURE: Shieldbearers willingly absorb 3-enemy blocks when adjacent to allies or plugging Mentor/squishy breaches!
                //   - FAVORABLE: survival-first — avoid 3+ surrounds & non-SW dives, double adjacent Shieldwall phalanx synergy!
                local isPres = (_info != null && ("IsPressure" in _info) && _info.IsPressure);
                local isCrush = (_info != null && ("IsCrushing" in _info) && _info.IsCrushing);
                local isFav = (_info != null && ("IsFavorable" in _info) && _info.IsFavorable && !isCrush);
                if (adjEnemies >= 3 && (isFav ? !pinsChiefThreat : (adjAllies == 0 && !pinsChiefThreat)))
                    continue;
                if (cost.Tiles >= 2 && adjAllies == 0 && adjEnemies >= 2 && !pinsChiefThreat && !isCrush)
                    continue;
                if (!canSWAfter && !isCrush && (isFav ? (!pinsChiefThreat && adjEnemies >= 1) : (adjEnemies >= 2 || (largeBattle && !pinsChiefThreat))))
                    continue;
                // High-ground discipline: never pin an uphill melee/polearm enemy from below when we can engage equal-level targets or lure them down!
                if (!pinsChiefThreat)
                {
                    local uphill = this.isUphillMeleeTrap(dest, _actor, _info);
                    if (uphill.IsTrap || (uphill.PolearmTrap && !canSWAfter))
                        continue;
                }
                // Against melee-only enemies with NO ranged weapons, don't march a shieldbearer forward to feed Zombies first strike unless peeling Mentor or striking this turn!
                if (_info.NoEnemyRanged && !pinsChiefThreat)
                {
                    local shAtk = this.cheapestMeleeSkill(_actor, true);
                    local canStrikeDest = false;
                    if (shAtk != null && shAtk.isUsableOn(ft, dest))
                    {
                        local effSh = this.previewSkillCostsAfterMove(_actor, shAtk, cost);
                        if (ap - cost.ActionPointsRequired >= effSh.AP && availFat - cost.FatigueRequired >= effSh.Fat)
                            canStrikeDest = true;
                    }
                    if (!canStrikeDest)
                        continue;
                }

                // Gen 42: Strongly reward pinning UNENGAGED enemies BEFORE they reach softer allies (forces pTarget=1.0 onto Tank!),
                // and discount hugging enemies already locked onto a lower-MDef ally (unless peeling Mentor or holding Bash/Rotation).
                local score = 8.0 + ::Math.min(2, unengagedEnemies) * 8.5 + unengagedEliteSum * 9.5;
                if (!pinsChiefThreat && alreadyOnSoftAlly > 0 && unengagedEnemies == 0)
                    score -= ::Math.min(2, alreadyOnSoftAlly) * 7.5;
                if (pinsChiefThreat)
                    score += foeBreachChief ? 28.0 : 18.0;
                if (foeBreachChief && chiefTile != null)
                {
                    if (dest.getDistanceTo(chiefTile) < ft.getDistanceTo(chiefTile))
                        score += 8.0;
                    // When Mentor is engaged in melee (dist <= 1), reward arriving with enough AP to strike immediately instead of Shieldwalling!
                    if (ft.getDistanceTo(chiefTile) <= 1)
                    {
                        local shAtk = this.cheapestMeleeSkill(_actor, true);
                        if (shAtk != null)
                        {
                            local effSh = this.previewSkillCostsAfterMove(_actor, shAtk, cost);
                            if (ap - cost.ActionPointsRequired >= effSh.AP && availFat - cost.FatigueRequired >= effSh.Fat)
                                score += 14.0;
                        }
                    }
                }
                if (!canSWAfter)
                    score -= 4.0;
                // Reward staying connected to the allied line and adjacent to fellow shieldbearers!
                score += ::Math.min(2, adjAllies) * 4.5 + ::Math.min(2, adjShieldAllies) * (isFav ? 6.0 : 3.5);
                // Penalize taking 3+ enemies at once (softer in PRESSURE when Shieldbearers sacrifice to hold the line).
                if (adjEnemies >= 3)
                    score -= (adjEnemies - 2) * (isPres ? 3.5 : 8.5);
                foreach (sq in squishies)
                {
                    local sqDist = sq.getDistanceTo(ft);
                    if (dest.getDistanceTo(sq) <= 2 && dest.getDistanceTo(ft) < sqDist)
                    {
                        score += isPres ? 9.0 : 4.5;
                        break;
                    }
                }
                score += (dest.Level - ft.Level) * 6.0 + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, "tank") * 0.65
                    - cost.ActionPointsRequired * 0.6;
                if (score > bestScore)
                {
                    bestScore = score;
                    bestTile = dest;
                    // Only true Mentor-breach peels override early Spearwall (870); regular intercepts stay at 850.
                    bestUrgent = pinsChiefThreat || (!largeBattle && unengagedEliteSum >= 1.5);
                }
            }
        }
        if (bestTile != null)
            return { Tile = bestTile, Urgent = bestUrgent, Score = bestScore };

        // Secondary: if an unengaged Enemy Elite or Mentor-breacher is 3-5 tiles away,
        // step 1 tile into a blocking lane directly between that threat and our Mentor/fragiles with AP left for Shieldwall/Spearwall!
        if (moveAPBudget >= 2)
        {
            local laneThreat = null;
            local laneThreatScore = 0.0;
            foreach (foe in _info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                local ft = foe.getTile();
                if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0) continue;
                local dMe = myTile.getDistanceTo(ft);
                if (dMe < 3 || dMe > 5) continue;
                local es = this.enemyEliteScore(foe, _info);
                local breachCh = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 3);
                local nearCh = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 5);
                // Always allow Mentor-breach lane-blocking even under enemy ranged fire; gate regular elite blocking as before.
                if (!breachCh && (_info.EnemyProjectileRanged >= 3.0 || _info.NoEnemyRanged)) continue;
                if (largeBattle && !nearCh) continue;
                if (es < 1.4 && !nearCh) continue;
                local sc = es * 10.0 + (breachCh ? 24.0 : (nearCh ? 12.0 : 0.0)) - dMe * 2.0;
                if (sc > laneThreatScore) { laneThreatScore = sc; laneThreat = foe; }
            }
            if (laneThreat != null)
            {
                local lft = laneThreat.getTile();
                local curDist = myTile.getDistanceTo(lft);
                local bestLaneTile = null;
                local bestLaneScore = 0.0;
                for (local d = 0; d < 6; ++d)
                {
                    if (!myTile.hasNextTile(d)) continue;
                    local step = myTile.getNextTile(d);
                    if (!step.IsEmpty || _behavior.hasNegativeTileEffect(step, _actor)) continue;
                    if (step.getDistanceTo(lft) >= curDist) continue;
                    if (!navigator.findPath(myTile, step, settings, 0)) continue;
                    local cost = navigator.getCostForPath(_actor, settings, moveAPBudget, availFat);
                    if (!cost.IsComplete || cost.End == null || cost.End.ID != step.ID) continue;
                    if (ap - cost.ActionPointsRequired < reserveAP) continue;
                    if (reserveFat > 0 && availFat - cost.FatigueRequired < reserveFat) continue;
                    local adjAllies = 0;
                    for (local d2 = 0; d2 < 6; ++d2)
                    {
                        if (!step.hasNextTile(d2)) continue;
                        local nt = step.getNextTile(d2);
                        if (nt.IsOccupiedByActor && nt.getEntity().isAlliedWith(_actor) && nt.getEntity().getID() != _actor.getID())
                            ++adjAllies;
                    }
                    local ls = 10.0 + (curDist - step.getDistanceTo(lft)) * 6.0 + ::Math.min(2, adjAllies) * 4.0
                        + this.scoreTerrainAdvantage(_actor, step, myTile, _info.Enemies, "tank") * 0.7;
                    if (chiefTile != null && step.getDistanceTo(chiefTile) <= 4 && step.getDistanceTo(lft) < chiefTile.getDistanceTo(lft))
                        ls += 8.0;
                    if (ls > bestLaneScore) { bestLaneScore = ls; bestLaneTile = step; }
                }
                if (bestLaneTile != null)
                    return { Tile = bestLaneTile, Urgent = true, Score = bestLaneScore };
            }
        }
        return null;
    },

    // Dynamic safe melee routing for unshielded DPS: flank weaker/fragile/already-engaged enemies with allies,
    // avoid suicidal solo snow-dives into 3+ enemy convergence traps, and peel threats closing on Mentor.
    function findSmartDpsMeleeTile( _behavior, _actor, _info )
    {
        if (::BGP.hasShield(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return null;
        if (_actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local atk = this.cheapestMeleeSkill(_actor, true);
        if (atk == null)
            return null;

        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local minRange = atk.getMinRange();
        local maxRange = atk.getMaxRange();
        // Polearm / 2-tile weapons are already handled cleanly by autopilot_step_n_hit.
        if (maxRange >= 2)
            return null;
        // Already in melee attack range without moving.
        if (atk.isAffordable() && this.hasAdjacentTarget(_actor, atk, _info.Enemies))
            return null;

        local hasTeamTank = false;
        local chiefTile = null;
        foreach (bro in _info.Brothers)
        {
            if (bro.getID() == _actor.getID()) continue;
            if (::BGP.hasShield(bro)) hasTeamTank = true;
            if (this.isCasterRole(bro)) chiefTile = bro.getTile();
        }
        if (!hasTeamTank)
        {
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
            {
                if (u != null && !::MSU.isNull(u) && u.isAlive() && u.isPlacedOnMap() && u.getFlags().has("undead"))
                {
                    hasTeamTank = true;
                    break;
                }
            }
        }

        local netSkill = _actor.getSkills().getSkillByID("actives.throw_net");
        local canUseNet = netSkill != null && !netSkill.isHidden() && netSkill.isUsable() && netSkill.isAffordable()
            && (::Autopilot.conf("nets") || ::Autopilot.conf("bgpAutoEquippedNet"));
        local isFragile = this.isFragileMelee(_actor);
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local seen = {};
        local bestTile = null;
        local bestScore = 0.0;
        local bestChiefPeel = false;
        local dpsCands = [];

        foreach (foe in _info.Enemies)
        {
            local ft = foe.getTile();
            if (myTile.getDistanceTo(ft) > 4)
                continue;
            local fleeing = foe.getMoraleState() == ::Const.MoraleState.Fleeing;
            local foeElite = this.enemyEliteScore(foe, _info);
            local foeFragile = this.isFragileHighThreat(foe, _info);
            local foeEngaged = ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0;
            local foeNearChief = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 3 && !fleeing);
            local foeBreachChief = (chiefTile != null && !fleeing && ft.getDistanceTo(chiefTile) <= 2 && this.isDangerousMeleeEnemy(foe));

            for (local dir = 0; dir < 6; ++dir)
            {
                if (!ft.hasNextTile(dir)) continue;
                local dest = ft.getNextTile(dir);
                if (!dest.IsEmpty || dest.ID == myTile.ID || (dest.ID in seen)) continue;
                seen[dest.ID] <- true;
                if (::Math.abs(dest.Level - ft.Level) > 1) continue;
                if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
                if (!atk.isUsableOn(ft, dest)) continue;
                if (this.isBadOpeningProtrusionOrDescent(_actor, dest, foe, _info)) continue;
                if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, ap, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID) continue;

                local apLeft = ap - cost.ActionPointsRequired;
                local fatLeft = availFat - cost.FatigueRequired;
                local eff = this.previewSkillCostsAfterMove(_actor, atk, cost);
                local canStrike = (apLeft >= eff.AP && fatLeft >= eff.Fat);
                local isLethalStrike = false;
                if (canStrike)
                {
                    try {
                        local hit = atk.getHitchance(foe);
                        local dmg = atk.getExpectedDamage(foe);
                        if (hit >= 40 && dmg.HitpointDamage + dmg.DirectDamage >= foe.getHitpoints())
                            isLethalStrike = true;
                    } catch (e) {}
                }

                // Critically wounded unshielded bro never re-enters melee unless securing a same-turn kill or fleeing cleanup.
                if (this.shouldWoundedRetreat(_actor, _info) && !fleeing && !isLethalStrike)
                    continue;
                // Hard anti-surround veto: never step into suicidal solo or 3+ surround pockets.
                if (!fleeing && this.isSuicidalDiveV2(_actor, dest, _info, apLeft, eff.AP))
                    continue;
                // High-ground discipline: never dive adjacent below uphill melee enemies unless executing a lethal kill or peeling Mentor.
                local urgentMentorPeel = (foeBreachChief && _actor.getHitpointsPct() >= 0.45);
                if (!fleeing && !isLethalStrike && !urgentMentorPeel && this.isUphillMeleeTrap(dest, _actor, _info).IsTrap)
                    continue;
                // Fragile bros must not burn all AP walking into melee with zero attack left (except healthy Mentor breach peel).
                if (isFragile && !canStrike && !fleeing && !urgentMentorPeel)
                    continue;

                // Never steal aggro of a full-HP Elite that our Shieldbearer/undead tank is already pinning while weaker foes live!
                local pinnedElite = this.isElitePinnedByTank(_actor, foe, _info) || this.hasAdjacentPinnedElite(_actor, dest, _info);
                if (pinnedElite && isFragile && _actor.getCurrentProperties().getMeleeDefense() < 18 && !isLethalStrike)
                    continue;

                local exp = this.evaluateTileExposure(_actor, dest, _info);
                // Gen 37: Enforce cohesive strike & anti-solo-dive discipline on ALL unshielded melee (both sturdy AND fragile!),
                // so Vigorous Assault / agile Duelists never leap solo (AdjAllies == 0) ahead of tanks & undead screens into early death!
                if (!fleeing)
                {
                    if (!canStrike && !urgentMentorPeel)
                        continue;
                    if (exp.AdjEnemies >= 3 || (exp.PotentialSurround >= (isFragile ? 3 : 4) && exp.AdjShieldAllies == 0 && !urgentMentorPeel && !isLethalStrike))
                        continue;
                    if (isFragile && exp.AdjEnemies >= 2 && exp.AdjShieldAllies == 0 && !urgentMentorPeel && !isLethalStrike)
                        continue;
                    if (exp.AdjAllies == 0 && !isLethalStrike && !foeNearChief && !urgentMentorPeel)
                        continue;
                }
                local score = 12.0;
                if (canStrike)
                {
                    score += 22.0 + (eff.Bonus ? 4.0 : 0.0);
                    if (isLethalStrike)
                        score += 18.0;
                }
                if (foeEngaged && !pinnedElite) score += 14.0;
                if (pinnedElite) score -= 28.0;
                if (foe.getSkills().hasSkill("effects.net") || foe.getCurrentProperties().IsStunned) score += 12.0;
                if (foeFragile) score += 11.0;
                if (!fleeing && foe.getHitpointsPct() <= 0.60) score += (0.65 - foe.getHitpointsPct()) * 16.0;
                if (foeBreachChief)
                {
                    score += 34.0;
                    if (dest.getDistanceTo(chiefTile) < ft.getDistanceTo(chiefTile))
                        score += 10.0;
                }
                else if (foeNearChief)
                {
                    score += 18.0;
                }
                // Discourage fragile unshielded DPS from solo-engaging full-HP unengaged elites when our tank/undead can pin them.
                if (isFragile && hasTeamTank && !foeEngaged && foeElite >= 1.5 && foe.getHitpointsPct() >= 0.70)
                    score -= 18.0;
                // Bonus if moving here also lets us throw our held net at an elite/high-threat target this turn.
                if (canUseNet && apLeft >= netSkill.getActionPointCost() && !fleeing && foeElite >= 1.2
                    && !foe.getSkills().hasSkill("effects.net") && !foe.getCurrentProperties().IsRooted)
                    score += 10.0;

                // Cohesion, anti-surround, enemy-aggro-selection EV, and terrain/elevation scoring.
                // Gen 42, 44 & 45: Account for enemy target selection at dest: penalize tiles that pull high expected damage
                // off a tank onto this unshielded DPS, and hard-reject R1-R2 convergence traps (PotentialSurround >= 3 on < 120 HP bros)
                // or fragile tiles where enemy focus-fire deals >= 48% HP!
                local aggroRisk = this.estimateTileAggroRisk(_actor, dest, _info, isLethalStrike ? foe.getID() : -1);
                if (!fleeing && !isLethalStrike && !urgentMentorPeel)
                {
                    if ((::Time.getRound() <= 2 || isFragile) && aggroRisk.ExpectedDmg >= _actor.getHitpoints() * 0.48)
                        continue;
                    if (::Time.getRound() <= 2 && (isFragile || _actor.getHitpointsMax() < 120) && exp.PotentialSurround >= 3)
                        continue;
                }
                score -= aggroRisk.ExpectedDmg * (isFragile ? 0.36 : 0.18);
                if (aggroRisk.AggroPullCount > 0 && !isLethalStrike && !urgentMentorPeel)
                    score -= aggroRisk.AggroPullCount * (isFragile ? 11.0 : 5.5);
                if (aggroRisk.SafeDecoyCount > 0)
                    score += ::Math.min(2, aggroRisk.SafeDecoyCount) * 7.5;
                score += ::Math.min(2, exp.AdjAllies) * 10.0 + ::Math.min(2, exp.AdjShieldAllies) * 8.0 + ::Math.min(2, exp.NearAllies2) * 3.0;
                if (exp.PotentialSurround >= 3)
                    score -= (exp.PotentialSurround - 2) * 14.0;
                if (isFragile && exp.AdjEnemies >= 2)
                    score -= 12.0;
                score += (dest.Level - ft.Level) * 7.5 + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, "dps") * 0.65
                    - cost.ActionPointsRequired * 0.8;

                local nSwDps = canStrike ? ::Math.min(2, ::Math.max(1, apLeft / ::Math.max(1, eff.AP))) : 0;
                dpsCands.push({ Tile = dest, Target = foe, Swings = nSwDps, Score = score, ChiefPeel = urgentMentorPeel });
                if (score > bestScore)
                {
                    bestScore = score;
                    bestTile = dest;
                    bestChiefPeel = urgentMentorPeel;
                }
            }
        }
        if (bestTile != null && ::Autopilot.conf("bgpMicroRollout") && !_actor.getFlags().has("zombie_minion") && dpsCands.len() >= 2)
        {
            try {
                dpsCands.sort(@(a, b) b.Score <=> a.Score);
                local topSw0 = dpsCands[0].Swings;
                local top4 = [];
                foreach (cp in dpsCands)
                {
                    if (top4.len() >= 4) break;
                    if (cp.Score >= dpsCands[0].Score - 10.0 && (topSw0 == 0 || cp.Swings >= 1))
                        top4.push(cp);
                }
                if (top4.len() >= 2)
                {
                    local evs = [];
                    local sumEV = 0.0;
                    foreach (cp in top4)
                    {
                        local ev = this.evaluateMicroRollout(_actor, cp.Tile, cp.Target, atk, cp.Swings);
                        evs.push(ev);
                        sumEV += ev;
                    }
                    local meanEV = sumEV / top4.len().tofloat();
                    local bestComb = -99999.0;
                    for (local i = 0; i < top4.len(); ++i)
                    {
                        local comb = top4[i].Score + ::Math.maxf(-8.0, ::Math.minf(10.0, (evs[i] - meanEV) * 0.14));
                        if (comb > bestComb)
                        {
                            bestComb = comb;
                            bestTile = top4[i].Tile;
                            bestChiefPeel = top4[i].ChiefPeel;
                        }
                    }
                }
            } catch (e) {}
        }
        return bestTile != null ? { Tile = bestTile, ChiefPeel = bestChiefPeel } : null;
    },

    // Gen 38: Row-2 safe positioning for 2-tile polearms (Halberd / Billhook / Polehammer / Voulge / Warscythe / Ancient Pike)
    // when no same-turn step-and-hit or Reap is available: advance cleanly to Row-2 behind allied Shieldbearers/frontline
    // (dist 2-3 from live enemies, zoc == 0 to avoid Reforged rf_polearm_adjacency -10% malus, screened from unengaged melee)
    // instead of idling with 6-9 AP or flanking solo like a Wolfrider!
    function findSmartPolearmTile( _behavior, _actor, _info )
    {
        if (::BGP.hasShield(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return null;
        if (_actor.getIdealRange() < 2 || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap < 2)
            return null;
        // Never compete with an immediate standing or same-turn 2-tile attack!
        local atk = this.cheapestMeleeSkill(_actor, true);
        if (atk != null && atk.isAffordable() && this.hasAdjacentTarget(_actor, atk, _info.Enemies))
            return null;
        if (this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
            return null;

        local curMeleeDist = 99;
        local nearestFoeTile = null;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < curMeleeDist) { curMeleeDist = d; nearestFoeTile = ft; }
        }
        if (nearestFoeTile == null)
            return null;
        // Gen 44: Never burn leftover AP double-moving after EngageMelee already stepped within Row-2 striking vicinity!
        if (ap < _actor.getActionPointsMax() && curMeleeDist <= 3)
            return null;
        // Already in ideal Row-2 striking pocket (dist == 2-3 behind allies) and not on bad ground? Keep position if screened.
        local curScreen = this.countScreenBlockersBetween(myTile, _actor, nearestFoeTile);
        if (curMeleeDist == 2 && curScreen.Blockers > 0 && !myTile.IsBadTerrain && !_behavior.hasNegativeTileEffect(myTile, _actor))
            return null;

        local maxMoveAP = (curMeleeDist == 3 && ap >= 7) ? 3 : ::Math.min(ap, 6);
        local maxRange = maxMoveAP >= 4 ? 2 : 1;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxRange);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;

            local newDist = 99;
            local destNearestFoe = null;
            local foesAt2 = 0;
            local unengagedMeleesAt2 = 0;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                local d = dest.getDistanceTo(ft);
                if (d < newDist) { newDist = d; destNearestFoe = ft; }
                if (d == 2 && ::Math.abs(dest.Level - ft.Level) <= 1)
                {
                    ++foesAt2;
                    if (this.isDangerousMeleeEnemy(foe) && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                        ++unengagedMeleesAt2;
                }
            }
            if (newDist <= 1 || destNearestFoe == null) continue;
            // Require meaningful forward progress toward Row-2 (dist 2-3) or stepping onto high ground / behind screen at dist 2-3.
            local improvedDist = (curMeleeDist > 3 && newDist < curMeleeDist) || (curMeleeDist == 3 && newDist == 2);
            local improvedPos = (newDist <= 3 && (dest.Level > myTile.Level || (curScreen.Blockers == 0 && this.countScreenBlockersBetween(dest, _actor, destNearestFoe).Blockers > 0)));
            if (!improvedDist && !improvedPos)
                continue;

            local exp = this.evaluateTileExposure(_actor, dest, _info);
            // Never park a 2-tile polearm isolated on a flank or exposed in front of unengaged melee killers without allied screen!
            if (exp.AdjAllies == 0 && exp.NearAllies2 < 2) continue;
            local scr = this.countScreenBlockersBetween(dest, _actor, destNearestFoe);
            if (newDist == 2 && unengagedMeleesAt2 >= 1 && scr.Blockers == 0 && exp.AdjShieldAllies == 0)
                continue;
            local uphillChk = this.isUphillMeleeTrap(dest, _actor, _info);
            if (uphillChk.IsTrap || uphillChk.PolearmTrap)
                continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > maxMoveAP) continue;

            local sc = 10.0;
            if (newDist == 2) sc += 22.0 + ::Math.min(3, foesAt2) * 5.0;
            else if (newDist == 3) sc += 14.0 + ::Math.max(0, curMeleeDist - newDist) * 8.0;
            else sc += ::Math.max(0, curMeleeDist - newDist) * 10.0;
            if (scr.Blockers > 0) sc += 16.0 + (scr.Strong > 0 ? 6.0 : 0.0);
            sc += ::Math.min(2, exp.AdjShieldAllies) * 9.0 + ::Math.min(2, exp.AdjAllies) * 5.0;
            if (exp.Polearms2 >= 1 && scr.Blockers == 0) sc -= 8.0;
            if (unengagedMeleesAt2 >= 1) sc -= unengagedMeleesAt2 * 6.0;
            sc += (dest.Level - destNearestFoe.Level) * 6.0 + (dest.Level - myTile.Level) * 4.0
                - (dest.IsBadTerrain ? 6.0 : 0.0) - cost.ActionPointsRequired * 0.7;
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    // Cohesive R1-R2 advance against hybrid heavy-ranged + strong-melee armies (e.g. Nomad mega-camps, Southern/Noble stacks):
    // Shieldbearers advance 1-2 tiles together keeping full Shieldwall AP/Fat; unshielded melee step 1-2 tiles right behind/beside them
    // with ranged cover instead of scattering 4 tiles ahead into Executioners/Desert Devils/Halberdiers!
    function findCohesiveAdvanceTile( _behavior, _actor, _info )
    {
        if (::Time.getRound() > 2 || !_info.HybridRangedHeavyMelee || _info.HoldLine)
            return null;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local atk = this.cheapestMeleeSkill(_actor);
        if (atk != null && this.hasAdjacentTarget(_actor, atk, _info.Enemies))
            return null;
        // Never pass up a real same-turn step-and-attack (e.g. R2 2-tile polearms or counter-strikers).
        if (this.findSameTurnStrikePlan(_actor, _info.Enemies) != null)
            return null;

        local isShield = ::BGP.hasShield(_actor);
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reserveAP = 0;
        local reserveFat = 0;
        if (isShield)
        {
            local sw = _actor.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !sw.isHidden() && sw.isUsable())
            {
                reserveAP = sw.getActionPointCost();
                reserveFat = sw.getFatigueCost();
            }
        }
        local moveAPBudget = isShield ? (ap - reserveAP) : ::Math.min(ap, 4);
        if (moveAPBudget < 2)
            return null;

        local curEnemyDist = 99;
        local nearestFoeTile = null;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < curEnemyDist) { curEnemyDist = d; nearestFoeTile = ft; }
        }
        if (nearestFoeTile == null || curEnemyDist <= 2)
            return null;

        local chiefTile = null;
        foreach (bro in _info.Brothers)
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, 2);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            local dZoc = dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
            if (!isShield && dZoc > 0) continue;
            if (isShield && dZoc > 1) continue;

            local newEnemyDist = 99;
            foreach (foe in _info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local d = dest.getDistanceTo(foe.getTile());
                if (d < newEnemyDist) newEnemyDist = d;
            }
            local climbs = dest.Level > myTile.Level;
            if (newEnemyDist >= curEnemyDist && !(climbs && newEnemyDist == curEnemyDist))
                continue;
            // Unshielded melee never step within 2 tiles of unengaged dangerous melee killers on opening R1-R2 without striking!
            local newMeleeDist = this.nearestDangerousMeleeDistAt(dest, _info.Enemies);
            if (!isShield && newMeleeDist <= 2)
                continue;
            // High-ground discipline: never park cohesive advance below uphill melee or inside uphill polearm reach.
            local uphillAdv = this.isUphillMeleeTrap(dest, _actor, _info);
            if (uphillAdv.IsTrap || uphillAdv.PolearmTrap)
                continue;

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, moveAPBudget, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > 2 || cost.ActionPointsRequired > moveAPBudget)
                continue;
            if (isShield && reserveFat > 0 && (availFat - cost.FatigueRequired) < reserveFat)
                continue;

            local exp = this.evaluateTileExposure(_actor, dest, _info);
            if (exp.AdjAllies == 0 && exp.NearAllies2 < 2)
                continue;

            local sc = (curEnemyDist - newEnemyDist) * 14.0
                + ::Math.min(2, exp.AdjAllies) * 10.0
                + ::Math.min(2, exp.AdjShieldAllies) * (isShield ? 8.0 : 12.0)
                + ::Math.min(3, exp.NearAllies2) * 3.5
                + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, isShield ? "tank" : "dps") * 0.75
                - cost.ActionPointsRequired * 0.5;
            if (isShield)
            {
                if (exp.AdjEnemies >= 2) sc -= 18.0;
                if (chiefTile != null && dest.getDistanceTo(chiefTile) <= 4 && dest.getDistanceTo(nearestFoeTile) < chiefTile.getDistanceTo(nearestFoeTile))
                    sc += 8.0;
            }
            else
            {
                if (this.hasRangedCoverAt(dest, _actor, _info.Enemies, 8))
                    sc += 10.0;
                if (exp.Polearms2 >= 1 && exp.AdjShieldAllies == 0)
                    sc -= 10.0;
            }
            if (sc > bestScore) { bestScore = sc; bestTile = dest; }
        }
        return bestTile;
    },

    // Smart target selection for equipped Throwing Nets (prioritizes enemy elites, Mentor-breachers, and high-MDef threats).
    function findBestNetTarget( _actor, _info )
    {
        if (!::Autopilot.conf("nets") && !::Autopilot.conf("bgpAutoEquippedNet"))
            return null;
        local skill = _actor.getSkills().getSkillByID("actives.throw_net");
        if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
            return null;

        local myTile = _actor.getTile();
        local maxRng = skill.getMaxRange();
        local chiefTile = null;
        foreach (bro in _info.Brothers)
        {
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }
        }

        local bestTile = null;
        local bestScore = 0.0;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            if (foe.getCurrentProperties().IsRooted || foe.getCurrentProperties().IsStunned) continue;
            if (foe.getSkills().hasSkill("effects.net")) continue;
            local ft = foe.getTile();
            if (myTile.getDistanceTo(ft) > maxRng || !skill.isUsableOn(ft, myTile)) continue;

            local elite = this.enemyEliteScore(foe, _info);
            // Never waste a net on a nearly dead non-elite trash mob.
            if (foe.getHitpoints() <= 22 && elite < 1.0)
                continue;

            local unengaged = ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0;
            local nearChief = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 3);
            local st = this.enemyLiveStats(foe);
            local sq = this.enemySquadThreat(foe, _info);
            // Compute marginal hit-chance value of Net's -45% MDef based on our nearby attackers' actual MSk + surround vs foe MDef!
            local adjFriendlyAttackers = 0;
            local minNearbyHit = 95;
            for (local d0 = 0; d0 < 6; ++d0)
            {
                if (!ft.hasNextTile(d0)) continue;
                local nt0 = ft.getNextTile(d0);
                if (!nt0.IsOccupiedByActor) continue;
                local a0 = nt0.getEntity();
                if (a0.isAlive() && a0.isAlliedWith(_actor) && !this.isCasterRole(a0) && !this.isRangedRole(a0))
                    ++adjFriendlyAttackers;
            }
            local surrOnFoe = foe.getSkills().hasSkill("perk.underdog") ? 0 : ::Math.max(0, adjFriendlyAttackers - 1) * 5;
            foreach (bro in _info.Brothers)
            {
                if (this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                if (bro.getTile().getDistanceTo(ft) <= 2)
                {
                    local estHit = ::Math.max(5, ::Math.min(95, bro.getCurrentProperties().getMeleeSkill() - st.MDef + surrOnFoe));
                    if (estHit < minNearbyHit) minNearbyHit = estHit;
                }
            }
            if (minNearbyHit == 95)
                minNearbyHit = ::Math.max(5, ::Math.min(95, sq.AvgAllyMSk - st.MDef + surrOnFoe));

            local sc = 15.0 + elite * 24.0;
            if (nearChief) sc += 22.0;
            if (unengaged) sc += 14.0;
            // High marginal net value when our attackers' actual hit chance (including surround) is suppressed <= 55%.
            if (minNearbyHit <= 38) sc += 24.0;
            else if (minNearbyHit <= 55) sc += 14.0;
            // High relative offensive threat against our threatened brothers.
            if (sq.MaxHit >= 55) sc += 14.0;
            // Turn-order priority: net dangerous enemies BEFORE they move/act this round!
            if (st.CanActThisRound)
            {
                sc += (st.TurnsUntil <= 3 ? 14.0 : 8.0);
                // Gen 62: Same-turn focus-fire synergy when an unacted ally can immediately punish the netted target!
                foreach (bro in _info.Brothers)
                {
                    if (bro.getID() == _actor.getID() || bro.isTurnDone() || bro.getCurrentProperties().IsStunned) continue;
                    local bd = bro.getTile().getDistanceTo(ft);
                    if ((this.isRangedRole(bro) && bd <= 6) || (!this.isRangedRole(bro) && !this.isCasterRole(bro) && bd <= bro.getIdealRange() + 2))
                    {
                        sc += 14.0;
                        break;
                    }
                }
            }
            else if (!nearChief) sc -= 10.0;
            // Gen 62: High-value anti-Dodge / Nomad Desert Devil / Executioner / Swordmaster / Berserker shutdown!
            local fSkills = foe.getSkills();
            local fCls = foe.ClassName;
            if (fSkills.hasSkill("perk.dodge") || fCls == "desert_devil" || fCls == "executioner"
                || fCls == "swordmaster" || fCls == "orc_berserker" || fCls == "rf_knight_anointed")
                sc += 22.0;
            if (st.IsExhausted && !nearChief) sc -= 14.0;
            if (foe.getHitpointsPct() >= 0.60) sc += 8.0;
            if (foe.getArmor(::Const.BodyPart.Body) >= 70) sc += 6.0;
            // Bonus if netting stops an enemy currently adjacent to a fragile ally.
            for (local d = 0; d < 6; ++d)
            {
                if (!ft.hasNextTile(d)) continue;
                local nt = ft.getNextTile(d);
                if (nt.IsOccupiedByActor && nt.getEntity().isAlliedWith(_actor) && nt.getEntity().getFaction() == ::Const.Faction.Player
                    && !::BGP.hasShield(nt.getEntity()))
                {
                    sc += 10.0;
                    break;
                }
            }
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = ft;
            }
        }
        return bestTile != null ? { Skill = skill, Tile = bestTile, Score = bestScore } : null;
    },

    // Count free unlocked backpack slots cleanly (vanilla/Reforged item_container has getUnlockedBagSlots(), not getNumberOfEmptyBagSlots()).
    function emptyBagSlots( _items )
    {
        return ::Math.max(0, _items.getUnlockedBagSlots() - _items.getAllItemsAtSlot(::Const.ItemSlot.Bag).len());
    },

    // Smart backpack Throwing Net unbagging for ANY brother (including 2H Crossbow/Bow/Polearm backliners,
    // whom upstream autopilot_unbag_net skips due to BlockedSlotType == Offhand!):
    // requires same-turn unbag + throw AP/Fatigue and a genuinely high-threat target within exact throw_net range.
    function findBagNetPlan( _actor, _info )
    {
        if (!::Autopilot.conf("nets") && !::Autopilot.conf("bgpAutoEquippedNet"))
            return null;
        // Already holding an equipped throwing net (handled by findBestNetTarget).
        if (_actor.getSkills().hasSkill("actives.throw_net"))
            return null;
        if (_actor.getCurrentProperties().IsStunned)
            return null;
        local items = _actor.getItems();
        local curOff = items.getItemAtSlot(::Const.ItemSlot.Offhand);
        if (curOff != null)
        {
            local emptyAmmo = false;
            try { emptyAmmo = curOff.isItemType(::Const.Items.ItemType.Ammo) && curOff.getAmmo() == 0; } catch (e) {}
            if (!emptyAmmo)
                return null; // Never drop an active Shield or offhand tool to unbag a net.
        }
        // Keep Mentor focused on summons/spells unless an urgent melee threat is right on top of him and no free summons remain.
        local isCaster = this.isCasterRole(_actor);
        if (isCaster)
        {
            foreach (sid in ["actives.unleash_companion", "actives.pale_summon_skeleton", "actives.pale_summon_zombie"])
            {
                local sk = _actor.getSkills().getSkillByID(sid);
                if (sk != null && !sk.isHidden() && sk.isUsable() && sk.isAffordable())
                    return null;
            }
        }

        local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
        if (bag.len() == 0)
            return null;
        local bestNet = null;
        local bestNetVal = -1;
        foreach (it in bag)
        {
            if (it == null) continue;
            local id = it.getID();
            if (id != "tool.throwing_net" && id != "tool.reinforced_throwing_net") continue;
            local emptyAmmo = false;
            try { emptyAmmo = it.isItemType(::Const.Items.ItemType.Ammo) && it.getAmmo() == 0; } catch (e) {}
            if (emptyAmmo) continue;
            if (it.getValue() > bestNetVal) { bestNetVal = it.getValue(); bestNet = it; }
        }
        if (bestNet == null)
            return null;

        local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        local needUnequipMain = (curMain != null && curMain.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
        // Never unequip a loaded 2H Crossbow/Bow to unbag a net when a valid ranged shot is already available this turn!
        if (needUnequipMain && curMain != null && curMain.isItemType(::Const.Items.ItemType.RangedWeapon))
        {
            local loadedOrReady = true;
            try { if ("isLoaded" in curMain) loadedOrReady = curMain.isLoaded(); } catch (e) {}
            if (loadedOrReady && this.hasRangedShotAvailable(_actor, _info.Enemies))
                return null;
        }
        if (needUnequipMain && curOff != null && this.emptyBagSlots(items) <= 0)
            return null;
        local swapList = needUnequipMain ? [curMain, bestNet] : [bestNet];
        if (!items.isActionAffordable(swapList))
            return null;

        // Probe exact runtime throw_net AP, Fatigue, Range, and target legality (Reforged: 5 AP, MaxRange 2, Reach immune check).
        local probe = null;
        local throwAP = 5;
        local throwFat = 15;
        local maxRng = 2;
        try {
            probe = ::new("scripts/skills/actives/throw_net");
            probe.setContainer(_actor.getSkills());
            try { probe.onAfterUpdate(_actor.getCurrentProperties()); } catch (e2) {}
            throwAP = probe.getActionPointCost();
            throwFat = probe.getFatigueCost();
            maxRng = probe.getMaxRange();
        } catch (e) { probe = null; }

        local swapAP = items.getActionCost(swapList);
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        // Reserve +4 Fatigue buffer so equipping the net from bag (max stamina penalty) cannot push availFat below throwFat!
        if (ap - swapAP < throwAP || availFat < throwFat + 4)
            return null;

        // With Quick Hands (0 AP swap) and a LOADED Crossbow at >= 8 AP, shoot the Crossbow FIRST (3 AP),
        // then immediately unbag (0 AP) and throw the Net (5 AP) on the same turn!
        if (needUnequipMain && swapAP == 0 && curMain != null)
        {
            local isLoadedXbow = false;
            try {
                isLoadedXbow = (curMain.isWeaponType(::Const.Items.WeaponType.Crossbow) || curMain.isWeaponType(::Const.Items.WeaponType.Firearm))
                    && curMain.isLoaded();
            } catch (e) {}
            if (isLoadedXbow && ap >= 3 + throwAP && _actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) == 0)
                return null;
        }

        // For 2H brothers WITHOUT Quick Hands (4 AP unbag + 5 AP throw + 4 AP re-equip = 13 AP across 2 turns),
        // reserve backpack nets strictly for genuine crises: adjacent attacker (d==1), Mentor breach (<=2),
        // unengaged Knight/Orc Warlord/Berserker/charger about to crash our line, or Goblin Champion.
        // Do NOT spend 13 AP netting ordinary Goblins or regular elites already pinned in our frontline ZoC!
        local highCost2H = (needUnequipMain && swapAP > 0);

        local myTile = _actor.getTile();
        local chiefTile = null;
        foreach (bro in _info.Brothers)
        {
            if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }
        }

        local bestTargetScore = 0.0;
        foreach (foe in _info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            if (foe.getCurrentProperties().IsRooted || foe.getCurrentProperties().IsStunned || foe.getCurrentProperties().IsImmuneToRoot) continue;
            if (foe.getSkills().hasSkill("effects.net")) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < 1 || d > maxRng || ::Math.abs(myTile.Level - ft.Level) > 1) continue;
            if (probe != null)
            {
                local ok = false;
                try { ok = probe.isUsableOn(ft, myTile); } catch (e) { ok = false; }
                if (!ok) continue;
            }
            local elite = this.enemyEliteScore(foe, _info);
            if (foe.getHitpoints() <= 28 && elite < 1.2) continue;
            local unengaged = (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0);
            local nearChief = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 2);
            local inMyFace = (d == 1 && (this.isRangedRole(_actor) || isCaster));
            local mdef = foe.getCurrentProperties().getMeleeDefense();
            local isGoblin = foe.getFlags().has("goblin");
            local isChampion = foe.getSkills().hasSkill("racial.champion");
            local isChargerOrApexBoss = foe.getSkills().hasSkill("effects.berserker_rage") || foe.getSkills().hasSkill("actives.charge")
                || foe.ClassName == "orc_berserker" || foe.ClassName == "orc_warlord"
                || foe.ClassName == "desert_devil" || foe.ClassName == "executioner"
                || foe.ClassName == "knight" || foe.ClassName == "rf_knight_anointed";
            local isApexThreat = isChampion || isChargerOrApexBoss
                || foe.ClassName == "desert_devil" || foe.ClassName == "executioner"
                || foe.ClassName == "rf_man_at_arms" || foe.ClassName == "noble_greatsword"
                || foe.ClassName == "rf_skeleton_legatus" || foe.ClassName == "rf_skeleton_centurion";
            local isHighThreat = false;
            if (needUnequipMain && this.isRangedRole(_actor))
            {
                // Gen 54: Dedicated 2H Bow / Crossbow shooters must NOT drop their primary ranged weapon for 2-3 turns
                // to throw routine nets at pinned frontline enemies; reserve strictly for personal d==1 ZoC or unengaged Mentor breach!
                isHighThreat = inMyFace || (nearChief && unengaged);
            }
            else if (highCost2H)
            {
                if (isGoblin)
                    isHighThreat = isChampion || inMyFace || nearChief;
                else
                    isHighThreat = inMyFace || nearChief || (unengaged && isChargerOrApexBoss);
            }
            else
            {
                isHighThreat = inMyFace || nearChief || isApexThreat || (elite >= 1.2) || (!foe.isArmedWithShield() && mdef >= 22);
            }
            if (!isHighThreat)
                continue;
            if (isCaster && !nearChief && d > 1)
                continue;

            local sc = 20.0 + elite * 24.0 + (nearChief ? 28.0 : 0.0) + (inMyFace ? 22.0 : 0.0)
                + (isApexThreat ? 18.0 : 0.0) + (unengaged ? 10.0 : 0.0) + (foe.getHitpointsPct() >= 0.50 ? 8.0 : 0.0);
            if (sc > bestTargetScore)
                bestTargetScore = sc;
        }
        if (bestTargetScore <= 0.0)
            return null;
        return { Net = bestNet, NeedUnequipMain = needUnequipMain, Score = 895.0 };
    },

    // Automatically re-equip a primary weapon from backpack whenever Mainhand is empty (e.g. right after a 2H backliner
    // unequipped their Crossbow/Bow/Polearm to throw a backpack Net!), OR when a Ranged brother out of ZoC is still holding
    // a backup melee weapon while usable ranged weapon + ammo remain in backpack (fixing Vanilla SwitchToRanged 17-round deadlock!).
    function findReequipMainWeapon( _actor, _info, _allowReplaceMelee = false )
    {
        local items = _actor.getItems();
        local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (curMain != null && (!_allowReplaceMelee || curMain.isItemType(::Const.Items.ItemType.RangedWeapon)))
            return null;
        // Wait until an equipped Throwing Net has actually been thrown first.
        if (_actor.getSkills().hasSkill("actives.throw_net"))
            return null;
        local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
        if (bag.len() == 0)
            return null;

        local inZoC = _actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0;
        if (_allowReplaceMelee && inZoC)
            return null;
        local isRanged = this.isRangedRole(_actor);
        local curOff = items.getItemAtSlot(::Const.ItemSlot.Offhand);
        local best = null;
        local bestScore = -1.0;
        foreach (it in bag)
        {
            if (it == null || !it.isItemType(::Const.Items.ItemType.Weapon))
                continue;
            local isRngWep = it.isItemType(::Const.Items.ItemType.RangedWeapon);
            if (_allowReplaceMelee && !isRngWep)
                continue;
            local is2H = it.getBlockedSlotType() == ::Const.ItemSlot.Offhand;
            if (is2H && curOff != null && curMain != null && this.emptyBagSlots(items) <= 0)
                continue;
            local swapList = [];
            if (curMain != null) swapList.push(curMain);
            if (is2H && curOff != null) swapList.push(curOff);
            swapList.push(it);
            if (!items.isActionAffordable(swapList))
                continue;
            local isThrow = false;
            try { isThrow = it.isWeaponType(::Const.Items.WeaponType.Throwing); } catch (e) {}
            if (isRngWep && !this.hasUsableRangedAmmo(_actor, it))
                continue;

            local sc = it.getValue().tofloat();
            if (inZoC)
            {
                if (!isRngWep) sc += 10000.0;
            }
            else if (isRanged)
            {
                if (isRngWep && !isThrow) sc += 10000.0;
                else if (isThrow) sc += 8000.0;
            }
            else
            {
                if (!isRngWep) sc += 10000.0;
            }
            if (sc > bestScore) { bestScore = sc; best = it; }
        }
        return best;
    },

    function shouldSuppressEngageMelee( _actor, _agent )
    {
        if (!::Autopilot.isUnderAIControl(_actor) || !::Autopilot.conf("bgpSmartFrontline"))
            return false;
        if (::Tactical.State.isAutoRetreat() || _actor.getMoraleState() == ::Const.MoraleState.Fleeing)
            return false;
        // Never walk away and cancel an active Shieldwall or Spearwall raised this turn.
        if (_actor.getSkills().hasSkill("effects.shieldwall") || _actor.getSkills().hasSkill("effects.spearwall"))
            return true;
        // After executing a cohesive R1-R2 formation step, uphill-bait stand-off, or opening high-ground move,
        // do not let vanilla EngageMelee spend leftover AP walking back off the hill or scattering!
        local fl = _agent != null ? _agent.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline) : null;
        local curRound = ::Time.getRound();
        if (fl != null && (("CohesiveMovedRound" in fl.m) && fl.m.CohesiveMovedRound == curRound
            || ("UphillBaitRound" in fl.m) && fl.m.UphillBaitRound == curRound
            || ("OpeningMovedRound" in fl.m) && fl.m.OpeningMovedRound == curRound
            || ("PolearmMovedRound" in fl.m) && fl.m.PolearmMovedRound == curRound
            || (curRound <= 2 && ("TerrainMovedRound" in fl.m) && fl.m.TerrainMovedRound == curRound)))
            return true;
        local decision = this.shouldActorHold(_actor, _agent);
        if (decision.Hold)
            return true;
        // Gen 43: During Round 1 Phase 1 ranged-bait wait, suppress vanilla EngageMelee sprints so unshielded melee wait
        // and shieldbearers take a controlled ~2-tile step then wait before charging together in Phase 2.
        if (curRound == 1 && !this.isRangedRole(_actor) && !this.isCasterRole(_actor)
            && ::Tactical.TurnSequenceBar.canEntityWait(_actor)
            && this.isRangedBaitPhase1Active(decision.Info, _actor))
            return true;
        // Hold our claimed Round 1-2 ridge/rear-fallback position until contact or a same-turn strike is available.
        local oPlan = decision.Info.OpeningPlan;
        if (curRound <= 2 && oPlan != null && oPlan.Mode != "NONE"
            && decision.Info.EngagedBrothers == 0 && !decision.Info.StallBroken
            && !decision.Info.LightMeleeVolleyRush && decision.Info.EnemyMiasmaPriests == 0
            && _actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) == 0
            && this.findSameTurnStrikePlan(_actor, decision.Info.Enemies) == null)
        {
            if (oPlan.Mode == "FALLBACK_REAR" || _actor.getTile().Level > oPlan.SquadBaseLvl + 0.25)
                return true;
        }
        // Suppress EngageMelee when Initiative/turn-order tactical Wait wants to hold Phase 1 for surround, first-strike, or uphill lure!
        local waitPlan = this.evaluateTacticalWait(_actor, decision.Info, _agent);
        if (waitPlan != null && waitPlan.SuppressMove)
            return true;
        if (!::BGP.hasShield(_actor) && !this.isRangedRole(_actor) && !this.isCasterRole(_actor)
            && this.canMeaningfullyWait(_actor)
            && _actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) == 0
            && this.hasUnactedShieldAlly(_actor, decision.Info))
            return true;
        return false;
    },

    function shouldSuppressEngageRanged( _actor, _agent, _targetTile, _skill = null )
    {
        if (_targetTile == null || !::Autopilot.isUnderAIControl(_actor) || !::Autopilot.conf("bgpSmartFrontline"))
            return false;
        if (::Tactical.State.isAutoRetreat() || _actor.getMoraleState() == ::Const.MoraleState.Fleeing)
            return false;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return false;
        local decision = this.shouldActorHold(_actor, _agent);
        if (decision.Info.Enemies.len() == 0)
            return false;
        // Never allow Mentor (caster) to undo a same-turn kite, walk forward without enough AP to cast, or step closer into melee/sniper danger for pale_weaken!
        if (this.isCasterRole(_actor))
        {
            local liveCnt = 0;
            foreach (e in decision.Info.Enemies)
                if (e.getMoraleState() != ::Const.MoraleState.Fleeing) ++liveCnt;
            local isEndgame = (liveCnt <= 3) || (liveCnt <= 5 && ::Time.getRound() >= 11) || (liveCnt <= 6 && ::Time.getRound() >= 17);
            if (_targetTile.ID != myTile.ID)
            {
                local fl = _agent.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline);
                if (fl != null && fl.m.KitedRound == ::Time.getRound())
                    return true;
                if (_skill != null && !isEndgame)
                {
                    local minStepAP = myTile.getDistanceTo(_targetTile) * 2;
                    if (_actor.getActionPoints() - minStepAP < _skill.getActionPointCost())
                        return true;
                }
            }
            local curArch = this.nearestEnemyArcherDist(myTile, decision.Info.Enemies);
            local newArch = this.nearestEnemyArcherDist(_targetTile, decision.Info.Enemies);
            local isGoblinPoisoned = _actor.getSkills().hasSkill("effects.goblin_poison");
            local lowHpMentor = _actor.getHitpointsPct() < 0.55 || (isGoblinPoisoned && _actor.getHitpointsPct() < 0.78);
            local destHasCover = this.hasRangedCoverAt(_targetTile, _actor, decision.Info.Enemies, 8);
            local extremeVolley = decision.Info.EnemyProjectileRanged >= 10.0;
            if (decision.Info.EnemyProjectileRanged >= 3.0 && newArch <= 7 && newArch < curArch && (lowHpMentor || !destHasCover || extremeVolley))
                return true;
            local curMelee = 99;
            local newMelee = 99;
            local nearestThreatTile = null;
            foreach (foe in decision.Info.Enemies)
            {
                if (!this.isLiveBacklineThreat(foe)) continue;
                local ft = foe.getTile();
                local cd = myTile.getDistanceTo(ft);
                local nd = _targetTile.getDistanceTo(ft);
                if (cd < curMelee) curMelee = cd;
                if (nd < newMelee) { newMelee = nd; nearestThreatTile = ft; }
            }
            if (newMelee <= 2)
                return true;
            // In endgame cleanup (<= 2 active enemies, or <= 3 from round 14+, healthy Mentor staying >= 3 tiles away),
            // allow Mentor to walk into pale_weaken range (3-4 tiles) to finish armored/shielded holdouts!
            local endgameCleanup = (isEndgame && !lowHpMentor && newMelee >= 3);
            if (!endgameCleanup && _skill != null && _skill.getID() == "actives.pale_weaken" && _targetTile.ID != myTile.ID && newMelee <= 4 && newMelee < curMelee)
                return true;
            if (!endgameCleanup && newMelee <= 4 && newMelee < curMelee && nearestThreatTile != null)
            {
                local scr = this.countScreenBlockersBetween(_targetTile, _actor, nearestThreatTile);
                if (scr.Blockers == 0)
                    return true;
            }
            // Never walk Mentor onto an isolated tile with zero adjacent allies while live melee threats exist within 4 tiles (except safe >= 3 endgame cleanup).
            if (!endgameCleanup && newMelee <= 4)
            {
                local adjAllies = 0;
                for (local d = 0; d < 6; ++d)
                {
                    if (!_targetTile.hasNextTile(d)) continue;
                    local nt = _targetTile.getNextTile(d);
                    if (nt.IsOccupiedByActor && nt.getEntity().isAlliedWith(_actor) && nt.getEntity().getID() != _actor.getID())
                        ++adjAllies;
                }
                if (adjAllies == 0)
                    return true;
            }
        }
        else if (this.isRangedRole(_actor) && _targetTile.ID != myTile.ID)
        {
            // Gen 41 & Gen 44: Never let EngageRanged undo a same-turn opening/terrain hill move,
            // walk OFF high ground when a valid shot already exists, or burn all AP moving when already able to shoot!
            local flR = _agent != null ? _agent.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline) : null;
            local curRoundR = ::Time.getRound();
            if (flR != null && (("OpeningMovedRound" in flR.m) && flR.m.OpeningMovedRound == curRoundR
                || ("TerrainMovedRound" in flR.m) && flR.m.TerrainMovedRound == curRoundR))
                return true;
            local oPlanR = decision.Info.OpeningPlan;
            if (curRoundR <= 2 && oPlanR != null && oPlanR.Mode != "NONE"
                && myTile.Level > oPlanR.SquadBaseLvl + 0.25 && _targetTile.Level < myTile.Level)
                return true;
            local hasShotHere = this.hasRangedShotAvailable(_actor, decision.Info.Enemies);
            // Gen 47: Crossbow/Handgonne reload discipline — if mainhand ranged weapon is UNLOADED and Reload is usable & affordable,
            // never let Engage.Ranged spend AP walking and leave the weapon unloaded at end of turn!
            local rwReload = _actor.getMainhandItem();
            local isUnloadedR = false;
            try { if (rwReload != null && ("isLoaded" in rwReload) && !rwReload.isLoaded()) isUnloadedR = true; } catch (e) {}
            if (isUnloadedR)
            {
                local relSk = _actor.getSkills().getSkillByID("actives.reload_bolt");
                if (relSk == null) relSk = _actor.getSkills().getSkillByID("actives.reload_handgonne");
                if (relSk != null && !relSk.isHidden() && relSk.isUsable() && relSk.isAffordable())
                {
                    local minStepAP = myTile.getDistanceTo(_targetTile) * 2;
                    if (_actor.getActionPoints() - minStepAP < relSk.getActionPointCost())
                        return true;
                }
            }
            if (hasShotHere && !myTile.IsBadTerrain)
            {
                if (myTile.Level >= 1 && _targetTile.Level < myTile.Level)
                    return true;
                // Gen 53: Preserve firing AP on ALL firm ground (including Level == 0 plains!), preventing Bow/Crossbow units
                // from burning their entire turn walking sideways with Engage.Ranged when a valid target is already in range!
                local cheapAP = this.findCheapestUsableRangedAP(_actor, decision.Info);
                if (cheapAP != null)
                {
                    local stepCost = 2;
                    try { stepCost = ::Math.max(2, _actor.getActionPointCosts()[_targetTile.Type]); } catch (e) {}
                    local minStepAP = myTile.getDistanceTo(_targetTile) * stepCost;
                    // Gen 61 (`g61_oath_r23_tempo`): Strictly for Quick Shot bowmen (`actives.quick_shot`, 4+4 = 8 AP — NEVER 3-AP Crossbows which reload!),
                    // preserve both shots (`cheapAP * 2 = 8 AP`) when already in firing range on firm ground unless stepping onto higher ground!
                    local isQuickShotBow = _actor.getSkills().hasSkill("actives.quick_shot") && cheapAP == 4;
                    local reqShotAP = (isQuickShotBow && _actor.getActionPoints() >= 8 && _targetTile.Level <= myTile.Level)
                        ? 8 : cheapAP;
                    if (_actor.getActionPoints() - minStepAP < reqShotAP)
                        return true;
                }
            }
            // Suppress premature forward stepping when ranged tactical Wait wants slower Phase-1 enemies to step into range first.
            local rWait = this.evaluateTacticalWait(_actor, decision.Info, _agent);
            if (rWait != null && rWait.SuppressMove)
                return true;
            // Prevent non-caster Bow/Crossbow/Throwing backliners from walking INTO dist <= 2 of a live melee threat
            // (which otherwise causes Engage.Ranged -> backline_kite ping-pong burning AP without firing!).
            local curMelee = 99;
            local newMelee = 99;
            foreach (foe in decision.Info.Enemies)
            {
                if (!this.isLiveBacklineThreat(foe)) continue;
                local ft = foe.getTile();
                local cd = myTile.getDistanceTo(ft);
                local nd = _targetTile.getDistanceTo(ft);
                if (cd < curMelee) curMelee = cd;
                if (nd < newMelee) newMelee = nd;
            }
            if (newMelee <= 2 && (curMelee > 2 || newMelee < curMelee))
                return true;
        }
        // Gen 52 (`ranged_hold_fire_lane = 0.0`): Never block Bow/Crossbow/Throwing units from stepping forward into firing range!
        if (!this.isCasterRole(_actor))
            return false;
        if (!decision.Hold)
            return false;
        // Suppress forward advance for Mentor (caster) while holding; allow retreating or holding tile.
        local curDist = 99;
        local newDist = 99;
        foreach (foe in decision.Info.Enemies)
        {
            local ft = foe.getTile();
            curDist = ::Math.min(curDist, myTile.getDistanceTo(ft));
            newDist = ::Math.min(newDist, _targetTile.getDistanceTo(ft));
        }
        return newDist < curDist;
    },

    // Focus-fire, lethal execution, weapon-matched ranged targeting, backline-breach peel, and riposte/shieldwall avoidance.
    function scoreFocusTarget( _score, _actor, _target, _skill )
    {
        if (_score <= 0.0 || _skill == null || !_skill.isAttack() || _actor == null || _target == null)
            return _score;
        if (::MSU.isNull(_actor) || ::MSU.isNull(_target) || _target.isAlliedWith(_actor))
            return _score;
        if (!::Autopilot.conf("bgpSmartFrontline"))
            return _score;
        local isChampPetFocus = false;
        if (!::Autopilot.isUnderAIControl(_actor))
        {
            isChampPetFocus = ::BGP.Champion.isGuard(_actor);
            if (!isChampPetFocus)
            {
                try { isChampPetFocus = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isChampionAI(_actor); } catch (e) {}
            }
            if (!isChampPetFocus)
                return _score;
        }

        local mult = 1.0;
        local hit = 50;
        local expectedHP = 0.0;
        try {
            hit = _skill.getHitchance(_target);
            local dmg = _skill.getExpectedDamage(_target);
            expectedHP = dmg.HitpointDamage + dmg.DirectDamage;
        } catch (e) {}

        local hp = _target.getHitpoints();
        local hpPct = _target.getHitpointsPct();
        local tMorale = _target.getMoraleState();
        local fleeing = (tMorale == ::Const.MoraleState.Fleeing);
        local breaking = (tMorale == ::Const.MoraleState.Breaking);
        local bodyArmor = _target.getArmor(::Const.BodyPart.Body);
        local isLethal = !fleeing && expectedHP >= hp && hit >= 40;

        // Gen 48 (User Doctrine): Adjacent multi-enemy morale priority with chain-white ("连锁白") exception!
        // When a melee actor has BOTH a Fleeing/Breaking enemy AND a higher-morale active enemy adjacent:
        //   - Prefer striking the higher-morale enemy (Fleeing x0.18, Breaking x0.62) so we suppress active attackers
        //     and get free ZoC AoO on fleeing foes;
        //   - EXCEPTION: if this strike is a likely lethal kill (expectedHP >= hp && hit >= 55) with high chain-white
        //     probability (multiple living morale-vulnerable enemies within 4 tiles already Wavering/Breaking or low Resolve),
        //     keep lethal priority to detonate a morale cascade!
        if (!_skill.isRanged() && (fleeing || breaking))
        {
            local myT = _actor.getTile();
            local tgtT = _target.getTile();
            if (myT.getDistanceTo(tgtT) <= 1)
            {
                local hasHigherMoraleAdj = false;
                for (local d = 0; d < 6; ++d)
                {
                    if (!myT.hasNextTile(d)) continue;
                    local nt = myT.getNextTile(d);
                    if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - myT.Level) > 1) continue;
                    local occ = nt.getEntity();
                    if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying() || occ.isAlliedWith(_actor)) continue;
                    if (occ.getID() == _target.getID() || !occ.isAttackable()) continue;
                    if (occ.getMoraleState() > tMorale)
                    {
                        hasHigherMoraleAdj = true;
                        break;
                    }
                }
                if (hasHigherMoraleAdj)
                {
                    local highChainWhite = false;
                    if (expectedHP >= hp && hit >= 55)
                    {
                        local livingNear4 = 0;
                        local weakMorale4 = 0;
                        local lowRes4 = 0;
                        foreach (fi, list in ::Tactical.Entities.getAllInstances())
                        {
                            if (list.len() == 0 || fi == _actor.getFaction() || _actor.isAlliedWith(fi)) continue;
                            foreach (fe in list)
                            {
                                if (fe == null || ::MSU.isNull(fe) || !fe.isAlive() || fe.isDying() || !fe.isPlacedOnMap()) continue;
                                if (fe.getID() == _target.getID() || fe.getFlags().has("undead")) continue;
                                local fm = fe.getMoraleState();
                                if (fm == ::Const.MoraleState.Fleeing || fm == ::Const.MoraleState.Ignore) continue;
                                if (tgtT.getDistanceTo(fe.getTile()) > 4) continue;
                                ++livingNear4;
                                if (fm == ::Const.MoraleState.Wavering || fm == ::Const.MoraleState.Breaking)
                                    ++weakMorale4;
                                local br = 60;
                                try { br = fe.getCurrentProperties().getBravery(); } catch (e) {}
                                if (br <= 55) ++lowRes4;
                            }
                        }
                        if (weakMorale4 >= 2 || (livingNear4 >= 3 && (weakMorale4 >= 1 || lowRes4 >= 1)))
                            highChainWhite = true;
                    }
                    if (highChainWhite)
                    {
                        mult *= 1.48;
                    }
                    else
                    {
                        if (fleeing)
                            mult *= 0.06;
                        else if (breaking && !(isLethal && _actor.getSkills().hasSkill("perk.berserk")))
                            mult *= 0.42;
                    }
                    if ("observeAdjacentMorale" in this)
                        this.observeAdjacentMorale(_actor, _target, _skill, highChainWhite, mult);
                }
            }
        }

        // 1. Strongly prioritize guaranteed / likely kills on active enemies (extra weight for Berserk chaining & denying unacted enemy turns!).
        local stLive = this.enemyLiveStats(_target);
        if (isLethal)
        {
            mult *= 1.60 + 0.40 * ::Math.minf(1.0, (hit - 35) / 45.0);
            if (_actor.getSkills().hasSkill("perk.berserk"))
                mult *= 1.15;
            if (stLive.CanActThisRound)
                mult *= (stLive.TurnsUntil <= 3 ? 1.28 : 1.16);
        }
        else if (!fleeing && hpPct <= 0.45)
            mult *= 1.0 + (0.50 - hpPct) * 1.15;

        // 1b. Relative threat to our threatened brothers (foe.MSk/RSk - ally.MDef/RDef + surround) & turn-order urgency.
        if (!fleeing && !isLethal)
        {
            local sqT = this.enemySquadThreat(_target, null);
            if (!stLive.IsExhausted)
            {
                if (sqT.MaxHit >= 55)
                    mult *= 1.24;
                else if (sqT.MaxHit <= 22 && _target.getTile().getZoneOfControlCountOtherThan(_target.getAlliedFactions()) > 0)
                    mult *= 0.85;
            }
            if (stLive.CanActThisRound && stLive.TurnsUntil <= 3)
                mult *= 1.12;
            if (stLive.IsExhausted)
                mult *= 0.88;
        }

        // 2. Focus armor-cracked/stripped enemies, netted/rooted targets (both Ranged & Melee!), and surrounded targets!
        if (!fleeing && _target.getArmorMax(::Const.BodyPart.Body) > 50 && bodyArmor <= 55)
            mult *= 1.24;
        else if (!fleeing && _target.getArmorMax(::Const.BodyPart.Body) > 30 && bodyArmor <= 10)
            mult *= 1.20;
        if (!fleeing)
        {
            local tSkEarly = _target.getSkills();
            if (tSkEarly.hasSkill("effects.net") || _target.getCurrentProperties().IsRooted)
                mult *= stLive.CanActThisRound ? 1.34 : 1.22;
            else if (_actor.getSkills().hasSkill("perk.overwhelm") && stLive.CanActThisRound && this.foeOffenseThreat(_target) >= 1.25)
                mult *= 1.12;
        }
        if (!fleeing)
        {
            local tTile = _target.getTile();
            local adjAllies = 0;
            for (local d = 0; d < 6; ++d)
            {
                if (!tTile.hasNextTile(d)) continue;
                local nt = tTile.getNextTile(d);
                if (nt.IsOccupiedByActor && ::Math.abs(nt.Level - tTile.Level) <= 1 && nt.getEntity().isAlliedWith(_actor))
                    ++adjAllies;
            }
            if (adjAllies >= 3)
                mult *= 1.22;
            else if (adjAllies >= 2)
                mult *= 1.12;
            // In Phase 2 (after Waiting), reinforce coordinated focus-fire on surrounded, armor-stripped, or wounded targets to trigger morale cascades!
            local isPhase2 = false;
            try { isPhase2 = _actor.isWaitActionSpent(); } catch (e) {}
            if (isPhase2 && (adjAllies >= 2 || hpPct <= 0.65 || (_target.getArmorMax(::Const.BodyPart.Body) > 30 && bodyArmor <= 25)))
                mult *= 1.12;
        }

        // 2b. Gen 60: Prey mark focus for Lich King / undead allies (+38%), and pure routing cleanup when 0 active enemies remain!
        if (!fleeing && _target.getSkills().hasSkill("effects.pale_prey")
            && (_actor.getFlags().has("undead") || _actor.getFaction() == ::Const.Faction.PlayerAnimals))
            mult *= 1.38;
        else if (fleeing)
        {
            local anyActiveLeft = false;
            foreach (fi, list in ::Tactical.Entities.getAllInstances())
            {
                if (list.len() == 0 || fi == _actor.getFaction() || _actor.isAlliedWith(fi)) continue;
                foreach (fe in list)
                {
                    if (fe != null && !::MSU.isNull(fe) && fe.isAlive() && !fe.isDying() && fe.isPlacedOnMap()
                        && fe.getMoraleState() != ::Const.MoraleState.Fleeing)
                    {
                        anyActiveLeft = true;
                        break;
                    }
                }
                if (anyActiveLeft) break;
            }
            if (!anyActiveLeft)
                mult *= 1.45;
        }

        // 3. Priority targets evaluated dynamically from live unit capability profile (equipped + bag weapons, perks, skills, aura, EHP).
        local tSkills = _target.getSkills();
        local tProf = this.getUnitDynamicProfile(_target);
        local fieldAvg = this.getEnemyFieldAverages(null);
        if (!fleeing)
        {
            local isPriestOrNecro = tSkills.hasSkill("actives.raise_undead") || tSkills.hasSkill("actives.horror") || tSkills.hasSkill("actives.miasma");
            local isCaster = isPriestOrNecro || tProf.IsCaster;
            // Reforged Noble Squire rule (discrete game mechanic): avoid killing RF_Squire while an enemy Knight is alive (killing Squire buffs the Knight!).
            local isSquireWithLiveKnight = false;
            try {
                if (_target.ClassName == "rf_squire") {
                    foreach (fi, list in ::Tactical.Entities.getAllInstances()) {
                        if (fi == ::Const.Faction.Player || fi == ::Const.Faction.PlayerAnimals) continue;
                        foreach (e in list) {
                            if (e != null && !::MSU.isNull(e) && e.isAlive() && !e.isDying()
                                && (e.ClassName == "knight" || e.ClassName == "rf_knight_anointed")) {
                                isSquireWithLiveKnight = true; break;
                            }
                        }
                        if (isSquireWithLiveKnight) break;
                    }
                }
            } catch (e) {}

            local isGhostOrBanshee = _target.ClassName == "ghost" || _target.ClassName == "rf_banshee" || tSkills.hasSkill("actives.ghastly_touch");
            local isGlassCannonBurst = !tProf.HasShield && !_target.isArmedWithRangedWeapon()
                && (tSkills.hasSkill("effects.berserker_rage")
                    || (tProf.OffenseScore >= ::Math.maxf(85.0, fieldAvg.AvgOff * 1.25) && bodyArmor <= 95));
            if (isSquireWithLiveKnight)
                mult *= 0.47;
            else if (tSkills.hasSkill("actives.raise_undead"))
                mult *= _skill.isRanged() ? 3.15 : 2.60;
            else if (isPriestOrNecro)
                mult *= _skill.isRanged() ? 2.30 : 1.75;
            else if (isGhostOrBanshee)
            {
                // Gen 63: Projectile ranged skills have 999+ RDef (5% hard-floor) vs Geists/Banshees -> deprioritize to 0.15x so Bows/Crossbows snipe Necromancers & Zombies!
                // For melee, evaluate multi-swing kill probability `1 - (1 - p)^nSwings` (accounting for Banshee's `perk.nine_lives`)!
                if (_skill.isRanged() && _skill.getID() != "actives.pale_weaken")
                {
                    mult *= 0.15;
                }
                else if (_actor.getTile().getDistanceTo(_target.getTile()) <= 2)
                {
                    local nSwG = ::Math.max(1, _actor.getActionPoints() / ::Math.max(1, _skill.getActionPointCost()));
                    local p1G = ::Math.maxf(0.05, ::Math.minf(0.95, hit / 100.0));
                    local pAnyHit = 1.0 - ::Math.pow(1.0 - p1G, nSwG);
                    local hasUnspentNL = false;
                    local nlSk = tSkills.getSkillByID("perk.nine_lives");
                    if (nlSk != null) { try { hasUnspentNL = !nlSk.isSpent(); } catch (eNL) { hasUnspentNL = true; } }
                    local multiBonus = (hasUnspentNL && nSwG >= 2) ? (0.35 + pAnyHit * 0.45) : (pAnyHit * 0.65 + (nSwG >= 2 ? 0.22 : 0.0));
                    mult *= 1.30 + multiBonus;
                }
            }
            else if (isCaster)
                mult *= _skill.isRanged() ? 1.70 : 1.50;
            else if (isGlassCannonBurst)
                mult *= _skill.isRanged() ? 1.68 : 1.52;
            else if (_target.isArmedWithRangedWeapon() || tProf.HasProjectileRanged)
            {
                local rBoost = ::Math.minf(0.25, ::Math.maxf(0.0, (tProf.RangedThreatScore - 1.4) * 0.14));
                mult *= (_skill.isRanged() ? 1.42 : 1.28) + rBoost;
            }
            else if (tProf.IsCommandSupport)
                mult *= 1.48;
            else if (tProf.Has2HMelee || tProf.MeleeThreat >= 1.35 || tProf.HasNet || tProf.HasTacticalPot)
            {
                local threatMult = tProf.HasShield ? 1.18 : 1.30;
                if (tProf.OffenseScore >= fieldAvg.AvgOff * 1.22)
                    threatMult += ::Math.minf(0.18, (tProf.OffenseScore / fieldAvg.AvgOff - 1.15) * 0.28);
                mult *= threatMult;
            }
            else if (_target.getFlags().has("undead") && !_target.getFlags().has("skeleton") && !isLethal
                && !tSkills.hasSkill("racial.champion") && tProf.OffenseScore < fieldAvg.AvgOff * 0.78)
            {
                // Deprioritize low-threat fodder undead when higher-threat undead / Necromancers exist on the field.
                mult *= 0.80;
            }

            // Against Ancient Dead: deprioritize shielded high-armor skeletons for ranged weapons and prioritize unshielded 2-tile Ancient Polearms!
            if (_target.getFlags().has("skeleton") && !isPriestOrNecro)
            {
                if (!tProf.HasShield && tProf.MaxMeleeReach >= 2)
                {
                    mult *= 1.38;
                }
                else if (_skill.isRanged() && bodyArmor >= 90 && _skill.getID() != "actives.throw_axe")
                {
                    local weapon = _actor.getMainhandItem();
                    local isBow = weapon != null && weapon.isWeaponType(::Const.Items.WeaponType.Bow);
                    if (isBow)
                        mult *= 0.38;
                    else if (tProf.HasShield)
                        mult *= 0.55;
                }
            }

            // 3b. Backline breach protection: prioritize any enemy within 2 tiles of our Mentor (1.85x) or archers (1.45x)!
            local targetTile = _target.getTile();
            local brothers = ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
            local breachMult = 1.0;
            foreach (bro in brothers)
            {
                if (::MSU.isNull(bro) || !bro.isAlive() || !bro.isPlacedOnMap()) continue;
                local isCh = this.isCasterRole(bro);
                if (isCh || this.isRangedRole(bro))
                {
                    if (targetTile.getDistanceTo(bro.getTile()) <= 2)
                    {
                        breachMult = ::Math.maxf(breachMult, isCh ? 1.85 : 1.45);
                    }
                }
            }
            mult *= breachMult;
        }

        // 4. Ranged weapon specialization: reward clean open shots, bows shred light armor, delete squishy 1-2 shot killers, avoid heavy shieldwall tanks.
        if (_skill.isRanged() && !isLethal)
        {
            // When a live melee threat is already within 2 tiles, discourage burning 7 AP on Aimed Shot if Quick Shot (4 AP) is available,
            // so the archer shoots FIRST at close range AND keeps enough AP left to kite safely afterwards!
            if (_skill.getID() == "actives.aimed_shot" && !this.isCasterRole(_actor))
            {
                local qs = _actor.getSkills().getSkillByID("actives.quick_shot");
                if (qs != null && !qs.isHidden() && qs.isUsable() && qs.isAffordable())
                {
                    local enemies = this.collectEnemies(_actor, null);
                    if (this.nearestLiveBacklineThreatDist(_actor, enemies) <= 2)
                    {
                        local stepAP = 2;
                        try { stepAP = ::Math.max(2, _actor.getActionPointCosts()[_actor.getTile().Type]); } catch (e) {}
                        if (_actor.getActionPoints() - _skill.getActionPointCost() < stepAP * 2)
                            mult *= 0.25;
                    }
                }
            }
            if (_target.getTile().getZoneOfControlCountOtherThan(_target.getAlliedFactions()) == 0)
                mult *= 1.24;
            // Gen 38: Obstructed Line-of-Fire & Crowd-Center Scatter Expected Value (archery / crossbow / throwing):
            // When line of fire is blocked by an ENEMY (not an ally) or target stands in a dense enemy cluster (0 adjacent allies),
            // missed/stray projectiles hit adjacent enemies at ~75% hitchance -> actively prefer shooting into the enemy crowd
            // rather than shooting isolated obstructed front targets or through our own brothers!
            local myT = _actor.getTile();
            local tT = _target.getTile();
            local shotDist = myT.getDistanceTo(tT);
            local adjClusterEnemies = 0;
            local adjClusterAllies = 0;
            local enemyLoFBlocker = false;
            local allyLoFBlocker = false;
            for (local sd = 0; sd < 6; ++sd)
            {
                if (!tT.hasNextTile(sd)) continue;
                local nt = tT.getNextTile(sd);
                if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - tT.Level) > 1) continue;
                local occ = nt.getEntity();
                if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying() || occ.getID() == _actor.getID()) continue;
                local inFront = (nt.getDistanceTo(myT) < shotDist);
                if (occ.isAlliedWith(_actor))
                {
                    ++adjClusterAllies;
                    if (inFront) allyLoFBlocker = true;
                }
                else if (occ.getMoraleState() != ::Const.MoraleState.Fleeing)
                {
                    ++adjClusterEnemies;
                    if (inFront) enemyLoFBlocker = true;
                }
            }
            local strongEnemyScatter = (enemyLoFBlocker && !allyLoFBlocker && adjClusterAllies == 0 && adjClusterEnemies >= 2);
            if (enemyLoFBlocker && !allyLoFBlocker)
            {
                if (adjClusterAllies == 0)
                    mult *= 1.0 + ::Math.minf(0.42, 0.14 * adjClusterEnemies);
                else if (adjClusterAllies == 1 && adjClusterEnemies >= 3)
                    mult *= 1.12;
            }
            else if (!allyLoFBlocker && adjClusterAllies == 0 && adjClusterEnemies >= 2 && hit < 75)
            {
                mult *= 1.0 + ::Math.minf(0.22, 0.07 * adjClusterEnemies);
            }
            else if (allyLoFBlocker && !fleeing && !_actor.getSkills().hasSkill("perk.rf_through_the_ranks")
                && !_actor.getSkills().hasSkill("effects.rf_take_aim"))
            {
                // Shooting through our own brother WITHOUT Through the Ranks risks friendly fire; steer toward clear or enemy-clustered targets instead!
                if (hit < 40)
                    mult *= 0.65;
                else if (hit < 65)
                    mult *= 0.78;
            }
            local weapon = _actor.getMainhandItem();
            local isBow = weapon != null && weapon.isWeaponType(::Const.Items.WeaponType.Bow);
            if (tSkills.hasSkill("effects.shieldwall"))
                mult *= strongEnemyScatter ? 0.72 : 0.46;
            // Relative hit-chance targeting (already incorporates our RSk - foe.RDef + height + shield + cover):
            // avoid dumping shots into <30% isolated brick walls, while allowing enemy-blocked crowd scatter shots!
            if (hit < 30 && !strongEnemyScatter)
                mult *= 0.55;
            else if (hit < 42 && _target.isArmedWithShield() && !strongEnemyScatter)
                mult *= 0.70;
            else if (hit >= 65 && !fleeing)
                mult *= 1.15;
            if (isBow)
            {
                if (bodyArmor <= 90)
                    mult *= 1.35;
                else if (bodyArmor >= 170)
                    mult *= 0.66;
            }
            else if (bodyArmor >= 220 && _target.isArmedWithShield())
            {
                mult *= 0.65;
            }
            // Extra ranged snipe priority on light-armor high-damage chargers/berserkers & 2-shot kills (Goblins, Berserkers, Arbalesters, Shamans).
            if (bodyArmor <= 80 && !fleeing)
            {
                if (tProf.MeleeThreat >= 1.25 || tSkills.hasSkill("actives.charge")
                    || tSkills.hasSkill("actives.werewolf_bite") || tSkills.hasSkill("effects.berserker_rage"))
                    mult *= 1.32;
                if (expectedHP > 0.0 && hp <= expectedHP * 1.55 && hit >= 45)
                    mult *= 1.32;
            }
        }

        // 5. Avoid feeding free Riposte counterattacks or wasting melee swings on Shieldwall / ultra-heavy shielded tanks; boost Knock Out stuns on heavy threats.
        if (!_skill.isRanged() && !isLethal)
        {
            if (tSkills.hasSkill("effects.riposte"))
                mult *= 0.48;
            if (tSkills.hasSkill("effects.shieldwall") && _skill.getID() != "actives.split_shield" && hit < 60)
                mult *= 0.46;
            // Relative hit-chance targeting via engine getHitchance (already fuses our MSk - foe.MDef + real-time surround bonus + height):
            // low-hit brothers pivot away from turtle walls, while high-MSk/surrounding attackers smash right through!
            local sid = _skill.getID();
            local isArmorBreaker = sid == "actives.split_shield" || sid == "actives.destroy_armor" || sid == "actives.crush_armor"
                || sid == "actives.smite" || sid == "actives.shatter" || sid == "actives.rf_pummel";
            if (sid != "actives.split_shield" && sid != "actives.knock_out")
            {
                if (hit < 30)
                    mult *= 0.52;
                else if (hit < 45 && _target.isArmedWithShield() && !tSkills.hasSkill("effects.shieldwall"))
                    mult *= 0.68;
                else if (hit >= 70)
                    mult *= 1.15;
            }
            // Deprioritize ultra-heavy armored shield tanks for normal blades/spears, EXCEPT armor-shredding Hammers (smite/shatter/rf_pummel) which LOVE heavy armor!
            if (isArmorBreaker && bodyArmor >= 140)
                mult *= 1.22;
            else if (bodyArmor >= 200 && _target.isArmedWithShield() && !isArmorBreaker)
                mult *= 0.72;
            // Gen 62 (`focus_cracked_armor` + `g62_necro_hills_tactics`):
            // Cleaver/Sword/Spear shred cracked/light armor (<= 60); melee units finish adjacent Necromancers (d == 1) & close Geists (d <= 2) cleanly!
            if (!fleeing && !isLethal)
            {
                local mhW = _actor.getMainhandItem();
                if (mhW != null && bodyArmor <= 60
                    && (mhW.isWeaponType(::Const.Items.WeaponType.Cleaver) || mhW.isWeaponType(::Const.Items.WeaponType.Sword) || mhW.isWeaponType(::Const.Items.WeaponType.Spear)))
                {
                    mult *= 1.16;
                }
            }
            if (!fleeing)
            {
                local dMelee = _actor.getTile().getDistanceTo(_target.getTile());
                if ((tSkills.hasSkill("actives.raise_undead") || tSkills.hasSkill("actives.possess_undead")) && dMelee == 1)
                    mult *= 1.18;
                else if ((_target.ClassName == "ghost" || _target.ClassName == "rf_banshee") && dMelee <= 2)
                    mult *= 1.22;
            }
            // Avoid wasting -15% hitchance Puncture on low-armor enemies where normal Stab deals more reliable damage.
            if (sid == "actives.puncture" && bodyArmor < 80)
                mult *= 0.22;
            // Role-differentiated focus: shieldbearers pin heavy elites; unshielded DPS melt fragile/weaker targets first.
            if (!fleeing)
            {
                local targetElite = this.enemyEliteScore(_target, null);
                if (::BGP.hasShield(_actor))
                {
                    if (targetElite >= 1.5)
                        mult *= 1.24;
                }
                else
                {
                    if (this.isFragileHighThreat(_target, null) && targetElite < 1.8)
                        mult *= 1.22;
                    else if (targetElite >= 1.8 && hp >= 100 && bodyArmor >= 75)
                        mult *= 0.86;
                }
            }
            if (sid == "actives.knock_out" || sid == "actives.strike_down")
            {
                if (!fleeing && !_target.getCurrentProperties().IsImmuneToStun && !_target.getCurrentProperties().IsStunned)
                {
                    local heavy = tProf.Has2HMelee || tProf.MeleeThreat >= 1.30 || tProf.IsCommandSupport
                        || tSkills.hasSkill("racial.champion") || tSkills.hasSkill("effects.berserker_rage");
                    mult *= heavy ? 1.25 : 0.45;
                    // Turn-order stun discipline: stunning an unacted heavy enemy before they swing denies their entire turn!
                    if (!stLive.CanActThisRound)
                        mult *= 0.45;
                    else if (stLive.TurnsUntil <= 4)
                        mult *= 1.18;
                }
                else
                {
                    mult *= 0.25;
                }
            }
        }

        // 5b. Gen 36 Slot-Denial / Crippled-Blocker Preservation:
        // When a pressured frontline actor is surrounded (zoc >= 2) and considering finishing a weak/crippled adjacent blocker
        // whose tile would immediately be filled by a much stronger fresh enemy behind it, softly shift focus onto the healthy adjacent threat!
        if (!_skill.isRanged() && !fleeing && (isLethal || hpPct <= 0.42))
        {
            local myT = _actor.getTile();
            if (myT.getDistanceTo(_target.getTile()) == 1 && myT.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) >= 2)
            {
                local repPen = this.computeReplacementThreatPenalty(_actor, _target, null);
                if (repPen >= 10.0)
                {
                    local damp = ::Math.maxf(0.58, 1.0 - repPen * 0.011);
                    mult *= damp;
                }
            }
        }

        return _score * mult;
    },

    function isHeavyMeleeThreat( _foe, _defender = null )
    {
        if (!this.isDangerousMeleeEnemy(_foe))
            return false;
        local prof = this.getUnitDynamicProfile(_foe);
        if (prof.Has2HMelee && prof.MaxMeleeReach <= 1)
            return true;
        local skills = _foe.getSkills();
        if (skills.hasSkill("actives.charge") || skills.hasSkill("actives.line_breaker")
            || skills.hasSkill("racial.champion") || skills.hasSkill("actives.warcry"))
            return true;
        local avg = this.getEnemyFieldAverages(null);
        if (prof.MeleeThreat >= 1.35 || (prof.OffenseScore >= avg.AvgOff * 1.18 && prof.EffectiveEHP >= avg.AvgEHP * 1.10))
            return true;
        local st = this.enemyLiveStats(_foe);
        local relHit = _defender != null ? this.enemyEffectiveHitOn(_foe, _defender) : this.enemySquadThreat(_foe, null).MaxHit;
        if (relHit >= 58 && !st.IsExhausted && prof.MeleeThreat >= 0.95)
            return true;
        return prof.EffectiveEHP >= ::Math.maxf(260.0, avg.AvgEHP * 1.35);
    },

    function hasHeavyMeleeAdjacent( _actor, _enemies )
    {
        local origin = _actor.getTile();
        foreach (foe in _enemies)
        {
            if (!this.isHeavyMeleeThreat(foe))
                continue;
            local ft = foe.getTile();
            if (origin.getDistanceTo(ft) == 1 && ::Math.abs(origin.Level - ft.Level) <= 1)
                return true;
        }
        return false;
    },

    // Detect imminent Orc Charge / Warrior Push (distance 2-3 unengaged) so frontliners can pre-cast Indomitable for Stun/Push immunity!
    function hasIncomingChargerWithin( _actor, _enemies, _maxDist )
    {
        local origin = _actor.getTile();
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            local ft = foe.getTile();
            local d = origin.getDistanceTo(ft);
            if (d < 2 || d > _maxDist)
                continue;
            if (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) > 0)
                continue;
            local skills = foe.getSkills();
            if (skills.hasSkill("actives.charge") || skills.hasSkill("actives.line_breaker"))
                return true;
        }
        return false;
    },

    // Find the best 1H melee weapon stashed in the backpack for a ranged brother caught in enemy ZoC.
    function findBestBagMeleeWeapon( _actor )
    {
        local bag = _actor.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag);
        local best = null;
        local bestVal = -1;
        foreach (item in bag)
        {
            if (item == null || !item.isItemType(::Const.Items.ItemType.MeleeWeapon))
                continue;
            local v = item.getValue();
            if (v > bestVal)
            {
                bestVal = v;
                best = item;
            }
        }
        return best;
    },

    // Smart weapon swapping for Crossbow/Bow + Throwing hybrids (especially Reforged perk.rf_hybridization / Quick Hands):
    // 1. Crossbow/Bow -> Throwing (free 0-AP swap): after firing Crossbow (now unloaded) or when Crossbow is unloaded
    //    and a live enemy is within 2-4 tiles with >= 4 AP left, swap free and throw Javelins/Axes (enabling Shoot + Free Swap + Throw
    //    or Unloaded -> Free Swap -> Throw x2 in one turn). Also swaps Bow -> Throwing vs armored/skeleton close targets.
    // 2. Throwing -> next Throwing bundle or back to Crossbow/Bow: immediately replace empty 0-ammo bundles; free-swap back
    //    to Crossbow/Bow when no targets remain in 4-tile throwing range (or when 3 AP left + loaded Crossbow in bag).
    function findHybridRangedSwap( _actor, _info )
    {
        if (!this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local items = _actor.getItems();
        local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        local curOff = items.getItemAtSlot(::Const.ItemSlot.Offhand);
        if (curMain == null || !curMain.isItemType(::Const.Items.ItemType.RangedWeapon))
            return null;

        local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
        if (bag.len() == 0)
            return null;

        local ap = _actor.getActionPoints();
        local isHoldingThrow = false;
        try { isHoldingThrow = curMain.isWeaponType(::Const.Items.WeaponType.Throwing); } catch (e) {}

        // Gen 56.1 Hybrid Throwing Range (`2..4` tiles base max range; never inflate by `+ myTile.Level` to 5-7 tiles where Reforged imposes -15%..-45% hit!):
        local throwMaxRng = 4;
        local vision = _actor.getCurrentProperties().getVision();
        local closeLive = 0;
        local closeNonSkel = 0;
        local closeArmoredOrSkel = 0;
        local closeSkel = 0;
        local longLive = 0;
        local anyLive = 0;
        foreach (foe in _info.Enemies)
        {
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < 2) continue;
            local active = foe.getMoraleState() != ::Const.MoraleState.Fleeing;
            if (active) ++anyLive;
            if (d <= throwMaxRng && (active || anyLive == 0))
            {
                if (!myTile.hasLineOfSightTo(ft, vision)) continue;
                ++closeLive;
                if (foe.getFlags().has("skeleton"))
                {
                    ++closeSkel;
                    ++closeArmoredOrSkel;
                }
                else
                {
                    ++closeNonSkel;
                    if (foe.getArmor(::Const.BodyPart.Body) >= 120)
                        ++closeArmoredOrSkel;
                }
            }
            if (d >= 5 && d <= 7 + ::Math.max(0, myTile.Level - ft.Level) && active)
                ++longLive;
        }

        // Locate best loaded Throwing bundle and best usable Crossbow/Bow in backpack.
        local bestThrow = null;
        local bestThrowScore = -1.0;
        local bestLongRanged = null;
        local bestLongLoaded = false;
        local bestLongScore = -1.0;
        foreach (it in bag)
        {
            if (it == null || !it.isItemType(::Const.Items.ItemType.Weapon))
                continue;
            local isThrow = false;
            try { isThrow = it.isWeaponType(::Const.Items.WeaponType.Throwing); } catch (e) {}
            if (isThrow)
            {
                local ammo = 0;
                try { ammo = it.getAmmo(); } catch (e) {}
                if (ammo <= 0) continue;
                local sc = it.getValue().tofloat();
                local isAxe = false;
                try { isAxe = it.isWeaponType(::Const.Items.WeaponType.Axe); } catch (e) {}
                if (closeSkel > 0 && isAxe) sc += 5000.0;
                else if (closeSkel == 0 && !isAxe) sc += 1000.0;
                if (sc > bestThrowScore) { bestThrowScore = sc; bestThrow = it; }
            }
            else if (it.isItemType(::Const.Items.ItemType.RangedWeapon) && this.hasUsableRangedAmmo(_actor, it))
            {
                local loaded = false;
                try { loaded = it.isLoaded(); } catch (e) {}
                local sc = it.getValue().tofloat() + (loaded ? 3000.0 : 0.0);
                if (sc > bestLongScore) { bestLongScore = sc; bestLongRanged = it; bestLongLoaded = loaded; }
            }
        }

        // Minimum AP needed for one throw (2 AP if Reforged Opportunist is primed/active on turns 1-2, otherwise 4 AP).
        local minThrowAP = 4;
        local opp = _actor.getSkills().getSkillByID("perk.rf_opportunist");
        if (opp != null)
        {
            try {
                if (opp.m.IsPrimed) minThrowAP = 0;
                else if (opp.m.AttacksRemaining > 0 && opp.m.TurnsRemaining > 0) minThrowAP = 2;
            } catch (e) {}
        }

        // Case 1: Currently holding Crossbow/Bow/Firearm -> consider swap to loaded Throwing weapon.
        if (!isHoldingThrow)
        {
            if (bestThrow == null)
                return null;
            local curHasAmmo = this.hasUsableRangedAmmo(_actor, curMain);
            local bestThrowIsAxe = false;
            try { bestThrowIsAxe = bestThrow.isWeaponType(::Const.Items.WeaponType.Axe); } catch (e) {}
            // Never swap to piercing Javelins when only Ancient Skeletons (heavy pierce resistance) are in range
            // UNLESS our Crossbow/Bow is completely out of ammo (otherwise the brother stands Idle at 9 AP forever!).
            local validThrowClose = bestThrowIsAxe ? closeLive : closeNonSkel;
            if (curHasAmmo && validThrowClose == 0)
                return null;
            if (!curHasAmmo && anyLive == 0 && closeLive == 0)
                return null;
            local swapList = [curMain, bestThrow];
            if (!items.isActionAffordable(swapList))
                return null;
            local swapAP = items.getActionCost(swapList);
            // Require 0-AP free swap (perk.rf_hybridization / perk.quick_hands) unless current ranged weapon is completely out of ammo.
            if (swapAP > 0 && curHasAmmo)
                return null;
            if (curHasAmmo && ap - swapAP < minThrowAP)
                return null;
            if (curHasAmmo && (_actor.getFatigueMax() - _actor.getFatigue()) < 12)
                return null;

            local isCrossbowOrGun = false;
            local isBow = false;
            try {
                isCrossbowOrGun = curMain.isWeaponType(::Const.Items.WeaponType.Crossbow) || curMain.isWeaponType(::Const.Items.WeaponType.Firearm);
                isBow = curMain.isWeaponType(::Const.Items.WeaponType.Bow);
            } catch (e) {}

            local shouldSwap = !curHasAmmo;
            if (!shouldSwap && isCrossbowOrGun)
            {
                // Shoot loaded Crossbow FIRST (3 AP -> becomes unloaded); then immediately free-swap & Throw with remaining >= 4 AP!
                // If Crossbow starts the turn unloaded, free-swap immediately to Throw x2 instead of spending 4 AP reloading!
                local loaded = false;
                try { loaded = curMain.isLoaded(); } catch (e) {}
                if (!loaded)
                    shouldSwap = true;
            }
            else if (!shouldSwap && isBow)
            {
                // Swap Bow -> Throwing when close targets are armored or skeletons (or Throwing Mastery gives huge close-range burst).
                if (closeArmoredOrSkel > 0 || _actor.getSkills().hasSkill("perk.mastery.throwing"))
                    shouldSwap = true;
            }
            if (shouldSwap)
                return { Weapon = bestThrow, Score = curHasAmmo ? 685.0 : 715.0, EmptyBundle = !curHasAmmo };
            return null;
        }

        // Case 2: Currently holding a Throwing weapon.
        local curAmmo = 0;
        try { curAmmo = curMain.getAmmo(); } catch (e) {}

        // 2a. Current Throwing bundle is empty (0 ammo): replace with another loaded bundle or switch back to Crossbow/Bow.
        if (curAmmo <= 0)
        {
            local targetWep = (bestThrow != null && closeLive > 0) ? bestThrow : (bestLongRanged != null ? bestLongRanged : bestThrow);
            if (targetWep == null)
                return null;
            if (curOff != null && targetWep.getBlockedSlotType() == ::Const.ItemSlot.Offhand && this.emptyBagSlots(items) <= 0)
                return null;
            local swapList = (curOff != null && targetWep.getBlockedSlotType() == ::Const.ItemSlot.Offhand) ? [curMain, curOff, targetWep] : [curMain, targetWep];
            if (!items.isActionAffordable(swapList))
                return null;
            return { Weapon = targetWep, Score = 720.0, EmptyBundle = true };
        }

        // 2b. Current Throwing bundle still has ammo: free-swap back to Crossbow/Bow if:
        //   - No valid target in throwing range (e.g. only pierce-resistant Skeletons for Javelins) AND enemies exist at range, OR
        //   - Cannot afford another throw (ap == 3 < minThrowAP) AND bag holds a LOADED Crossbow ready to fire for 3 AP!
        if (bestLongRanged != null)
        {
            local curIsAxe = false;
            try { curIsAxe = curMain.isWeaponType(::Const.Items.WeaponType.Axe); } catch (e) {}
            local curValidClose = curIsAxe ? closeLive : closeNonSkel;
            if (curOff != null && bestLongRanged.getBlockedSlotType() == ::Const.ItemSlot.Offhand && this.emptyBagSlots(items) <= 0)
                return null;
            local swapList = (curOff != null && bestLongRanged.getBlockedSlotType() == ::Const.ItemSlot.Offhand) ? [curMain, curOff, bestLongRanged] : [curMain, bestLongRanged];
            if (items.isActionAffordable(swapList))
            {
                local swapAP = items.getActionCost(swapList);
                if (swapAP == 0)
                {
                    if (curValidClose == 0 && (longLive > 0 || closeSkel > 0) && ap >= 3)
                        return { Weapon = bestLongRanged, Score = 680.0, EmptyBundle = false };
                    if (ap < minThrowAP && ap >= 3 && bestLongLoaded && (closeLive > 0 || longLive > 0))
                        return { Weapon = bestLongRanged, Score = 680.0, EmptyBundle = false };
                }
            }
        }
        return null;
    },

    // Count unengaged dangerous melee enemies at distance 2 (about to step in and surround our Shieldbearer).
    function countUnengagedMeleeAtDist2( _actor, _enemies )
    {
        local origin = _actor.getTile();
        local n = 0;
        foreach (foe in _enemies)
        {
            if (!this.isDangerousMeleeEnemy(foe))
                continue;
            local ft = foe.getTile();
            if (origin.getDistanceTo(ft) == 2 && ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0)
                ++n;
        }
        return n;
    },

    // Check if an enemy can genuinely reach/strike our backliner from <= 2 tiles (either UNENGAGED and not rooted/netted, or polearm/2-tile weapon, or Wolfrider/Footwork).
    function isLiveBacklineThreat( _foe )
    {
        if (!this.isDangerousMeleeEnemy(_foe))
            return false;
        local ft = _foe.getTile();
        if (_foe.getIdealRange() >= 2)
            return true;
        if (_foe.getCurrentProperties().IsRooted || _foe.getSkills().hasSkill("effects.net"))
            return false;
        if (ft.getZoneOfControlCountOtherThan(_foe.getAlliedFactions()) == 0)
            return true;
        local s = _foe.getSkills();
        return s.hasSkill("actives.footwork") || s.hasSkill("actives.werewolf_bite");
    },

    // Rate whether a live melee threat near Mentor is truly dangerous (high burst/elite/polearm/swarm/hurt-or-fragile Mentor)
    // vs a lone low-threat fodder unit (Zombie, Ancient Auxiliary, Goblin Skirmisher) that a healthy armored/Nimble Mentor can tolerate briefly.
    function isHighBacklineThreat( _actor, _foe, _info )
    {
        if (_actor.getHitpointsPct() <= 0.65)
            return true;
        local aSkills = _actor.getSkills();
        if (!aSkills.hasSkill("perk.nimble") && !aSkills.hasSkill("perk.battle_forged")
            && _actor.getArmor(::Const.BodyPart.Body) < 70)
            return true;
        if (this.isHeavyMeleeThreat(_foe) || this.enemyEliteScore(_foe, _info) >= 1.2)
            return true;
        if (_foe.getIdealRange() >= 2)
            return true;
        local cn = _foe.ClassName;
        if (cn == "ghost" || cn == "rf_banshee")
            return true;
        local prof = this.getUnitDynamicProfile(_foe);
        if (prof.MeleeThreat >= 1.15 || prof.Has2HMelee)
            return true;
        local fs = _foe.getSkills();
        return fs.hasSkill("actives.ghastly_touch") || fs.hasSkill("actives.werewolf_bite") || fs.hasSkill("effects.berserker_rage");
    },

    function assessBacklineThreat( _actor, _info )
    {
        local myTile = _actor.getTile();
        local nearestDist = 99;
        local nearestTile = null;
        local highNearestDist = 99;
        local highNearestTile = null;
        local closeCount2 = 0;
        foreach (foe in _info.Enemies)
        {
            if (!this.isLiveBacklineThreat(foe))
                continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < nearestDist) { nearestDist = d; nearestTile = ft; }
            if (d <= 2) ++closeCount2;
            if (this.isHighBacklineThreat(_actor, foe, _info) && d < highNearestDist)
            {
                highNearestDist = d;
                highNearestTile = ft;
            }
        }
        // Two or more live melee threats within 2 tiles always escalate to urgent high threat.
        local urgentHigh = (highNearestDist <= 2) || (closeCount2 >= 2);
        local unscreenedHigh3 = (!urgentHigh && highNearestDist == 3 && highNearestTile != null
            && this.countScreenBlockersBetween(myTile, _actor, highNearestTile).Blockers == 0);
        return {
            NearestDist = nearestDist,
            NearestTile = nearestTile,
            HighDist = highNearestDist,
            HighTile = highNearestTile,
            CloseCount2 = closeCount2,
            UrgentHigh = urgentHigh,
            UnscreenedHigh3 = unscreenedHigh3,
            LowThreatClose = (!urgentHigh && nearestDist <= 2)
        };
    },

    function nearestLiveBacklineThreatDist( _actor, _enemies )
    {
        local origin = _actor.getTile();
        local best = 99;
        foreach (foe in _enemies)
        {
            if (!this.isLiveBacklineThreat(foe))
                continue;
            local d = origin.getDistanceTo(foe.getTile());
            if (d < best)
                best = d;
        }
        return best;
    },

    function nearestEnemyArcherDist( _tile, _enemies )
    {
        local best = 99;
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || !foe.isArmedWithRangedWeapon())
                continue;
            local w = foe.getMainhandItem();
            if (w != null && w.isItemType(::Const.Items.ItemType.Ammo))
                continue;
            local d = _tile.getDistanceTo(foe.getTile());
            if (d < best)
                best = d;
        }
        return best;
    },

    // Check if adjacent allies (exact Battle Brothers dist == 1 soft ranged cover: +50% obstruction) block enemy shooters' line of fire to _tile.
    // Note: an ally at dist == 2 does NOT grant BB ranged cover! Require zero unobstructed shooters within 7 tiles and >= 75% covered overall.
    function hasRangedCoverAt( _tile, _actor, _enemies, _maxDist = 9 )
    {
        local shooters = [];
        foreach (foe in _enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || !foe.isArmedWithRangedWeapon())
                continue;
            local w = foe.getMainhandItem();
            if (w != null && w.isItemType(::Const.Items.ItemType.Ammo))
                continue;
            local ft = foe.getTile();
            local d = _tile.getDistanceTo(ft);
            if (d <= _maxDist)
                shooters.push({ Tile = ft, Dist = d });
        }
        if (shooters.len() == 0)
            return true;

        local adjBlockers = [];
        for (local dir = 0; dir < 6; ++dir)
        {
            if (!_tile.hasNextTile(dir)) continue;
            local nt = _tile.getNextTile(dir);
            if (!nt.IsOccupiedByActor) continue;
            local occ = nt.getEntity();
            if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying()) continue;
            if (occ.getID() != _actor.getID() && occ.isAlliedWith(_actor))
                adjBlockers.push(nt);
        }
        if (adjBlockers.len() == 0)
            return false;

        local covered = 0;
        local uncoveredClose = 0;
        foreach (sh in shooters)
        {
            local isBlocked = false;
            foreach (bt in adjBlockers)
            {
                if (bt.getDistanceTo(sh.Tile) < sh.Dist)
                {
                    isBlocked = true;
                    break;
                }
            }
            if (isBlocked)
                ++covered;
            else if (sh.Dist <= 7)
                ++uncoveredClose;
        }
        return uncoveredClose == 0 && covered * 4 >= shooters.len() * 3;
    },

    // Find the lowest AP cost among currently usable & affordable ranged weapon attacks with at least one valid target in sight/range.
    function findCheapestUsableRangedAP( _actor, _info )
    {
        local myTile = _actor.getTile();
        local bestAP = null;
        foreach (s in _actor.getSkills().m.Skills)
        {
            if (s == null || !s.m.IsActive || !s.m.IsAttack || !s.m.IsTargeted || !s.m.IsRanged || !s.m.IsWeaponSkill)
                continue;
            if (s.isHidden() || !s.isUsable() || !s.isAffordable())
                continue;
            local cost = s.getActionPointCost();
            if (bestAP != null && cost >= bestAP)
                continue;
            local maxR = s.getMaxRange();
            local minR = s.getMinRange();
            local hasTarget = false;
            foreach (foe in _info.Enemies)
            {
                local ft = foe.getTile();
                local d = myTile.getDistanceTo(ft);
                if (d < minR || d > maxR + ::Math.max(0, myTile.Level - ft.Level)) continue;
                local ok = false;
                try { ok = s.isUsableOn(ft, myTile); } catch (e) { ok = false; }
                if (ok) { hasTarget = true; break; }
            }
            if (hasTarget)
                bestAP = cost;
        }
        return bestAP;
    },

    // Find a safe kiting/ally-screened tile for backline casters and ranged units under melee or sniper pressure.
    function findBacklineSafeTile( _behavior, _actor, _info )
    {
        local myTile = _actor.getTile();
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local isCaster = this.isCasterRole(_actor);
        if (_actor.getCurrentProperties().IsRooted)
            return null;

        local threat = this.assessBacklineThreat(_actor, _info);
        local curMeleeDist = threat.NearestDist;
        local nearestThreatTile = threat.HighTile != null ? threat.HighTile : threat.NearestTile;
        local curScreen = (isCaster && nearestThreatTile != null)
            ? this.countScreenBlockersBetween(myTile, _actor, nearestThreatTile)
            : { Blockers = 1, Strong = 0 };
        local meleeDanger = isCaster
            ? (threat.UrgentHigh || threat.UnscreenedHigh3 || threat.LowThreatClose)
            : (curMeleeDist <= 2);
        local curArcherDist = isCaster ? this.nearestEnemyArcherDist(myTile, _info.Enemies) : 99;
        local isGoblinPoisoned = isCaster && _actor.getSkills().hasSkill("effects.goblin_poison");
        // Gen 46: Raise Mentor sniper-retreat HP threshold (0.55 -> 0.72) and treat close-range enemy shooters (<= 5 tiles, e.g. Take Aim Crossbows)
        // as cover-saturated so Mentor kites out of point-blank sniper focus before dropping to lethal HP!
        local lowHpMentor = isCaster && (_actor.getHitpointsPct() < 0.72 || (isGoblinPoisoned && _actor.getHitpointsPct() < 0.82));
        local sniperRange = _info.EnemyProjectileRanged >= 5.0 ? (lowHpMentor ? 9 : 8) : 7;
        local hasCoverNow = isCaster ? this.hasRangedCoverAt(myTile, _actor, _info.Enemies, sniperRange) : true;
        local coverSaturated = isCaster && ((_info.EnemyProjectileRanged >= 10.0 && curArcherDist <= 7)
            || (_info.EnemyProjectileRanged >= 4.0 && curArcherDist <= 5));
        local sniperDanger = isCaster && _info.EnemyProjectileRanged >= 2.0 && curArcherDist <= sniperRange && (!hasCoverNow || lowHpMentor || coverSaturated);

        if (!meleeDanger && !sniperDanger)
            return null;

        // Threat-tiered AP budget:
        // - Mentor (caster): safety first (urgent high -> 6 AP; unscreened dist 3 -> 4 AP; healthy sniper/coverSaturated/fodder -> 2 AP).
        // - Non-caster Ranged (Bow/Crossbow/Throwing): SHOOT FIRST at closer distance for higher hit chance (+ Throwing Mastery dist-2 dmg
        //   & kill/Berserk chance!) whenever remaining AP after shooting still covers terrain escape cost, THEN kite immediately afterwards!
        local maxMoveAP = 0;
        if (isCaster)
        {
            if (threat.UrgentHigh)
                maxMoveAP = ::Math.min(ap, 6);
            else if (threat.UnscreenedHigh3)
                maxMoveAP = ::Math.min(ap, 4);
            else if (threat.LowThreatClose && !sniperDanger)
                maxMoveAP = ::Math.min(ap, 2);
            else if (sniperDanger && !lowHpMentor)
                maxMoveAP = ::Math.min(ap, 2);
            else
                maxMoveAP = ap >= 7 ? 4 : (ap <= 2 ? ap : ::Math.min(ap - 3, 2));
        }
        else
        {
            local stepAP = 2;
            try { stepAP = ::Math.max(2, _actor.getActionPointCosts()[myTile.Type]); } catch (e) {}
            local needEscapeAP = threat.UrgentHigh ? (stepAP * 2) : stepAP;
            local cheapRangedAP = this.findCheapestUsableRangedAP(_actor, _info);
            // Shoot FIRST at dist <= 2 if we have a usable ranged attack AND enough AP left afterwards to retreat safely!
            if (cheapRangedAP != null && ap - cheapRangedAP >= needEscapeAP)
                return null;
            // Also allow free-swap Crossbow -> Throwing at dist 2 when non-urgent and remaining AP still leaves a 1-tile step (e.g. 6 AP -> 4 AP Throw -> 2 AP kite).
            if (cheapRangedAP == null && !threat.UrgentHigh && ap >= 4 + needEscapeAP)
            {
                local hSwap = this.findHybridRangedSwap(_actor, _info);
                if (hSwap != null && !hSwap.EmptyBundle)
                    return null;
            }
            maxMoveAP = threat.UrgentHigh ? ::Math.min(ap, stepAP * 2) : ::Math.min(ap, stepAP);
        }
        if (maxMoveAP < 2)
            return null;

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxMoveAP >= 4 ? 2 : 1);
        local bestTile = null;
        local bestScore = -9999.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID)
                continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
                continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor))
                continue;
            if (!navigator.findPath(myTile, dest, settings, 0))
                continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > maxMoveAP)
                continue;

            local minMeleeDist = 99;
            local destNearestThreat = null;
            foreach (foe in _info.Enemies)
            {
                if (!this.isLiveBacklineThreat(foe))
                    continue;
                local ft = foe.getTile();
                local d = dest.getDistanceTo(ft);
                if (d < minMeleeDist) { minMeleeDist = d; destNearestThreat = ft; }
            }
            local newArcherDist = isCaster ? this.nearestEnemyArcherDist(dest, _info.Enemies) : 99;
            local newCover = isCaster ? this.hasRangedCoverAt(dest, _actor, _info.Enemies, sniperRange) : false;
            local newScreen = (isCaster && destNearestThreat != null)
                ? this.countScreenBlockersBetween(dest, _actor, destNearestThreat)
                : { Blockers = 0, Strong = 0 };

            // Allow stepping behind a friendly blocker at same distance if we were unscreened at dist 3, otherwise require more distance.
            if (meleeDanger && minMeleeDist < curMeleeDist)
                continue;
            if (meleeDanger && minMeleeDist == curMeleeDist && !(newScreen.Blockers > curScreen.Blockers && minMeleeDist >= 3))
                continue;
            if (!meleeDanger && sniperDanger)
            {
                if (minMeleeDist <= 2) continue;
                if (newArcherDist <= curArcherDist && (coverSaturated || !(newCover && !hasCoverNow))) continue;
            }

            // Gen 38b Ally-Hugging Kite: strongly prefer arcing behind nearby melee/shield/Rotation/soon-to-free allies
            // (so brothers who finish off adjacent enemies or hold Rotation can immediately step in to guard Mentor!),
            // rather than retreating straight backward into an isolated corner!
            local nearAllies = 0;
            local adjAllies = 0;
            local nearestAllyDist = 99;
            local peelSupportBonus = 0.0;
            local openExits = 0;
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() == _actor.getID()) continue;
                if (this.isRangedRole(bro) || this.isCasterRole(bro)) continue;
                local bt = bro.getTile();
                local d = dest.getDistanceTo(bt);
                if (d < nearestAllyDist) nearestAllyDist = d;
                if (d <= 2)
                {
                    ++nearAllies;
                    if (d == 1) ++adjAllies;
                    local broHealthy = bro.getHitpointsPct() >= 0.45;
                    if (broHealthy)
                    {
                        if (::BGP.hasShield(bro))
                            peelSupportBonus += (d == 1 ? 8.0 : 5.0);
                        if (bro.getSkills().hasSkill("actives.rotation"))
                            peelSupportBonus += (d == 1 ? 12.0 : 7.0);
                        local bZoc = bt.getZoneOfControlCountOtherThan(bro.getAlliedFactions());
                        if (bZoc == 0)
                        {
                            // Free ally can immediately step in to intercept pursuers!
                            peelSupportBonus += (d == 1 ? 9.0 : 6.0);
                        }
                        else
                        {
                            // Check if this ally is about to finish off a wounded adjacent enemy and free up to guard Mentor!
                            for (local bd = 0; bd < 6; ++bd)
                            {
                                if (!bt.hasNextTile(bd)) continue;
                                local bnt = bt.getNextTile(bd);
                                if (!bnt.IsOccupiedByActor) continue;
                                local bOcc = bnt.getEntity();
                                if (bOcc != null && !::MSU.isNull(bOcc) && bOcc.isAlive() && !bOcc.isAlliedWith(_actor) && bOcc.getHitpointsPct() <= 0.45)
                                {
                                    peelSupportBonus += (d == 1 ? 7.0 : 4.5);
                                    break;
                                }
                            }
                        }
                    }
                }
            }
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
            {
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || !u.isPlacedOnMap()) continue;
                local d = dest.getDistanceTo(u.getTile());
                if (d < nearestAllyDist) nearestAllyDist = d;
                if (d <= 2)
                {
                    ++nearAllies;
                    if (d == 1) ++adjAllies;
                    peelSupportBonus += (d == 1 ? 4.5 : 2.5);
                }
            }
            peelSupportBonus = ::Math.minf(16.0, peelSupportBonus * 0.65);
            for (local dir = 0; dir < 6; ++dir)
            {
                if (dest.hasNextTile(dir) && dest.getNextTile(dir).IsEmpty)
                    ++openExits;
            }

            local score = 0.0;
            local hasChargers = _info.EnemyChargers >= 3;
            if (meleeDanger)
            {
                // Gen 40.1: Keep distance-from-threat primary (especially vs Orc Charge / Line Breaker!) so ally-hugging guides the DIRECTION
                // of retreat without pinning Mentor 1 tile behind frontliners into Orc push range!
                score += (minMeleeDist - curMeleeDist) * (hasChargers ? 20.0 : 16.0);
                if (newScreen.Blockers > 0)
                    score += 18.0 + (newScreen.Strong > 0 ? 8.0 : 0.0);
                if (nearAllies == 0)
                    score -= 16.0;
            }
            if (sniperDanger)
                score += ::Math.max(0, newArcherDist - curArcherDist) * 7.5 + (newArcherDist >= 8 ? 9.0 : 0.0) + (newCover ? (lowHpMentor ? 10.0 : 20.0) : 0.0);
            if (isCaster)
            {
                score += peelSupportBonus + (hasChargers ? 0.0 : ::Math.min(2, adjAllies) * 3.5);
                if (nearestAllyDist == 2 || (!hasChargers && nearestAllyDist == 1))
                    score += 10.0;
                else if (nearestAllyDist == 3)
                    score += 5.0;
                else if (nearestAllyDist < 90 && nearestAllyDist >= 4)
                    score -= (nearestAllyDist - 3) * 9.0;
            }
            score += ::Math.min(3, nearAllies) * 4.5 + ::Math.min(3, openExits) * 1.2
                + this.scoreTerrainAdvantage(_actor, dest, myTile, _info.Enemies, isCaster ? "caster" : "ranged") * 0.55
                - cost.ActionPointsRequired * 1.0;
            if (score > bestScore)
            {
                bestScore = score;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    // Gen 37: Safe forward repositioning for healthy casters (Mentor / Necromancer) who got kited far behind the frontline
    // and would otherwise end their turn Idle out of range of Lich King (Infusion/Reforge), corpses (Raise Dead), or endgame holdouts (Weaken).
    function findCasterRepositionTile( _behavior, _actor, _info )
    {
        if (!this.isCasterRole(_actor) || _actor.getCurrentProperties().IsRooted)
            return null;
        local myTile = _actor.getTile();
        if (myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        if (ap < 2)
            return null;
        local hpPct = _actor.getHitpointsPct();
        local isGoblinPoisoned = _actor.getSkills().hasSkill("effects.goblin_poison");
        if (hpPct < 0.60 || (isGoblinPoisoned && hpPct < 0.85))
            return null;

        local threat = this.assessBacklineThreat(_actor, _info);
        if (threat.UrgentHigh || threat.UnscreenedHigh3 || threat.LowThreatClose || threat.NearestDist <= 3)
            return null;

        local skills = _actor.getSkills();
        local hasMentorInfuse = skills.hasSkill("actives.bgp_necro_infusion") || skills.hasSkill("actives.bgp_necro_flesh_reforge");
        local hasBgpRaise = skills.hasSkill("actives.bgp_necro_raise");
        local hasVanillaRaise = skills.hasSkill("actives.raise_undead");
        local hasWeaken = skills.hasSkill("actives.pale_weaken");

        local anchorTile = null;
        local wantDist = 5;

        // Priority 1: Champion / Scourge Mentor stays within Infusion/Reforge range (<= 6) of Lich King / Eternal Guard.
        if (hasMentorInfuse)
        {
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
            {
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap()) continue;
                local isChampPet = ::BGP.Champion.isGuard(u);
                if (!isChampPet)
                {
                    try { isChampPet = ("PaleSovereign" in ::getroottable()) && ::PaleSovereign.isActive() && ::PaleSovereign.isDeployed(::PaleSovereign.mainPet(), u); } catch (e) {}
                }
                if (isChampPet)
                {
                    local pt = u.getTile();
                    if (myTile.getDistanceTo(pt) > 6)
                    {
                        anchorTile = pt;
                        wantDist = 5;
                    }
                    break;
                }
            }
        }

        // Priority 2: Necromancer / Mentor out of Raise Dead / Corpse Explosion range of ALL corpses steps within range of the closest usable corpse.
        if (anchorTile == null && (hasBgpRaise || hasVanillaRaise))
        {
            local rSk = hasBgpRaise ? skills.getSkillByID("actives.bgp_necro_raise") : skills.getSkillByID("actives.raise_undead");
            local raiseRange = rSk != null ? ::Math.min(12, rSk.getMaxRange()) : (hasVanillaRaise ? 9 : 6);
            if (skills.hasSkill("actives.bgp_corpse_explosion"))
            {
                local ceSk = skills.getSkillByID("actives.bgp_corpse_explosion");
                if (ceSk != null) raiseRange = ::Math.min(raiseRange, ceSk.getMaxRange());
            }
            local hasCorpseInRange = false;
            local nearestCorpse = null;
            local nearestCorpseDist = 17;
            local mapSize = ::Tactical.getMapSize();
            for (local x = 0; x < mapSize.X; ++x)
            {
                for (local y = 0; y < mapSize.Y; ++y)
                {
                    local t = ::Tactical.getTileSquare(x, y);
                    if (t == null || !t.IsCorpseSpawned || !t.IsEmpty) continue;
                    local d = myTile.getDistanceTo(t);
                    if (d <= raiseRange)
                    {
                        hasCorpseInRange = true;
                        break;
                    }
                    if (d < nearestCorpseDist)
                    {
                        nearestCorpseDist = d;
                        nearestCorpse = t;
                    }
                }
                if (hasCorpseInRange) break;
            }
            if (!hasCorpseInRange && nearestCorpse != null)
            {
                anchorTile = nearestCorpse;
                wantDist = ::Math.max(4, raiseRange - 1);
            }
        }

        // Priority 3: Endgame cleanup (Mentor pale_weaken), Ancient Priest Horror/Miasma positioning, or following far behind advancing melee line (> 6 tiles).
        if (anchorTile == null)
        {
            local hasPriestSpell = skills.hasSkill("actives.horror") || skills.hasSkill("actives.miasma");
            if (hasPriestSpell)
            {
                local bestLiv = null;
                local bestLivD = 99;
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getFlags().has("undead")) continue;
                    local d = myTile.getDistanceTo(foe.getTile());
                    if (d < bestLivD) { bestLivD = d; bestLiv = foe.getTile(); }
                }
                if (bestLiv != null && bestLivD > 7)
                {
                    anchorTile = bestLiv;
                    wantDist = 6;
                }
            }
            if (anchorTile == null && hasWeaken && _info.ActiveEnemies <= 4 && ::Time.getRound() >= 8)
            {
                local bestE = null;
                local bestED = 99;
                foreach (foe in _info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local d = myTile.getDistanceTo(foe.getTile());
                    if (d < bestED) { bestED = d; bestE = foe.getTile(); }
                }
                if (bestE != null && bestED > 5)
                {
                    anchorTile = bestE;
                    wantDist = 4;
                }
            }
            if (anchorTile == null)
            {
                local bestAlly = null;
                local bestAllyD = 99;
                foreach (bro in _info.Brothers)
                {
                    if (bro.getID() == _actor.getID() || this.isCasterRole(bro) || this.isRangedRole(bro)) continue;
                    local d = myTile.getDistanceTo(bro.getTile());
                    if (d < bestAllyD) { bestAllyD = d; bestAlly = bro.getTile(); }
                }
                foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
                {
                    if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap()) continue;
                    local d = myTile.getDistanceTo(u.getTile());
                    if (d < bestAllyD) { bestAllyD = d; bestAlly = u.getTile(); }
                }
                if (bestAlly != null && bestAllyD > 5)
                {
                    anchorTile = bestAlly;
                    wantDist = 4;
                }
            }
        }

        if (anchorTile == null)
            return null;
        local curAnchorDist = myTile.getDistanceTo(anchorTile);
        if (curAnchorDist <= wantDist)
            return null;

        local maxMoveAP = ::Math.min(ap, 4);
        local sniperRange = _info.EnemyProjectileRanged >= 5.0 ? 8 : 7;
        local coverSaturated = _info.EnemyProjectileRanged >= 10.0;
        local minSafeMelee = (_info.ActiveEnemies <= 2 && hpPct >= 0.75) ? 3 : (_info.EnemyChargers >= 3 ? 5 : 4);

        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local candidates = this.tilesInRange(myTile, 1, maxMoveAP >= 4 ? 2 : 1);
        local bestTile = null;
        local bestScore = 0.0;

        foreach (dest in candidates)
        {
            if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
            if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
            if (_behavior.hasNegativeTileEffect(dest, _actor)) continue;
            local newAnchorDist = dest.getDistanceTo(anchorTile);
            if (newAnchorDist >= curAnchorDist) continue;

            local minMeleeDist = 99;
            local destNearestThreat = null;
            foreach (foe in _info.Enemies)
            {
                if (!this.isLiveBacklineThreat(foe)) continue;
                local ft = foe.getTile();
                local d = dest.getDistanceTo(ft);
                if (d < minMeleeDist) { minMeleeDist = d; destNearestThreat = ft; }
            }
            if (minMeleeDist < minSafeMelee)
                continue;

            local newCover = true;
            if (_info.EnemyProjectileRanged >= 2.0)
            {
                local newArch = this.nearestEnemyArcherDist(dest, _info.Enemies);
                newCover = this.hasRangedCoverAt(dest, _actor, _info.Enemies, sniperRange);
                if (newArch <= sniperRange && (!newCover || (coverSaturated && newArch <= 7)))
                    continue;
            }

            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > maxMoveAP) continue;

            local newScreen = destNearestThreat != null
                ? this.countScreenBlockersBetween(dest, _actor, destNearestThreat)
                : { Blockers = 0, Strong = 0 };
            local nearAllies = 0;
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() != _actor.getID() && !this.isCasterRole(bro) && dest.getDistanceTo(bro.getTile()) <= 2)
                    ++nearAllies;
            }
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
            {
                if (u != null && !::MSU.isNull(u) && u.isAlive() && u.isPlacedOnMap() && dest.getDistanceTo(u.getTile()) <= 2)
                    ++nearAllies;
            }

            local score = (curAnchorDist - newAnchorDist) * 14.0
                + (newScreen.Blockers > 0 ? 12.0 : 0.0)
                + (_info.EnemyProjectileRanged >= 2.0 && newCover ? 8.0 : 0.0)
                + ::Math.min(3, nearAllies) * 3.5
                + (dest.Level - myTile.Level) * 3.0
                - (dest.IsBadTerrain ? 4.0 : 0.0)
                - cost.ActionPointsRequired * 0.8;
            if (score > bestScore)
            {
                bestScore = score;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    // Find the safest adjacent clean tile to step out of Miasma / Fire / negative tile effects (2-3 AP, leaving AP to shoot/cast/strike).
    function findHazardEscapeTile( _behavior, _actor, _info )
    {
        local myTile = _actor.getTile();
        if (!_behavior.hasNegativeTileEffect(myTile, _actor))
            return null;
        if (_actor.getCurrentProperties().IsRooted || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
            return null;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local maxMoveAP = ::Math.min(ap, 3);
        if (maxMoveAP < 2)
            return null;

        local isBackline = this.isCasterRole(_actor) || this.isRangedRole(_actor);
        local isPolearm = !isBackline && _actor.getIdealRange() >= 2;
        local navigator = ::Tactical.getNavigator();
        local settings = this.navSettings(_actor, navigator);
        local bestTile = null;
        local bestScore = -9999.0;

        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local dest = myTile.getNextTile(d);
            if (!dest.IsEmpty || _behavior.hasNegativeTileEffect(dest, _actor)) continue;
            local zones = dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
            if ((isBackline || isPolearm) && zones > 0) continue;
            if (!isBackline && zones >= 2) continue;
            if (!navigator.findPath(myTile, dest, settings, 0)) continue;
            local cost = navigator.getCostForPath(_actor, settings, maxMoveAP, availFat);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.ActionPointsRequired > maxMoveAP) continue;

            local minThreat = 99;
            foreach (foe in _info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                local dist = dest.getDistanceTo(foe.getTile());
                if (dist < minThreat) minThreat = dist;
            }
            local nearAllies = 0;
            foreach (bro in _info.Brothers)
            {
                if (bro.getID() != _actor.getID() && dest.getDistanceTo(bro.getTile()) <= 2)
                    ++nearAllies;
            }
            local score = 20.0 + ::Math.min(3, nearAllies) * 3.0 + (dest.Level - myTile.Level) * 2.0
                - cost.ActionPointsRequired * 1.5 - (dest.IsBadTerrain ? 2.5 : 0.0) - zones * 8.0;
            if (isBackline)
                score += ::Math.min(5, minThreat) * 4.0 + (this.hasRangedCoverAt(dest, _actor, _info.Enemies) ? 5.0 : 0.0);
            else if (isPolearm)
                score += (minThreat == 2 ? 8.0 : (minThreat == 3 ? 4.0 : 0.0));
            else
                score += (minThreat <= 2 ? 5.0 : 0.0);

            if (score > bestScore)
            {
                bestScore = score;
                bestTile = dest;
            }
        }
        return bestTile;
    },

    // Strict anti-surround check: catches immediate 3+ surrounds, next-turn 2-tile convergence traps,
    // zero-attack solo snow-dives by fragile unshielded bros, and critically wounded suicides.
    function isSuicidalDiveV2( _actor, _destTile, _info, _apAfter = 9, _effMinAtkAP = null )
    {
        if (_destTile == null || ::BGP.hasShield(_actor) || this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        if (_actor.getTile().ID == _destTile.ID || _actor.getSkills().hasSkill("effects.indomitable"))
            return false;
        local exp = this.evaluateTileExposure(_actor, _destTile, _info);
        local skills = _actor.getSkills();
        local hasDefPerk = skills.hasSkill("perk.battle_forged") || skills.hasSkill("perk.nimble");
        local hasUnderdog = skills.hasSkill("perk.underdog");
        local mdef = _actor.getCurrentProperties().getMeleeDefense();
        local isFragile = this.isFragileMelee(_actor);
        local atk = _effMinAtkAP == null ? this.cheapestMeleeSkill(_actor, true) : null;
        local minAtkAP = _effMinAtkAP != null ? _effMinAtkAP : (atk != null ? atk.getActionPointCost() : 4);
        local hpPct = _actor.getHitpointsPct();

        local rawZoc = _destTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
        local effAdj = ::Math.max(exp.AdjEnemies, rawZoc);

        if (effAdj >= 4)
            return true;
        // No unshielded bro without Indomitable should walk into 3+ adjacent enemies (including raw ZoC!) unless high-MDef Underdog
        // or a healthy high-HP bruiser (e.g. Marshal/Orc Berserker >= 140 HP) flanked by 2+ allies with attack AP left!
        local sturdyBruiserGap = (_actor.getHitpointsMax() >= 140 && hpPct >= 0.70 && !isFragile && exp.AdjAllies >= 2 && _apAfter >= minAtkAP);
        if (effAdj >= 3 && !sturdyBruiserGap && (exp.AdjAllies == 0 || mdef < 35 || isFragile || !hasUnderdog || _apAfter < minAtkAP))
            return true;
        // Gen 36 2-tile Polearm/Reach Guard: reach-2 unshielded backliners must NEVER spend leftover AP walking into enemy melee ZoC,
        // and must never walk into 2+ enemy ZoC unless only fleeing enemies remain!
        if (_actor.getIdealRange() >= 2 && _info.ActiveEnemies > 0)
        {
            if (rawZoc >= 2)
                return true;
            if (rawZoc >= 1 && _apAfter < minAtkAP)
            {
                // Allow stepping adjacent with leftover AP ONLY to lock down an unengaged enemy Caster/Archer (no dangerous melee adjacent).
                if (exp.AdjEnemies >= 1)
                    return true;
            }
        }
        // Gen 36 Post-Attack Leftover-AP Dive Guard: an unshielded bro currently free of ZoC who already spent their attack AP
        // (starting move with < minAtkAP, cannot attack this turn) must never casually step into 2+ enemy ZoC!
        if (_actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) == 0
            && _actor.getActionPoints() < minAtkAP && rawZoc >= 2 && _info.ActiveEnemies > 0)
        {
            local peelingMentor = false;
            foreach (bro in _info.Brothers)
            {
                if (this.isCasterRole(bro) && _destTile.getDistanceTo(bro.getTile()) <= 2)
                {
                    peelingMentor = true;
                    break;
                }
            }
            if (!peelingMentor)
                return true;
        }
        // Stop isolated solo flank leaps (zero allies even within 2 tiles, zero attack AP left) into enemy convergence
        // (allow BF frontliners to rush pure light-melee archer swarms like Goblin24, NOT Nomad Executioner/Desert Devil hybrids!).
        if (exp.AdjAllies == 0 && exp.NearAllies2 == 0 && _apAfter < minAtkAP
            && !(_info.LightMeleeVolleyRush && !isFragile && exp.AdjEnemies <= 1)
            && (exp.AdjEnemies >= 1 || exp.ThreatDist2 >= 2 || exp.Polearms2 >= 1))
            return true;
        // Stop unshielded melee brothers (e.g. 2H Hammer/Sword) from sprinting 3+ tiles ahead of the frontline on opening R1-R2
        // into isolated forward tiles (dAllies == 0, no shield/undead support, zero attack AP left) where enemies swarm them next turn!
        // Restrict to opening rounds (<= 2) so mid/late-battle flankers returning from killing backline Priests never freeze in Idle!
        local moveDist = _actor.getTile().getDistanceTo(_destTile);
        if (::Time.getRound() <= 2 && moveDist >= 3 && _apAfter < minAtkAP
            && !(_info.LightMeleeVolleyRush && !isFragile && exp.AdjEnemies <= 1))
        {
            if (_info.HybridRangedHeavyMelee && exp.AdjShieldAllies == 0
                && (exp.AdjEnemies >= 1 || (exp.Polearms2 >= 1 && exp.AdjAllies < 2)))
                return true;
            if (exp.AdjAllies == 0 && exp.AdjShieldAllies == 0)
            {
                local nearEnemies3 = 0;
                foreach (foe in _info.Enemies)
                {
                    if (this.isDangerousMeleeEnemy(foe) && _destTile.getDistanceTo(foe.getTile()) <= 3)
                        ++nearEnemies3;
                }
                if (nearEnemies3 >= 2)
                    return true;
            }
        }
        // On opening R1-R2, prevent unshielded frontliners from stepping 2+ tiles into ZoC with insufficient post-move AP to strike
        // (using dynamic previewSkillCostsAfterMove AP, so Vigorous Assault / Vanquisher bros who CAN strike after moving 2 tiles are never blocked!)
        // right in front of enemy polearms / 3+ convergence traps without an adjacent Shieldbearer protecting them!
        if (::Time.getRound() <= 2 && moveDist >= 2 && _apAfter < minAtkAP
            && exp.AdjEnemies >= 1 && exp.AdjShieldAllies == 0 && (exp.Polearms2 >= 1 || exp.PotentialSurround >= 3)
            && !(_info.LightMeleeVolleyRush && !isFragile && exp.AdjEnemies <= 1))
            return true;
        // Never walk into a Halberdier/Ancient Polearm kill-box (2+ adjacent + reach-2 polearms) with zero shield support and zero attack AP left!
        if (exp.AdjEnemies >= 2 && (exp.Polearms2 >= 2 || (exp.Polearms2 >= 1 && mdef < 28)) && exp.AdjShieldAllies == 0 && _apAfter < minAtkAP && mdef < 35)
            return true;
        if (exp.AdjEnemies >= 2 && exp.AdjAllies == 0 && _apAfter < minAtkAP && (exp.Polearms2 >= 1 || exp.ThreatDist2 >= 2) && mdef < 30)
            return true;
        if (!hasDefPerk && !hasUnderdog && exp.AdjEnemies >= 3 && exp.AdjShieldAllies == 0)
            return true;
        if (isFragile && exp.AdjAllies == 0 && exp.AdjEnemies >= 2)
            return true;
        if (isFragile && exp.AdjAllies == 0 && exp.AdjEnemies >= 1 && exp.ThreatDist2 >= 2)
            return true;
        // Gen 37: Fragile unshielded melee (e.g. light-armor / <20 MDef Duelists with Vigorous Assault)
        // must never solo-dive (AdjAllies == 0) into enemy convergence (PotentialSurround >= 3 or R1-R2 >= 2-tile leap),
        // even when Vigorous Assault leaves AP for a single swing!
        if (isFragile && exp.AdjAllies == 0 && exp.AdjEnemies >= 1 && _info.ActiveEnemies > 2)
        {
            local peelingChiefFrag = false;
            foreach (bro in _info.Brothers)
            {
                if (this.isCasterRole(bro) && _destTile.getDistanceTo(bro.getTile()) <= 2)
                {
                    peelingChiefFrag = true;
                    break;
                }
            }
            if (!peelingChiefFrag)
            {
                if (exp.PotentialSurround >= 3)
                    return true;
                if (::Time.getRound() <= 2 && moveDist >= 2 && !(_info.LightMeleeVolleyRush && exp.PotentialSurround <= 2))
                    return true;
            }
        }
        // Prevent fragile low-MDef or no-BF/no-Nimble 1H unshielded bros from burning AP walking into melee contact with zero AP left to strike
        // against non-ranged/non-caster melee waves (do NOT paralyze 2H 6-AP heavy frontliners who normally move 2 tiles!).
        if (isFragile && (mdef < 18 || !hasDefPerk) && minAtkAP <= 4 && _apAfter < minAtkAP)
        {
            if (exp.AdjEnemies >= 2)
                return true;
            if (exp.AdjAllies == 0 && (exp.AdjEnemies >= 1 || exp.ThreatDist2 >= 2))
                return true;
            if (exp.PotentialSurround >= 3 && exp.AdjShieldAllies == 0)
                return true;
            local urgentAdvance = _info.EnemyProjectileRanged >= 3.0 || _info.EnemyUrgentCasters > 0 || _info.EnemyChargers >= 3;
            if (!urgentAdvance && exp.AdjEnemies >= 1 && exp.AdjShieldAllies == 0)
            {
                // Still allow peeling an enemy standing within 2 tiles of our Mentor.
                local peelingChief = false;
                foreach (bro in _info.Brothers)
                {
                    if (this.isCasterRole(bro) && _destTile.getDistanceTo(bro.getTile()) <= 2)
                    {
                        peelingChief = true;
                        break;
                    }
                }
                if (!peelingChief)
                    return true;
            }
        }
        if (this.shouldWoundedRetreat(_actor, _info) && exp.AdjEnemies >= 1)
            return true;
        // Gen 39 FAVORABLE survival-first anti-dive: when already winning, unshielded non-Underdog DPS must not jump into 3+ convergence pockets without shield cover!
        if (_info != null && ("IsFavorable" in _info) && _info.IsFavorable && _info.ActiveEnemies > 2
            && !hasUnderdog && exp.AdjShieldAllies == 0 && exp.PotentialSurround >= 3 && (exp.AdjEnemies >= 2 || hpPct <= 0.72))
            return true;
        if (hpPct <= 0.35 && mdef < 18 && (exp.AdjEnemies >= 2 || (exp.AdjEnemies >= 1 && exp.AdjAllies == 0)))
            return true;
        return false;
    },

    // Check if a target enemy is afflicted by any necromantic debuff.
    function hasNecroDebuff( _target )
    {
        if (_target == null || ::MSU.isNull(_target)) return false;
        local skills = _target.getSkills();
        if (skills == null) return false;
        if (skills.hasSkill("effects.pale_weaken") || skills.hasSkill("effects.bgp_curse_of_ages")
            || skills.hasSkill("effects.pale_corpse_poison") || skills.hasSkill("effects.bgp_undead_poison")
            || skills.hasSkill("effects.pale_prey"))
            return true;
        local st = skills.getSkillByID("effects.staggered");
        return st != null && ("BGP_FromCorpseExplosion" in st.m) && st.m.BGP_FromCorpseExplosion;
    },

    // Smart evaluation & tile selection for regular combat pets (warhounds, dreadwolves, beasts - NOT Pale Sovereign Lich King).
    // Holds pets during the opening so they don't suicide on Round 1-2 and feed enemy Confident morale;
    // unleashes when: (1) owner is surrounded / low HP needing survival peel, (2) owner needs surround hit-chance bonus
    // against a tough/high-value engaged enemy and can attack same turn, or (3) late battle / enemy routing cleanup.
    function evaluateSmartPetUnleash( _behavior, _entity, _skill )
    {
        local myTile = _entity.getTile();
        local info = this.assessBattle(_entity, _behavior.getAgent());
        if (info.Enemies.len() == 0)
            return { Score = 0.0, Tile = null };

        local round = ::Time.getRound();
        local ap = _entity.getActionPoints();
        local unleashAP = _skill.getActionPointCost();
        local hpPct = _entity.getHitpointsPct();
        local hasInjury = _entity.getSkills().hasSkillOfType(::Const.SkillType.TemporaryInjury);
        local isShield = ::BGP.hasShield(_entity);
        local meleeAdj = this.countDangerousMeleeAdjacent(_entity, info.Enemies);
        local alliesAdj = 0;
        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local nt = myTile.getNextTile(d);
            if (nt.IsOccupiedByActor && nt.getEntity().isAlliedWith(_entity) && nt.getEntity().isAlive())
                ++alliesAdj;
        }

        // Count active vs fleeing enemies & detect any threatened fragile/Mentor ally nearby.
        local activeEnemies = 0;
        local fleeingEnemies = 0;
        foreach (foe in info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) ++fleeingEnemies;
            else ++activeEnemies;
        }
        local fragileThreatTile = null;
        foreach (bro in info.Brothers)
        {
            if (bro.getID() == _entity.getID()) continue;
            if (!(this.isCasterRole(bro) || this.isRangedRole(bro) || bro.getHitpointsPct() <= 0.40)) continue;
            local bt = bro.getTile();
            if (myTile.getDistanceTo(bt) > 2) continue;
            if (bt.getZoneOfControlCountOtherThan(bro.getAlliedFactions()) > 0)
            {
                fragileThreatTile = bt;
                break;
            }
        }

        // Trigger 1: Emergency survival / peel (stricter on Round 1; on Round 2 allow fragile unshielded owners in 2+ melee to peel early).
        local emergencySurvival = (round <= 1)
            ? ((meleeAdj >= 3 && (!isShield || hpPct <= 0.60))
                || (meleeAdj >= 1 && hpPct <= 0.50))
            : (round == 2)
                ? ((meleeAdj >= 3 && (!isShield || hpPct <= 0.60))
                    || (meleeAdj >= 2 && this.isFragileMelee(_entity))
                    || (meleeAdj >= 1 && hpPct <= 0.55)
                    || (fragileThreatTile != null))
            : ((meleeAdj >= 3)
                || (meleeAdj >= 2 && (!isShield || hpPct <= 0.60 || alliesAdj == 0))
                || (meleeAdj >= 1 && (hpPct <= 0.50 || (hasInjury && hpPct <= 0.65)))
                || (fragileThreatTile != null));

        // Trigger 2: Surround hit-chance bonus against a tough/evasive/high-value engaged enemy (mid-battle, Round >= 2, melee joined).
        local surroundTarget = null;
        local surroundNeed = false;
        if (!emergencySurvival && round >= 2 && meleeAdj >= 1 && info.EngagedBrothers >= 1)
        {
            local atk = this.cheapestMeleeSkill(_entity);
            local canComboAtk = atk != null && (ap - unleashAP >= atk.getActionPointCost());
            local bestTargetScore = 0.0;
            foreach (foe in info.Enemies)
            {
                if (!this.isDangerousMeleeEnemy(foe)) continue;
                local ft = foe.getTile();
                if (myTile.getDistanceTo(ft) != 1 || ::Math.abs(myTile.Level - ft.Level) > 1) continue;
                local hit = 70;
                if (atk != null) { try { hit = atk.getHitchance(foe); } catch (e) {} }
                local tough = foe.getSkills().hasSkill("racial.champion") || foe.isArmedWithShield()
                    || foe.getHitpointsMax() >= 115 || foe.getCurrentProperties().getMeleeDefense() >= 20;
                if ((hit <= 68 || tough) && (canComboAtk || round >= 3))
                {
                    local ts = (100 - hit) + (tough ? 25.0 : 0.0) + (foe.getSkills().hasSkill("racial.champion") ? 30.0 : 0.0);
                    if (ts > bestTargetScore) { bestTargetScore = ts; surroundTarget = foe; }
                }
            }
            if (surroundTarget != null)
                surroundNeed = true;
        }

        // Trigger 3: Safe late-battle cleanup or enemy routing chase.
        local safeCleanup = ::Tactical.Entities.isEnemyRetreating()
            || (fleeingEnemies >= 2 && fleeingEnemies >= activeEnemies)
            || (round >= 5 && activeEnemies > 0 && activeEnemies <= 5 && info.EngagedBrothers >= 1);

        // Gen 63 (#7): Never unleash non-emergency warhounds while squad is in HoldLine or before frontline contact!
        if (!emergencySurvival && !safeCleanup && (info.HoldLine || (info.EngagedBrothers == 0 && info.FrontlineMinDist > 2)))
            return { Score = 0.0, Tile = null };

        if (!emergencySurvival && !surroundNeed && !safeCleanup)
            return { Score = 0.0, Tile = null };

        // Score every valid adjacent empty tile for optimal surround & pet survivability.
        local bestTile = null;
        local bestTileScore = -9999.0;
        for (local d = 0; d < 6; ++d)
        {
            if (!myTile.hasNextTile(d)) continue;
            local tile = myTile.getNextTile(d);
            if (!tile.IsEmpty || !_skill.onVerifyTarget(myTile, tile)) continue;
            if (_behavior.hasNegativeTileEffect(tile, _entity)) continue;

            local adjDang = 0;
            local adjAllies = 0;
            local adjToSurround = (surroundTarget != null && tile.getDistanceTo(surroundTarget.getTile()) == 1 && ::Math.abs(tile.Level - surroundTarget.getTile().Level) <= 1);
            local adjToAnyMelee = false;
            local screensFragile = (fragileThreatTile != null && tile.getDistanceTo(fragileThreatTile) <= 2);
            for (local d2 = 0; d2 < 6; ++d2)
            {
                if (!tile.hasNextTile(d2)) continue;
                local n = tile.getNextTile(d2);
                if (!n.IsOccupiedByActor || ::Math.abs(n.Level - tile.Level) > 1) continue;
                local occ = n.getEntity();
                if (!occ.isAlive()) continue;
                if (occ.isAlliedWith(_entity)) ++adjAllies;
                else if (this.isDangerousMeleeEnemy(occ)) { ++adjDang; adjToAnyMelee = true; }
            }

            // For non-emergency surround/cleanup, NEVER drop a fragile pet directly adjacent to 3+ dangerous enemies!
            if (!emergencySurvival && adjDang >= 3)
                continue;
            // For surround trigger, require the pet tile to actually flank the target (or at least an adjacent enemy).
            if (surroundNeed && !emergencySurvival && !adjToSurround && !adjToAnyMelee)
                continue;

            local ts = 20.0 + ::Math.min(3, adjAllies) * 6.0;
            if (adjToSurround) ts += 40.0;
            else if (adjToAnyMelee) ts += 18.0;
            if (screensFragile) ts += 28.0;
            if (adjDang >= 3) ts -= (adjDang - 2) * 35.0;
            else if (adjDang == 2) ts -= 8.0;
            if (tile.IsBadTerrain) ts -= 8.0;

            if (ts > bestTileScore)
            {
                bestTileScore = ts;
                bestTile = tile;
            }
        }

        if (bestTile == null)
            return { Score = 0.0, Tile = null };

        // Score above normal weapon attack (~150-400) so owner unleashes FIRST to gain +5% surround hit bonus before swinging,
        // while staying below emergency Rotation / Shieldwall (~900) unless truly critical.
        local finalScore = 0.0;
        if (emergencySurvival)
            finalScore = (hpPct <= 0.45 || meleeAdj >= 3) ? 820.0 : 620.0;
        else if (surroundNeed)
            finalScore = 540.0;
        else if (safeCleanup)
            finalScore = 460.0;

        return { Score = finalScore, Tile = bestTile };
    },

    // =========================================================================
    // Gen 35: Zero-Friendly-Fire AoE Geometry, Step-and-Reap, Precision Decapitate & Mace Stun Discipline
    // =========================================================================

    // Return the exact engine-verified list of tiles hit by melee AoE skills from _origin aiming at _targetTile.
    // Verified against live Battle Brothers tactical execution:
    //   - Dist-1 3-tile arcs (shatter, swing, rf_cleaving_swing, sweep, tail_slam, ghost_swing, censer_castigate, dist-1 reap):
    //       dir d0 = origin.getDirectionTo(target), hits d0, (d0+5)%6, (d0+4)%6 (counterclockwise).
    //   - Dist-2 reap:
    //       12-tile clockwise dist-2 ring where ring[2*d] = origin->d->d and ring[2*d+1] = origin->d->(d+1)%6;
    //       targeting ring[k] hits ring[k], ring[(k+11)%12], ring[(k+10)%12] (counterclockwise).
    //   - Line split (split, rf_cleaving_split, split_axe, ignite_firelance, excalibur_split):
    //       targetTile + (_lineLen - 1) sequential steps along dir = origin.getDirectionTo(target).
    //   - 360-degree swings (thresh, round_swing, tail_slam_big):
    //       all 6 adjacent tiles around _origin.
    function getAoEAffectedTiles( _origin, _targetTile, _skillID, _maxLevelDiff = 1, _lineLen = 2 )
    {
        local out = [];
        if (_origin == null || _targetTile == null)
            return out;

        if (_skillID == "actives.thresh" || _skillID == "actives.round_swing" || _skillID == "actives.tail_slam_big")
        {
            for (local d = 0; d < 6; ++d)
            {
                if (!_origin.hasNextTile(d)) continue;
                local t = _origin.getNextTile(d);
                if (::Math.abs(t.Level - _origin.Level) <= _maxLevelDiff)
                    out.push(t);
            }
            return out;
        }

        if (_skillID == "actives.split" || _skillID == "actives.rf_cleaving_split"
            || _skillID == "actives.split_axe" || _skillID == "actives.ignite_firelance"
            || _skillID == "actives.tail_slam_split" || _skillID == "actives.uproot"
            || _skillID == "actives.ghost_split" || _skillID == "actives.excalibur_split")
        {
            local dir = _origin.getDirectionTo(_targetTile);
            local cur = _targetTile;
            local steps = ::Math.max(2, _lineLen);
            for (local i = 0; i < steps; ++i)
            {
                if (cur == null) break;
                if (::Math.abs(cur.Level - _origin.Level) <= _maxLevelDiff)
                    out.push(cur);
                if (i + 1 < steps && cur.hasNextTile(dir))
                    cur = cur.getNextTile(dir);
                else
                    break;
            }
            return out;
        }

        local dist = _origin.getDistanceTo(_targetTile);
        if (_skillID == "actives.reap" && dist == 2)
        {
            local ring2 = array(12, null);
            local hitIdx = -1;
            for (local d = 0; d < 6; ++d)
            {
                if (!_origin.hasNextTile(d)) continue;
                local mid = _origin.getNextTile(d);
                if (mid.hasNextTile(d))
                {
                    local c = mid.getNextTile(d);
                    ring2[2 * d] = c;
                    if (c.ID == _targetTile.ID) hitIdx = 2 * d;
                }
                local dn = (d + 1) % 6;
                if (mid.hasNextTile(dn))
                {
                    local e = mid.getNextTile(dn);
                    ring2[2 * d + 1] = e;
                    if (e.ID == _targetTile.ID) hitIdx = 2 * d + 1;
                }
            }
            if (hitIdx >= 0)
            {
                foreach (off in [0, 11, 10])
                {
                    local t = ring2[(hitIdx + off) % 12];
                    if (t != null && ::Math.abs(t.Level - _origin.Level) <= _maxLevelDiff)
                        out.push(t);
                }
            }
            return out;
        }

        // Default: dist-1 3-tile counterclockwise arc (reap at dist 1, shatter, swing, rf_cleaving_swing, sweep, censer_castigate, etc.)
        if (dist == 1)
        {
            local d0 = _origin.getDirectionTo(_targetTile);
            foreach (off in [0, 5, 4])
            {
                local dir = (d0 + off) % 6;
                if (!_origin.hasNextTile(dir)) continue;
                local t = _origin.getNextTile(dir);
                if (::Math.abs(t.Level - _origin.Level) <= _maxLevelDiff)
                    out.push(t);
            }
        }
        return out;
    },

    // Enumerate all candidate aim tiles in range around _origin for an AoE skill (including empty tiles for clean friendly-fire shift aiming).
    function collectAoEAimTiles( _origin, _skill )
    {
        local out = [];
        if (_origin == null || _skill == null)
            return out;
        local minR = _skill.getMinRange();
        local maxR = _skill.getMaxRange();
        local seen = {};
        for (local d = 0; d < 6; ++d)
        {
            if (!_origin.hasNextTile(d)) continue;
            local t1 = _origin.getNextTile(d);
            if (minR <= 1 && maxR >= 1 && !(t1.ID in seen))
            {
                seen[t1.ID] <- true;
                out.push(t1);
            }
            if (maxR >= 2)
            {
                foreach (d2 in [d, (d + 1) % 6])
                {
                    if (!t1.hasNextTile(d2)) continue;
                    local t2 = t1.getNextTile(d2);
                    if (_origin.getDistanceTo(t2) == 2 && !(t2.ID in seen))
                    {
                        seen[t2.ID] <- true;
                        out.push(t2);
                    }
                }
            }
        }
        return out;
    },

    // Compute exact part-aware mathematical expected damage for _skill against _target from _originTile:
    //   - Uses live hit chance P(hit) (with elevation delta when evaluating stepped origins)
    //   - Uses live headshot probability p_head & headshot crit mult (respecting Steel Brow / IsImmuneToCriticals / IsHeadless)
    //   - Evaluates Body and Head hits separately against live Head Armor vs Body Armor (plus Battle Forged / Nimble)
    //   - Discounts armor chipping on a thick secondary armor bar (e.g. 300 helm when body armor is already broken)
    //   - Models Head vs Body Temporary Injury value on living targets (crossing live light 25% / heavy 50% injury thresholds,
    //     respecting Crippling Strikes & target injury resistance, weighting severe head trauma higher than body injuries!)
    //   - Models 2H Axe actives.split_man exact 100% primary-part + 50% secondary-part split damage!
    function computeSkillExpectedDamage( _actor, _skill, _target, _originTile = null )
    {
        local hit = 55;
        try {
            hit = _skill.getHitchance(_target);
            if (_originTile != null && _originTile.ID != _actor.getTile().ID)
            {
                local tt = _target.getTile();
                local curLvlDiff = _actor.getTile().Level - tt.Level;
                local newLvlDiff = _originTile.Level - tt.Level;
                hit = ::Math.max(5, ::Math.min(95, hit + (newLvlDiff - curLvlDiff) * 10));
            }
        } catch (e) {}
        local hitF = hit * 0.01;

        local hp = ::Math.maxf(1.0, _target.getHitpoints().tofloat());
        local maxHP = ::Math.maxf(hp, _target.getHitpointsMax().tofloat());
        local bodyArm = _target.getArmor(::Const.BodyPart.Body).tofloat();
        local headArm = _target.getArmor(::Const.BodyPart.Head).tofloat();

        local usedExact = false;
        local onHitRawHP = 0.0;
        local onHitHP = 0.0;
        local onHitArm = 0.0;
        local onHitVal = 0.0;
        local pKill = 0.0;

        try {
            local p = _actor.getSkills().buildPropertiesForUse(_skill, _target);
            local tp = _target.getCurrentProperties();
            local regDmg = (p.DamageRegularMin + p.DamageRegularMax) * 0.5 * p.DamageRegularMult * p.DamageTotalMult;
            if (regDmg > 0.01)
            {
                local armDmgRaw = regDmg * p.DamageArmorMult;
                local skillDir = 0.0;
                try { skillDir = _skill.m.DirectDamageMult; } catch (e2) {}
                local dirMult = ::Math.maxf(0.0, ::Math.minf(1.0, (skillDir + p.DamageDirectAdd) * p.DamageDirectMult));

                local canHeadshot = !tp.IsImmuneToHeadshots;
                try { if (_target.m.IsHeadless) canHeadshot = false; } catch (e2) {}
                local headP = canHeadshot ? ::Math.maxf(0.0, ::Math.minf(1.0, p.getHitchance(::Const.BodyPart.Head) * 0.01)) : 0.0;
                local bodyP = 1.0 - headP;
                local headMult = tp.IsImmuneToCriticals ? 1.0 : p.DamageAgainstMult[::Const.BodyPart.Head];
                local bodyMult = p.DamageAgainstMult[::Const.BodyPart.Body];

                local armRecv = tp.DamageReceivedArmorMult * tp.DamageReceivedTotalMult;
                local hpRecv = tp.DamageReceivedRegularMult * tp.DamageReceivedTotalMult;
                local dirRecv = tp.DamageReceivedDirectMult;
                local tSkills = _target.getSkills();
                if (tSkills.hasSkill("perk.battle_forged"))
                    armRecv *= ::Math.maxf(0.10, 1.0 - 0.0005 * (bodyArm + headArm));
                local nmb = tSkills.getSkillByID("perk.nimble");
                if (nmb != null)
                {
                    try { hpRecv *= nmb.getChance(); } catch (e2) { hpRecv *= 0.50; }
                }

                // Temporary injury thresholds (respecting Crippling Strikes & target injury resistance; undead are immune).
                local canInjure = false;
                local lightInjThr = maxHP * 0.25;
                local heavyInjThr = maxHP * 0.50;
                try {
                    canInjure = tp.IsAffectedByInjuries;
                    if (canInjure)
                    {
                        local injMult = p.ThresholdToInflictInjuryMult * tp.ThresholdToReceiveInjuryMult;
                        lightInjThr = ::Math.maxf(10.0, maxHP * 0.25 * injMult);
                        heavyInjThr = ::Math.maxf(20.0, maxHP * 0.50 * injMult);
                    }
                } catch (e2) { canInjure = false; }

                // Helper: evaluate hitting one body part with live armor _partArm vs opposite bar _otherArm.
                local function evalPart( _partArm, _otherArm, _partMult, _scale, _isHead ) {
                    local r = regDmg * _scale;
                    local aRaw = armDmgRaw * _scale * armRecv;
                    local armHit = ::Math.minf(_partArm, aRaw);
                    local armAfter = ::Math.maxf(0.0, _partArm - armHit);

                    local dirHP = ::Math.maxf(0.0, r * dirMult * dirRecv - 0.10 * armAfter);
                    local ovfHP = (_partArm <= 0.01) ? r : (armAfter <= 0.01 ? ::Math.maxf(0.0, r - armHit) : 0.0);
                    local rawHP = ::Math.maxf(dirHP, ovfHP) * _partMult * hpRecv;
                    local effHP = ::Math.minf(rawHP, hp * 1.05);

                    // Smart armor-strip weight: chipping an intact thick bar (e.g. 300 helm) while the opposite bar
                    // (e.g. 20 body) is already broken/much thinner contributes far less to killing the target!
                    local armW = 0.50;
                    if (armHit > 0.01)
                    {
                        if (_partArm >= _otherArm + 140.0 && armAfter > 60.0)
                            armW = 0.15;
                        else if (_partArm >= _otherArm + 75.0 && _otherArm <= 50.0 && armAfter > 30.0)
                            armW = 0.22;
                        else if (armAfter <= 0.01)
                            armW = 0.60;
                    }

                    // Head vs Body Temporary Injury bonus when target survives the hit:
                    // head trauma (Severe Concussion, Fractured Skull, Brain Damage, Cut Artery) inflicts far harsher combat debuffs
                    // than average body injuries, provided HP damage actually gets past Head Armor!
                    local injBonus = 0.0;
                    if (canInjure && rawHP < hp * 0.95)
                    {
                        if (rawHP >= heavyInjThr)
                            injBonus = _isHead ? 22.0 : 12.0;
                        else if (rawHP >= lightInjThr)
                            injBonus = _isHead ? 11.0 : 6.0;
                    }

                    // Per-part kill probability on hit (1.0 if guaranteed kill, partial ramp if close to lethal roll).
                    local partKillP = 0.0;
                    if (rawHP >= hp * 0.96) partKillP = 1.0;
                    else if (rawHP >= hp * 0.78) partKillP = 0.55;

                    return {
                        RawHP = rawHP,
                        EffHP = effHP,
                        ArmHit = armHit,
                        InjBonus = injBonus,
                        KillP = partKillP,
                        Val = effHP + armHit * armW + injBonus
                    };
                };

                local sid = _skill.getID();
                if (sid == "actives.split_man")
                {
                    // 2H Axe Split Man strikes primary part at 100% and opposite part at 50%!
                    local b1 = evalPart(bodyArm, headArm, bodyMult, 1.0, false);
                    local h2 = evalPart(headArm, bodyArm, headMult, 0.5, true);
                    local h1 = evalPart(headArm, bodyArm, headMult, 1.0, true);
                    local b2 = evalPart(bodyArm, headArm, bodyMult, 0.5, false);
                    local rawIfBody = b1.RawHP + h2.RawHP;
                    local rawIfHead = h1.RawHP + b2.RawHP;
                    local hpIfBody = ::Math.minf(rawIfBody, hp * 1.05);
                    local hpIfHead = ::Math.minf(rawIfHead, hp * 1.05);
                    local injIfBody = rawIfBody >= hp * 0.95 ? 0.0 : (b1.InjBonus + h2.InjBonus * 0.75);
                    local injIfHead = rawIfHead >= hp * 0.95 ? 0.0 : (h1.InjBonus + b2.InjBonus * 0.75);
                    local valIfBody = hpIfBody + (b1.Val - b1.EffHP - b1.InjBonus) + (h2.Val - h2.EffHP - h2.InjBonus) + injIfBody;
                    local valIfHead = hpIfHead + (h1.Val - h1.EffHP - h1.InjBonus) + (b2.Val - b2.EffHP - b2.InjBonus) + injIfHead;
                    local kBody = rawIfBody >= hp * 0.96 ? 1.0 : (rawIfBody >= hp * 0.78 ? 0.55 : 0.0);
                    local kHead = rawIfHead >= hp * 0.96 ? 1.0 : (rawIfHead >= hp * 0.78 ? 0.55 : 0.0);
                    onHitRawHP = bodyP * rawIfBody + headP * rawIfHead;
                    onHitHP = bodyP * hpIfBody + headP * hpIfHead;
                    onHitArm = bodyP * (b1.ArmHit + h2.ArmHit) + headP * (h1.ArmHit + b2.ArmHit);
                    onHitVal = bodyP * valIfBody + headP * valIfHead;
                    pKill = hitF * (bodyP * kBody + headP * kHead);
                }
                else
                {
                    local bRes = evalPart(bodyArm, headArm, bodyMult, 1.0, false);
                    local hRes = evalPart(headArm, bodyArm, headMult, 1.0, true);
                    onHitRawHP = bodyP * bRes.RawHP + headP * hRes.RawHP;
                    onHitHP = bodyP * bRes.EffHP + headP * hRes.EffHP;
                    onHitArm = bodyP * bRes.ArmHit + headP * hRes.ArmHit;
                    onHitVal = bodyP * bRes.Val + headP * hRes.Val;
                    pKill = hitF * (bodyP * bRes.KillP + headP * hRes.KillP);
                }
                usedExact = true;
            }
        } catch (e) { usedExact = false; }

        if (!usedExact)
        {
            local expHP = 25.0, expArm = 20.0;
            try {
                local dmg = _skill.getExpectedDamage(_target);
                expHP = dmg.HitpointDamage + dmg.DirectDamage;
                expArm = dmg.ArmorDamage;
            } catch (e) {}
            onHitRawHP = expHP;
            onHitHP = ::Math.minf(expHP, hp * 1.05);
            onHitArm = ::Math.minf(expArm, bodyArm + headArm);
            onHitVal = onHitHP + onHitArm * 0.50;
            pKill = hitF * (onHitRawHP >= hp * 0.96 ? 1.0 : (onHitRawHP >= hp * 0.78 ? 0.55 : 0.0));
        }

        return {
            Hit = hit,
            HitF = hitF,
            OnHitRawHP = onHitRawHP,
            OnHitHP = onHitHP,
            OnHitArm = onHitArm,
            OnHitVal = onHitVal,
            PKill = pKill,
            ExpHP = hitF * onHitHP,
            ExpArm = hitF * onHitArm,
            ExpVal = hitF * onHitVal
        };
    },

    // Equivalent tactical damage value of actually killing _foe this swing:
    // accounts for board/action removal, living-army Morale Cascade checks on nearby enemies,
    // unacted-turn denial, Berserk / Killing Frenzy tempo, and Mentor-breach / high-priority threat removal.
    // Gen 36 Slot-Denial / Crippled-Blocker Preservation:
    // Estimate the net defensive penalty of killing an adjacent weakened/crippled enemy _foe whose vacated tile
    // can immediately be stepped into by a much stronger mobile enemy behind it ("releasing a tiger into the slot").
    // Continuous penalty (never an absolute veto): strongest vs morale-immune Undead & unacted heavy replacements;
    // offset by Berserk tempo, living morale cascades, or high-priority targets (casters/champions/berserkers/Mentor breachers).
    function computeReplacementThreatPenalty( _actor, _foe, _info = null )
    {
        if (_actor == null || _foe == null || ::MSU.isNull(_actor) || ::MSU.isNull(_foe))
            return 0.0;
        local myTile = _actor.getTile();
        local ft = _foe.getTile();
        if (myTile == null || ft == null || myTile.getDistanceTo(ft) != 1 || ::Math.abs(myTile.Level - ft.Level) > 1)
            return 0.0;

        // Only applies when our actor is under real frontline pressure (surrounded or damaged armor/HP).
        local myZoc = myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions());
        local myArmMax = _actor.getArmorMax(::Const.BodyPart.Body);
        local myDamaged = _actor.getHitpointsPct() <= 0.72 || (myArmMax >= 60 && _actor.getArmor(::Const.BodyPart.Body) <= myArmMax * 0.50);
        if (myZoc < 2 && !myDamaged)
            return 0.0;

        // Never protect priority enemy casters, Berserkers, Champions, or anyone threatening Mentor!
        local fs = _foe.getSkills();
        if (fs.hasSkill("racial.champion") || fs.hasSkill("actives.raise_undead")
            || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
            || fs.hasSkill("effects.berserker_rage") || _foe.ClassName == "orc_berserker")
            return 0.0;
        local enemies = (_info != null && "Enemies" in _info) ? _info.Enemies : this.collectEnemies(_actor, null);
        if (enemies.len() <= 2)
            return 0.0;
        // Gen 37: Never preserve zombie blockers while an Enemy Necromancer is alive (Necromancer possesses them and stalls our push!).
        foreach (eChk in enemies)
        {
            if (eChk != null && !::MSU.isNull(eChk) && eChk.getSkills().hasSkill("actives.raise_undead"))
                return 0.0;
        }

        // Compute current offensive threat of the occupying enemy _foe (heavily discounted by injuries, Dazed, exhaustion, or already having acted!).
        local stFoe = this.enemyLiveStats(_foe);
        local foeHit = this.enemyEffectiveHitOn(_foe, _actor);
        local foeDmgMult = 1.0;
        try { foeDmgMult = _foe.getCurrentProperties().DamageTotalMult; } catch (e) { foeDmgMult = 1.0; }
        local injCount = 0;
        try {
            foreach (sk in fs.m.Skills)
                if (sk != null && sk.isType(::Const.SkillType.TemporaryInjury)) ++injCount;
        } catch (e) {}
        local foeThreat = foeHit * foeDmgMult;
        local foeWep = _foe.getMainhandItem();
        if (foeWep != null && foeWep.isItemType(::Const.Items.ItemType.TwoHanded) && foeWep.isItemType(::Const.Items.ItemType.MeleeWeapon))
            foeThreat *= 1.28;
        if (fs.hasSkill("effects.dazed") || fs.hasSkill("effects.overwhelmed"))
            foeThreat *= 0.65;
        if (injCount >= 2) foeThreat *= 0.58;
        else if (injCount == 1) foeThreat *= 0.76;
        if (stFoe.IsExhausted) foeThreat *= 0.78;
        if (stFoe.TurnDone) foeThreat *= 0.58; // Already acted this round -> keeping alive costs 0 attacks this round!
        if (_foe.getMoraleState() == ::Const.MoraleState.Breaking) foeThreat *= 0.65;

        // Scan mobile/unengaged enemies within 1-2 tiles of _foe's tile who can step into ft if _foe dies!
        local bestRepThreat = 0.0;
        local bestRepUnacted = false;
        foreach (y in enemies)
        {
            if (y == null || ::MSU.isNull(y) || y.getID() == _foe.getID()) continue;
            if (!this.isDangerousMeleeEnemy(y)) continue;
            local yt = y.getTile();
            if (yt == null) continue;
            // Skip enemies already adjacent to _actor (they are already hitting us!).
            if (myTile.getDistanceTo(yt) <= 1) continue;
            local dToSlot = ft.getDistanceTo(yt);
            if (dToSlot > 2 || ::Math.abs(yt.Level - ft.Level) > 1) continue;
            // Replacement must be free of ZoC to step cleanly into ft.
            if (yt.getZoneOfControlCountOtherThan(y.getAlliedFactions()) > 0) continue;
            local stY = this.enemyLiveStats(y);
            local yHit = this.enemyEffectiveHitOn(y, _actor, ft);
            local yDmgMult = 1.0;
            try { yDmgMult = y.getCurrentProperties().DamageTotalMult; } catch (e) { yDmgMult = 1.0; }
            local yThreat = yHit * yDmgMult;
            local yWep = y.getMainhandItem();
            if (yWep != null && yWep.isItemType(::Const.Items.ItemType.TwoHanded) && yWep.isItemType(::Const.Items.ItemType.MeleeWeapon))
                yThreat *= 1.32;
            local ys = y.getSkills();
            if (ys.hasSkill("racial.champion")) yThreat *= 1.35;
            if (ys.hasSkill("effects.berserker_rage") || y.ClassName == "orc_berserker") yThreat *= 1.40;
            if (stY.CanActThisRound) yThreat *= 1.25;
            if (yThreat > bestRepThreat)
            {
                bestRepThreat = yThreat;
                bestRepUnacted = stY.CanActThisRound;
            }
        }

        if (bestRepThreat < foeThreat * 1.55 || (bestRepThreat - foeThreat) < 22.0)
            return 0.0;

        local delta = bestRepThreat - foeThreat;
        local pen = ::Math.minf(36.0, delta * 0.42);
        if (bestRepUnacted && stFoe.TurnDone)
            pen *= 1.30; // Killing an already-acted cripple hands an unacted heavy hitter a FREE swing THIS round!
        // Against morale-immune Undead, killing the blocker gives 0 morale cascade; against living enemies, scale down slightly to respect morale checks.
        if (!_foe.getFlags().has("undead"))
            pen *= 0.58;
        // Berserk killers can turn a kill into +4 AP for shield/retreat/counter-swing.
        if (_actor.getSkills().hasSkill("perk.berserk"))
            pen *= 0.45;
        // Gen 39/40 Regime scaling: disable slot-denial in CRUSHING (blitz finish!), reinforce in PRESSURE, soften in FAVORABLE.
        if (_info != null && ("IsCrushing" in _info) && _info.IsCrushing)
            return 0.0;
        if (_info != null && ("IsPressure" in _info) && _info.IsPressure)
            pen *= 1.20;
        else if (_info != null && ("IsFavorable" in _info) && _info.IsFavorable)
            pen *= 0.50;
        return ::Math.minf(44.0, pen);
    },

    function computeKillEquivalentValue( _actor, _foe, _info = null )
    {
        if (_foe == null || ::MSU.isNull(_foe) || _foe.getMoraleState() == ::Const.MoraleState.Fleeing)
            return 0.0;

        local val = 32.0; // Base board removal & action-economy gain.

        // Living-army Morale Cascade: killing a non-undead enemy triggers morale drops on nearby living enemies!
        if (!_foe.getFlags().has("undead"))
        {
            val += 14.0;
            if (_info != null && "Enemies" in _info)
            {
                local ft = _foe.getTile();
                local nearLiving = 0;
                foreach (e in _info.Enemies)
                {
                    if (e.getID() == _foe.getID() || e.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    if (!e.getFlags().has("undead") && ft.getDistanceTo(e.getTile()) <= 4)
                        ++nearLiving;
                }
                val += ::Math.min(3, nearLiving) * 4.0;
            }
        }

        // Turn-order action denial: killing an enemy BEFORE they act this round saves immediate incoming attacks.
        local st = this.enemyLiveStats(_foe);
        if (st.CanActThisRound)
            val += (st.TurnsUntil <= 3 ? 15.0 : 10.0);

        // Attacker on-kill tempo perks (Berserk +4 AP, Killing Frenzy +25% dmg).
        local aSk = _actor.getSkills();
        if (aSk.hasSkill("perk.berserk")) val += 16.0;
        if (aSk.hasSkill("perk.killing_frenzy") && !aSk.hasSkill("effects.killing_frenzy")) val += 8.0;

        // Threat & Mentor-breach multiplier.
        local fs = _foe.getSkills();
        local isHigh = fs.hasSkill("racial.champion") || fs.hasSkill("actives.raise_undead")
            || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
            || fs.hasSkill("effects.berserker_rage") || _foe.ClassName == "orc_berserker";
        if (!isHigh && _info != null && "Brothers" in _info)
        {
            local ft = _foe.getTile();
            foreach (bro in _info.Brothers)
            {
                if (this.isCasterRole(bro) && ft.getDistanceTo(bro.getTile()) <= 2)
                {
                    isHigh = true;
                    break;
                }
            }
        }
        if (isHigh) val *= 1.45;
        // Subtract continuous Slot-Denial replacement penalty if killing a weak/crippled blocker invites a stronger killer into the hex!
        val -= this.computeReplacementThreatPenalty(_actor, _foe, _info);
        return ::Math.maxf(-8.0, val);
    },

    // Evaluate one concrete AoE strike from _originTile aiming at _targetTile.
    // Strictly detects ANY allied unit on affected tiles so friendly fire is cleanly eliminated.
    function evaluateAoEStrike( _actor, _originTile, _targetTile, _skill, _info = null, _lineLen = 2 )
    {
        local maxLvl = 1;
        try { maxLvl = _skill.getMaxLevelDifference(); } catch (e) { maxLvl = 1; }
        local sid = _skill.getID();
        local tiles = this.getAoEAffectedTiles(_originTile, _targetTile, sid, maxLvl, _lineLen);

        local alliesHit = 0;
        local activeEnemies = 0;
        local fleeingEnemies = 0;
        local lethalKills = 0;
        local priorityKills = 0;
        local totalExpHP = 0.0;
        local totalExpArm = 0.0;
        local totalEffDmg = 0.0;
        local totalCompVal = 0.0;
        local totalExpKills = 0.0;
        local totalValue = 0.0;
        local hitSum = 0.0;
        local nonDefBuffEnemies = 0;
        local hitIDs = {};

        local chiefTile = null;
        if (_info != null && "Brothers" in _info)
        {
            foreach (bro in _info.Brothers)
                if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }
        }

        foreach (t in tiles)
        {
            if (t == null || !t.IsOccupiedByActor) continue;
            local occ = t.getEntity();
            if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying()) continue;
            if (occ.getID() == _actor.getID()) continue;
            if (occ.isAlliedWith(_actor))
            {
                ++alliesHit;
                continue;
            }
            if (!occ.isAttackable() || occ.isHiddenToPlayer() || !t.IsVisibleForPlayer)
                continue;

            local isFleeing = (occ.getMoraleState() == ::Const.MoraleState.Fleeing);
            if (isFleeing)
            {
                ++fleeingEnemies;
                continue;
            }
            ++activeEnemies;
            hitIDs[occ.getID()] <- true;

            // Exact headshot-rate, head/body-armor & head/body-injury weighted expected damage!
            local ed = this.computeSkillExpectedDamage(_actor, _skill, occ, _originTile);
            local killEq = ed.PKill > 0.0 ? this.computeKillEquivalentValue(_actor, occ, _info) : 0.0;
            hitSum += ed.Hit;
            totalExpHP += ed.ExpHP;
            totalExpArm += ed.ExpArm;
            totalEffDmg += ed.ExpVal;
            totalExpKills += ed.PKill;
            totalCompVal += ed.ExpVal + ed.PKill * killEq;

            local os = occ.getSkills();
            if (!os.hasSkill("effects.shieldwall") && !os.hasSkill("effects.riposte"))
                ++nonDefBuffEnemies;

            local kills = (ed.OnHitRawHP >= occ.getHitpoints() * 0.92 && ed.Hit >= 40);
            if (kills)
            {
                ++lethalKills;
                local isUrg = os.hasSkill("racial.champion") || os.hasSkill("actives.raise_undead")
                    || os.hasSkill("actives.horror") || os.hasSkill("actives.miasma")
                    || os.hasSkill("effects.berserker_rage") || occ.ClassName == "orc_berserker"
                    || (chiefTile != null && t.getDistanceTo(chiefTile) <= 2);
                if (isUrg) ++priorityKills;
            }

            // Compute tactical value per enemy hit using focus-target multipliers.
            local baseVal = ed.ExpVal + ed.PKill * killEq * 0.65;
            if (kills) baseVal *= 1.35;
            if (os.hasSkill("effects.riposte")) baseVal *= 0.45;
            else if (os.hasSkill("effects.shieldwall") && ed.Hit < 55) baseVal *= 0.55;
            if (os.hasSkill("racial.champion") || os.hasSkill("effects.berserker_rage")
                || os.hasSkill("actives.raise_undead") || os.hasSkill("actives.horror") || os.hasSkill("actives.miasma"))
                baseVal *= 1.35;
            if (chiefTile != null && t.getDistanceTo(chiefTile) <= 2)
                baseVal *= 1.45;
            if (sid == "actives.shatter")
            {
                // Gen 61 (`g61_smart_aoe_skill1`): Guard against Shatter knockback shoving a wounded enemy out of an allied surround!
                local adjOtherAllies = 0;
                for (local dsh = 0; dsh < 6; ++dsh)
                {
                    if (!t.hasNextTile(dsh)) continue;
                    local ntsh = t.getNextTile(dsh);
                    if (ntsh.IsOccupiedByActor && ::Math.abs(ntsh.Level - t.Level) <= 1)
                    {
                        local ash = ntsh.getEntity();
                        if (ash != null && !::MSU.isNull(ash) && ash.isAlive() && ash.isAlliedWith(_actor) && ash.getID() != _actor.getID())
                            ++adjOtherAllies;
                    }
                }
                if (!kills && occ.getHitpointsPct() <= 0.58 && adjOtherAllies >= 2)
                    baseVal *= 0.72;
                else if (!os.hasSkill("effects.staggered") && !occ.getCurrentProperties().IsImmuneToStun)
                    baseVal += 10.0 * ed.HitF;
            }
            totalValue += baseVal;
        }

        local avgHit = activeEnemies > 0 ? (hitSum / activeEnemies) : 0.0;

        return {
            AimTile = _targetTile,
            AlliesHit = alliesHit,
            ActiveEnemies = activeEnemies,
            FleeingEnemies = fleeingEnemies,
            LethalKills = lethalKills,
            PriorityKills = priorityKills,
            TotalExpHP = totalExpHP,
            TotalExpArm = totalExpArm,
            EffDmg = totalEffDmg,
            CompVal = totalCompVal,
            ExpKills = totalExpKills,
            AvgHit = avgHit,
            NonDefBuffEnemies = nonDefBuffEnemies,
            TotalValue = totalValue,
            HitIDs = hitIDs
        };
    },

    // Measure the highest AP-normalized mathematical expected damage AND kill+morale competitive value achievable
    // by ANY usable non-AoE primary weapon attack (Skill 1) from _originTile (e.g. overhead_strike, pound, split_man,
    // smite, strike, cleave), ensuring a high-hit Skill-1 finish on a wounded enemy properly competes against AoE!
    function bestSingleTargetMetric( _actor, _originTile, _info, _aoeSkill = null )
    {
        local aoeID = _aoeSkill != null ? _aoeSkill.getID() : null;
        local aoeAP = _aoeSkill != null ? _aoeSkill.getActionPointCost() : 6;

        local primSkills = [];
        foreach (s in _actor.getSkills().m.Skills)
        {
            if (s == null || !s.m.IsActive || !s.m.IsAttack || !s.m.IsTargeted || s.m.IsRanged || !s.m.IsWeaponSkill)
                continue;
            local sid = s.getID();
            if (s.m.IsAOE || sid == aoeID) continue;
            if (sid == "actives.knock_out" || sid == "actives.strike_down"
                || sid == "actives.split_shield" || sid == "actives.disarm"
                || sid == "actives.hook" || sid == "actives.repel" || sid == "actives.knock_back"
                || sid == "actives.rf_hook_shield" || sid == "actives.rf_deep_impact"
                || sid == "actives.decapitate" || sid == "actives.exesword_decapitate"
                || sid == "actives.golem_decapitate" || sid == "actives.lash")
                continue;
            if (s.isHidden() || !s.isUsable()) continue;
            primSkills.push(s);
        }
        if (primSkills.len() == 0)
            return { Skill = null, BestEffDmg = 0.0, BestCompVal = 0.0, BestPKill = 0.0, PrimAP = 6, PrimFat = 15, UrgentKillID = -1, AnyKillID = -1 };

        local chiefTile = null;
        if (_info != null && "Brothers" in _info)
        {
            foreach (bro in _info.Brothers)
                if (this.isCasterRole(bro)) { chiefTile = bro.getTile(); break; }
        }

        local bestSkill = null;
        local bestNormDmg = 0.0;
        local bestNormComp = 0.0;
        local bestPKill = 0.0;
        local bestPrimAP = 6;
        local bestPrimFat = 15;
        local urgentKillID = -1;
        local anyKillID = -1;
        local enemies = (_info != null && "Enemies" in _info) ? _info.Enemies : this.collectEnemies(_actor, null);

        foreach (prim in primSkills)
        {
            local minR = prim.getMinRange();
            local maxR = prim.getMaxRange();
            local pAP = ::Math.max(1, prim.getActionPointCost());
            local pFat = prim.getFatigueCost();
            local apScale = ::Math.maxf(1.0, aoeAP.tofloat() / pAP.tofloat());

            foreach (foe in enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ft = foe.getTile();
                local d = _originTile.getDistanceTo(ft);
                if (d < minR || d > maxR) continue;
                local ok = false;
                try { ok = prim.isUsableOn(ft, _originTile); } catch (e) { ok = false; }
                if (!ok) continue;

                local ed = this.computeSkillExpectedDamage(_actor, prim, foe, _originTile);
                local killEq = ed.PKill > 0.0 ? this.computeKillEquivalentValue(_actor, foe, _info) : 0.0;
                local normEff = ed.ExpVal * apScale;
                local normComp = (ed.ExpVal + ed.PKill * killEq) * apScale;

                if (normEff > bestNormDmg) bestNormDmg = normEff;
                if (ed.PKill > bestPKill) bestPKill = ed.PKill;
                if (normComp > bestNormComp)
                {
                    bestNormComp = normComp;
                    bestSkill = prim;
                    bestPrimAP = pAP;
                    bestPrimFat = pFat;
                }

                if (ed.OnHitRawHP >= foe.getHitpoints() * 0.95 && ed.Hit >= 48)
                {
                    anyKillID = foe.getID();
                    local fs = foe.getSkills();
                    local st = this.enemyLiveStats(foe);
                    local isUrg = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 2)
                        || fs.hasSkill("racial.champion") || fs.hasSkill("actives.raise_undead")
                        || fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma")
                        || fs.hasSkill("effects.berserker_rage") || foe.ClassName == "orc_berserker"
                        || (st.CanActThisRound && this.isHeavyMeleeThreat(foe, _actor));
                    if (isUrg) urgentKillID = foe.getID();
                }
            }
        }
        return {
            Skill = bestSkill,
            BestEffDmg = bestNormDmg,
            BestCompVal = bestNormComp,
            BestPKill = bestPKill,
            PrimAP = bestPrimAP,
            PrimFat = bestPrimFat,
            UrgentKillID = urgentKillID,
            AnyKillID = anyKillID
        };
    },

    // Compute the minimum expected-damage ratio (AoE E[Dmg] / AP-normalized Skill-1 E[Dmg]) required to justify
    // spending an AoE skill's higher Fatigue/AP cost over focused Skill-1 damage (covers Greatsword split/swing,
    // 2H Flail thresh, 2H Axe round_swing/split_axe, 2H Hammer shatter, Polearm reap, and Reforged AoE swings/splits).
    function computeAoERequiredMult( _actor, _aoeSkill, _single, _ev, _kind, _moveAP = 0 )
    {
        local aoeFat = _aoeSkill.getFatigueCost();
        local primFat = (_single != null && _single.PrimFat > 0) ? _single.PrimFat : 15;
        local fatDelta = ::Math.max(0, aoeFat - primFat);
        local fatPct = _actor.getFatigueMax() > 0 ? (_actor.getFatigue().tofloat() / _actor.getFatigueMax().tofloat()) : 0.0;

        // Require AoE expected damage to significantly beat focused Skill-1 expected damage:
        // base 1.35x + extra fatigue surcharge (+1.2% per extra Fat up to +0.25) + tiredness surcharge + step AP surcharge.
        // (Extra AP cost of AoE vs Skill 1 is already folded into _single.BestEffDmg via apScale = aoeAP / primAP.)
        local reqMult = 1.35 + ::Math.minf(0.25, fatDelta * 0.012);
        local isUndead = _actor.getFlags().has("undead");
        if (!isUndead && fatPct >= 0.35)
            reqMult += (fatPct - 0.35) * 0.65;
        else if (fatPct >= 0.40)
            reqMult += (fatPct - 0.40) * 0.55;
        if (_moveAP > 0)
            reqMult += _moveAP * 0.03;

        // Gen 61 (`g61_smart_aoe_skill1`): Discrete turn-attack count preservation for living brothers
        // (e.g. 9-10 AP Polearm `2 x 5-AP Impale` or 8-9 AP 1H/Cleaver `2 x 4-AP Strike` vs 1 non-lethal 2-target AoE),
        // keeping zero-fatigue Undead (`p6`) and 3-target sweeps unthrottled!
        if (!isUndead && _single != null && _ev.ActiveEnemies <= 2 && _ev.LethalKills == 0)
        {
            local curAP = ::Math.max(0, _actor.getActionPoints() - _moveAP);
            local primAP = ::Math.max(1, _single.PrimAP);
            local aoeAP = ::Math.max(1, _aoeSkill.getActionPointCost());
            local nPrim = curAP / primAP;
            local nAfter = curAP >= aoeAP ? ((curAP - aoeAP) / primAP) : 0;
            if (nPrim > 1 + nAfter)
                reqMult *= 1.14;
        }

        // High-risk 360-degree -15% hitchance AoEs (Thresh, Round Swing) require an even clearer edge (>= 1.60x).
        if (_kind == "thresh")
            reqMult = ::Math.maxf(reqMult, 1.60);

        // Modest relaxation when AoE delivers a multi-kill (>= 2) or secures a kill Skill 1 cannot get,
        // while still requiring a clear expected-damage advantage over Skill 1.
        if (_ev.LethalKills >= 2)
            reqMult = ::Math.maxf(1.20, reqMult - 0.22);
        else if (_ev.LethalKills >= 1 && (_single == null || _single.AnyKillID == -1))
            reqMult = ::Math.maxf(1.25, reqMult - 0.14);

        return reqMult;
    },

    // Unified Zero-Friendly-Fire optimizer & expected-damage gate for standing melee AoE behaviors:
    //   kind = "reap"   (ai_attack_reap: actives.reap, actives.censer_castigate)
    //   kind = "swing"  (ai_attack_swing: actives.shatter, actives.swing, actives.rf_cleaving_swing, actives.sweep, ...)
    //   kind = "split"  (ai_attack_split: actives.split, actives.rf_cleaving_split, actives.split_axe, ...)
    //   kind = "thresh" (ai_attack_thresh: actives.thresh, actives.round_swing, ...)
    function evaluateSmartMeleeAoE( _behavior, _actor, _origScore, _kind )
    {
        _behavior.m.TargetTile = null;
        _behavior.m.Skill = null;
        if (_actor.getActionPoints() < ::Const.Movement.AutoEndTurnBelowAP
            || _actor.getMoraleState() == ::Const.MoraleState.Fleeing
            || _actor.getCurrentProperties().IsStunned)
            return ::Const.AI.Behavior.Score.Zero;

        local info = this.assessBattle(_actor, _behavior.getAgent());
        if (info.Enemies.len() == 0)
            return ::Const.AI.Behavior.Score.Zero;

        // Respect ironclad Phase-1 tactical combo / buff-expire wait for Autopilot player brothers.
        if (::Autopilot.isUnderAIControl(_actor) && ::Tactical.TurnSequenceBar.canEntityWait(_actor))
        {
            local wPlan = this.evaluateTacticalWait(_actor, info, _behavior.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
                return ::Const.AI.Behavior.Score.Zero;
        }

        local skill = _behavior.selectSkill(_behavior.m.PossibleSkills);
        if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
            return ::Const.AI.Behavior.Score.Zero;

        local myTile = _actor.getTile();
        local lineLen = 2;
        if (_kind == "split")
        {
            try { if (_behavior.m.Length > 0) lineLen = _behavior.m.Length; } catch (e) { lineLen = 2; }
        }

        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local fatAfter = availFat - skill.getFatigueCost();
        local single = this.bestSingleTargetMetric(_actor, myTile, info, skill);

        local bestEval = null;
        local aimCandidates = (_kind == "thresh") ? [myTile.hasNextTile(0) ? myTile.getNextTile(0) : null] : this.collectAoEAimTiles(myTile, skill);

        foreach (aimTile in aimCandidates)
        {
            if (aimTile == null) continue;
            if (_kind != "thresh")
            {
                local usable = false;
                try { usable = skill.isUsableOn(aimTile, myTile); } catch (e) { usable = false; }
                if (!usable) continue;
            }
            else
            {
                // For 360-degree thresh/round_swing, find any valid target tile to execute the skill on.
                local validAim = null;
                for (local d = 0; d < 6; ++d)
                {
                    if (!myTile.hasNextTile(d)) continue;
                    local nt = myTile.getNextTile(d);
                    local ok = false;
                    try { ok = skill.isUsableOn(nt, myTile); } catch (e) { ok = false; }
                    if (ok) { validAim = nt; break; }
                }
                if (validAim == null) continue;
                aimTile = validAim;
            }

            local ev = this.evaluateAoEStrike(_actor, myTile, aimTile, skill, info, lineLen);
            // HARD ZERO FRIENDLY-FIRE RULE: never hit ANY ally (brothers, Mentor, Lich King, pets, undead allies)!
            if (ev.AlliesHit > 0)
                continue;
            // Require at least 2 active non-fleeing enemies hit (3+ for 360-degree thresh/round_swing unless multi-kill).
            if (_kind == "thresh")
            {
                if (ev.ActiveEnemies < 3 && !(ev.ActiveEnemies == 2 && ev.LethalKills >= 2 && fatAfter >= 14))
                    continue;
            }
            else
            {
                if (ev.ActiveEnemies < 2)
                    continue;
            }
            // Do not waste 2x fatigue grazing Shieldwall/Riposte turtles at poor hit chance with zero kills.
            if (ev.LethalKills == 0 && ev.NonDefBuffEnemies == 0 && ev.AvgHit < 52)
                continue;
            if (ev.ActiveEnemies == 2 && ev.LethalKills == 0 && ev.AvgHit < 38)
                continue;
            // Fatigue headroom gate for non-lethal 2-target AoEs.
            if (ev.ActiveEnemies == 2 && ev.LethalKills == 0 && fatAfter < 10)
                continue;

            // UNIVERSAL UNIFIED EXPECTED-VALUE COMPETITION GATE:
            // Compares AoE CompVal = Sum(part-aware ExpDmg + Head/Body Injury + P(kill)*KillMorale)
            // directly against Skill-1 AP-normalized BestCompVal * reqMult (scaled by extra Fatigue, tiredness, and 360 risk).
            // Smooth & continuous (never absolute): a reliable Skill-1 wounded finish beats marginal 2-man AoEs,
            // while a multi-kill AoE or overwhelming 3-man sweep still cleanly wins over a routine single finish!
            local reqMult = this.computeAoERequiredMult(_actor, skill, single, ev, _kind, 0);
            if (single.UrgentKillID != -1 && ev.LethalKills == 0)
                reqMult += 0.18;
            if (single.BestCompVal > 0.0 && ev.CompVal < single.BestCompVal * reqMult)
                continue;

            if (bestEval == null || ev.TotalValue > bestEval.TotalValue)
                bestEval = ev;
        }

        if (bestEval == null)
            return ::Const.AI.Behavior.Score.Zero;

        _behavior.m.Skill = skill;
        _behavior.m.TargetTile = bestEval.AimTile;

        local bMult = 1.0;
        try { bMult = _behavior.getProperties().BehaviorMult[_behavior.m.ID]; } catch (e) {}
        if (bMult <= 0.0) bMult = 1.0;

        // Calibrate score so clean 0-FF high-expected-damage sweeps reliably beat single-target Attack.Default (~180-550)
        // while staying cleanly below wounded_retreat (820) and emergency rescues / kiting / Shieldwall (850-1650).
        local targetScore = ::Const.AI.Behavior.Score.Attack * bMult
            * (bestEval.ActiveEnemies >= 3 ? 4.8 : (bestEval.LethalKills >= 1 ? 3.8 : 2.8))
            + bestEval.TotalValue * 2.2
            + bestEval.LethalKills * 140.0 + bestEval.PriorityKills * 110.0;
        if (_origScore > 0.0)
            targetScore = ::Math.maxf(targetScore, _origScore * (bestEval.ActiveEnemies >= 3 ? 1.35 : 1.10));
        local scoreCap = (bestEval.ActiveEnemies >= 3 || bestEval.LethalKills >= 1) ? 780.0 : 620.0;
        return ::Math.minf(scoreCap, targetScore);
    },

    // Find the best zero-friendly-fire actives.reap plan for a 2-tile polearm wielder (standing OR after a 1-2 tile safe non-ZoC step),
    // using live previewSkillCostsAfterMove() so Polearm Mastery (5 AP) & Vigorous Assault (-1 AP / 2 tiles) work seamlessly,
    // and enforcing the mathematical expected-damage margin over Skill-1 strike!
    function findBestReapPlan( _behavior, _actor, _info )
    {
        if (_actor == null || _info == null || _info.Enemies.len() < 2)
            return null;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor) || _actor.getCurrentProperties().IsStunned)
            return null;
        local reap = _actor.getSkills().getSkillByID("actives.reap");
        if (reap == null || reap.isHidden() || !reap.isUsable())
            return null;

        local myTile = _actor.getTile();
        local inZoC = myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0;
        local ap = _actor.getActionPoints();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local reapAP = reap.getActionPointCost();
        local reapFat = reap.getFatigueCost();

        // Optimistic minimum AP after move-discount perks (Vigorous Assault / Vanquisher).
        local skills = _actor.getSkills();
        local hasMoveDiscount = skills.hasSkill("perk.rf_vigorous_assault") || skills.hasSkill("perk.rf_vanquisher");
        local optimisticAP = hasMoveDiscount ? ::Math.max(1, reapAP - 2) : reapAP;
        if (ap < optimisticAP)
            return null;

        // Check standing single-target baseline (and urgent kill check).
        local singleHere = this.bestSingleTargetMetric(_actor, myTile, _info, reap);
        local canStep = (!inZoC && !_actor.getCurrentProperties().IsRooted && !this.shouldWoundedRetreat(_actor, _info));

        local origins = [{ Tile = myTile, MoveAP = 0, MoveFat = 0, EffAP = reapAP, EffFat = reapFat }];
        if (canStep && (ap - optimisticAP) >= 2)
        {
            local maxStepTiles = (ap - optimisticAP) >= 4 ? 2 : 1;
            local navigator = ::Tactical.getNavigator();
            local settings = this.navSettings(_actor, navigator);
            local cands = this.tilesInRange(myTile, 1, maxStepTiles);
            foreach (dest in cands)
            {
                if (!dest.IsEmpty || dest.ID == myTile.ID) continue;
                if (dest.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0) continue;
                if (_behavior != null && _behavior.hasNegativeTileEffect(dest, _actor)) continue;
                // Do not step into an uphill polearm/melee trap or isolated forward danger for a reap.
                local uphill = this.isUphillMeleeTrap(dest, _actor, _info);
                if (uphill.IsTrap || uphill.PolearmTrap) continue;
                if (!navigator.findPath(myTile, dest, settings, 0)) continue;
                local cost = navigator.getCostForPath(_actor, settings, ap, availFat);
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles > maxStepTiles) continue;
                local eff = this.previewSkillCostsAfterMove(_actor, reap, cost);
                if (ap - cost.ActionPointsRequired < eff.AP || availFat - cost.FatigueRequired < eff.Fat)
                    continue;
                // Avoid stepping directly adjacent to an unengaged dangerous melee killer when current tile was safer.
                local curThreatD = this.nearestDangerousMeleeDist(_actor, _info.Enemies);
                local newThreatD = this.nearestDangerousMeleeDistAt(dest, _info.Enemies);
                if (curThreatD >= 3 && newThreatD <= 1) continue;
                origins.push({
                    Tile = dest,
                    MoveAP = cost.ActionPointsRequired,
                    MoveFat = cost.FatigueRequired,
                    EffAP = eff.AP,
                    EffFat = eff.Fat
                });
            }
        }

        local bestPlan = null;
        local bestRank = -9999.0;

        foreach (org in origins)
        {
            local oTile = org.Tile;
            if (ap - org.MoveAP < org.EffAP || availFat - org.MoveFat < org.EffFat)
                continue;
            local fatAfter = availFat - org.MoveFat - org.EffFat;
            local singleOrg = (oTile.ID == myTile.ID) ? singleHere : this.bestSingleTargetMetric(_actor, oTile, _info, reap);
            local refSingle = (singleOrg.BestCompVal >= singleHere.BestCompVal) ? singleOrg : singleHere;
            local aimTiles = this.collectAoEAimTiles(oTile, reap);

            foreach (aim in aimTiles)
            {
                local usable = false;
                try { usable = reap.isUsableOn(aim, oTile); } catch (e) { usable = false; }
                if (!usable) continue;

                local ev = this.evaluateAoEStrike(_actor, oTile, aim, reap, _info, 2);
                // STRICT ZERO FRIENDLY FIRE!
                if (ev.AlliesHit > 0 || ev.ActiveEnemies < 2)
                    continue;
                if (ev.LethalKills == 0 && ev.NonDefBuffEnemies == 0 && ev.AvgHit < 52)
                    continue;
                if (ev.ActiveEnemies == 2 && ev.LethalKills == 0)
                {
                    if (fatAfter < 10) continue;
                    if (ev.AvgHit < 40) continue;
                }
                // Unified mathematical expected-value margin over Skill-1 strike (damage + head/body injury + kill/morale competition + fatigue + step AP)!
                local reqMult = this.computeAoERequiredMult(_actor, reap, refSingle, ev, "reap", org.MoveAP);
                if (singleHere.UrgentKillID != -1 && ev.LethalKills == 0)
                    reqMult += 0.18;
                if (refSingle.BestCompVal > 0.0 && ev.CompVal < refSingle.BestCompVal * reqMult)
                    continue;

                // Rank candidate (origin, aim) plans: 3-man clean sweeps >> 2-man lethal sweeps > 2-man clean sweeps; prefer staying on high ground.
                local rank = ev.TotalValue
                    + (ev.ActiveEnemies >= 3 ? 85.0 : 0.0)
                    + ev.LethalKills * 55.0 + ev.PriorityKills * 45.0
                    + (oTile.Level - myTile.Level) * 14.0
                    - org.MoveAP * 2.5
                    - (oTile.IsBadTerrain ? 12.0 : 0.0);
                if (rank > bestRank)
                {
                    bestRank = rank;
                    local behScore = (ev.ActiveEnemies >= 3) ? 740.0 : (ev.LethalKills >= 1 ? 660.0 : 590.0);
                    bestPlan = {
                        OriginTile = oTile,
                        AimTile = aim,
                        Skill = reap,
                        Eval = ev,
                        Score = behScore,
                        NeedsMove = (oTile.ID != myTile.ID)
                    };
                }
            }
        }
        return bestPlan;
    },

    // Precision timing optimizer for actives.decapitate (Cleaver Duelists & Lich King):
    //   1. Execution: use when Decapitate secures a kill that primary Cleave cannot reliably confirm.
    //   2. Anti-Resurrection Behead: use to permanently behead Zombies / Wiedergangers / Fallen Heroes.
    //   3. Overkill Prevention: VETO when Cleave already kills a non-zombie cleanly (saves +67% fatigue!).
    //   4. 1-2 Combo & Wounded Burst: on full/high-HP targets, swing Cleave FIRST (2x bleed + drop HP + cheap fat),
    //      then follow up with Decapitate on swing 2 once HP is wounded and armor is low (or on bleed-immune wounded targets!).
    function evaluateSmartDecapitate( _behavior, _actor, _origScore )
    {
        _behavior.m.TargetTile = null;
        _behavior.m.Skill = null;
        if (_actor.getActionPoints() < ::Const.Movement.AutoEndTurnBelowAP
            || _actor.getMoraleState() == ::Const.MoraleState.Fleeing
            || _actor.getCurrentProperties().IsStunned)
            return ::Const.AI.Behavior.Score.Zero;

        local info = this.assessBattle(_actor, _behavior.getAgent());
        if (info.Enemies.len() == 0)
            return ::Const.AI.Behavior.Score.Zero;

        if (::Autopilot.isUnderAIControl(_actor) && ::Tactical.TurnSequenceBar.canEntityWait(_actor))
        {
            local wPlan = this.evaluateTacticalWait(_actor, info, _behavior.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
                return ::Const.AI.Behavior.Score.Zero;
        }

        local decap = _behavior.selectSkill(_behavior.m.PossibleSkills);
        if (decap == null || decap.isHidden() || !decap.isUsable() || !decap.isAffordable())
            return ::Const.AI.Behavior.Score.Zero;

        local cleave = _actor.getSkills().getSkillByID("actives.cleave");
        if (cleave != null && (cleave.isHidden() || !cleave.isUsable() || !cleave.isAffordable()))
            cleave = null;

        local myTile = _actor.getTile();
        local ap = _actor.getActionPoints();
        local decapAP = decap.getActionPointCost();
        local decapFat = decap.getFatigueCost();
        local availFat = _actor.getFatigueMax() - _actor.getFatigue();
        local fatPct = _actor.getFatigue().tofloat() / ::Math.maxf(1.0, _actor.getFatigueMax().tofloat());
        local canSwingTwice = (ap >= decapAP * 2);
        local isPlayerBro = (_actor.getFaction() == ::Const.Faction.Player);

        local enemyHasNecro = false;
        foreach (e in info.Enemies)
        {
            if (e.getMoraleState() != ::Const.MoraleState.Fleeing && e.getSkills().hasSkill("actives.raise_undead"))
            {
                enemyHasNecro = true;
                break;
            }
        }

        local bestTile = null;
        local bestScore = 0.0;

        foreach (foe in info.Enemies)
        {
            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d < decap.getMinRange() || d > decap.getMaxRange()) continue;
            local usable = false;
            try { usable = decap.isUsableOn(ft, myTile); } catch (e) { usable = false; }
            if (!usable) continue;

            local hp = foe.getHitpoints();
            local hpPct = foe.getHitpointsPct();
            local bleedImmune = foe.getCurrentProperties().IsImmuneToBleeding;
            local cn = foe.ClassName;
            local isZombieRes = foe.getFlags().has("zombie_minion")
                || cn == "zombie" || cn == "zombie_yeoman" || cn == "zombie_knight"
                || cn == "rf_zombie_hero" || cn == "zombie_betrayer";

            local dEd = this.computeSkillExpectedDamage(_actor, decap, foe, myTile);
            local dHit = dEd.Hit;
            local dExpHP = dEd.OnHitHP;
            local dRawHP = dEd.OnHitRawHP;
            if (dHit < 32) continue;

            local cHit = dHit, cExpHP = 0.0, cRawHP = 0.0;
            if (cleave != null)
            {
                local cEd = this.computeSkillExpectedDamage(_actor, cleave, foe, myTile);
                cHit = cEd.Hit;
                cExpHP = cEd.OnHitHP;
                cRawHP = cEd.OnHitRawHP;
            }

            local decapKills = (dRawHP >= hp * 0.92 && dHit >= 38);
            local cleaveCleanKills = (cleave != null && cRawHP >= hp * 1.12 && cHit >= 45);

            local modeMult = 0.0;
            // Mode A: True Execution (Decapitate kills what Cleave cannot reliably kill!).
            if (decapKills && !cleaveCleanKills)
            {
                modeMult = 1.65;
            }
            // Mode B: Anti-Resurrection Zombie / Fallen Hero Behead!
            else if (isZombieRes && dExpHP >= hp * (enemyHasNecro ? 0.72 : 0.85) && dHit >= 38
                && (availFat >= decapFat + 6 || enemyHasNecro || foe.getHitpointsMax() >= 115))
            {
                modeMult = (enemyHasNecro || foe.getHitpointsMax() >= 115) ? 1.65 : 1.40;
            }
            // Mode C: Overkill Prevention (never waste +67% fatigue overkilling non-resurrecting low-HP foes Cleave already kills!).
            else if (cleaveCleanKills)
            {
                continue;
            }
            // Mode D: Wounded HP Burst (strictly after target HP & armor are opened; swing Cleave first on full-HP targets!).
            else
            {
                local hpGate = bleedImmune ? 0.72 : (canSwingTwice ? 0.50 : 0.58);
                if (hpPct > hpGate) continue;
                if (dHit < 48) continue;
                local fatBuf = isPlayerBro ? 16 : 12;
                if (_actor.getFatigueMax() > 0 && (availFat < decapFat + fatBuf || (isPlayerBro && fatPct > 0.68))) continue;
                if (cleave != null)
                {
                    local minGain = bleedImmune ? 12.0 : 22.0;
                    local minRatio = bleedImmune ? 1.15 : 1.24;
                    if (dExpHP < cExpHP + minGain || dExpHP < cExpHP * minRatio)
                        continue;
                }
                modeMult = 1.32;
            }

            // Score using vanilla queryTargetValue (which already incorporates our scoreFocusTarget multipliers!).
            local tv = 1.0;
            try { tv = _behavior.queryTargetValue(_actor, foe, decap); } catch (e) { tv = 1.0; }
            local sc = ::Const.AI.Behavior.Score.Attack * tv * modeMult * (dHit * 0.01);
            if (decapKills) sc = ::Math.maxf(sc, 420.0 * modeMult);
            if (sc > bestScore)
            {
                bestScore = sc;
                bestTile = ft;
            }
        }

        if (bestTile == null)
            return ::Const.AI.Behavior.Score.Zero;

        _behavior.m.Skill = decap;
        _behavior.m.TargetTile = bestTile;
        return bestScore;
    },

    // Precision gate for 2H Mace actives.strike_down & 1H Mace actives.knock_out:
    // eliminates routine / overkill / low-value / surrounded-fodder / low-fatigue stun spam (preserving full-dmg Dazing Cudgel
    // + Reforged Concussive Strikes headshot stuns!), while firing cleanly on genuine clutch stuns (Champions, Berserkers,
    // Knights, Warlords, Executioners, Mentor-breachers, and active Riposte/Spearwall cancels).
    function evaluateSmartKnockOut( _behavior, _actor, _origScore )
    {
        if ((typeof _origScore != "integer" && typeof _origScore != "float") || _origScore <= 0.0 || _behavior.m.Skill == null)
            return _origScore;

        local info = this.assessBattle(_actor, _behavior.getAgent());
        if (::Tactical.TurnSequenceBar.canEntityWait(_actor))
        {
            local wPlan = this.evaluateTacticalWait(_actor, info, _behavior.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
            {
                _behavior.m.TargetTile = null;
                _behavior.m.Skill = null;
                _behavior.m.BestTarget = null;
                return ::Const.AI.Behavior.Score.Zero;
            }
        }

        local skill = _behavior.m.Skill;
        local sid = skill.getID();
        // Only govern Mace stun skills (leave Disarm, RF Hook Shield, and RF Deep Impact unaffected).
        if (sid != "actives.strike_down" && sid != "actives.knock_out")
            return _origScore;

        local foe = null;
        if (_behavior.m.TargetTile != null && _behavior.m.TargetTile.IsOccupiedByActor)
            foe = _behavior.m.TargetTile.getEntity();
        else if (_behavior.m.BestTarget != null)
        {
            if (typeof _behavior.m.BestTarget == "table" && ("Target" in _behavior.m.BestTarget))
                foe = _behavior.m.BestTarget.Target;
            else
                foe = _behavior.m.BestTarget;
        }

        local veto = false;
        if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying()
            || foe.getMoraleState() == ::Const.MoraleState.Fleeing
            || foe.getCurrentProperties().IsStunned
            || foe.getCurrentProperties().IsImmuneToStun)
        {
            veto = true;
        }

        local isEmergencyPeel = false;
        local isApexKiller = false;
        local isCancelStance = false;

        if (!veto)
        {
            local is2H = (sid == "actives.strike_down");
            local prim = _actor.getSkills().getSkillByID(is2H ? "actives.cudgel" : "actives.bash");
            if (prim == null || prim.isHidden() || !prim.isUsable() || !prim.isAffordable())
                prim = this.cheapestMeleeSkill(_actor);

            local ft = foe.getTile();
            local fs = foe.getSkills();
            local cn = foe.ClassName;
            local st = this.enemyLiveStats(foe);
            local elite = this.enemyEliteScore(foe, info);
            local availFat = _actor.getFatigueMax() - _actor.getFatigue();
            local fatPct = _actor.getFatigue().tofloat() / ::Math.maxf(1.0, _actor.getFatigueMax().tofloat());
            local skillFat = skill.getFatigueCost();

            // Check emergency peel: enemy breaching Mentor (dist <= 2) or adjacent to a ranged / wounded (<48% HP) unshielded brother.
            foreach (bro in info.Brothers)
            {
                local bt = bro.getTile();
                local bd = ft.getDistanceTo(bt);
                if (this.isCasterRole(bro) && bd <= 2)
                {
                    isEmergencyPeel = true;
                    break;
                }
                if (bd <= 1 && (this.isRangedRole(bro) || (!::BGP.hasShield(bro) && bro.getHitpointsPct() <= 0.48)))
                {
                    isEmergencyPeel = true;
                    break;
                }
            }

            isApexKiller = fs.hasSkill("racial.champion") || fs.hasSkill("effects.berserker_rage")
                || cn == "orc_berserker" || cn == "orc_warlord"
                || cn == "knight" || cn == "rf_knight_anointed"
                || cn == "executioner" || cn == "desert_devil"
                || cn == "barbarian_chosen" || cn == "barbarian_champion"
                || cn == "swordmaster" || cn == "blade_dancer"
                || cn == "rf_marshal" || cn == "nomad_leader" || cn == "hedge_knight";

            isCancelStance = (fs.hasSkill("effects.riposte") || fs.hasSkill("effects.spearwall") || fs.hasSkill("effects.shieldwall"))
                && elite >= 1.25 && foe.getHitpointsPct() >= 0.50;

            local stunHit = 50;
            try { stunHit = skill.getHitchance(foe); } catch (e) {}

            // 1. Kill > Stun: never spend 2x fatigue for 0.5x damage when primary Cudgel/Bash already kills or target is dying!
            if (prim != null && prim.getID() != sid)
            {
                local pEd = this.computeSkillExpectedDamage(_actor, prim, foe, _actor.getTile());
                if (pEd.OnHitRawHP >= foe.getHitpoints() * 0.90 && pEd.Hit >= 40)
                    veto = true;
            }
            if (!veto && !isEmergencyPeel && foe.getHitpointsPct() <= 0.42 && foe.getHitpoints() <= 60)
                veto = true;

            // 2. Hit chance & Fatigue discipline.
            if (!veto)
            {
                if (isEmergencyPeel)
                {
                    if (stunHit < 42 || availFat < skillFat + 6)
                        veto = true;
                }
                else
                {
                    if (stunHit < 52 || availFat < skillFat + 22 || fatPct > 0.58)
                        veto = true;
                }
            }

            // 3. Surround discipline: do not stun enemies already surrounded by 3+ allies (just smash them down!).
            local adjAllies = 0;
            if (!veto)
            {
                for (local d = 0; d < 6; ++d)
                {
                    if (!ft.hasNextTile(d)) continue;
                    local nt = ft.getNextTile(d);
                    if (nt.IsOccupiedByActor && ::Math.abs(nt.Level - ft.Level) <= 1 && nt.getEntity().isAlliedWith(_actor))
                        ++adjAllies;
                }
                if (adjAllies >= 3 && !isEmergencyPeel && (!isApexKiller || foe.getHitpointsPct() <= 0.60))
                    veto = true;
            }

            // 4. Target threat tier & Daze/Concussive-Strikes discipline:
            //    2H Cudgel already deals 2x damage + auto-Daze 2T + free headshot Stun (rf_concussive_strikes).
            //    Reserve Strike Down / Knock Out strictly for Apex Killers, Emergency Peels, Stance Cancels, or high-elite unacted undazed 2H threats!
            if (!veto)
            {
                local hasConcussive = _actor.getSkills().hasSkill("perk.rf_concussive_strikes");
                local highElite = this.isHeavyMeleeThreat(foe, _actor) && elite >= (hasConcussive ? 1.80 : 1.65)
                    && foe.getHitpointsPct() >= 0.58 && adjAllies <= 2
                    && st.CanActThisRound && (!hasConcussive || st.TurnsUntil <= 4)
                    && !fs.hasSkill("effects.dazed");
                if (!isEmergencyPeel && !isApexKiller && !isCancelStance && !highElite)
                    veto = true;
            }

            // 5. Turn-order & late-battle cleanup discipline.
            if (!veto && !st.CanActThisRound)
            {
                if (!is2H)
                {
                    if (!isEmergencyPeel && !isCancelStance)
                        veto = true;
                }
                else
                {
                    // Even for 2-turn Strike Down, only stun an already-acted enemy if it's a healthy Apex Killer or Emergency Peel with abundant stamina.
                    if (!((isEmergencyPeel || isApexKiller) && foe.getHitpointsPct() >= 0.58 && availFat >= skillFat + 26))
                        veto = true;
                }
            }
            if (!veto && info.ActiveEnemies <= 3 && !isEmergencyPeel && !isApexKiller)
                veto = true;
        }

        if (veto)
        {
            _behavior.m.TargetTile = null;
            _behavior.m.Skill = null;
            _behavior.m.BestTarget = null;
            return ::Const.AI.Behavior.Score.Zero;
        }

        if (isEmergencyPeel || isApexKiller || isCancelStance)
            return ::Math.maxf(_origScore, 340.0);
        return _origScore * 0.85;
    }
};

// Smart pet unleash timing for Autopilot (replaces vanilla Round 1 "Playing with dog" / suicidal "Bullying with dog").
::BGP.HooksMod.hook("scripts/ai/autopilot_unleash_dog", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (!::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return __original(_entity);
        // Never interfere with Pale Sovereign Mentor's Lich King (handled by pale_sovereign/autopilot.nut).
        if ("PaleSovereign" in ::getroottable() && ::PaleSovereign.isChief(_entity) && ::PaleSovereign.mainPet() != null)
            return ::Const.AI.Behavior.Score.Zero;
        this.m.Skill = null;
        this.m.TargetTile = null;
        if (_entity.getActionPoints() < ::Const.Movement.AutoEndTurnBelowAP)
            return ::Const.AI.Behavior.Score.Zero;
        if (_entity.getMoraleState() == ::Const.MoraleState.Fleeing || ::Tactical.State.isAutoRetreat())
            return ::Const.AI.Behavior.Score.Zero;
        this.m.Skill = this.selectSkill(this.m.PossibleSkills);
        if (this.m.Skill == null)
            return ::Const.AI.Behavior.Score.Zero;
        local plan = F.evaluateSmartPetUnleash(this, _entity, this.m.Skill);
        if (plan.Tile == null || plan.Score <= 0.0)
        {
            this.m.Skill = null;
            return ::Const.AI.Behavior.Score.Zero;
        }
        this.m.TargetTile = plan.Tile;
        return plan.Score;
    };
});

// Prevent shieldbearers with Reforged Line Breaker from breaking Phalanx cohesion or diving into surrounds,
// and stop wounded / unshielded 2H brothers from using actives.rf_pummel to push forward into lethal surrounds!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_line_breaker", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0 || !::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return score;
        if (::BGP.hasShield(_entity))
        {
            // Never push out of an active Shieldwall/Spearwall or dive solo into 3+ enemies.
            if (_entity.getSkills().hasSkill("effects.shieldwall") || _entity.getSkills().hasSkill("effects.spearwall"))
                return ::Const.AI.Behavior.Score.Zero;
            if (this.m.TargetTile != null)
            {
                local destZones = this.m.TargetTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                if (destZones >= 3 || _entity.getSkills().hasSkill("perk.rf_phalanx"))
                    return ::Const.AI.Behavior.Score.Zero;
            }
        }
        else if (this.m.TargetTile != null)
        {
            // Gen 45 & 46: Unshielded 2H Hammer/Mace (actives.rf_pummel) steps into TargetTile on hit!
            // Never push forward when wounded (< 65% HP), into 2+ enemy ZoC, or onto an isolated dAllies == 0 flank tile (use normal Smite instead!).
            local hpPct = _entity.getHitpointsPct();
            local destZones = this.m.TargetTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
            if (hpPct < 0.65 || destZones >= 2)
                return ::Const.AI.Behavior.Score.Zero;
            local info = F.assessBattle(_entity, this.getAgent());
            local expLB = F.evaluateTileExposure(_entity, this.m.TargetTile, info);
            if (expLB.AdjAllies == 0)
                return ::Const.AI.Behavior.Score.Zero;
            local skAP = (this.m.Skill != null) ? this.m.Skill.getActionPointCost() : 6;
            if (F.isSuicidalDiveV2(_entity, this.m.TargetTile, info, ::Math.max(0, _entity.getActionPoints() - skAP)))
                return ::Const.AI.Behavior.Score.Zero;
        }
        return score;
    };
});

// Gen 45: Prevent Reforged ai_distract from casting actives.rf_shield_bash on Autopilot Shieldbearers
// bypassing BGP_Frontline's fatigue headroom check (which otherwise stamina-locks tanks at 0 Fatigue for R3-R7!).
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_distract", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0 || !::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return score;
        if (::BGP.hasShield(_entity) && this.m.Skill != null && this.m.Skill.getID() == "actives.rf_shield_bash")
            return ::Const.AI.Behavior.Score.Zero;
        return score;
    };
});

// Focus-fire target scoring for Autopilot-controlled player brothers.
::BGP.HooksMod.hook("scripts/ai/tactical/behavior", function(q) {
    q.queryTargetValue = @(__original) function( _entity, _target, _skill = null ) {
        return F.scoreFocusTarget(__original(_entity, _target, _skill), _entity, _target, _skill);
    };
});

// Skip Break Free for safe backline ranged/caster units when no immediate threat is in range.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_break_free", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline")
            && (F.isRangedRole(_entity) || F.isCasterRole(_entity))
            && _entity.getTile().getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0)
        {
            local enemies = F.collectEnemies(_entity, this.getAgent());
            local liveDist = F.nearestLiveBacklineThreatDist(_entity, enemies);
            local onlyVines = _entity.getSkills().hasSkill("effects.rooted") && !_entity.getSkills().hasSkill("effects.net");
            if (liveDist > (onlyVines ? 1 : 2))
                return ::Const.AI.Behavior.Score.Zero;
        }
        return __original(_entity);
    };
});

// Track offensive hits from player side for the hold-line stall-breaker.
::BGP.HooksMod.hook("scripts/entity/tactical/actor", function(q) {
    q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo ) {
        local ret = __original(_attacker, _skill, _hitInfo);
        if (_attacker != null && !::MSU.isNull(_attacker) && (_attacker.getFaction() == ::Const.Faction.Player || _attacker.getFaction() == ::Const.Faction.PlayerAnimals)
            && !this.isAlliedWith(_attacker))
        {
            F.battleState().LastOffenseRound = ::Time.getRound();
        }
        return ret;
    };
});

// Gen 36 Smart Defend.KnockBack discipline (covers BOTH Autopilot players & PlayerAnimals like Lich King!):
// Prevent healthy high-DPS units (e.g. 16-AP Lich King) from wasting 4 AP shoving enemies out of allied surrounds
// only to spend 2-4 more AP chasing them! Keep Knock Back strictly for breaking Shieldwall/Spearwall/Riposte,
// peeling enemies off Mentor / ranged / critically wounded allies, or emergency self-survival when low HP.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_defend_knock_back", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (done && this.m.Score > 0 && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local isFriendly = ::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals;
            if (isFriendly)
            {
                local foe = null;
                try { if (this.m.TargetTile != null && this.m.TargetTile.IsOccupiedByActor) foe = this.m.TargetTile.getEntity(); } catch (e) {}
                try { if (foe == null && this.m.TargetActor != null) foe = this.m.TargetActor; } catch (e) {}
                if (foe != null && !::MSU.isNull(foe) && foe.isAlive() && !foe.isAlliedWith(_entity))
                {
                    local fs = foe.getSkills();
                    local breaksStance = fs.hasSkill("effects.shieldwall") || fs.hasSkill("effects.spearwall") || fs.hasSkill("effects.riposte");
                    local peelsFragile = false;
                    local adjAllies = 0;
                    local ft = foe.getTile();
                    for (local d = 0; d < 6; ++d)
                    {
                        if (!ft.hasNextTile(d)) continue;
                        local nt = ft.getNextTile(d);
                        if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - ft.Level) > 1) continue;
                        local a = nt.getEntity();
                        if (a != null && !::MSU.isNull(a) && a.isAlive() && a.isAlliedWith(_entity))
                        {
                            ++adjAllies;
                            if (a.getID() != _entity.getID()
                                && (F.isCasterRole(a) || F.isRangedRole(a) || a.getHitpointsPct() <= 0.45))
                                peelsFragile = true;
                        }
                    }
                    local myTile = _entity.getTile();
                    local myZoc = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    local myHpPct = _entity.getHitpointsPct();
                    local emergencySelf = (myHpPct <= 0.40) || (myZoc >= 3 && myHpPct <= 0.62);
                    local isHighDpsKiller = (_entity.getFaction() == ::Const.Faction.PlayerAnimals && _entity.getActionPoints() >= 4)
                        || (_entity.getActionPoints() >= 4 && !::BGP.hasShield(_entity));
                    local cliffDrop = 0;
                    try {
                        local dirPush = myTile.getDirectionTo(ft);
                        if (ft.hasNextTile(dirPush))
                        {
                            local btPush = ft.getNextTile(dirPush);
                            if (btPush.IsEmpty && (ft.Level - btPush.Level) >= 2)
                                cliffDrop = ft.Level - btPush.Level;
                        }
                    } catch (e) {}
                    local activeEnemiesKB = 99;
                    try {
                        local allE = F.collectEnemies(_entity, this.getAgent());
                        activeEnemiesKB = 0;
                        foreach (ekb in allE) if (ekb.getMoraleState() != ::Const.MoraleState.Fleeing) ++activeEnemiesKB;
                    } catch (e) { activeEnemiesKB = 99; }
                    local vetoKB = false;
                    if (cliffDrop >= 2)
                    {
                        this.m.Score *= 1.35;
                    }
                    else if (!breaksStance && !peelsFragile && !emergencySelf)
                    {
                        if (adjAllies >= 2 || activeEnemiesKB <= 3 || isHighDpsKiller || myHpPct >= 0.55)
                            vetoKB = true;
                    }
                    else if (breaksStance && !peelsFragile && !emergencySelf && (adjAllies >= 2 || activeEnemiesKB <= 3) && myHpPct >= 0.55)
                    {
                        // Gen 61: Extend anti-surround-break Knock Back veto to BOTH Player Shieldbearers AND PlayerAnimals!
                        local atk = F.cheapestMeleeSkill(_entity);
                        local hit = 60;
                        if (atk != null) { try { hit = atk.getHitchance(foe); } catch (e) {} }
                        if (hit >= 42)
                            vetoKB = true;
                    }
                    if (vetoKB)
                    {
                        try { this.m.TargetTile = null; } catch (e) {}
                        try { this.m.TargetActor = null; } catch (e) {}
                        try { this.m.Skill = null; } catch (e) {}
                        this.m.Score = 0;
                    }
                }
            }
        }
        return done;
    };
});

// Gate ai_engage_melee during hold-line, shieldbearer yield, or suicidal unshielded dives into 3+ enemy surrounds.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_engage_melee", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (F.shouldSuppressEngageMelee(_entity, this.getAgent()))
        {
            this.m.Thread = null;
            this.m.TargetTile = null;
            this.m.TargetActor = null;
            this.m.Score = 0;
            return true;
        }
        local done = __original(_entity);
        if (done && this.m.Score > 0 && ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline")
            && this.m.TargetTile != null && !this.m.IsWaitingBeforeMove)
        {
            local info = F.assessBattle(_entity, this.getAgent());
            local myTile = _entity.getTile();
            local ap = _entity.getActionPoints();
            local approxApAfter = ap;
            local effAtkAP = null;
            // Gen 52 Critical Fix: `this.m.TargetTile` in Vanilla `ai_engage_melee` is the multi-turn GOAL tile next to the enemy!
            // Always evaluate safety/exposure on `stopTile` (`cost.End` — the actual tile where `_entity` stops THIS TURN!),
            // never vetoing multi-turn approaches because the distant enemy formation currently surrounds the goal tile!
            local stopTile = this.m.TargetTile;
            try {
                local nav = ::Tactical.getNavigator();
                local st = F.navSettings(_entity, nav);
                if (nav.findPath(myTile, this.m.TargetTile, st, 0))
                {
                    local cost = nav.getCostForPath(_entity, st, ap, _entity.getFatigueMax() - _entity.getFatigue());
                    if (cost.Tiles > 0)
                    {
                        if (cost.End != null)
                            stopTile = cost.End;
                        approxApAfter = ap - cost.ActionPointsRequired;
                        local atk = F.cheapestMeleeSkill(_entity, true);
                        if (atk != null)
                            effAtkAP = F.previewSkillCostsAfterMove(_entity, atk, cost).AP;
                    }
                }
                else
                {
                    local stepCost = _entity.getActionPointCosts()[this.m.TargetTile.Type];
                    if (stepCost < 2) stepCost = 2;
                    approxApAfter = ap - myTile.getDistanceTo(this.m.TargetTile) * stepCost;
                }
            } catch (e) {
                local stepCost = this.m.TargetTile.IsBadTerrain ? 3 : 2;
                approxApAfter = ap - myTile.getDistanceTo(this.m.TargetTile) * stepCost;
            }
            local veto = F.isSuicidalDiveV2(_entity, stopTile, info, approxApAfter, effAtkAP);
            // Against melee-only enemies with NO ranged weapons and NO Miasma/Horror priests,
            // never walk into enemy melee strike range THIS TURN without AP left to strike first!
            if (!veto && F.isGivingMeleeFirstStrike(_entity, stopTile, info, approxApAfter, effAtkAP))
            {
                veto = true;
            }
            // Gen 41.2: High-ground point & refused-flank discipline on Rounds 1-2 `[hills]`.
            if (!veto && F.isBadOpeningProtrusionOrDescent(_entity, stopTile, this.m.TargetActor, info))
            {
                veto = true;
            }
            // Prevent living brothers from ending their turn inside Miasma / Fire / negative tile hazards unless finishing a dying target or peeling Mentor!
            if (!veto && stopTile.ID != myTile.ID && this.hasNegativeTileEffect(stopTile, _entity))
            {
                local tgt = this.m.TargetActor;
                local lethalOrFleeing = tgt != null && !::MSU.isNull(tgt)
                    && (tgt.getMoraleState() == ::Const.MoraleState.Fleeing || tgt.getHitpoints() <= 28);
                local peelingChief = false;
                if (tgt != null && !::MSU.isNull(tgt))
                {
                    local tt = tgt.getTile();
                    foreach (bro in info.Brothers)
                    {
                        if (F.isCasterRole(bro) && tt.getDistanceTo(bro.getTile()) <= 2)
                        {
                            peelingChief = true;
                            break;
                        }
                    }
                }
                if (!lethalOrFleeing && !peelingChief)
                {
                    local reqAP = effAtkAP != null ? effAtkAP : 4;
                    if (!::BGP.hasShield(_entity) || _entity.getHitpointsPct() <= 0.65 || approxApAfter < reqAP)
                        veto = true;
                    else
                        this.m.Score *= 0.30;
                }
            }
            // Keep critically wounded unshielded melee bros (free of ZoC) from undoing wounded_retreat via EngageMelee!
            if (!veto && F.shouldWoundedRetreat(_entity, info)
                && myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0
                && stopTile.ID != myTile.ID
                && (this.m.TargetActor == null || ::MSU.isNull(this.m.TargetActor) || this.m.TargetActor.getMoraleState() != ::Const.MoraleState.Fleeing))
            {
                veto = true;
            }
            // Gen 54.1 (`outnum_tank_sync`): On R1-R2 Phase 1 (`!_entity.isWaitActionSpent()`) when outnumbered and our brothers haven't engaged yet,
            // prevent unshielded 1-tile melee without post-move attack AP from lunging ahead of our Shieldbearer / Lich King vanguard into <= 4-tile enemy charge range
            // (never vetoing Phase 2 where slow Ini=4 tanks act AFTER faster melee!).
            if (!veto && ::Time.getRound() <= 2 && !_entity.isWaitActionSpent() && info.EngagedBrothers == 0 && !::BGP.hasShield(_entity)
                && !F.isRangedRole(_entity) && !F.isCasterRole(_entity) && _entity.getIdealRange() == 1
                && stopTile.ID != myTile.ID && info.Brothers.len() <= info.ActiveEnemies * 0.70)
            {
                local reqAtkAP = effAtkAP != null ? effAtkAP : 4;
                if (approxApAfter < reqAtkAP && !F.hasBacklineBreach(info))
                {
                    local tankFrontDist = 99;
                    foreach (bro in info.Brothers)
                    {
                        if (!::BGP.hasShield(bro)) continue;
                        local bt = bro.getTile();
                        foreach (foe in info.Enemies)
                        {
                            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local d = bt.getDistanceTo(foe.getTile());
                            if (d < tankFrontDist) tankFrontDist = d;
                        }
                    }
                    foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.PlayerAnimals))
                    {
                        if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap() || u.getHitpointsMax() < 150) continue;
                        local ut = u.getTile();
                        foreach (foe in info.Enemies)
                        {
                            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local d = ut.getDistanceTo(foe.getTile());
                            if (d < tankFrontDist) tankFrontDist = d;
                        }
                    }
                    if (tankFrontDist < 99)
                    {
                        local myCurDist = 99;
                        local myStopDist = 99;
                        foreach (foe in info.Enemies)
                        {
                            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local ft = foe.getTile();
                            local cd = myTile.getDistanceTo(ft);
                            local sd = stopTile.getDistanceTo(ft);
                            if (cd < myCurDist) myCurDist = cd;
                            if (sd < myStopDist) myStopDist = sd;
                        }
                        if (myStopDist < myCurDist && myStopDist <= 4 && myStopDist < tankFrontDist)
                            veto = true;
                    }
                }
            }
            // High-ground discipline on `stopTile` (never step onto a low tile directly adjacent to an elevated melee enemy!).
            if (!veto && stopTile.ID != myTile.ID && !F.isRangedRole(_entity) && !F.isCasterRole(_entity))
            {
                local tgt = this.m.TargetActor;
                local tgtFleeing = tgt != null && !::MSU.isNull(tgt) && tgt.getMoraleState() == ::Const.MoraleState.Fleeing;
                local tgtDying = tgt != null && !::MSU.isNull(tgt) && tgt.getHitpoints() <= 24;
                if (!tgtFleeing && !tgtDying)
                {
                    local uphill = F.isUphillMeleeTrap(stopTile, _entity, info);
                    local reqAP = effAtkAP != null ? effAtkAP : 4;
                    if (uphill.IsTrap)
                    {
                        veto = true;
                    }
                    else if (uphill.PolearmTrap && (approxApAfter < reqAP || ::BGP.hasShield(_entity)))
                    {
                        veto = true;
                    }
                }
            }
            // Stop shieldbearers from landing THIS TURN in 3+ isolated enemy surrounds without Shieldwall AP!
            if (!veto && ::BGP.hasShield(_entity) && stopTile.ID != myTile.ID)
            {
                local exp = F.evaluateTileExposure(_entity, stopTile, info);
                local sw = _entity.getSkills().getSkillByID("actives.shieldwall");
                local swAP = (sw != null && !sw.isHidden() && sw.isUsable()) ? sw.getActionPointCost() : 4;
                if (exp.AdjEnemies >= 3 && (exp.AdjAllies == 0 || (approxApAfter < swAP && _entity.getCurrentProperties().getMeleeDefense() < 40)))
                    veto = true;
                else if (exp.AdjAllies == 0 && exp.NearAllies2 == 0 && approxApAfter < swAP && exp.AdjEnemies >= 2)
                    veto = true;
            }
            if (veto)
            {
                this.m.TargetTile = null;
                this.m.TargetActor = null;
                this.m.Score = 0;
            }
            else if (stopTile.ID != myTile.ID && stopTile.ID == this.m.TargetTile.ID
                && ::Autopilot.conf("bgpMicroRollout") && !_entity.getFlags().has("zombie_minion")
                && !F.isRangedRole(_entity) && !F.isCasterRole(_entity) && _entity.getIdealRange() == 1)
            {
                // Gen 62 Universal 1-Tile Melee Engagement Rollout (`g62_universal_rollout`):
                // When stepping directly into 1-tile melee engagement this turn, compare Top-4 safe reachable engagement tiles
                // using zero-mean Bellman-clean continuation rollout (Plan A + optional Plan B Coprocessor)!
                try {
                    local atkSk = F.cheapestMeleeSkill(_entity, true);
                    if (atkSk != null && atkSk.getMaxRange() == 1)
                    {
                        local nav = ::Tactical.getNavigator();
                        local st = F.navSettings(_entity, nav);
                        local availFat = _entity.getFatigueMax() - _entity.getFatigue();
                        local flankM = this.getProperties().EngageFlankingMult;
                        local formM = this.getProperties().OverallFormationMult;
                        local multiM = ::Math.maxf(0.5, this.getProperties().EngageTargetMultipleOpponentsMult);
                        local seenTiles = {};
                        local engCands = [];

                        local scoreEngTile = function( beh, dest, costAp, costFat, effAp, effFat ) {
                            local dZoc = dest.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                            if (!::BGP.hasShield(_entity) && dZoc > 2) return null;
                            local bestFoe = null;
                            local bestTV = -9999.0;
                            local bestSw = 0;
                            for (local d0 = 0; d0 < 6; ++d0)
                            {
                                if (!dest.hasNextTile(d0)) continue;
                                local nt = dest.getNextTile(d0);
                                if (!nt.IsOccupiedByActor || ::Math.abs(nt.Level - dest.Level) > 1) continue;
                                local occ = nt.getEntity();
                                if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.isDying() || occ.isAlliedWith(_entity)) continue;
                                if (occ.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                                local tv = beh.queryTargetValue(_entity, occ, atkSk) * 28.0;
                                local surrCnt = 0;
                                for (local d1 = 0; d1 < 6; ++d1)
                                {
                                    if (!nt.hasNextTile(d1)) continue;
                                    local aT = nt.getNextTile(d1);
                                    if (aT.ID == dest.ID || (aT.IsOccupiedByActor && aT.getEntity().isAlliedWith(_entity)))
                                        ++surrCnt;
                                }
                                tv += ::Math.max(0, surrCnt - 1) * 8.5 * flankM;
                                local nSwHere = (ap - costAp >= effAp && availFat - costFat >= effFat) ? ::Math.min(2, ::Math.max(1, (ap - costAp) / ::Math.max(1, effAp))) : 0;
                                if (nSwHere >= 1) tv *= 1.42;
                                if (tv > bestTV) { bestTV = tv; bestFoe = occ; bestSw = nSwHere; }
                            }
                            if (bestFoe == null) return null;
                            local adjAllies = 0;
                            local spwPen = 0.0;
                            for (local d2 = 0; d2 < 6; ++d2)
                            {
                                if (!dest.hasNextTile(d2)) continue;
                                local nb = dest.getNextTile(d2);
                                if (!nb.IsOccupiedByActor) continue;
                                local nbE = nb.getEntity();
                                if (nbE.isAlliedWith(_entity)) ++adjAllies;
                                else if (nbE.getSkills().hasSkill("effects.spearwall")) spwPen += (::BGP.hasShield(_entity) ? 22.0 : 48.0);
                            }
                            local zocPen = ::Math.max(0, dZoc - 1) * (16.0 / multiM);
                            local coordPen = 0.0;
                            local hasEternalChampD = false;
                            foreach (broD in info.Brothers)
                            {
                                if (broD.getSkills().hasSkill("perk.bgp_pale_champion"))
                                {
                                    hasEternalChampD = true;
                                    break;
                                }
                            }
                            // Gen 63 Anti-`Throw Dirt` (`Nomad20`, non-Champion squads): in Rounds 1-3 before striking (`bestSw == 0`), unshielded 1-tile DPS avoids parking
                            // within 2 hexes of unengaged Nomads holding `actives.throw_dirt` unless an allied Shieldbearer/Undead already screens!
                            if (!hasEternalChampD && bestSw == 0 && ::Time.getRound() <= 3 && !::BGP.hasShield(_entity) && _entity.getIdealRange() == 1)
                            {
                                local dirtThreats = 0;
                                local hasShieldScreen = false;
                                for (local ds = 0; ds < 6; ++ds)
                                {
                                    if (!dest.hasNextTile(ds)) continue;
                                    local nbs = dest.getNextTile(ds);
                                    if (nbs.IsOccupiedByActor && nbs.getEntity().isAlliedWith(_entity)
                                        && (::BGP.hasShield(nbs.getEntity()) || nbs.getEntity().getFaction() == ::Const.Faction.PlayerAnimals))
                                        hasShieldScreen = true;
                                }
                                if (!hasShieldScreen)
                                {
                                    foreach (ef in info.Enemies)
                                    {
                                        if (ef.getMoraleState() == ::Const.MoraleState.Fleeing || ef.getCurrentProperties().IsStunned || ef.getCurrentProperties().IsRooted)
                                            continue;
                                        local eft = ef.getTile();
                                        if (dest.getDistanceTo(eft) <= 2 && eft.getZoneOfControlCountOtherThan(ef.getAlliedFactions()) == 0
                                            && ef.getSkills().hasSkill("actives.throw_dirt"))
                                            ++dirtThreats;
                                    }
                                    coordPen += ::Math.min(2, dirtThreats) * 20.0;
                                }
                            }
                            local sc = bestTV + dest.Level * 7.5 + adjAllies * 4.5 * formM - zocPen - spwPen - coordPen - costAp * 1.1 - (dest.IsBadTerrain ? 14.0 : 0.0);
                            return { Tile = dest, Target = bestFoe, Swings = bestSw, Score = sc };
                        };

                        foreach (foe in info.Enemies)
                        {
                            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local ft = foe.getTile();
                            if (myTile.getDistanceTo(ft) > 4) continue;
                            for (local dir = 0; dir < 6; ++dir)
                            {
                                if (!ft.hasNextTile(dir)) continue;
                                local dest = ft.getNextTile(dir);
                                if (!dest.IsEmpty || dest.ID == myTile.ID || (dest.ID in seenTiles)) continue;
                                seenTiles[dest.ID] <- true;
                                if (::Math.abs(dest.Level - ft.Level) > 1) continue;
                                if (this.hasNegativeTileEffect(dest, _entity)) continue;
                                if (!nav.findPath(myTile, dest, st, 0)) continue;
                                local cPath = nav.getCostForPath(_entity, st, ap, availFat);
                                if (!cPath.IsComplete || cPath.End == null || cPath.End.ID != dest.ID) continue;
                                local dApAfter = ap - cPath.ActionPointsRequired;
                                local dEff = F.previewSkillCostsAfterMove(_entity, atkSk, cPath);
                                if (dest.ID != stopTile.ID)
                                {
                                    if (F.isSuicidalDiveV2(_entity, dest, info, dApAfter, dEff.AP)) continue;
                                    if (F.isGivingMeleeFirstStrike(_entity, dest, info, dApAfter, dEff.AP)) continue;
                                    if (F.isBadOpeningProtrusionOrDescent(_entity, dest, foe, info)) continue;
                                    if (F.isUphillMeleeTrap(dest, _entity, info).IsTrap) continue;
                                }
                                local candObj = scoreEngTile(this, dest, cPath.ActionPointsRequired, cPath.FatigueRequired, dEff.AP, dEff.Fat);
                                if (candObj != null)
                                    engCands.push(candObj);
                            }
                        }
                        if (engCands.len() >= 2)
                        {
                            engCands.sort(@(a, b) b.Score <=> a.Score);
                            local topSw = engCands[0].Swings;
                            local top4 = [];
                            foreach (cp in engCands)
                            {
                                if (top4.len() >= 4) break;
                                if (cp.Score >= engCands[0].Score - 10.0 && (topSw == 0 || cp.Swings >= 1))
                                    top4.push(cp);
                            }
                            if (top4.len() >= 2)
                            {
                                if (F.Rollout.ServerOnline)
                                    F.requestCoprocessorRollout(_entity, top4, atkSk);
                                local evs = [];
                                local sumEV = 0.0;
                                foreach (cp in top4)
                                {
                                    local ev = F.evaluateMicroRollout(_entity, cp.Tile, cp.Target, atkSk, cp.Swings);
                                    evs.push(ev);
                                    sumEV += ev;
                                }
                                local meanEV = sumEV / top4.len().tofloat();
                                local bestPick = top4[0];
                                local bestComb = -99999.0;
                                for (local i = 0; i < top4.len(); ++i)
                                {
                                    local comb = top4[i].Score + ::Math.maxf(-8.0, ::Math.minf(10.0, (evs[i] - meanEV) * 0.14));
                                    if (comb > bestComb) { bestComb = comb; bestPick = top4[i]; }
                                }
                                this.m.TargetTile = bestPick.Tile;
                                this.m.TargetActor = bestPick.Target;
                            }
                        }
                    }
                } catch (e) {}
            }
        }
        return done;
    };
});

// Smart Adrenaline discipline for Autopilot-controlled player brothers:
// Never waste 20 Fatigue on Adrenaline when every nearby threatening enemy already has lower Initiative and the brother is healthy/uninjured!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_adrenaline", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0 || !::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return score;
        local adr = _entity.getSkills().getSkillByID("actives.adrenaline");
        if (adr == null || adr.isHidden() || !adr.isUsable() || !adr.isAffordable() || _entity.getSkills().hasSkill("effects.adrenaline"))
            return ::Const.AI.Behavior.Score.Zero;

        local info = F.assessBattle(_entity, this.getAgent());
        if (info.Enemies.len() == 0)
            return ::Const.AI.Behavior.Score.Zero;

        local hasTempInjury = _entity.getSkills().hasSkillOfType(::Const.SkillType.TemporaryInjury);
        // Attack FIRST before considering Adrenaline unless actively suffering a temporary injury that Reforged Adrenaline suppresses immediately.
        if (!hasTempInjury)
        {
            local atk = F.cheapestMeleeSkill(_entity);
            if (atk != null && F.hasAdjacentTarget(_entity, atk, info.Enemies))
                return ::Const.AI.Behavior.Score.Zero;
        }
        // Keep enough fatigue headroom so Adrenaline never stamina-locks next turn's attack.
        local availFat = _entity.getFatigueMax() - _entity.getFatigue();
        if (availFat < adr.getFatigueCost() + 12)
            return ::Const.AI.Behavior.Score.Zero;

        local myTile = _entity.getTile();
        local inZoC = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0;
        local myFatRec = 15;
        try { myFatRec = _entity.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { myFatRec = 15; }
        local myNextIni = _entity.getInitiative() + ::Math.min(_entity.getFatigue(), myFatRec);

        local meleeAdj = 0;
        local fasterAdj = 0;
        local heavyFasterAdj = 0;
        local fasterClose = 0;
        local nearestFastDist = 99;
        local hasHeavyKillOrEliteFaster = false;
        local scanMaxDist = inZoC ? 2 : 3;
        foreach (foe in info.Enemies)
        {
            if (!F.isDangerousMeleeEnemy(foe)) continue;
            // Never burn 20 Fatigue on Adrenaline to "outspeed" high-Initiative Geists/Banshees (low HP, huge MDef).
            if (foe.ClassName == "ghost" || foe.ClassName == "rf_banshee") continue;
            local ft = foe.getTile();
            local d = myTile.getDistanceTo(ft);
            if (d > scanMaxDist) continue;
            local isAdj = (d == 1 && ::Math.abs(myTile.Level - ft.Level) <= 1);
            if (isAdj)
                ++meleeAdj;
            local eFatRec = 15;
            try { eFatRec = foe.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { eFatRec = 15; }
            local eNextIni = foe.getInitiative() + ::Math.min(foe.getFatigue(), eFatRec);
            local foeFaster = (eNextIni >= myNextIni - 2) || foe.getSkills().hasSkill("effects.adrenaline");
            if (foeFaster)
            {
                local isHeavyOrElite = F.isHeavyMeleeThreat(foe) || F.enemyEliteScore(foe, info) >= 1.4;
                ++fasterClose;
                if (d < nearestFastDist) nearestFastDist = d;
                if ((isAdj || (d == 2 && foe.getIdealRange() >= 2 && ::Math.abs(myTile.Level - ft.Level) <= 1)))
                {
                    ++fasterAdj;
                    if (isHeavyOrElite) ++heavyFasterAdj;
                }
                if (d <= 2 && (isHeavyOrElite || (foe.getHitpointsPct() <= 0.50 && foe.getHitpointsMax() >= 85)))
                    hasHeavyKillOrEliteFaster = true;
            }
        }

        local hpPct = _entity.getHitpointsPct();
        local bodyArm = _entity.getArmor(::Const.BodyPart.Body);
        local inDanger = inZoC && (hpPct <= 0.55 || (bodyArm <= 45 && hpPct <= 0.75) || (meleeAdj >= 3 && (hpPct <= 0.78 || heavyFasterAdj >= 1)));

        // Core rule: if EVERY nearby threatening enemy is already slower than us (e.g. Zombies),
        // strictly block Adrenaline unless truly needed for Reforged survival / injury immunity!
        if (fasterAdj == 0 && fasterClose == 0)
        {
            if ((inDanger && hpPct <= 0.50) || (inZoC && hasTempInjury))
                return score;
            return ::Const.AI.Behavior.Score.Zero;
        }
        // Against faster enemies, only spend 20 Fatigue when truly in danger, injured, or leapfrogging an adjacent heavy/elite threat with spare fatigue
        // (never waste Adrenaline at 100% HP & full Battle Forged armor against weak fodder zombies!).
        if (fasterAdj > 0 && (inDanger || hasTempInjury || (heavyFasterAdj > 0 && (hpPct <= 0.80 || availFat >= adr.getFatigueCost() + 20))))
            return score;
        if (!inZoC && fasterClose > 0 && hasHeavyKillOrEliteFaster && nearestFastDist <= 2 && availFat >= adr.getFatigueCost() + 26)
            return score;
        return ::Const.AI.Behavior.Score.Zero;
    };
});

// Prevent unengaged brothers who just raised Spearwall from burning 20 extra fatigue stacking vanilla Shieldwall on the same turn,
// prevent shieldbearers peeling a melee enemy off Mentor from wasting attack AP on Shieldwall,
// and skip pointless Shieldwall when ZERO adjacent/reach enemies can attack before our next turn!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_defend_shieldwall", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local myTile = _entity.getTile();
            local inZoC = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0;
            if (_entity.getSkills().hasSkill("effects.spearwall") && !inZoC)
            {
                return ::Const.AI.Behavior.Score.Zero;
            }
            local info = F.assessBattle(_entity, this.getAgent());
            if (::BGP.hasShield(_entity) && F.isPeelingMentorMelee(_entity, info))
            {
                return ::Const.AI.Behavior.Score.Zero;
            }
            if (inZoC && !(info.EnemyProjectileRanged >= 4.0 && _entity.getHitpointsPct() <= 0.65))
            {
                local preThreat = F.hasThreatBeforeNextTurn(_entity, info.Enemies);
                if (preThreat.Count == 0)
                    return ::Const.AI.Behavior.Score.Zero;
            }
            // Gen 43: During R1 Phase-1 ranged-bait wait, shieldbearers step ~2 tiles and Wait (keeping Phase-2 charge AP) instead of locking AP on early Shieldwall.
            if (!inZoC && ::Time.getRound() == 1 && ::Tactical.TurnSequenceBar.canEntityWait(_entity)
                && F.isRangedBaitPhase1Active(info, _entity))
                return ::Const.AI.Behavior.Score.Zero;
            // Gen 59 CRUSHING blitz: healthy Shieldbearers facing <= 2 melee enemies skip passive Shieldwall and attack immediately!
            if (info.IsCrushing && _entity.getHitpointsPct() >= 0.50 && F.countDangerousMeleeAdjacent(_entity, info.Enemies) <= 2)
                return ::Const.AI.Behavior.Score.Zero;
            // Gen 42 Expected-Damage Shieldwall consistency: never let vanilla Defend.Shieldwall override BGP_Frontline
            // when expected damage saved is negligible (adjacent enemies targeting softer allies or 5% hit-chance floor!).
            local swSk = _entity.getSkills().getSkillByID("actives.shieldwall");
            if (swSk != null)
            {
                local swEV = F.evaluateShieldwallEV(_entity, swSk, info);
                local isHeavyBruiser = (_entity.getHitpointsMax() >= 150);
                local curHP = ::Math.maxf(1.0, _entity.getHitpoints().tofloat());
                local lowHP = _entity.getHitpointsPct() <= 0.45 || _entity.getArmor(::Const.BodyPart.Body) <= 45;
                local lethalRisk = (swEV.DmgNoSW >= curHP * 0.42) || (lowHP && swEV.DmgSaved >= 10.0);
                if (inZoC && !lethalRisk)
                {
                    local meleeAdjSW = F.countDangerousMeleeAdjacent(_entity, info.Enemies);
                    if (info.ActiveEnemies == 1 && meleeAdjSW == 1
                        && _entity.getHitpointsPct() >= 0.45 && _entity.getArmor(::Const.BodyPart.Body) >= 40)
                        return ::Const.AI.Behavior.Score.Zero;
                    // Gen 43: Mirror BGP_Frontline late-game fatigued Shieldwall stalemate breaker so lone shieldbearers swing instead of timing out at R40!
                    local atkSW = F.cheapestMeleeSkill(_entity);
                    local availFatSW = _entity.getFatigueMax() - _entity.getFatigue();
                    local canComboSW = atkSW != null && F.hasAdjacentTarget(_entity, atkSW, info.Enemies)
                        && _entity.getActionPoints() >= atkSW.getActionPointCost() + swSk.getActionPointCost()
                        && availFatSW >= atkSW.getFatigueCost() + swSk.getFatigueCost();
                    if (!canComboSW && meleeAdjSW <= 2 && !lowHP && ::Time.getRound() >= 8)
                    {
                        local unshieldedAllies = 0;
                        foreach (bro in info.Brothers)
                            if (bro.getID() != _entity.getID() && !::BGP.hasShield(bro)) ++unshieldedAllies;
                        if ((unshieldedAllies == 0 && swEV.DmgSaved < 42.0) || (unshieldedAllies <= 1 && swEV.DmgSaved < 28.0))
                            return ::Const.AI.Behavior.Score.Zero;
                    }
                    local minSave = isHeavyBruiser ? 22.0 : 11.0;
                    if (swEV.DmgSaved < minSave)
                        return ::Const.AI.Behavior.Score.Zero;
                }
                else if (!inZoC && isHeavyBruiser && swEV.DmgSaved < 16.0)
                {
                    return ::Const.AI.Behavior.Score.Zero;
                }
            }
        }
        return __original(_entity);
    };
});

// Let BGP_Frontline handle smart Throwing Net unbagging & targeting when bgpSmartFrontline is enabled so nets are not wasted on trash
// or unbagged without a valid same-turn target.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_throw_net", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            this.m.Thread = null;
            this.m.TargetTile = null;
            this.m.Skill = null;
            this.m.Score = 0;
            return true;
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/autopilot_unbag_net", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
            return ::Const.AI.Behavior.Score.Zero;
        return __original(_entity);
    };
});

// Guard upstream autopilot_swap_quiver against throwing weapons (ItemType.Ammo without getAmmoType()) crashing in an infinite loop when a quiver empties!
::BGP.HooksMod.hook("scripts/ai/autopilot_swap_quiver", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        this.m.QuiverToEquip = null;
        local scoreMult = this.getProperties().BehaviorMult[this.m.ID];
        if (_entity.getMoraleState() == ::Const.MoraleState.Fleeing || _entity.getCurrentProperties().IsStunned)
            return 0;
        if (!_entity.getItems().isActionAffordable([]) || this.queryTargetsInMeleeRange().len() != 0)
            return 0;
        local ammoItem = _entity.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
        if (ammoItem == null || ammoItem.getAmmo() != 0)
            return 0;
        local ammoType = null;
        try { ammoType = ammoItem.getAmmoType(); } catch (e) { return 0; }
        local bestQuiver = null;
        foreach (item in _entity.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (item == null || item.getSlotType() != ::Const.ItemSlot.Ammo)
                continue;
            local itType = null;
            try { itType = item.getAmmoType(); } catch (e) { continue; }
            if (item.getAmmo() > 0 && itType == ammoType)
            {
                if (bestQuiver == null || item.getAmmo() > bestQuiver.getAmmo())
                    bestQuiver = item;
            }
        }
        if (bestQuiver == null)
            return 0;
        this.m.QuiverToEquip = bestQuiver;
        return ::Const.AI.Behavior.Score.AP_SwapQuiver * scoreMult;
    };
});

// Prevent vanilla SwitchToMelee (6000 score when Mainhand == null!) / SwitchToRanged from hijacking a 2H backliner
// right after unbag_net (before throw_net fires) or right after throwing a net (before reequip_main restores their Bow/Crossbow)!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_switchto_melee", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local hasNet = _entity.getSkills().hasSkill("actives.throw_net");
            local emptyMain = _entity.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) == null;
            if (hasNet || emptyMain)
            {
                local info = F.assessBattle(_entity, this.getAgent());
                if (hasNet && F.findBestNetTarget(_entity, info) != null)
                    return ::Const.AI.Behavior.Score.Zero;
                if (emptyMain && F.findReequipMainWeapon(_entity, info) != null)
                    return ::Const.AI.Behavior.Score.Zero;
            }
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_switchto_ranged", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            // Never switch back to a ranged weapon when completely out of all ranged ammo!
            if (!F.hasAnyRangedAmmoLeft(_entity))
                return ::Const.AI.Behavior.Score.Zero;
            if (_entity.getSkills().hasSkill("actives.throw_net"))
            {
                local info = F.assessBattle(_entity, this.getAgent());
                if (F.findBestNetTarget(_entity, info) != null)
                    return ::Const.AI.Behavior.Score.Zero;
            }
        }
        return __original(_entity);
    };
});

// Gate forward movement of ranged/caster units during hold-line.
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_engage_ranged", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (this.m.Thread != null && this.m.Thread.getstatus() == "dead")
            this.m.Thread = null;
        local done;
        try { done = __original(_entity); }
        catch (e) {
            local threadDead = this.m.Thread != null && this.m.Thread.getstatus() == "dead";
            if (threadDead) {
                this.m.Thread = null;
                this.m.TargetTile = null;
                this.m.Score = 0;
            }
            if (threadDead && (e == "the index 'getID' does not exist"
                || e == "the index 'IsEmpty' does not exist"
                || e == "the index 'selectBestTarget' does not exist"
                || e == "resuming dead generator"))
                return true;
            throw e;
        }
        if (done && this.m.Score > 0 && F.shouldSuppressEngageRanged(_entity, this.getAgent(), this.m.TargetTile, this.m.Skill))
        {
            this.m.TargetTile = null;
            this.m.Score = 0;
        }
        return done;
    };
});

// Gen 38: Upgrade 2-tile polearm autopilot_step_n_hit:
//   1) Yield Phase 1 for tactical Wait & zero-FF actives.reap opportunities;
//   2) Fix snh_scorePlan flat-ground /1.5 bug & strongly prefer Row-2 allied-screened tiles (avoiding isolated flanks & Reforged rf_polearm_adjacency);
//   3) Upgrade chosen attack skill dynamically across ALL affordable 2-tile single-target skills (e.g. RF_Halberd sunder/demolish_armor vs impale,
//      Polehammer demolish_armor vs batter, RF_Voulge gouge vs cleave) using full expected-damage / armor-shred / lethal EV!
::BGP.HooksMod.hook("scripts/ai/autopilot_step_n_hit", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        local decision = null;
        if (smart && _entity.getTile().getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0)
        {
            decision = F.shouldActorHold(_entity, this.getAgent());
            if (!::BGP.hasShield(_entity) && ::Tactical.TurnSequenceBar.canEntityWait(_entity))
            {
                local wPlan = F.evaluateTacticalWait(_entity, decision.Info, this.getAgent());
                if ((wPlan != null && wPlan.SuppressMove) || F.hasUnactedShieldAlly(_entity, decision.Info))
                    return 0;
            }
            // Yield single-target step-and-strike whenever a clean zero-FF 2-3 enemy Reap sweep is available (standing or stepping)!
            if (_entity.getSkills().hasSkill("actives.reap"))
            {
                local reapPlan = F.findBestReapPlan(this, _entity, decision.Info);
                if (reapPlan != null)
                    return 0;
            }
        }
        F.Rollout.SNHCands = [];
        local score = __original(_entity);
        if (smart && score > 0 && ::Autopilot.conf("bgpMicroRollout") && !_entity.getFlags().has("zombie_minion") && F.Rollout.SNHCands.len() >= 2)
        {
            try {
                F.Rollout.SNHCands.sort(@(a, b) b.Score <=> a.Score);
                local topSw = F.Rollout.SNHCands[0].Swings;
                local top4 = [];
                foreach (cp in F.Rollout.SNHCands)
                {
                    if (top4.len() >= 4) break;
                    if (cp.Score >= F.Rollout.SNHCands[0].Score * 0.85 && (topSw == 0 || cp.Swings >= 1))
                        top4.push(cp);
                }
                if (top4.len() >= 2)
                {
                    local evs = [];
                    local sumEV = 0.0;
                    foreach (cp in top4)
                    {
                        local ev = F.evaluateMicroRollout(_entity, cp.Tile, cp.Target, cp.Skill, cp.Swings);
                        evs.push(ev);
                        sumEV += ev;
                    }
                    local meanEV = sumEV / top4.len().tofloat();
                    local bestTot = -99999.0;
                    local bestPick = top4[0];
                    for (local i = 0; i < top4.len(); ++i)
                    {
                        local roDelta = evs[i] - meanEV;
                        local tot = top4[i].Score * (1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, roDelta * 0.0085)));
                        if (tot > bestTot) { bestTot = tot; bestPick = top4[i]; }
                    }
                    this.m.TargetTile = bestPick.Tile;
                    this.m.TargetActor = bestPick.Target;
                    this.m.Skill = bestPick.Skill;
                }
            } catch (e) {}
        }
        if (smart && score > 0 && this.m.TargetTile != null && this.m.TargetActor != null && this.m.Skill != null)
        {
            try {
                local info = decision != null ? decision.Info : F.assessBattle(_entity, this.getAgent());
                local myTile = _entity.getTile();
                local destTile = this.m.TargetTile;
                local target = this.m.TargetActor;
                local targetTile = target.getTile();
                local remAP = _entity.getActionPoints();
                local remFat = _entity.getFatigueMax() - _entity.getFatigue();
                local moveCost = null;
                if (destTile.ID != myTile.ID)
                {
                    local nav = ::Tactical.getNavigator();
                    local settings = this.snh_buildSettings(_entity, nav);
                    if (nav.findPath(myTile, destTile, settings, 0))
                    {
                        moveCost = nav.getCostForPath(_entity, settings, remAP, remFat);
                        if (moveCost.IsComplete)
                        {
                            remAP -= moveCost.ActionPointsRequired;
                            remFat -= moveCost.FatigueRequired;
                        }
                    }
                }
                local bestSkill = this.m.Skill;
                local baseEV = F.evaluateExpectedStrikeValue(_entity, target, bestSkill, info);
                local baseVal = baseEV.ExpVal + baseEV.PKill * F.computeKillEquivalentValue(_entity, target, info) - bestSkill.getFatigueCost() * 0.25;
                local bestEV = baseVal + 4.0; // Require clear EV margin before upgrading to a higher-fatigue alternate skill!
                local tArm = target.getArmor(::Const.BodyPart.Body) + target.getArmor(::Const.BodyPart.Head);
                local tLiving = !target.getFlags().has("undead");
                foreach (sk in _entity.getSkills().m.Skills)
                {
                    if (sk == null || sk == this.m.Skill || !sk.m.IsActive || !sk.m.IsAttack || !sk.m.IsWeaponSkill || !sk.m.IsTargeted || sk.m.IsRanged)
                        continue;
                    if (sk.isHidden() || !sk.isUsable() || sk.getMaxRange() < 2)
                        continue;
                    local sid = sk.getID();
                    if (sid == "actives.hook" || sid == "actives.repel" || sid == "actives.reap" || sid == "actives.split" || sid == "actives.swing")
                        continue;
                    local effAP = sk.getActionPointCost();
                    local effFat = sk.getFatigueCost();
                    if (moveCost != null && moveCost.IsComplete)
                    {
                        local eff = F.previewSkillCostsAfterMove(_entity, sk, moveCost);
                        effAP = eff.AP;
                        effFat = eff.Fat;
                    }
                    // Gen 56 (`smart_lash_crush`) Fatigue, Body-Armor & Steel-Brow discipline on 2-tile Polearm alternates (`demolish_armor`, `rf_lash_pole`, `rf_gouge`):
                    local bArmTgt = target.getArmor(::Const.BodyPart.Body);
                    local hArmTgt = target.getArmor(::Const.BodyPart.Head);
                    local isCrush = (sid == "actives.demolish_armor" || sid == "actives.crush_armor" || sid == "actives.destroy_armor");
                    local isLash = (sid == "actives.rf_lash_pole" || sid == "actives.lash");
                    if (remAP < effAP || remFat < effFat + (isCrush ? 22 : 18))
                        continue;
                    if (isCrush && (bArmTgt < 185 || target.getHitpoints() <= 45 || baseEV.PKill >= 0.65))
                        continue;
                    if (isLash && (target.getSkills().hasSkill("perk.steel_brow") || hArmTgt >= 95 || baseEV.PKill >= 0.80
                        || (bArmTgt < hArmTgt + 35 && !(hArmTgt == 0 && bArmTgt >= 50))))
                        continue;
                    if (!sk.isUsableOn(targetTile, destTile))
                        continue;
                    local ev = F.evaluateExpectedStrikeValue(_entity, target, sk, info);
                    local val = ev.ExpVal + ev.PKill * F.computeKillEquivalentValue(_entity, target, info) - effFat * 0.30;
                    if (ev.PKill < 0.70)
                    {
                        if (isCrush && bArmTgt >= 205 && target.getHitpoints() >= 70)
                            val += 14.0;
                        else if (isLash && hArmTgt <= 60 && bArmTgt >= 120)
                            val += 14.0;
                        else if (sid == "actives.rf_gouge" && tLiving && bArmTgt <= 60 && target.getHitpoints() >= 35)
                            val += 10.0;
                    }
                    if (val > bestEV)
                    {
                        bestEV = val;
                        bestSkill = sk;
                    }
                }
                this.m.Skill = bestSkill;
            } catch (e) {}
        }
        return score;
    };
    q.snh_scorePlan = @(__original) function( _entity, _target, _skill, _apCost, _tile ) {
        if (!::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return __original(_entity, _target, _skill, _apCost, _tile);
        local v = this.queryTargetValue(_entity, _target, _skill);
        if (v <= 0) return 0;
        local targetTile = _target.getTile();
        local s = v - _apCost * 0.04;
        local lvlDiff = _tile.Level - targetTile.Level;
        if (lvlDiff > 0) s *= 1.35;
        else if (lvlDiff < 0) s *= 0.74;
        if (_tile.IsBadTerrain) s *= 0.65;
        if (this.hasNegativeTileEffect(_tile, _entity) || _tile.Properties.IsMarkedForImpact) s *= 0.25;
        // Row-2 screen & Reforged rf_polearm_adjacency protection: strongly prefer non-ZoC tiles behind allied shields/frontline!
        local dZoc = _tile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
        if (dZoc > 0) s *= 0.35;
        local info = F.assessBattle(_entity, this.getAgent());
        if (dZoc >= 2 && _entity.getMoraleState() == ::Const.MoraleState.Breaking && !info.IsCrushing) s *= 0.45;
        local exp = F.evaluateTileExposure(_entity, _tile, info);
        local scr = F.countScreenBlockersBetween(_tile, _entity, targetTile);
        if (scr.Blockers > 0) s *= 1.18;
        if (exp.AdjShieldAllies >= 1) s *= 1.22;
        else if (exp.AdjAllies >= 1) s *= 1.10;
        else if (exp.NearAllies2 == 0) s *= 0.62;
        if (exp.ThreatDist2 >= 2 && exp.AdjShieldAllies == 0 && scr.Blockers == 0) s *= 0.75;
        if (_apCost == 0 && dZoc == 0) s *= 1.06;
        if (s > 0.0 && dZoc <= 1 && ::Autopilot.conf("bgpMicroRollout") && !_entity.getFlags().has("zombie_minion"))
        {
            local skAP = ::Math.max(1, _skill.getActionPointCost());
            local remAP = ::Math.max(0, _entity.getActionPoints() - _apCost);
            local nSw = remAP >= skAP ? ::Math.min(2, remAP / skAP) : 0;
            F.Rollout.SNHCands.push({ Tile = _tile, Target = _target, Skill = _skill, Swings = nSw, Score = s });
        }
        return s;
    };
    q.snh_isTileInDanger = @(__original) function( _entity, _tile ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline") && this.hasNegativeTileEffect(_tile, _entity))
            return true;
        if (!::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline") || F.isCasterRole(_entity) || _entity.getHitpointsPct() < 0.50)
            return __original(_entity, _tile);
        foreach (op in this.getAgent().getKnownOpponents()) {
            local opp = op.Actor;
            if (opp == null || ::MSU.isNull(opp) || !opp.isAlive() || opp.isDying() || opp.isNonCombatant()) continue;
            if (opp.getMoraleState() == ::Const.MoraleState.Fleeing || opp.getCurrentProperties().IsStunned) continue;
            // Gen 44: Never let distant enemy archers/crossbows mark every Row-2 tile as "in danger" and paralyze polearm StepNHit!
            if (opp.isArmedWithRangedWeapon()) continue;
            local ot = opp.getTile();
            local oppZoc = ot.getZoneOfControlCountOtherThan(opp.getAlliedFactions());
            // Enemies already locked in our frontline ZoC cannot walk over to hit a 2-tile polearm bro (unless Footwork).
            // For enemy reach-2 polearms, allow Row-2 striking whenever screened behind an allied frontliner or pinned in ZoC!
            if (oppZoc > 0 && !opp.getSkills().hasSkill("actives.footwork"))
            {
                if (opp.getIdealRange() < 2) continue;
                if (ot.getDistanceTo(_tile) >= 2 && F.countScreenBlockersBetween(_tile, _entity, ot).Blockers > 0) continue;
            }
            if (opp.getIdealRange() >= 2 && ot.getDistanceTo(_tile) >= 2
                && _tile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0
                && F.countScreenBlockersBetween(_tile, _entity, ot).Blockers > 0)
                continue;
            if (this.queryActorTurnsNearTarget(opp, _tile, _entity).TurnsWithAttack <= 1.0)
                return true;
        }
        return false;
    };
});

// Gen 38: Tactical timing hooks for Bannerman Rally, Orc Warlord Warcry, Ancient Priest Miasma & Horror, and Polearm Hook (ai_drag).
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_rally", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        local fleeing = 0, breaking = 0, wavering = 0;
        if (smart)
        {
            local myT = _entity.getTile();
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(_entity.getFaction()))
            {
                if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap() || a.getID() == _entity.getID()) continue;
                if (a.getFlags().has("undead")) continue;
                if (myT.getDistanceTo(a.getTile()) > 4) continue;
                local ms = a.getMoraleState();
                if (ms == ::Const.MoraleState.Fleeing) ++fleeing;
                else if (ms == ::Const.MoraleState.Breaking) ++breaking;
                else if (ms == ::Const.MoraleState.Wavering) ++wavering;
            }
            if (fleeing == 0 && breaking == 0 && wavering == 0)
            {
                this.m.Score = 0;
                return true;
            }
        }
        local done = __original(_entity);
        if (smart && done && this.m.Score > 0)
        {
            if (fleeing >= 1 || breaking >= 2 || (breaking >= 1 && wavering >= 1))
                this.m.Score = ::Math.maxf(this.m.Score * 1.85, 980.0);
            else if (fleeing == 0 && breaking == 0 && wavering == 1)
            {
                local info = F.assessBattle(_entity, this.getAgent());
                if (F.canKillActiveTargetNow(_entity, info))
                    this.m.Score *= 0.45;
            }
        }
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_warcry", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        local nearLiving4 = 0, nearLiving5 = 0, fatiguedAllies = 0, lowMoraleAllies = 0;
        if (smart)
        {
            local myT = _entity.getTile();
            local info = F.assessBattle(_entity, this.getAgent());
            foreach (foe in info.Enemies)
            {
                if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getFlags().has("undead")) continue;
                local d = myT.getDistanceTo(foe.getTile());
                if (d <= 4) ++nearLiving4;
                if (d <= 5) ++nearLiving5;
            }
            foreach (a in ::Tactical.Entities.getInstancesOfFaction(_entity.getFaction()))
            {
                if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap()) continue;
                if (a.getFatigue() >= 20) ++fatiguedAllies;
                local ms = a.getMoraleState();
                if (!a.getFlags().has("undead") && ms != ::Const.MoraleState.Ignore && ms < ::Const.MoraleState.Steady)
                    ++lowMoraleAllies;
            }
            // Hold Warcry on R1-R2 while enemies are still far away (> 5 tiles) AND our warband has barely built fatigue,
            // so we save the massive army-wide -20 Fatigue refresh + close-range morale shock for the real melee clash!
            if (::Time.getRound() <= 2 && nearLiving5 == 0 && fatiguedAllies < 3 && lowMoraleAllies == 0)
            {
                this.m.Score = 0;
                return true;
            }
        }
        local done = __original(_entity);
        if (smart && done && this.m.Score > 0)
        {
            if (nearLiving4 >= 3 || fatiguedAllies >= 4 || lowMoraleAllies >= 2)
                this.m.Score = ::Math.maxf(this.m.Score * 1.45, 520.0);
        }
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_miasma", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        local info = null;
        if (smart)
        {
            info = F.assessBattle(_entity, this.getAgent());
            local livingEnemies = 0;
            foreach (foe in info.Enemies)
                if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && !foe.getFlags().has("undead")) ++livingEnemies;
            // Miasma deals ZERO damage to Undead -> never waste AP casting it against pure-undead armies!
            if (livingEnemies == 0)
            {
                this.m.Score = 0;
                return true;
            }
        }
        local done = __original(_entity);
        if (smart && done && this.m.Score > 0 && ("TargetTile" in this.m) && this.m.TargetTile != null)
        {
            try {
                local ct = this.m.TargetTile;
                local livE = 0, livA = 0;
                local tiles = [ct];
                for (local d = 0; d < 6; ++d)
                    if (ct.hasNextTile(d)) tiles.push(ct.getNextTile(d));
                foreach (t in tiles)
                {
                    if (!t.IsOccupiedByActor) continue;
                    local occ = t.getEntity();
                    if (occ == null || ::MSU.isNull(occ) || !occ.isAlive() || occ.getFlags().has("undead")) continue;
                    if (occ.isAlliedWith(_entity)) ++livA;
                    else if (occ.getMoraleState() != ::Const.MoraleState.Fleeing) ++livE;
                }
                if (livE == 0 || livA > livE)
                    this.m.Score = 0;
                else if (livE >= 2 && livA == 0)
                    this.m.Score *= 1.45;
            } catch (e) {}
        }
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_horror", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        if (smart)
        {
            local info = F.assessBattle(_entity, this.getAgent());
            local livingEnemies = 0;
            foreach (foe in info.Enemies)
                if (foe.getMoraleState() != ::Const.MoraleState.Fleeing && !foe.getFlags().has("undead")) ++livingEnemies;
            if (livingEnemies == 0)
            {
                this.m.Score = 0;
                return true;
            }
        }
        local done = __original(_entity);
        if (smart && done && this.m.Score > 0 && ("TargetTile" in this.m) && this.m.TargetTile != null && this.m.TargetTile.IsOccupiedByActor)
        {
            try {
                local tgt = this.m.TargetTile.getEntity();
                if (tgt == null || ::MSU.isNull(tgt) || tgt.getFlags().has("undead") || tgt.getMoraleState() == ::Const.MoraleState.Ignore)
                {
                    this.m.Score = 0;
                }
                else
                {
                    local st = F.enemyLiveStats(tgt);
                    if (st.CanActThisRound && (F.isHeavyMeleeThreat(tgt) || tgt.getSkills().hasSkill("racial.champion")))
                        this.m.Score *= 1.40;
                }
            } catch (e) {}
        }
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_drag", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (done && this.m.Score > 0 && ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline"))
        {
            try {
                local tgt = ("TargetActor" in this.m) ? this.m.TargetActor : null;
                local dest = ("TargetTile" in this.m) ? this.m.TargetTile : null;
                if (tgt != null && !::MSU.isNull(tgt) && tgt.isAlive())
                {
                    local ts = tgt.getSkills();
                    local tt = tgt.getTile();
                    local myT = _entity.getTile();
                    local breaksDef = ts.hasSkill("effects.shieldwall") || ts.hasSkill("effects.spearwall") || ts.hasSkill("effects.riposte");
                    local isBacklineHVT = tgt.isArmedWithRangedWeapon() || tgt.getIdealRange() >= 2
                        || ts.hasSkill("actives.raise_undead") || ts.hasSkill("actives.horror")
                        || ts.hasSkill("actives.miasma") || ts.hasSkill("actives.rally_the_troops");
                    local dropsHeight = (dest != null && dest.Level < tt.Level) || (tt.Level > myT.Level);
                    // Veto pulling heavy melee killers adjacent to our Mentor or fragile ranged backline!
                    if (dest != null && F.isHeavyMeleeThreat(tgt))
                    {
                        foreach (bro in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
                        {
                            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || !bro.isPlacedOnMap()) continue;
                            if ((F.isCasterRole(bro) || F.isRangedRole(bro)) && dest.getDistanceTo(bro.getTile()) <= 1)
                            {
                                this.m.Score = 0;
                                return done;
                            }
                        }
                    }
                    if (breaksDef || isBacklineHVT || dropsHeight)
                    {
                        this.m.Score *= 1.45;
                    }
                    else
                    {
                        // Avoid burning 4 AP + 18 Fat pulling an enemy already engaged by >= 2 of our melee allies!
                        local adjAllies = 0;
                        for (local d = 0; d < 6; ++d)
                        {
                            if (!tt.hasNextTile(d)) continue;
                            local nt = tt.getNextTile(d);
                            if (nt.IsOccupiedByActor && nt.getEntity().isAlliedWith(_entity)) ++adjAllies;
                        }
                        if (adjAllies >= 2 || tgt.getMoraleState() == ::Const.MoraleState.Fleeing)
                            this.m.Score *= 0.25;
                    }
                }
            } catch (e) {}
        }
        return done;
    };
});

// Yield melee attacks ONLY when our ironclad safe Phase-1 tactical combo wait (wait_combo_inzoc / wait_buff_expire) triggers,
// so fast Cleaver/Sword/Polearm DPS waits for slower Hammer/2H Mace/Tank allies to strip armor & surround before bursting in Phase 2!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_default", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline")
            && ::Tactical.TurnSequenceBar.canEntityWait(_entity))
        {
            local info = F.assessBattle(_entity, this.getAgent());
            local wPlan = F.evaluateTacticalWait(_entity, info, this.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
                return ::Const.AI.Behavior.Score.Zero;
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/autopilot_attack_alternate", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        if (::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline")
            && ::Tactical.TurnSequenceBar.canEntityWait(_entity))
        {
            local info = F.assessBattle(_entity, this.getAgent());
            local wPlan = F.evaluateTacticalWait(_entity, info, this.getAgent());
            if (wPlan != null && wPlan.SuppressAttack)
                return ::Const.AI.Behavior.Score.Zero;
        }
        return __original(_entity);
    };
});

// Gen 35: Zero-friendly-fire & timing optimization for Polearm Reap, 2H Hammer Shatter / Swings, Line Splits, 360 Thresh/Round Swing,
// Cleaver Decapitate (both player brothers & Lich King / PlayerAnimals), and Mace Strike Down / Knock Out!
// Note: when empty-tile shift aiming is selected to avoid friendly fire, onExecute safely invokes skill.use(TargetTile) directly.
local function safeEmptyTileAoEExecute( _behavior, _entity )
{
    if (::Autopilot.conf("bgpSmartFrontline")
        && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals)
        && _behavior.m.TargetTile != null && !_behavior.m.TargetTile.IsOccupiedByActor
        && _behavior.m.Skill != null)
    {
        local sk = _behavior.m.Skill;
        local tt = _behavior.m.TargetTile;
        _behavior.m.TargetTile = null;
        _behavior.m.Skill = null;
        if (sk.isUsable() && sk.isAffordable() && sk.isUsableOn(tt, _entity.getTile()))
        {
            _behavior.getAgent().adjustCameraToTarget(tt);
            if (sk.use(tt))
            {
                if (!_entity.isHiddenToPlayer())
                    _behavior.getAgent().declareAction();
                if (sk.getDelay() != 0)
                    _behavior.getAgent().declareEvaluationDelay(sk.getDelay());
            }
        }
        return true;
    }
    return false;
}

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_reap", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline")
            && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.evaluateSmartMeleeAoE(this, _entity, 0.0, "reap");
            return true;
        }
        return __original(_entity);
    };
    q.onExecute = @(__original) function( _entity ) {
        if (safeEmptyTileAoEExecute(this, _entity))
            return true;
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_swing", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline")
            && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.evaluateSmartMeleeAoE(this, _entity, 0.0, "swing");
            return true;
        }
        return __original(_entity);
    };
    q.onExecute = @(__original) function( _entity ) {
        if (safeEmptyTileAoEExecute(this, _entity))
            return true;
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_split", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline")
            && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.evaluateSmartMeleeAoE(this, _entity, 0.0, "split");
            return true;
        }
        return __original(_entity);
    };
    q.onExecute = @(__original) function( _entity ) {
        if (safeEmptyTileAoEExecute(this, _entity))
            return true;
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_thresh", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline")
            && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.evaluateSmartMeleeAoE(this, _entity, 0.0, "thresh");
            return true;
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_decapitate", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline")
            && (::Autopilot.isUnderAIControl(_entity) || _entity.getFaction() == ::Const.Faction.PlayerAnimals))
        {
            try { this.m.Thread = null; } catch (e) {}
            this.m.Score = F.evaluateSmartDecapitate(this, _entity, 0.0);
            return true;
        }
        return __original(_entity);
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_knock_out", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (done && ::Autopilot.conf("bgpSmartFrontline") && ::Autopilot.isUnderAIControl(_entity))
            this.m.Score = F.evaluateSmartKnockOut(this, _entity, this.m.Score);
        return done;
    };
});

// Track last round player-side Curse of Ages was cast for 2-round AI pacing cooldown.
::BGP.HooksMod.hook("scripts/skills/actives/bgp_necro_curse_of_ages_skill", function(q) {
    q.onUse = @(__original) function( _user, _targetTile ) {
        local ret = __original(_user, _targetTile);
        if (ret && _user != null && !::MSU.isNull(_user) && _user.getFaction() == ::Const.Faction.Player)
            F.battleState().LastCurseRound = ::Time.getRound();
        return ret;
    };
});

// Gate Reforged RF_CoverAlly (costs 4 AP, 20 Fatigue, and debuffs caster's own MSk/MDef!):
// never let player brothers burn 4 AP & self-debuff to "cover" disposable undead summons or healthy melee tanks;
// restrict strictly to rescuing Mentor, a ranged backliner, or a critically wounded unshielded brother (<= 40% HP)!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_rf_cover_ally", function(q) {
    q.onEvaluate = @(__original) function( _entity ) {
        local score = __original(_entity);
        if (score <= 0)
            return score;
        if (::Autopilot.conf("bgpSmartFrontline") && ::Autopilot.isUnderAIControl(_entity))
        {
            local ally = this.m.TargetAlly;
            if (ally == null || ::MSU.isNull(ally) || ally.getFaction() != ::Const.Faction.Player)
                return ::Const.AI.Behavior.Score.Zero;
            local isEmergencyAlly = F.isCasterRole(ally) || F.isRangedRole(ally)
                || (!::BGP.hasShield(ally) && ally.getHitpointsPct() <= 0.40);
            if (!isEmergencyAlly || _entity.getHitpointsPct() < 0.50)
                return ::Const.AI.Behavior.Score.Zero;
        }
        return score;
    };
});

// Track per-round Infusion casts so Mentor never casts Infusion twice on the same undead target in one turn.
::BGP.HooksMod.hook("scripts/skills/actives/bgp_necro_infusion_skill", function(q) {
    q.m.BGPAutoInfuseRound <- -1;
    q.m.BGPAutoInfuseTargets <- null;
    q.onCombatStarted = @(__original) function() {
        __original();
        this.m.BGPAutoInfuseRound = -1;
        this.m.BGPAutoInfuseTargets = null;
    };
    q.onUse = @(__original) function(user, tile) {
        local ent = tile != null && tile.IsOccupiedByActor ? tile.getEntity() : null;
        local id = ent != null ? ent.getID() : -1;
        local result = __original(user, tile);
        if (result && id != -1) {
            if (this.m.BGPAutoInfuseRound != ::Time.getRound()) {
                this.m.BGPAutoInfuseRound = ::Time.getRound();
                this.m.BGPAutoInfuseTargets = {};
            }
            this.m.BGPAutoInfuseTargets[id] <- true;
        }
        return result;
    };
});

// Keep per-target history on the skill so toggling Autopilot cannot reset it mid-round.
::BGP.HooksMod.hook("scripts/skills/actives/bgp_necro_possess_skill", function(q) {
    q.m.BGPAutoPossessRound <- -1;
    q.m.BGPAutoPossessTargets <- null;
    q.onCombatStarted = @(__original) function() {
        __original();
        this.m.BGPAutoPossessRound = -1;
        this.m.BGPAutoPossessTargets = null;
    };
    q.onUse = @(__original) function(user, tile) {
        local id = tile.getEntity().getID();
        local result = __original(user, tile);
        if (result) {
            if (this.m.BGPAutoPossessRound != ::Time.getRound()) {
                this.m.BGPAutoPossessRound = ::Time.getRound();
                this.m.BGPAutoPossessTargets = {};
            }
            this.m.BGPAutoPossessTargets[id] <- true;
        }
        return result;
    };
});

// Gen 55 + Gen 62: Crossbow `effects.rf_take_aim` zero-cover/zero-FF evaluation parity + Top-3 Ranged Target Rollout (`g62_ranged_rollout`)!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_bow", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local smart = ::Autopilot.isUnderAIControl(_entity) && ::Autopilot.conf("bgpSmartFrontline");
        local w = _entity.getMainhandItem();
        local isXbow = false;
        try { isXbow = w != null && w.isWeaponType(::Const.Items.WeaponType.Crossbow); } catch (e) {}
        local aimXbow = smart && isXbow && _entity.getSkills().hasSkill("effects.rf_take_aim");
        local done = false;
        if (aimXbow)
        {
            local props = this.getProperties();
            local saved = props.TargetPriorityHittingAlliesMult;
            props.TargetPriorityHittingAlliesMult = 1.0;
            try { done = __original(_entity); }
            catch (err) { props.TargetPriorityHittingAlliesMult = saved; throw err; }
            props.TargetPriorityHittingAlliesMult = saved;
        }
        else
        {
            done = __original(_entity);
        }

        if (done && this.m.Score > 0 && smart && ::Autopilot.conf("bgpMicroRollout") && !_entity.getFlags().has("zombie_minion"))
        {
            try {
                local sk = this.m.Skill;
                local curTT = this.m.TargetTile;
                if (sk != null && curTT != null && curTT.IsOccupiedByActor && sk.isRanged() && !sk.m.IsAOE)
                {
                    local myT = _entity.getTile();
                    local minR = sk.getMinRange();
                    local maxR = sk.getMaxRange() + myT.Level;
                    local enemies = F.collectEnemies(_entity, this.getAgent());
                    local props = this.getProperties();
                    local saved2 = props.TargetPriorityHittingAlliesMult;
                    if (aimXbow) props.TargetPriorityHittingAlliesMult = 1.0;
                    local cands = [];
                    try {
                        foreach (foe in enemies)
                        {
                            if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                            local ft = foe.getTile();
                            local d = myT.getDistanceTo(ft);
                            if (d < minR || d > maxR) continue;
                            local usable = false;
                            try { usable = sk.isUsableOn(ft, myT); } catch (e2) { usable = false; }
                            if (!usable) continue;
                            local tv = ("scoreRangedTarget" in this)
                                ? this.scoreRangedTarget(_entity, foe, sk)
                                : (this.queryTargetValue(_entity, foe, sk) * (sk.getHitchance(foe) * 0.01));
                            if (tv > 0.0)
                                cands.push({ Target = foe, Tile = ft, TV = tv });
                        }
                    } catch (e3) {}
                    if (aimXbow) props.TargetPriorityHittingAlliesMult = saved2;

                    if (cands.len() >= 2)
                    {
                        cands.sort(@(a, b) b.TV <=> a.TV);
                        local top3 = [];
                        foreach (c in cands)
                        {
                            if (top3.len() >= 3) break;
                            if (c.TV >= cands[0].TV * 0.85)
                                top3.push(c);
                        }
                        if (top3.len() >= 2)
                        {
                            if (F.Rollout.ServerOnline)
                                F.requestCoprocessorRollout(_entity, top3, sk);
                            local nShots = (sk.getActionPointCost() <= 4 && _entity.getActionPoints() >= 8 && !isXbow) ? 2 : 1;
                            local evs = [];
                            local sumEV = 0.0;
                            foreach (c in top3)
                            {
                                local ev = F.evaluateMicroRollout(_entity, myT, c.Target, sk, nShots);
                                evs.push(ev);
                                sumEV += ev;
                            }
                            local meanEV = sumEV / top3.len().tofloat();
                            local bestTile = top3[0].Tile;
                            local bestTot = -99999.0;
                            for (local i = 0; i < top3.len(); ++i)
                            {
                                local tot = top3[i].TV * (1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, (evs[i] - meanEV) * 0.0055)));
                                if (tot > bestTot) { bestTot = tot; bestTile = top3[i].Tile; }
                            }
                            this.m.TargetTile = bestTile;
                        }
                    }
                }
            } catch (e) {}
        }
        return done;
    };
});

// Gen 56 (`smart_lash_crush`): Precision Stamina, Body-Armor & Steel-Brow EV Discipline for Crush/Demolish Armor & Flail/Poleflail Lash!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_crush_armor", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline"))
            return done;
        if (!::Autopilot.isUnderAIControl(_entity) && _entity.getFaction() != ::Const.Faction.PlayerAnimals)
            return done;
        try {
            local sk = ("Skill" in this.m) ? this.m.Skill : null;
            local tt = ("TargetTile" in this.m) ? this.m.TargetTile : null;
            local foe = (tt != null && tt.IsOccupiedByActor) ? tt.getEntity() : null;
            if (foe == null && ("BestTarget" in this.m) && this.m.BestTarget != null)
                foe = (typeof this.m.BestTarget == "table" && ("Target" in this.m.BestTarget)) ? this.m.BestTarget.Target : this.m.BestTarget;
            if (sk != null && foe != null)
            {
                local bArm = foe.getArmor(::Const.BodyPart.Body);
                local hp = foe.getHitpoints();
                local availFat = _entity.getFlags().has("undead") ? 999 : (_entity.getFatigueMax() - _entity.getFatigue());
                local skFat = sk.getFatigueCost();
                local prim = F.cheapestMeleeSkill(_entity);
                local primKills = false;
                if (prim != null)
                {
                    try {
                        local d = prim.getExpectedDamage(foe);
                        if (d.HitpointDamage + d.DirectDamage >= hp * 0.70) primKills = true;
                    } catch (e2) {}
                }
                // Gen 62 Critical Bugfix: 2H Hammer `actives.smite` ALREADY deals 200% armor damage + full HP / 50% direct damage + Stagger,
                // whereas `actives.demolish_armor` caps HP damage at 10! NEVER waste 6 AP on Demolish Armor when Smite is available!
                local has2HSmite = (sk.getID() == "actives.demolish_armor" && _entity.getSkills().hasSkill("actives.smite"));
                if (has2HSmite || bArm < 185 || hp <= 45 || availFat < skFat + 22 || primKills)
                {
                    try { this.m.TargetTile = null; } catch (e3) {}
                    try { this.m.Skill = null; } catch (e4) {}
                    this.m.Score = 0;
                }
                else if (bArm >= 210 && hp >= 75)
                {
                    this.m.Score *= 1.28;
                }
            }
        } catch (e) {}
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_lash", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline"))
            return done;
        if (!::Autopilot.isUnderAIControl(_entity) && _entity.getFaction() != ::Const.Faction.PlayerAnimals)
            return done;
        try {
            local sk = ("Skill" in this.m) ? this.m.Skill : null;
            local tt = ("TargetTile" in this.m) ? this.m.TargetTile : null;
            local foe = (tt != null && tt.IsOccupiedByActor) ? tt.getEntity() : null;
            if (foe == null && ("BestTarget" in this.m) && this.m.BestTarget != null)
                foe = (typeof this.m.BestTarget == "table" && ("Target" in this.m.BestTarget)) ? this.m.BestTarget.Target : this.m.BestTarget;
            if (sk != null && foe != null)
            {
                local bArm = foe.getArmor(::Const.BodyPart.Body);
                local hArm = foe.getArmor(::Const.BodyPart.Head);
                local hp = foe.getHitpoints();
                local availFat = _entity.getFlags().has("undead") ? 999 : (_entity.getFatigueMax() - _entity.getFatigue());
                local skFat = sk.getFatigueCost();
                local prim = F.cheapestMeleeSkill(_entity);
                local primKills = false;
                if (prim != null)
                {
                    try {
                        local d = prim.getExpectedDamage(foe);
                        if (d.HitpointDamage + d.DirectDamage >= hp * 0.85) primKills = true;
                    } catch (e2) {}
                }
                if (foe.getSkills().hasSkill("perk.steel_brow") || hArm >= 95 || availFat < skFat + 18 || primKills
                    || (bArm < hArm + 35 && !(hArm == 0 && bArm >= 50)))
                {
                    try { this.m.TargetTile = null; } catch (e3) {}
                    try { this.m.Skill = null; } catch (e4) {}
                    this.m.Score = 0;
                }
                else if (hArm <= 60 && bArm >= 120)
                {
                    this.m.Score *= 1.38;
                }
            }
        } catch (e) {}
        return done;
    };
});

::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_attack_splitshield", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        local done = __original(_entity);
        if (!done || this.m.Score <= 0 || !::Autopilot.conf("bgpSmartFrontline"))
            return done;
        if (!::Autopilot.isUnderAIControl(_entity) && _entity.getFaction() != ::Const.Faction.PlayerAnimals)
            return done;
        try {
            local mh = _entity.getMainhandItem();
            local tt = ("TargetTile" in this.m) ? this.m.TargetTile : null;
            local foe = (tt != null && tt.IsOccupiedByActor) ? tt.getEntity() : (("TargetActor" in this.m) ? this.m.TargetActor : null);
            local sh = foe != null ? foe.getOffhandItem() : null;
            if (mh != null && foe != null && sh != null)
            {
                local rawSDmg = mh.getShieldDamage();
                if (_entity.getSkills().hasSkill("perk.mastery.axe"))
                    rawSDmg = ::Math.floor(rawSDmg * 1.5);
                local effSDmg = foe.getSkills().hasSkill("perk.shield_expert") ? ::Math.max(1, ::Math.floor(rawSDmg * 0.5)) : rawSDmg;
                local sCond = sh.getCondition();
                local atk = F.cheapestMeleeSkill(_entity);
                local hit = 55;
                local primKills = false;
                if (atk != null)
                {
                    try {
                        hit = atk.getHitchance(foe);
                        local d = atk.getExpectedDamage(foe);
                        if (hit >= 52 && d.HitpointDamage + d.DirectDamage >= foe.getHitpoints() * 0.85)
                            primKills = true;
                    } catch (e2) {}
                }
                local hasSW = foe.getSkills().hasSkill("effects.shieldwall");
                local worthSplit = foe.getFlags().has("skeleton");
                // Gen 63 (`g63_s4_ancient_breaker`): Exact `effSDmg` accounting for Axe Mastery (`1.5x`) and foe `perk.shield_expert` (`0.5x`)!
                // - 1-hit shatter (`effSDmg >= sCond`) beats Attack.Default (~1000) on worthSplit or <=45%-hit shields unless a high-hit normal strike already kills `foe`!
                // - 2-hit shatter (`sCond <= effSDmg * 2`) cracks worthSplit Shieldwall / Skeleton / Heavy-Armor turtles (`<=48%` hit)!
                if (primKills)
                {
                    try { this.m.TargetTile = null; } catch (e3) {}
                    try { this.m.Skill = null; } catch (e4) {}
                    this.m.Score = 0;
                }
                else if (effSDmg >= sCond && (worthSplit || hit <= 45) && (hasSW || hit <= 64 || foe.getHitpoints() >= 40))
                {
                    this.m.Score = ::Math.maxf(this.m.Score * 2.2, 1350.0);
                }
                else if (worthSplit && sCond <= effSDmg * 2 && effSDmg >= 16 && (hasSW || hit <= 48) && foe.getHitpoints() >= 35)
                {
                    this.m.Score = ::Math.maxf(this.m.Score * 1.75, 1180.0);
                }
                else if (sCond > effSDmg * 2 && hit >= 28)
                {
                    try { this.m.TargetTile = null; } catch (e3) {}
                    try { this.m.Skill = null; } catch (e4) {}
                    this.m.Score = 0;
                }
            }
        } catch (e) {}
        return done;
    };
});

// Gen 58 (`fix_rotation_polearm_safe`): Prevent Vanilla `ai_defend_rotation` (generator — MUST hook `evaluate()`) from swapping
// Row-2 2-tile Polearms / Archers / Mentor into frontline enemy ZoC!
// - Autopilot player brothers (`Faction.Player`) use `bgp_autopilot_frontline` (`rotate_rescue`) exclusively.
// - `PlayerAnimals` (summoned skeletons, etc.) may only rotate a `Faction.Player` ally into a strictly safer tile (`myZone < allyZone`)
//   and NEVER put a 2-tile Polearm, Ranged, or Caster brother into `myZone > 0`!
::BGP.HooksMod.hook("scripts/ai/tactical/behaviors/ai_defend_rotation", function(q) {
    q.evaluate = @(__original) function( _entity ) {
        if (::Autopilot.conf("bgpSmartFrontline"))
        {
            if (::Autopilot.isUnderAIControl(_entity))
            {
                this.m.Thread = null;
                this.m.TargetTile = null;
                this.m.Score = 0;
                return true;
            }
            if (_entity.getFaction() == ::Const.Faction.PlayerAnimals)
            {
                // Formation undead (Lich King & Bound Triarius) use `PaleChampionRotation` (`Order = 20`) exclusively;
                // other raised undead never rotate away an active `perk.rf_exploit_opening` counter-window!
                local isFormRot = false;
                try { isFormRot = ("PaleSovereign" in ::getroottable()) && (::PaleSovereign.isChampionAI(_entity) || ::PaleSovereign.isFormationUndead(_entity)); } catch (eFR) {}
                local expRot = _entity.getSkills().getSkillByID("perk.rf_exploit_opening");
                if (isFormRot || (expRot != null && !expRot.isHidden()))
                {
                    this.m.Thread = null;
                    this.m.TargetTile = null;
                    this.m.Score = 0;
                    return true;
                }
                local done = __original(_entity);
                if (done && this.m.Score > 0 && this.m.TargetTile != null && this.m.TargetTile.IsOccupiedByActor)
                {
                    local ally = this.m.TargetTile.getEntity();
                    if (ally != null && !::MSU.isNull(ally) && ally.getFaction() == ::Const.Faction.Player)
                    {
                        local myZone = _entity.getTile().getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                        local allyZone = this.m.TargetTile.getZoneOfControlCountOtherThan(ally.getAlliedFactions());
                        local allyReach2 = !::BGP.hasShield(ally) && ally.getIdealRange() >= 2;
                        local allyWantsZeroZoC = allyReach2 || F.isRangedRole(ally) || F.isCasterRole(ally);
                        if (myZone >= allyZone || (allyWantsZeroZoC && myZone > 0 && !(F.isCasterRole(ally) && myZone < allyZone)))
                        {
                            this.m.TargetTile = null;
                            this.m.Score = 0;
                        }
                    }
                }
                return done;
            }
        }
        return __original(_entity);
    };
});

::BGP.Autopilot.Frontline.applyRoleAndBagParity <- function( _actor, _agent, _allowAddBehaviors = false )
{
    if (_actor == null || _agent == null || !::Autopilot.conf("bgpSmartFrontline"))
        return;
    local skills = _actor.getSkills();
    local weights = "autopilot_mults" in _agent ? _agent.autopilot_mults : _agent.m.Properties.BehaviorMult;
    local isRanged = this.isRangedRole(_actor);
    local isCaster = this.isCasterRole(_actor);
    local hasShield = ::BGP.hasShield(_actor);

    // 1. Parity Fix: Unshielded 2H / Polearm / Duelist / Fencer DPS must NOT run `ai_protect` (walking backward to bodyguard Banner/Marshal),
    // and use headless-tuned flanking & formation weights (`flank_dps_mult = 2.25`, `OverallFormationMult = 0.85`).
    if (!hasShield && !isRanged && !isCaster)
    {
        if (::Const.AI.Behavior.ID.Protect < weights.len())
            weights[::Const.AI.Behavior.ID.Protect] = 0.0;
        if (::Const.AI.Behavior.ID.Protect < _agent.m.Properties.BehaviorMult.len())
            _agent.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Protect] = 0.0;
        _agent.m.Properties.EngageFlankingMult = 1.95;
        _agent.m.Properties.OverallFormationMult = 0.85;
        _agent.m.Properties.EngageTargetMultipleOpponentsMult = 1.25;
    }

    // 2. Gen 55/60 Ranged Friendly-Fire & Bullseye/TTR Algebra Calibration:
    // - `perk.rf_through_the_ranks` (0% friendly fire): `0.42`
    // - `perk.bullseye` (Bowman `p16` reduced cover penalty): `0.40`
    // - Un-aimed Crossbow / other without TTR/Bullseye: `0.25`
    if (isRanged)
    {
        _agent.m.Properties.TargetPriorityHittingAlliesMult = skills.hasSkill("perk.rf_through_the_ranks")
            ? 0.42
            : (skills.hasSkill("perk.bullseye") ? 0.40 : 0.25);
        if (!skills.hasSkill("actives.footwork") && !skills.hasSkill("actives.rf_move_under_cover")
            && this.findBestBagMeleeWeapon(_actor) != null)
        {
            weights[::Const.AI.Behavior.ID.Disengage] = 0.35;
            if (::Const.AI.Behavior.ID.SwitchToMelee < weights.len())
                weights[::Const.AI.Behavior.ID.SwitchToMelee] = 3.0;
        }
    }

    // 3. Parity Fix: Attach missing Backpack (`ItemSlot.Bag`) weapon behaviors on `enableAIControl()` before behavior sorting!
    if (_allowAddBehaviors)
    {
        local bag = _actor.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag);
        local hasBagMelee = false, hasBagRanged = false, hasBagBowOrXbow = false, hasBagShield = false;
        foreach (it in bag)
        {
            if (it == null) continue;
            try {
                if (it.isItemType(::Const.Items.ItemType.MeleeWeapon)) hasBagMelee = true;
                if (it.isItemType(::Const.Items.ItemType.RangedWeapon))
                {
                    hasBagRanged = true;
                    if (!it.isItemType(::Const.Items.ItemType.Ammo))
                        hasBagBowOrXbow = true;
                }
                if (it.isItemType(::Const.Items.ItemType.Shield)) hasBagShield = true;
            } catch (e) {}
        }
        local ensureBeh = function( idKey, scriptPath ) {
            if (!(idKey in ::Const.AI.Behavior.ID)) return;
            local bid = ::Const.AI.Behavior.ID[idKey];
            if (_agent.getBehavior(bid) == null)
            {
                try { _agent.addBehavior(::new(scriptPath)); } catch (e) {}
            }
        };
        if (hasBagMelee)
        {
            ensureBeh("EngageMelee", "scripts/ai/tactical/behaviors/ai_engage_melee");
            ensureBeh("AttackDefault", "scripts/ai/tactical/behaviors/ai_attack_default");
            ensureBeh("CrushArmor", "scripts/ai/tactical/behaviors/ai_attack_crush_armor");
            ensureBeh("Decapitate", "scripts/ai/tactical/behaviors/ai_attack_decapitate");
            ensureBeh("KnockOut", "scripts/ai/tactical/behaviors/ai_attack_knock_out");
            ensureBeh("Puncture", "scripts/ai/tactical/behaviors/ai_attack_puncture");
            ensureBeh("Split", "scripts/ai/tactical/behaviors/ai_attack_split");
            ensureBeh("SplitShield", "scripts/ai/tactical/behaviors/ai_attack_splitshield");
            ensureBeh("Swing", "scripts/ai/tactical/behaviors/ai_attack_swing");
            ensureBeh("Reap", "scripts/ai/tactical/behaviors/ai_attack_reap");
            ensureBeh("Thresh", "scripts/ai/tactical/behaviors/ai_attack_thresh");
            ensureBeh("Gash", "scripts/ai/tactical/behaviors/ai_attack_gash");
            ensureBeh("Lash", "scripts/ai/tactical/behaviors/ai_attack_lash");
            ensureBeh("Riposte", "scripts/ai/tactical/behaviors/ai_defend_riposte");
            ensureBeh("Spearwall", "scripts/ai/tactical/behaviors/ai_defend_spearwall");
        }
        if (hasBagShield)
        {
            ensureBeh("Shieldwall", "scripts/ai/tactical/behaviors/ai_defend_shieldwall");
            ensureBeh("KnockBack", "scripts/ai/tactical/behaviors/ai_defend_knock_back");
        }
        if (hasBagRanged)
        {
            if (hasBagBowOrXbow)
                ensureBeh("EngageRanged", "scripts/ai/tactical/behaviors/ai_engage_ranged");
            ensureBeh("AttackBow", "scripts/ai/tactical/behaviors/ai_attack_bow");
            ensureBeh("AttackHandgonne", "scripts/ai/tactical/behaviors/ai_attack_handgonne");
            ensureBeh("Reload", "scripts/ai/tactical/behaviors/ai_reload");
            ensureBeh("SwitchToRanged", "scripts/ai/tactical/behaviors/ai_switchto_ranged");
        }
    }
};

::BGP.HooksMod.hook("scripts/entity/tactical/player", function(q) {
    q.enableAIControl = @(__original) function() {
        __original();
        local agent = this.getAIAgent();
        agent.addBehavior(::new("scripts/ai/bgp_autopilot_frontline"));
        local skills = this.getSkills();
        local weights = "autopilot_mults" in agent ? agent.autopilot_mults : agent.m.Properties.BehaviorMult;

        F.applyRoleAndBagParity(this, agent, true);

        local eligible = skills.getSkillsByFunction(@(s) s.getID() in A.Actions
            && (s.getID() != "actives.possess_undead" || s.ClassName == "bgp_necro_possess_skill")
            && s.getID() != "actives.unleash_companion");
        if (eligible.len() > 0) {
            agent.addBehavior(::new("scripts/ai/bgp_autopilot_tactics"));
            local possess = skills.getSkillByID("actives.possess_undead");
            if (possess != null && possess.ClassName == "bgp_necro_possess_skill")
                agent.removeBehavior(::Const.AI.Behavior.ID.PossessUndead);
            if (skills.hasSkill("actives.bgp_necro_raise")) {
                if (agent.getBehavior(::Const.AI.Behavior.ID.EngageRanged) == null)
                    agent.addBehavior(::new("scripts/ai/tactical/behaviors/ai_engage_ranged"));
                agent.removeBehavior(::Const.AI.Behavior.ID.Protect);
                weights[::Const.AI.Behavior.ID.EngageMelee] = ::Autopilot.conf("bgpSmartFrontline") ? 0.0 : 0.18;
                weights[::Const.AI.Behavior.ID.Disengage] = ::Autopilot.conf("bgpSmartFrontline") ? 3.0 : 2.0;
            }
        }
        agent.finalizeBehaviors();
    };
});

// =================================================================================================
// Gen 61 Dual-Mode Multi-Step / Cross-Turn Rollout Engine (Plan A Built-In + Plan B Coprocessor)
// - Plan A (100% built into zz_local_rules.zip Squirrel, active for all players out-of-the-box):
//   Bellman-clean continuation micro-rollout (gamma = 0.52, Step-0 pure state transition, soft-kill
//   survival discounting, disc < 0.002 cutoff ~10 plies in < 0.6 ms, mean-centered across Top-K).
// - Plan B (Optional local Python/Numba HTTP coprocessor `tools/headless_bb/rollout_server.py` on
//   127.0.0.1:18765 via CoherentUI `rollout_bridge.js`): auto-detected on TacticalScreen show;
//   zero-latency fallback to Plan A whenever offline!
// =================================================================================================
F.Rollout <- {
    Gamma = 0.52,
    ServerOnline = false,
    CachedDeliver = null,
    SNHCands = []
};

F.primaryRolloutSkill <- function( _u )
{
    local best = null;
    local bestAP = 99;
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
            if (ap < bestAP) { bestAP = ap; best = sk; }
        }
    } catch (e) {}
    return best;
};

F.evaluateMicroRollout <- function( _root, _candTile, _candTarget, _candSkill, _nRootSwings = 1 )
{
    if (_root == null || ::MSU.isNull(_root) || !_root.isAlive() || _candTile == null)
        return 0.0;

    local gamma = this.Rollout.Gamma;
    local actors = {};
    local simTile = {};
    local simHP = {};
    local simArm = {};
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
            local ut = (u.getID() == rootID) ? _candTile : u.getTile();
            if (ut == null || _candTile.getDistanceTo(ut) > 10)
                continue;

            local uid = u.getID();
            local uSkSet = u.getSkills();
            actors[uid] <- u;
            simTile[uid] <- ut;
            simHP[uid] <- ::Math.maxf(1.0, u.getHitpoints().tofloat());
            simArm[uid] <- ::Math.maxf(0.0, u.getArmor(::Const.BodyPart.Body).tofloat());
            local md = 0.0;
            try { md = u.getCurrentProperties().getMeleeDefense().tofloat(); } catch (e) { md = 0.0; }
            simMDef[uid] <- md;
            simOvw[uid] <- uSkSet.hasSkill("effects.overwhelmed") ? 1 : 0;
            simDist[uid] <- uSkSet.hasSkill("effects.distracted");
            simNet[uid] <- uSkSet.hasSkill("effects.net") || u.getCurrentProperties().IsRooted;
            surv[uid] <- 1.0;
            liveIDs.push(uid);

            local isAlly = u.isAlliedWith(_root);
            if (isAlly)
            {
                local isSummon = (u.getFaction() == ::Const.Faction.PlayerAnimals && !::BGP.Champion.isGuard(u));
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

            local curIni = u.getInitiative();
            if (uid != rootID && !u.isTurnDone() && !u.getCurrentProperties().IsStunned && u.getActionPoints() >= 4)
            {
                unacted.push({ ID = uid, Ini = curIni });
                unactedSet[uid] <- true;
            }
            local fatRec = 15;
            try { fatRec = u.getCurrentProperties().getFatigueRecoveryRate(); } catch (e) { fatRec = 15; }
            nextRound.push({ ID = uid, Ini = curIni + ::Math.min(u.getFatigue(), fatRec) });
        }
    }

    if (liveIDs.len() <= 1)
        return 0.0;

    unacted.sort(@(a, b) b.Ini <=> a.Ini);
    nextRound.sort(@(a, b) b.Ini <=> a.Ini);
    local order = [];
    foreach (it in unacted) { if (order.len() >= 14) break; order.push(it.ID); }
    foreach (it in nextRound) { if (order.len() >= 14) break; order.push(it.ID); }

    local applySoftHit = function( atk, dfn, expHPRaw, expArmRaw, pHit, nSw, weight )
    {
        if (nSw <= 0 || expHPRaw <= 0.5)
            return 0.0;
        local uidD = dfn.getID();
        if (!(uidD in surv))
            return 0.0;
        local oldSurv = surv[uidD];
        if (oldSurv <= 0.04)
            return 0.0;
        if ((uidD in unactedSet) && !atk.isAlliedWith(dfn) && atk.getSkills().hasSkill("perk.overwhelm"))
            simOvw[uidD] = ::Math.min(7, simOvw[uidD] + nSw);
        local hpDealt = ::Math.minf(simHP[uidD] + 12.0, pHit * expHPRaw * nSw);
        local armDealt = ::Math.minf(simArm[uidD], pHit * expArmRaw * nSw);
        simArm[uidD] = ::Math.maxf(0.0, simArm[uidD] - armDealt);
        simHP[uidD] -= hpDealt;

        local killThresh = ::Math.maxf(16.0, expHPRaw * 0.85);
        local newSurv = oldSurv;
        if (simHP[uidD] <= 0.0)
            newSurv = ::Math.maxf(0.0, oldSurv * (1.0 - ::Math.minf(0.92, pHit * 1.05)));
        else if (simHP[uidD] < killThresh)
            newSurv = oldSurv * (1.0 - ::Math.minf(0.85, pHit * (1.0 - simHP[uidD] / killThresh)));
        surv[uidD] = newSurv;

        local deltaKill = ::Math.maxf(0.0, oldSurv - newSurv);
        local dfnAlly = dfn.isAlliedWith(_root);
        local cb = (!dfnAlly && dfn.ClassName != "ghost" && dfn.ClassName != "rf_banshee") ? corpseBonus : 0.0;
        local evStep = (hpDealt * 0.55 + armDealt * 0.14 + deltaKill * (26.0 + cb)) * valW[uidD];
        if (dfnAlly && simHP[uidD] <= dfn.getHitpointsMax() * 0.25)
        {
            local isDisp = (dfn.getFaction() == ::Const.Faction.PlayerAnimals && !::BGP.Champion.isGuard(dfn));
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
        applySoftHit(_root, _candTarget, ed0.OnHitRawHP, ed0.OnHitArm, ed0.HitF, _nRootSwings, 0.0);
    }

    // Steps 1..N: Discounted greedy continuation (`gamma = 0.52`, cutoff `disc < 0.002`)
    local netEV = 0.0;
    local disc = 1.0;
    foreach (uidU in order)
    {
        disc *= gamma;
        if (disc < 0.002)
            break;
        local su = surv[uidU];
        if (su <= 0.05)
            continue;
        local u = actors[uidU];
        local tu = simTile[uidU];
        local uSk = this.primaryRolloutSkill(u);
        local mhU = u.getMainhandItem();
        local atkAP = uSk != null ? ::Math.max(1, uSk.getActionPointCost()) : ((mhU != null && mhU.isItemType(::Const.Items.ItemType.TwoHanded)) ? 6 : 4);
        local isRng = u.isArmedWithRangedWeapon() && mhU != null;
        local uNetted = simNet[uidU];
        local reachU = 1;
        local maxDU = 2;
        if (isRng)
        {
            local inZocU = false;
            foreach (vid in liveIDs)
            {
                if (surv[vid] <= 0.20) continue;
                local vu = actors[vid];
                if (!vu.isAlliedWith(u) && !vu.isArmedWithRangedWeapon() && tu.getDistanceTo(simTile[vid]) == 1)
                {
                    inZocU = true;
                    break;
                }
            }
            if (inZocU)
            {
                if (uidU in unactedSet) delete unactedSet[uidU];
                simOvw[uidU] = 0;
                simDist[uidU] = false;
                continue;
            }
            reachU = uSk != null ? uSk.getMaxRange() : 6;
            maxDU = reachU + (uNetted ? 0 : 1);
        }
        else
        {
            reachU = uSk != null ? uSk.getMaxRange() : ::Math.max(1, u.getIdealRange());
            local stepB = uNetted ? 0 : ::Math.max(0, (::Math.min(9, u.getActionPointsMax()) - atkAP) / 2);
            maxDU = reachU + ::Math.min(3, stepB);
        }

        local bestV = null;
        local bestVSc = -9999.0;
        local bestDUV = 99;
        foreach (vid in liveIDs)
        {
            if (surv[vid] <= 0.06) continue;
            local v = actors[vid];
            if (v.isAlliedWith(u)) continue;
            local dUV = tu.getDistanceTo(simTile[vid]);
            if (dUV > maxDU || (isRng && dUV < 2)) continue;
            local hpRatio = simHP[vid] <= 38.0 ? 1.35 : (simHP[vid] <= v.getHitpointsMax() * 0.55 ? 1.15 : 1.0);
            local netMult = simNet[vid] ? ((vid in unactedSet) ? 1.30 : 1.16) : 1.0;
            local scV = valW[vid] * hpRatio * netMult - ::Math.max(0, dUV - reachU) * 0.22 - simMDef[vid] * 0.008;
            if (scV > bestVSc)
            {
                bestVSc = scV;
                bestV = v;
                bestDUV = dUV;
            }
        }

        if (bestV == null && uNetted)
        {
            // Netted melee unit with 0 targets in reach spends its turn breaking free instead of swinging!
            simNet[uidU] = false;
        }
        else if (bestV != null)
        {
            local vid = bestV.getID();
            local tv = simTile[vid];
            if (!isRng && bestDUV > reachU)
            {
                for (local dn = 0; dn < 6; ++dn)
                {
                    if (!tv.hasNextTile(dn)) continue;
                    local nbV = tv.getNextTile(dn);
                    if (nbV.IsEmpty && tu.getDistanceTo(nbV) <= (maxDU - reachU + 1))
                    {
                        simTile[uidU] = nbV;
                        break;
                    }
                }
            }
            local ehpU = 18.0;
            local earmU = 25.0;
            local phU = 0.55;
            if (uSk != null)
            {
                try {
                    local edU = this.computeSkillExpectedDamage(u, uSk, bestV, simTile[uidU]);
                    ehpU = edU.OnHitRawHP;
                    earmU = edU.OnHitArm;
                    phU = edU.HitF;
                } catch (e) {}
            }
            if (simOvw[uidU] > 0)
                phU = ::Math.maxf(0.05, phU * ::Math.maxf(0.30, 1.0 - 0.10 * simOvw[uidU]));
            if (simDist[uidU])
            {
                ehpU *= 0.65;
                earmU *= 0.65;
            }
            local nswU = (bestDUV <= reachU && atkAP <= 4 && u.getActionPointsMax() >= 8) ? 2 : 1;
            netEV += applySoftHit(u, bestV, ehpU, earmU, phU, nswU, su * disc);
        }
        if (uidU in unactedSet) delete unactedSet[uidU];
        simOvw[uidU] = 0;
        simDist[uidU] = false;
    }
    return netEV;
};

F.requestCoprocessorRollout <- function( _actor, _cands, _skill )
{
    if (!this.Rollout.ServerOnline || _cands.len() < 2)
        return;
    try {
        local ts = ::Tactical.State.m.TacticalScreen;
        if (ts == null || ts.m.JSHandle == null) return;
        local units = [];
        local myT = _actor.getTile();
        foreach (fi, fList in ::Tactical.Entities.getAllInstances())
        {
            foreach (u in fList)
            {
                if (u == null || ::MSU.isNull(u) || !u.isAlive() || u.isDying() || !u.isPlacedOnMap()) continue;
                local ut = u.getTile();
                if (ut == null || myT.getDistanceTo(ut) > 10) continue;
                local mh = u.getMainhandItem();
                local uSk = u.getSkills();
                local pList = [];
                if (uSk.hasSkill("perk.duelist")) pList.push("perk.duelist");
                if (uSk.hasSkill("perk.overwhelm")) pList.push("perk.overwhelm");
                if (uSk.hasSkill("perk.dodge")) pList.push("perk.dodge");
                local eList = [];
                if (uSk.hasSkill("effects.net")) eList.push("effects.net");
                if (uSk.hasSkill("effects.distracted")) eList.push("effects.distracted");
                if (uSk.hasSkill("effects.shieldwall")) eList.push("effects.shieldwall");
                local fListOut = [];
                if (u.getFlags().has("undead")) fListOut.push("undead");
                if (this.isCasterRole(u)) fListOut.push("isChief");
                units.push({
                    id = u.getID(),
                    uid = u.getID(),
                    side = u.isAlliedWith(_actor) ? 0 : 1,
                    cls = u.ClassName,
                    x = ut.SquareCoords.X,
                    y = ut.SquareCoords.Y,
                    level = ut.Level,
                    hp = u.getHitpoints(),
                    hp_max = u.getHitpointsMax(),
                    body_arm = u.getArmor(::Const.BodyPart.Body),
                    head_arm = u.getArmor(::Const.BodyPart.Head),
                    ap = u.getActionPoints(),
                    ap_max = u.getActionPointsMax(),
                    msk = u.getCurrentProperties().getMeleeSkill(),
                    mdef = u.getCurrentProperties().getMeleeDefense(),
                    rsk = u.getCurrentProperties().getRangedSkill(),
                    rdef = u.getCurrentProperties().getRangedDefense(),
                    init = u.getInitiative(),
                    is_2h = mh != null && mh.isItemType(::Const.Items.ItemType.TwoHanded),
                    is_ranged = u.isArmedWithRangedWeapon(),
                    has_shield = ::BGP.hasShield(u),
                    perks = pList,
                    effects = eList,
                    flags = fListOut
                });
            }
        }
        local actions = [];
        local sid = _skill != null ? _skill.getID() : "actives.slash";
        foreach (c in _cands)
        {
            local dTile = ("Swings" in c && "Tile" in c && c.Tile != null) ? c.Tile : myT;
            actions.push({
                kind = dTile.ID != myT.ID ? "move_atk" : "skill",
                skill_id = ("Skill" in c && c.Skill != null) ? c.Skill.getID() : sid,
                target_id = c.Target.getID(),
                target_uid = c.Target.getID(),
                dest_x = dTile.SquareCoords.X,
                dest_y = dTile.SquareCoords.Y
            });
        }
        ts.m.JSHandle.asyncCall("bgpRolloutRequest", {
            round = ::Time.getRound(),
            actor_id = _actor.getID(),
            units = units,
            candidates = actions
        });
    } catch (e) {}
};

// Top-3 melee & throwing/sling target rollout refinement in `ai_attack_default` (Plan A + optional Plan B Coprocessor).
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
            local top3 = [];
            foreach (c in cands)
            {
                if (top3.len() >= 3) break;
                if (c.TV >= cands[0].TV * 0.85)
                    top3.push(c);
            }
            if (top3.len() < 2)
                return done;

            // Check if Plan B local coprocessor delivered a fresh deep Monte-Carlo evaluation for this actor & round
            local deliv = F.Rollout.CachedDeliver;
            if (F.Rollout.ServerOnline && deliv != null && deliv.round == ::Time.getRound()
                && deliv.actor_id == _entity.getID() && ("scores" in deliv) && deliv.scores.len() == top3.len())
            {
                local meanS = 0.0;
                foreach (sv in deliv.scores) meanS += sv;
                meanS /= deliv.scores.len().tofloat();
                local bestIdx = 0;
                local bestComb = -99999.0;
                for (local i = 0; i < top3.len(); ++i)
                {
                    local multP = 1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, (deliv.scores[i] - meanS) * 0.005));
                    local comb = top3[i].TV * multP;
                    if (comb > bestComb) { bestComb = comb; bestIdx = i; }
                }
                this.m.TargetTile = top3[bestIdx].Tile;
                F.Rollout.CachedDeliver = null;
                return done;
            }
            if (F.Rollout.ServerOnline)
                F.requestCoprocessorRollout(_entity, top3, sk);

            // Plan A: Instant in-engine Bellman-clean continuation micro-rollout (gamma = 0.52)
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
            local bestTile = top3[0].Tile;
            local bestTot = -99999.0;
            for (local i = 0; i < top3.len(); ++i)
            {
                local roDelta = evs[i] - meanEV;
                local tot = top3[i].TV * (1.0 + ::Math.maxf(-0.08, ::Math.minf(0.10, roDelta * 0.0055)));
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
                if (dest != null && sk != null && sk.getID() != "actives.footwork" && sk.getID() != "actives.rf_move_under_cover")
                {
                    local dZoc = dest.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    if (!::BGP.hasShield(_entity))
                    {
                        local info = F.assessBattle(_entity, this.getAgent());
                        local exp = F.evaluateTileExposure(_entity, dest, info);
                        if (dZoc >= 3 || (dZoc >= 2 && (_entity.getHitpointsPct() < 0.72 || exp.AdjAllies == 0)))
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

// Plan B CoherentUI <-> Squirrel bridge on `TacticalScreen` (pure new `<-` slots -> zero ancestor hook risk!).
::BGP.HooksMod.hook("scripts/ui/screens/tactical/tactical_screen", function(q) {
    q.bgpRolloutSetStatus <- function( _data ) {
        try {
            F.Rollout.ServerOnline = (_data != null && ("online" in _data) && _data.online == true);
        } catch (e) { F.Rollout.ServerOnline = false; }
    };
    q.bgpRolloutDeliver <- function( _data ) {
        try {
            if (_data != null && ("ok" in _data) && _data.ok)
                F.Rollout.CachedDeliver = _data;
        } catch (e) {}
    };
});
