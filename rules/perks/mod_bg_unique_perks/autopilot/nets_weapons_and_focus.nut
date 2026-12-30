// Throwing nets, bag weapon swaps, hybrid ranged-melee switching, engage suppression, and target focus multipliers.
local A = ::BGP.Autopilot;
local F = A.Frontline;

foreach (_k, _v in {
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

            local factor = this.netValueFactor(_actor, foe);
            if (factor <= 0.0) continue;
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
            // Gen 62/64: High-value anti-Dodge / Nomad Desert Devil / Executioner / Swordmaster / Chosen / Adrenaline shutdown + Distracted 100%-hit net!
            local fSkills = foe.getSkills();
            local fCls = foe.ClassName;
            if (fSkills.hasSkill("perk.dodge") || fCls == "desert_devil" || fCls == "executioner"
                || fCls == "swordmaster" || fCls == "orc_berserker" || fCls == "rf_knight_anointed"
                || fCls == "barbarian_champion" || fCls == "barbarian_chosen")
                sc += 22.0;
            if (fSkills.hasSkill("effects.adrenaline") || fCls == "barbarian_champion" || fCls == "barbarian_chosen")
                sc += 16.0;
            if (_actor.getSkills().hasSkill("effects.distracted"))
                sc += 16.0;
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
            sc *= factor;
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
        // The equipped-net override does not grant permission to open the bag.
        if (!::Autopilot.conf("nets"))
            return null;
        // Already holding an equipped throwing net (handled by findBestNetTarget).
        if (_actor.getSkills().hasSkill("actives.throw_net"))
            return null;
        if (_actor.getCurrentProperties().IsStunned)
            return null;
        local items = _actor.getItems();
        local curOff = items.getItemAtSlot(::Const.ItemSlot.Offhand);
        local stowShield = false;
        if (curOff != null)
        {
            local emptyAmmo = false;
            try { emptyAmmo = curOff.isItemType(::Const.Items.ItemType.Ammo) && curOff.getAmmo() == 0; } catch (e) {}
            if (!emptyAmmo)
            {
                if (!("canScreenWithNet" in this) || !curOff.isItemType(::Const.Items.ItemType.Shield))
                    return null;
                stowShield = true;
            }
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
            // The regular shield recovery behavior waits until the last bag net is spent.
            if (stowShield && bestNet != null) return null;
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
        local swapList = [];
        if (needUnequipMain) swapList.push(curMain);
        if (curOff != null) swapList.push(curOff);
        swapList.push(bestNet);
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
            // The preview is detached, so perks that edit the equipped offhand
            // skill in their own onAfterUpdate have not seen this object.
            if (_actor.getSkills().hasSkill("perk.rf_angler") && probe.getMaxRange() < 3)
                probe.m.MaxRange = 3;
            local training = _actor.getSkills().getSkillByID("perk.rf_offhand_training");
            if (training != null && !training.m.IsSpent && bestNet.getStaminaModifier() > training.m.StaminaModifierThreshold)
                probe.m.ActionPointCost = 0;
            throwAP = probe.getActionPointCost();
            throwFat = probe.getFatigueCost();
            maxRng = probe.getMaxRange();
        } catch (e) { probe = null; }

        if (stowShield && (needUnequipMain || probe == null)) return null;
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
            local factor = this.netValueFactor(_actor, foe);
            if (factor <= 0.0) continue;
            local elite = this.enemyEliteScore(foe, _info);
            if (stowShield && !this.canScreenWithNet(_actor, foe)) continue;
            if (foe.getHitpoints() <= 28 && elite < 1.2 && !stowShield) continue;
            local unengaged = (ft.getZoneOfControlCountOtherThan(foe.getAlliedFactions()) == 0);
            local nearChief = (chiefTile != null && ft.getDistanceTo(chiefTile) <= 2);
            local inMyFace = (d == 1 && (this.isRangedRole(_actor) || isCaster));
            local mdef = foe.getCurrentProperties().getMeleeDefense();
            local isGoblin = foe.getFlags().has("goblin");
            local isChampion = foe.getSkills().hasSkill("racial.champion");
            local isChargerOrApexBoss = foe.getSkills().hasSkill("effects.berserker_rage") || foe.getSkills().hasSkill("actives.charge")
                || foe.getSkills().hasSkill("effects.adrenaline")
                || foe.ClassName == "orc_berserker" || foe.ClassName == "orc_warlord"
                || foe.ClassName == "desert_devil" || foe.ClassName == "executioner"
                || foe.ClassName == "barbarian_champion" || foe.ClassName == "barbarian_chosen"
                || foe.ClassName == "knight" || foe.ClassName == "rf_knight_anointed"
                || foe.getFlags().has("FH_Boss") || foe.getSkills().hasSkill("actives.orc_ironscar_slam")
                || foe.getSkills().hasSkill("actives.orc_scar_pounce") || foe.getSkills().hasSkill("actives.fh_ancestor_chop")
                || foe.getSkills().hasSkill("actives.orc_reaver_hook_slash");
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
            if (!isHighThreat && !stowShield)
                continue;
            if (isCaster && !nearChief && d > 1)
                continue;

            local sc = 20.0 + elite * 24.0 + (nearChief ? 28.0 : 0.0) + (inMyFace ? 22.0 : 0.0)
                + (isApexThreat ? 18.0 : 0.0) + (unengaged ? 10.0 : 0.0) + (foe.getHitpointsPct() >= 0.50 ? 8.0 : 0.0)
                + (_actor.getSkills().hasSkill("effects.distracted") ? 16.0 : 0.0);
            sc *= factor;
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
        // Gen 91 Step 2: An unengaged armed Crossbowman/Archer with usable ammo must NEVER fall through into vanilla ai_engage_melee.
        if (this.isRangedRole(_actor) && _actor.isArmedWithRangedWeapon() && this.hasAnyRangedAmmoLeft(_actor)
            && _actor.getTile() != null
            && _actor.getTile().getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) == 0)
            return true;
        // Never walk away and cancel an active Shieldwall or Spearwall raised this turn.
        if (_actor.getSkills().hasSkill("effects.shieldwall") || _actor.getSkills().hasSkill("effects.spearwall"))
            return true;
        // After executing a cohesive R1-R2 formation step, uphill-bait stand-off, or opening high-ground move,
        // do not let vanilla EngageMelee spend leftover AP walking back off the hill or scattering!
        local fl = _agent != null ? _agent.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline) : null;
        local curRound = ::Time.getRound();
        local decision = this.shouldActorHold(_actor, _agent);
        local holdingHGMe = ("HoldingHighGroundDef" in decision.Info) && decision.Info.HoldingHighGroundDef;
        if (fl != null && (("CohesiveMovedRound" in fl.m) && fl.m.CohesiveMovedRound == curRound
            || ("UphillBaitRound" in fl.m) && fl.m.UphillBaitRound == curRound
            || ("OpeningMovedRound" in fl.m) && fl.m.OpeningMovedRound == curRound
            || ("FlatRetreatDoneRound" in fl.m) && fl.m.FlatRetreatDoneRound == curRound
            || ("PolearmMovedRound" in fl.m) && fl.m.PolearmMovedRound == curRound
            || ((curRound <= 2 || holdingHGMe) && ("TerrainMovedRound" in fl.m) && fl.m.TerrainMovedRound == curRound)))
            return true;
        // After a Bannerman pre-rally approach step, never let EngageMelee spend remaining AP before ai_rally blows the horn!
        if (fl != null && ("RallySteppedRound" in fl.m) && fl.m.RallySteppedRound == curRound)
        {
            local rSkM = _actor.getSkills().getSkillByID("actives.rally_the_troops");
            if (rSkM != null && !rSkM.isHidden() && rSkM.isUsable() && rSkM.isAffordable())
                return true;
        }
        if (decision.Hold)
            return true;
        // Gen 86.2: Never let a caster/Mentor scout Fog of War using a 2-tile Staff via vanilla EngageMelee.
        if (this.isCasterRole(_actor) && decision.Info.Enemies.len() == 0
            && (decision.Info.FogDiscovered > 0 || decision.Info.HasUndiscovered))
            return true;
        // Suppress EngageMelee across the entire squad while R1 flat-ground retreat kite is active so no brother charges forward.
        if (curRound == 1 && this.isFlatRetreatKiteR1Active(decision.Info))
            return true;
        // Gen 43 + Gen 91 Step 2: During Round 1 Phase 1 ranged-bait wait, suppress vanilla EngageMelee sprints so unshielded melee wait
        // and non-anti-lag shieldbearers take a controlled ~2-tile step, while calibrated anti-lag main shield tanks may seize forward L1 hills.
        if (curRound == 1 && !this.isRangedRole(_actor) && !this.isCasterRole(_actor)
            && ::Tactical.TurnSequenceBar.canEntityWait(_actor)
            && !this.isShieldAntiLagR1(_actor, decision.Info)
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
        local curRound = ::Time.getRound();
        local fl = _agent != null ? _agent.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline) : null;
        local holdingHG = ("HoldingHighGroundDef" in decision.Info) && decision.Info.HoldingHighGroundDef;
        if (_targetTile.ID != myTile.ID)
        {
            // Gen 86.2 + Gen 91 Step 2: Never let vanilla EngageRanged undo a same-turn kite/opening/high-ground/safe-approach step.
            if (fl != null && (("KitedRound" in fl.m) && fl.m.KitedRound == curRound
                || ("OpeningMovedRound" in fl.m) && fl.m.OpeningMovedRound == curRound
                || ("FlatRetreatDoneRound" in fl.m) && fl.m.FlatRetreatDoneRound == curRound
                || ("SafeApproachRound" in fl.m) && fl.m.SafeApproachRound == curRound
                || ((curRound <= 2 || holdingHG) && ("TerrainMovedRound" in fl.m) && fl.m.TerrainMovedRound == curRound)))
                return true;
            local oPlan = decision.Info.OpeningPlan;
            if (curRound <= 2 && oPlan != null && oPlan.Mode != "NONE"
                && decision.Info.EngagedBrothers == 0 && !decision.Info.StallBroken
                && !decision.Info.LightMeleeVolleyRush && decision.Info.EnemyMiasmaPriests == 0)
            {
                if (oPlan.Mode == "FALLBACK_REAR" || (myTile.Level > oPlan.SquadBaseLvl + 0.25 && _targetTile.Level < myTile.Level))
                    return true;
            }
        }
        // Gen 86.2: Close the `Enemies.len() == 0 -> return false` fog loophole!
        // Vanilla `ai_engage_ranged` reads `agent.getKnownOpponents()` without visibility filtering; Mentor MUST NEVER march into fog for pale_weaken,
        // and ranged units must NEVER break HoldLine / High-Ground defense to chase invisible fog memories.
        if (decision.Info.Enemies.len() == 0)
        {
            if (_targetTile.ID == myTile.ID)
                return false;
            if (this.isCasterRole(_actor))
                return true;
            if (decision.Hold || holdingHG)
                return true;
            return false;
        }
        // Never allow Mentor (caster) to undo a same-turn kite, walk forward without enough AP to cast, or step closer into melee/sniper danger for pale_weaken!
        if (this.isCasterRole(_actor))
        {
            local liveCnt = 0;
            foreach (e in decision.Info.Enemies)
                if (e.getMoraleState() != ::Const.MoraleState.Fleeing) ++liveCnt;
            local totalKnownLive = liveCnt + decision.Info.FogDiscovered;
            local isEndgame = !decision.Info.HasUndiscovered && (
                (totalKnownLive <= 3 && (curRound >= 5 || decision.Info.EngagedBrothers > 0 || this.battleState().MeleeJoined || decision.Info.StallBroken))
                || (totalKnownLive <= 5 && curRound >= 11)
                || (totalKnownLive <= 6 && curRound >= 17)
            );
            if (_targetTile.ID != myTile.ID)
            {
                if (fl != null && fl.m.KitedRound == curRound)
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
            // Gen 86.1/86.2: Never walk Mentor closer to enemies while the squad holds formation or defends high ground!
            if (_targetTile.ID != myTile.ID && (decision.Hold || holdingHG) && newMelee < curMelee)
                return true;
            // In endgame cleanup (<= 3 total known enemies with zero undiscovered fog, healthy Mentor staying >= 3 tiles away),
            // allow Mentor to walk into pale_weaken range (3-4 tiles) to finish armored/shielded holdouts!
            local endgameCleanup = (isEndgame && !lowHpMentor && newMelee >= 3);
            // Gen 86.2: Before genuine endgame cleanup, NEVER let Mentor step abreast of or ahead of our human melee frontline!
            if (!endgameCleanup && _targetTile.ID != myTile.ID && newMelee < curMelee && nearestThreatTile != null)
            {
                local frontMeleeDist = 99;
                foreach (broM in decision.Info.Brothers)
                {
                    if (broM.getID() == _actor.getID() || this.isCasterRole(broM) || this.isRangedRole(broM))
                        continue;
                    local dBro = broM.getTile().getDistanceTo(nearestThreatTile);
                    if (dBro < frontMeleeDist)
                        frontMeleeDist = dBro;
                }
                if (frontMeleeDist < 99 && newMelee <= frontMeleeDist)
                    return true;
            }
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
                || ("TerrainMovedRound" in flR.m) && flR.m.TerrainMovedRound == curRoundR
                || ("SafeApproachRound" in flR.m) && flR.m.SafeApproachRound == curRoundR))
                return true;
            if (_targetTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0)
                return true;
            local oPlanR = decision.Info.OpeningPlan;
            if (curRoundR <= 2 && oPlanR != null && oPlanR.Mode != "NONE"
                && myTile.Level > oPlanR.SquadBaseLvl + 0.25 && _targetTile.Level < myTile.Level)
                return true;
            local hasShotHere = this.hasRangedShotAvailable(_actor, decision.Info.Enemies);
            // Measure actual single-turn path AP to _targetTile (never inflate multi-turn distant goals via raw dist * 2).
            local turnMoveAP = ::Math.min(_actor.getActionPoints(), myTile.getDistanceTo(_targetTile) * 2);
            try {
                local navR = ::Tactical.getNavigator();
                local navStR = this.navSettings(_actor, navR);
                local availFatR = _actor.getFlags().has("undead") ? 999 : ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
                if (navR.findPath(myTile, _targetTile, navStR, 0))
                {
                    local cR = navR.getCostForPath(_actor, navStR, _actor.getActionPoints(), availFatR);
                    if (cR != null && cR.ActionPointsRequired > 0)
                        turnMoveAP = cR.ActionPointsRequired;
                }
            } catch (eNR) {}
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
                    if (_actor.getActionPoints() - turnMoveAP < relSk.getActionPointCost())
                        return true;
                }
            }
            if (hasShotHere && !myTile.IsBadTerrain)
            {
                // Allow stepping off a distant rear hill or advancing toward safe Row-2 behind engaged allies
                // when melee is already joined and `_targetTile` closes distance to engaged frontliners!
                local advancingTowardRow2 = false;
                if (decision.Info.EngagedBrothers >= 1 && _targetTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) == 0)
                {
                    local curEngD = 99;
                    local dstEngD = 99;
                    foreach (broE in decision.Info.Brothers)
                    {
                        if (broE.getID() == _actor.getID() || this.isRangedRole(broE) || this.isCasterRole(broE)) continue;
                        local btE = broE.getTile();
                        if (btE.getZoneOfControlCountOtherThan(broE.getAlliedFactions()) > 0)
                        {
                            local dcE = myTile.getDistanceTo(btE);
                            local ddE = _targetTile.getDistanceTo(btE);
                            if (dcE < curEngD) curEngD = dcE;
                            if (ddE < dstEngD) dstEngD = ddE;
                        }
                    }
                    if (curEngD >= 2 && dstEngD < curEngD && (dstEngD == 1 || curEngD >= 3))
                        advancingTowardRow2 = true;
                }
                if (!advancingTowardRow2 && myTile.Level >= 1 && _targetTile.Level < myTile.Level)
                    return true;
                // Gen 53: Preserve firing AP on ALL firm ground (including Level == 0 plains!), preventing Bow/Crossbow units
                // from burning their entire turn walking sideways with Engage.Ranged when a valid target is already in range!
                local cheapAP = this.findCheapestUsableRangedAP(_actor, decision.Info);
                if (cheapAP != null)
                {
                    // Gen 61: Quick Shot bowmen preserve 8 AP (4+4); Loaded Crossbows preserve shoot+reload (3+4 = 7 AP) on level/downhill ground
                    // UNLESS descending/advancing toward engaged Row-2 where keeping cheapAP (3 AP same-turn shot) unlocks leaving a rear hill!
                    local isQuickShotBow = _actor.getSkills().hasSkill("actives.quick_shot") && cheapAP == 4;
                    local relBolt = _actor.getSkills().getSkillByID("actives.reload_bolt");
                    local isLoadedXbow = !isUnloadedR && relBolt != null && this.hasAnyRangedAmmoLeft(_actor);
                    local xbowShotPlusReload = isLoadedXbow ? (cheapAP + 4) : cheapAP;
                    local reqShotAP = cheapAP;
                    if (isQuickShotBow && !advancingTowardRow2 && _actor.getActionPoints() >= 8 && _targetTile.Level <= myTile.Level)
                        reqShotAP = 8;
                    else if (isLoadedXbow && !advancingTowardRow2 && _actor.getActionPoints() >= xbowShotPlusReload && _targetTile.Level <= myTile.Level)
                        reqShotAP = xbowShotPlusReload;
                    if (_actor.getActionPoints() - turnMoveAP < reqShotAP)
                        return true;
                }
            }
            if (!hasShotHere && decision.Info.Enemies.len() > 0)
            {
                local allUnreachR = true;
                foreach (foeR in decision.Info.Enemies)
                {
                    if ((foeR.getMoraleState() != ::Const.MoraleState.Fleeing && !::Tactical.Entities.isEnemyRetreating())
                        || !this.isUnreachableFleeingTarget(_actor, foeR, decision.Info))
                    {
                        allUnreachR = false;
                        break;
                    }
                }
                if (allUnreachR)
                    return true;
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

    // Kinematic escape-border intercept check for fleeing or globally retreating enemies:
    // returns true when `_foe` is free of ZoC/CC, cannot be reached this turn, and will reach
    // its nearest open map border tile and despawn before `_actor` can intercept it.
    function isUnreachableFleeingTarget( _actor, _foe, _info = null )
    {
        if (_actor == null || _foe == null || ::MSU.isNull(_actor) || ::MSU.isNull(_foe))
            return false;
        if (!_actor.isAlive() || !_actor.isPlacedOnMap() || !_foe.isAlive() || _foe.isDying() || !_foe.isPlacedOnMap())
            return false;
        local isFleeing = _foe.getMoraleState() == ::Const.MoraleState.Fleeing;
        local isGlobalRetreat = ::Tactical.Entities.isEnemyRetreating();
        if (!isFleeing && !isGlobalRetreat)
            return false;
        if (_foe.getCurrentProperties().IsStunned || _foe.getCurrentProperties().IsRooted)
            return false;
        if (::Time.getRound() >= 12)
            return false;
        local myTile = _actor.getTile();
        local ft = _foe.getTile();
        if (myTile == null || ft == null)
            return false;
        if (ft.getZoneOfControlCountOtherThan(_foe.getAlliedFactions()) > 0)
            return false;

        local myDist = myTile.getDistanceTo(ft);
        local myStepAP = 2;
        try { myStepAP = ::Math.max(2, _actor.getActionPointCosts()[myTile.Type]); } catch (e) {}
        local availFatF = _actor.getFlags().has("undead") ? 999 : ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
        local curTurnSteps = ::Math.min((_actor.getActionPoints() / myStepAP).tointeger(), (availFatF / 4).tointeger());
        local effReach = this.isRangedRole(_actor) ? 6 : ::Math.max(1, _actor.getIdealRange());
        if (myDist <= curTurnSteps + effReach || myDist <= 4)
            return false;

        local mapSz = ::Tactical.getMapSize();
        local mapW = mapSz.X;
        local mapH = mapSz.Y;
        local foeID = _foe.getID();
        local bestBorder = null;
        local dFoeEdge = 999;
        for (local bx = 0; bx < mapW; ++bx)
        {
            foreach (by in [0, mapH - 1])
            {
                local bt = ::Tactical.getTileSquare(bx, by);
                if (bt == null) continue;
                if (!bt.IsEmpty && (!bt.IsOccupiedByActor || bt.getEntity().getID() != foeID)) continue;
                local d = ft.getDistanceTo(bt);
                if (d < dFoeEdge) { dFoeEdge = d; bestBorder = bt; }
            }
        }
        for (local by = 1; by < mapH - 1; ++by)
        {
            foreach (bx in [0, mapW - 1])
            {
                local bt = ::Tactical.getTileSquare(bx, by);
                if (bt == null) continue;
                if (!bt.IsEmpty && (!bt.IsOccupiedByActor || bt.getEntity().getID() != foeID)) continue;
                local d = ft.getDistanceTo(bt);
                if (d < dFoeEdge) { dFoeEdge = d; bestBorder = bt; }
            }
        }
        if (bestBorder == null)
            return false;

        foreach (bro in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
        {
            if (bro == null || ::MSU.isNull(bro) || !bro.isAlive() || bro.isDying() || !bro.isPlacedOnMap()) continue;
            if (bro.getCurrentProperties().IsStunned || bro.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
            local btA = bro.getTile();
            if (btA != null && (btA.getDistanceTo(bestBorder) <= dFoeEdge + 1 || btA.getDistanceTo(ft) <= 2))
                return false;
        }

        local foeStepAP = 2;
        try { foeStepAP = ::Math.max(2, _foe.getActionPointCosts()[ft.Type]); } catch (e) {}
        local vMe = ::Math.max(1, (_actor.getActionPointsMax() / myStepAP).tointeger());
        local vFoe = ::Math.max(2, (_foe.getActionPointsMax() / foeStepAP).tointeger());
        local foeEscapeTurns = (dFoeEdge <= 0) ? 1 : (((dFoeEdge + vFoe - 1) / vFoe).tointeger());
        local dMeEdge = myTile.getDistanceTo(bestBorder);
        local meInterceptDist = ::Math.max(0, dMeEdge - effReach);
        local meInterceptTurns = (meInterceptDist <= 0) ? 0 : (((meInterceptDist + vMe - 1) / vMe).tointeger());
        local myInitF = 0;
        local foeInitF = 0;
        try { myInitF = _actor.getInitiative(); foeInitF = _foe.getInitiative(); } catch (eIF) {}
        local freePre = (_foe.isTurnDone() && myInitF > foeInitF) ? 1 : 0;

        if (dFoeEdge + 1 < dMeEdge
            && (meInterceptTurns > foeEscapeTurns || (vMe <= vFoe && myDist > curTurnSteps + freePre * vMe + effReach)))
            return true;
        return false;
    },

    // True once the same foe has been spared for its Riposte in an earlier round of an unbroken streak.
    RiposteStall = {},
    function isRiposteStalling( _target )
    {
        local id = _target.getID(), round = ::Time.getRound();
        if (!(id in this.RiposteStall) || round < this.RiposteStall[id].Last || round > this.RiposteStall[id].Last + 1)
            this.RiposteStall[id] <- { First = round, Last = round };
        this.RiposteStall[id].Last = round;
        return round > this.RiposteStall[id].First;
    },

    // Evaluate enemy Riposte counterattack risk for a melee skill strike from `_fromTile` against `_target`.
    // Mirrors Rust `riposte_counter_risk_rs` (pure expected-value trade; no rigid hit-chance hard floor).
    function evaluateRiposteAttackSafety( _actor, _target, _skill, _fromTile = null )
    {
        local pass = { Allow = true, Triggered = false, Mult = 1.0 };
        if (_actor == null || _target == null || _skill == null || _skill.isRanged())
            return pass;
        try { if (_skill.isIgnoringRiposte()) return pass; } catch (eIR) {}
        local sid = "";
        try { sid = _skill.getID(); } catch (eS) { sid = ""; }
        if (sid == "actives.split_shield" || sid == "actives.rf_hook_shield"
            || sid == "actives.knock_back" || sid == "actives.repel" || sid == "actives.hook"
            || sid == "actives.throw_net" || sid == "actives.throw_dirt" || sid == "actives.rf_pocket_sand_skill"
            || sid == "actives.line_breaker" || sid == "actives.rf_line_breaker" || sid == "actives.rf_line_breaker_onslaught")
            return pass;
        local tSkills = _target.getSkills();
        if (!tSkills.hasSkill("effects.riposte") || !_target.hasZoneOfControl())
            return pass;
        local origT = _fromTile != null ? _fromTile : _actor.getTile();
        local tgtT = _target.getTile();
        if (origT == null || tgtT == null || origT.getDistanceTo(tgtT) != 1)
            return pass;

        local ed = this.computeSkillExpectedDamage(_actor, _skill, _target, origT);
        local hc = ed.Hit;
        local pHit = hc * 0.01;
        local pMiss = 1.0 - pHit;
        local tHP = _target.getHitpoints().tofloat();
        local isSafeKill = (ed.OnHitRawHP >= tHP * 0.95 && hc >= 52) || (tHP <= 12.0 && hc >= 42);
        local killB = (ed.OnHitRawHP >= tHP) ? 38.0 : ((ed.OnHitRawHP >= tHP * 0.60) ? 14.0 : 0.0);
        local ccB = (sid == "actives.knock_out" || sid == "actives.disarm" || sid == "actives.cudgel" || sid == "actives.strike_down")
            ? 22.0 : ((sid == "actives.bash" || sid == "actives.rf_pummel" || sid == "actives.rf_shield_bash") ? 10.0 : 0.0);
        local vulnB = !::BGP.hasShield(_target) ? 6.0 : 2.5;
        local evGain = pHit * (ed.OnHitRawHP * 1.65 + ed.OnHitArm * 0.38 + killB + ccB + vulnB);

        local ripHit = 55;
        local ripEHP = 30.0;
        local ripEArm = 18.0;
        local eSk = this.cheapestMeleeSkill(_target, true);
        if (eSk != null)
        {
            try {
                ripHit = eSk.getHitchance(_actor);
                if (!tSkills.hasSkill("perk.mastery.sword"))
                    ripHit -= 10;
                ripHit = ::Math.max(5, ::Math.min(95, ripHit));
                local eExp = eSk.getExpectedDamage(_actor);
                ripEHP = (eExp.HitpointDamage + eExp.DirectDamage).tofloat();
                ripEArm = ("ArmorDamage" in eExp) ? eExp.ArmorDamage.tofloat() : 18.0;
            } catch (eRE) {}
        }
        else
        {
            try {
                local eMSk = _target.getCurrentProperties().getMeleeSkill();
                local myMDef = _actor.getCurrentProperties().getMeleeDefense();
                ripHit = ::Math.max(5, ::Math.min(95, eMSk - (tSkills.hasSkill("perk.mastery.sword") ? 0 : 10) - myMDef));
            } catch (eRE2) {}
        }
        local ripF = ripHit * 0.01;
        local myHP = _actor.getHitpoints().tofloat();
        local myHpPct = _actor.getHitpointsPct();
        local counterOneShot = (ripEHP >= myHP * 0.85) || (myHP <= 22.0 && ripEHP >= myHP * 0.60);
        local counterDangerous = counterOneShot || (ripEHP >= myHP * 0.40) || (myHpPct <= 0.45);
        local dangerMult = counterOneShot ? 1.85 : (counterDangerous ? 1.35 : 1.0);
        local hpUrg = ::Math.minf(2.5, ::Math.maxf(1.0, 100.0 / ::Math.maxf(25.0, myHP)));
        local myBodyArmR = 120;
        try { myBodyArmR = _actor.getArmor(::Const.BodyPart.Body); } catch (eBAR) {}
        local armUrg = (!::BGP.hasShield(_actor) && myBodyArmR <= 110) ? 0.60 : 0.40;
        local evLoss = pMiss * ripF * (ripEHP * 1.55 * hpUrg + ripEArm * armUrg) * dangerMult;

        if (!isSafeKill && ((counterOneShot && pMiss * ripF >= 0.18 && evLoss > evGain) || (evLoss > evGain * 1.05)))
        {
            // Yield to a Riposte for one round only: a foe who keeps it up every round would otherwise hold several brothers idle while he strikes freely.
            if (!counterOneShot && this.isRiposteStalling(_target))
                return { Allow = true, Triggered = true, Mult = 0.35 };
            return { Allow = false, Triggered = true, Mult = 0.0 };
        }

        local mult = ::Math.maxf(0.28, 1.0 - (evLoss / ::Math.maxf(12.0, evGain + evLoss)) * (counterDangerous ? 0.90 : 0.65));
        return { Allow = true, Triggered = true, Mult = mult };
    },

    // Returns true when an engaged melee brother has at least one in-range Riposting target blocked as unsafe,
    // ZERO safely attackable melee targets in range, and no immediate safe Riposte-breaking utility skill usable.
    function allInRangeMeleeBlockedByRiposte( _actor, _info )
    {
        if (_actor == null || _info == null || _info.Enemies == null || _info.Enemies.len() == 0)
            return false;
        if (this.isRangedRole(_actor) || this.isCasterRole(_actor))
            return false;
        local myTile = _actor.getTile();
        if (myTile == null || myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) == 0)
            return false;
        local priSk = this.cheapestMeleeSkill(_actor, true);
        if (priSk == null || (_actor.isDisarmed() && priSk.m.IsWeaponSkill))
            return false;
        local minR = priSk.getMinRange();
        local maxR = priSk.getMaxRange();
        local anyBlocked = false;
        local anySafe = false;
        local ripFoes = [];
        foreach (foe in _info.Enemies)
        {
            if (foe == null || ::MSU.isNull(foe) || !foe.isAlive() || foe.isDying()) continue;
            local ft = foe.getTile();
            if (ft == null) continue;
            local d = myTile.getDistanceTo(ft);
            if (d < minR || d > maxR || ::Math.abs(myTile.Level - ft.Level) > 1) continue;
            local safe = this.evaluateRiposteAttackSafety(_actor, foe, priSk, myTile);
            if (!safe.Allow)
            {
                anyBlocked = true;
                ripFoes.push(foe);
            }
            else
            {
                anySafe = true;
            }
        }
        if (!anyBlocked || anySafe)
            return false;
        // Allow safe Riposte-breaking utilities (Hook Shield, Split Shield, Throw Net, Pocket Sand, Throw Dirt) to act first!
        local sks = _actor.getSkills();
        foreach (bid in ["actives.rf_hook_shield", "actives.split_shield", "actives.throw_net", "actives.rf_pocket_sand_skill", "actives.throw_dirt"])
        {
            local bsk = sks.getSkillByID(bid);
            if (bsk == null || bsk.isHidden() || !bsk.isUsable() || !bsk.isAffordable()) continue;
            foreach (rf in ripFoes)
            {
                try {
                    if (bsk.isUsableOn(rf.getTile(), myTile))
                        return false;
                } catch (eBU) {}
            }
        }
        return true;
    },

    // Focus-fire, lethal execution, weapon-matched ranged targeting, backline-breach peel, and riposte/shieldwall avoidance.
    function scoreFocusTarget( _score, _actor, _target, _skill )
    {
        if (_score <= 0.0 || _actor == null || _target == null)
            return _score;
        if (::MSU.isNull(_actor) || ::MSU.isNull(_target) || _target.isAlliedWith(_actor))
            return _score;
        local isEngageQuery = (_skill == null);
        if (_skill == null)
            _skill = this.isRangedRole(_actor) ? this.primaryRolloutSkill(_actor) : this.cheapestMeleeSkill(_actor, true);
        if (_skill == null || !_skill.isAttack())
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
        local hit = 65;
        local expectedHP = 0.0, killChance=0.0;
        local inSkillRangeNow = !isEngageQuery;
        if (isEngageQuery && _actor.getTile() != null && _target.getTile() != null)
        {
            local qDist = _actor.getTile().getDistanceTo(_target.getTile());
            local qMaxR = ::Math.max(1, _skill.getMaxRange() + (_skill.isRanged() ? ::Math.max(0, _actor.getTile().Level - _target.getTile().Level) : 0));
            inSkillRangeNow = (qDist <= qMaxR);
        }
        if (inSkillRangeNow)
        {
            // Use the same head/body, mount and resistance forecast as the
            // local rollout. PKill already contains the chance to hit.
            local outcome=this.computeSkillExpectedDamage(_actor,_skill,_target);
            hit=outcome.Hit;
            expectedHP=outcome.OnHitRawHP;
            killChance=outcome.PKill;
        }

        local hp = _target.getHitpoints();
        local hpPct = _target.getHitpointsPct();
        local tMorale = _target.getMoraleState();
        local fleeing = (tMorale == ::Const.MoraleState.Fleeing);
        local breaking = (tMorale == ::Const.MoraleState.Breaking);
        local bodyArmor = _target.getArmor(::Const.BodyPart.Body);
        local headArmor = _target.getArmor(::Const.BodyPart.Head);
        local isLethal = !fleeing && inSkillRangeNow && killChance>=0.38 && killChance>=hit*0.006;
        if (!fleeing && !_target.isTurnDone() && !_target.getCurrentProperties().IsStunned && inSkillRangeNow)
        {
            local hostile=_target.getSkills();
            if (hit>=40 && (hostile.hasSkill("actives.orc_scar_bone_shard") || hostile.hasSkill("actives.pale_bat_tide")
                || hostile.hasSkill("actives.pale_dark_swarm") || hostile.hasSkill("actives.pale_crusader_redemption")))
                mult*=1.20;
            if (killChance>=0.62 && hit>=65) mult*=1.12;
            else if (hostile.hasSkill("effects.pale_guard_shield") && _skill.getActionPointCost()>=5) mult*=0.72;
        }

        // Movement-target pursuit guard (`ai_engage_melee` calls queryTargetValue with `_skill == null`):
        // never abandon live enemies to chase a fleeing enemy, and return 0.0 for unreachable map-edge flee/retreat chases!
        if (isEngageQuery)
        {
            if (fleeing)
            {
                local pubEng = this.updateAndGetPublicHostiles(_actor, null);
                local anyActiveEng = pubEng.HasUndiscovered || pubEng.FogDiscovered > 0;
                if (!anyActiveEng)
                {
                    foreach (feE in pubEng.Enemies)
                    {
                        if (feE.getMoraleState() != ::Const.MoraleState.Fleeing)
                        {
                            anyActiveEng = true;
                            break;
                        }
                    }
                }
                if (anyActiveEng)
                {
                    if (_actor.getTile() != null && _target.getTile() != null
                        && _actor.getTile().getDistanceTo(_target.getTile()) > (this.isRangedRole(_actor) ? 6 : 1))
                        return 0.0;
                    return _score * 0.02;
                }
                if (this.isUnreachableFleeingTarget(_actor, _target, null))
                    return 0.0;
            }
            else if (::Tactical.Entities.isEnemyRetreating() && this.isUnreachableFleeingTarget(_actor, _target, null))
            {
                return 0.0;
            }
        }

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
                    if (isLethal && hit >= 55)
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
                                if (fe.isHiddenToPlayer() || !fe.getTile().IsVisibleForPlayer) continue;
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

        // Compensate vanilla TargetPriorityFleeingMult when finishing a ZoC-pinned fleeing roadblock enemy
        // with no non-fleeing enemy currently within weapon reach, preventing 0-attack detour wander.
        if (fleeing && !isEngageQuery && !_skill.isRanged()
            && _actor.getTile() != null && _target.getTile() != null
            && _target.getTile().getZoneOfControlCountOtherThan(_target.getAlliedFactions()) > 0)
        {
            local myTFl = _actor.getTile();
            local maxRFl = ::Math.max(1, _skill.getMaxRange());
            local hasActiveInReach = false;
            local pubFl = this.updateAndGetPublicHostiles(_actor, null);
            foreach (feFl in pubFl.Enemies)
            {
                if (feFl.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                local ftFl = feFl.getTile();
                if (myTFl.getDistanceTo(ftFl) <= maxRFl && ::Math.abs(myTFl.Level - ftFl.Level) <= 1)
                {
                    hasActiveInReach = true;
                    break;
                }
            }
            if (!hasActiveInReach)
                mult *= 2.2;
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
            local pubFlee = this.updateAndGetPublicHostiles(_actor, null);
            local anyActiveLeft = pubFlee.HasUndiscovered || pubFlee.FogDiscovered > 0;
            if (!anyActiveLeft)
            {
                foreach (fe in pubFlee.Enemies)
                {
                    if (fe.getMoraleState() != ::Const.MoraleState.Fleeing)
                    {
                        anyActiveLeft = true;
                        break;
                    }
                }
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
                    local obsMapSq = this.battleState().ObsEnemies;
                    foreach (fi, list in ::Tactical.Entities.getAllInstances()) {
                        if (fi == ::Const.Faction.Player || fi == ::Const.Faction.PlayerAnimals) continue;
                        foreach (e in list) {
                            if (e != null && !::MSU.isNull(e) && e.isAlive() && !e.isDying() && e.isPlacedOnMap()
                                && (e.ClassName == "knight" || e.ClassName == "rf_knight_anointed")
                                && ((!e.isHiddenToPlayer() && e.getTile().IsVisibleForPlayer) || (e.getID() in obsMapSq))) {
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
                mult *= (_skill.isRanged() ? 1.58 : 1.28) + rBoost;
                if (_skill.isRanged() && _actor.getSkills().hasSkill("effects.rf_take_aim"))
                    mult *= 1.18;
            }
            else if (tProf.IsCommandSupport)
                mult *= 1.48;
            else if (tProf.Has2HMelee || tProf.MeleeThreat >= 1.35 || tProf.HasNet || tProf.HasTacticalPot)
            {
                local threatMult = tProf.HasShield ? 1.18 : 1.30;
                if (tProf.OffenseScore >= fieldAvg.AvgOff * 1.22)
                    threatMult += ::Math.minf(0.18, (tProf.OffenseScore / fieldAvg.AvgOff - 1.15) * 0.28);
                if (_skill.isRanged() && !tProf.HasShield && (tProf.Has2HMelee || tProf.MaxMeleeReach >= 2))
                    threatMult *= 1.38;
                mult *= threatMult;
            }
            else if (_target.getFlags().has("undead") && !_target.getFlags().has("skeleton") && !isLethal
                && !tSkills.hasSkill("racial.champion") && tProf.OffenseScore < fieldAvg.AvgOff * 0.78)
            {
                // Deprioritize low-threat fodder undead when higher-threat undead / Necromancers exist on the field.
                mult *= 0.80;
            }

            // Gen 64 Ancient15 Seam Breach + Nomad20 Devil/Exec Lock + Barbarian16 Anti-Adrenaline Focus:
            // Focus in-strike-range Row-1 unshielded Skeleton Honor Guards (`MaxMeleeReach == 1`) without splitting damage onto Row-2 Pikes!
            local inStrikeNow = _actor.getTile().getDistanceTo(_target.getTile()) <= ::Math.max(1, _skill.getMaxRange());
            if (_target.getFlags().has("skeleton") && !isPriestOrNecro)
            {
                if (inStrikeNow && !tProf.HasShield && tProf.MaxMeleeReach == 1)
                {
                    mult *= 1.20;
                }
                else if (_skill.isRanged() && bodyArmor >= 110 && tProf.HasShield && _skill.getID() != "actives.throw_axe")
                {
                    mult *= 0.65;
                }
            }
            if (_target.ClassName == "desert_devil" || _target.ClassName == "executioner")
            {
                local tgtZoc = _target.getTile().getZoneOfControlCountOtherThan(_target.getAlliedFactions());
                if (_target.getCurrentProperties().IsRooted || tSkills.hasSkill("effects.dazed")
                    || tSkills.hasSkill("effects.staggered") || tgtZoc >= 2)
                {
                    mult *= 1.24;
                }
            }
            if (inStrikeNow)
            {
                if (tSkills.hasSkill("effects.adrenaline") && hpPct <= 0.65)
                    mult *= 1.18;
                else if ((_target.ClassName == "barbarian_champion" || _target.ClassName == "barbarian_chosen")
                    && !tProf.HasShield && stLive.CanActThisRound && hpPct <= 0.75)
                    mult *= 1.12;
            }
            local hasMentorF = false;
            foreach (broF in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
            {
                if (!::MSU.isNull(broF) && broF.isAlive() && broF.isPlacedOnMap() && this.isCasterRole(broF)) { hasMentorF = true; break; }
            }
            if (inStrikeNow && hasMentorF && this.FeatureSwitches.EliteVolleyFocus)
            {
                if (tSkills.hasSkill("actives.fire_handgonne"))
                    mult *= 1.24;
                else if (tSkills.hasSkill("actives.throw_daze_bomb") || tSkills.hasSkill("actives.throw_fire_bomb"))
                    mult *= 1.18;
                if (hpPct <= 0.55 && !tSkills.hasSkill("effects.shieldwall") && this.foeOffenseThreat(_target) >= 1.15)
                    mult *= 1.22;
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
            else if (_target.isArmedWithShield() && bodyArmor >= 110)
            {
                local totArmR = bodyArmor + headArmor;
                local anyUnshOrHvtInRange = false;
                if (totArmR >= 240)
                {
                    local pubHost = this.updateAndGetPublicHostiles(_actor, null).Enemies;
                    foreach (oe in pubHost)
                    {
                        if (oe == null || ::MSU.isNull(oe) || !oe.isAlive() || oe.isDying() || oe.getID() == _target.getID()) continue;
                        if (oe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                        if (oe.isArmedWithShield() && !oe.isArmedWithRangedWeapon() && oe.getHitpoints() > 35) continue;
                        local otR = oe.getTile();
                        if (otR == null) continue;
                        local odR = myT.getDistanceTo(otR);
                        if (odR >= _skill.getMinRange() && odR <= _skill.getMaxRange() + ::Math.max(0, myT.Level - otR.Level)
                            && _skill.isUsableOn(otR, myT))
                        {
                            anyUnshOrHvtInRange = true;
                            break;
                        }
                    }
                }
                if (anyUnshOrHvtInRange && totArmR >= 240)
                    mult *= (totArmR >= 340 ? (tSkills.hasSkill("effects.shieldwall") ? 0.12 : 0.18) : 0.28);
                else
                    mult *= (bodyArmor >= 180 ? 0.52 : 0.66);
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
        if (!_skill.isRanged())
        {
            local ripSafe = this.evaluateRiposteAttackSafety(_actor, _target, _skill);
            if (!ripSafe.Allow)
                return 0.0;
            if (ripSafe.Triggered)
                mult *= ripSafe.Mult;
        }
        if (!_skill.isRanged() && !isLethal)
        {
            if (tSkills.hasSkill("effects.shieldwall") && _skill.getID() != "actives.split_shield" && hit < 60)
                mult *= 0.46;
            // Relative hit-chance targeting via engine getHitchance (already fuses our MSk - foe.MDef + real-time surround bonus + height):
            // low-hit brothers pivot away from turtle walls, while high-MSk/surrounding attackers smash right through!
            local sid = _skill.getID();
            local actorArmorShred = this.isArmorShredder(_actor);
            local isArmorBreaker = actorArmorShred
                || sid == "actives.split_shield" || sid == "actives.destroy_armor" || sid == "actives.crush_armor"
                || sid == "actives.hammer" || sid == "actives.batter" || sid == "actives.demolish_armor"
                || sid == "actives.smite" || sid == "actives.shatter" || sid == "actives.rf_pummel" || sid == "actives.strike_down";
            if (sid != "actives.split_shield" && sid != "actives.knock_out")
            {
                if (hit < 30)
                    mult *= 0.52;
                else if (hit < 45 && _target.isArmedWithShield() && !tSkills.hasSkill("effects.shieldwall"))
                    mult *= 0.68;
                else if (hit >= 70)
                    mult *= 1.15;
            }
            // Deprioritize ultra-heavy armored shield tanks for normal blades/spears, EXCEPT armor-shredding Hammers which LOVE cracking Knights/Footmen!
            if (isArmorBreaker && bodyArmor >= 130)
                mult *= (bodyArmor >= 210 ? 1.52 : 1.36);
            else if (bodyArmor >= 200 && _target.isArmedWithShield() && !isArmorBreaker)
                mult *= 0.72;
            // Armor-shredder Knight-surround discipline: prioritize active heavy-armor melee threats engaged with our squad
            // and never peel off across the map to chase enemy archers while heavy-armor elites are still fighting our line!
            if (actorArmorShred && !fleeing)
            {
                local tgtTotArm = bodyArmor + _target.getArmor(::Const.BodyPart.Head);
                local hasActiveHeavyMelee = false;
                local pubH = this.updateAndGetPublicHostiles(_actor, null);
                foreach (feH in pubH.Enemies)
                {
                    if (feH.getMoraleState() == ::Const.MoraleState.Fleeing || feH.isArmedWithRangedWeapon()) continue;
                    if (feH.getArmor(::Const.BodyPart.Body) + feH.getArmor(::Const.BodyPart.Head) >= 220)
                    {
                        hasActiveHeavyMelee = true;
                        break;
                    }
                }
                if (!_target.isArmedWithRangedWeapon() && tgtTotArm >= 220)
                {
                    local tZocH = _target.getTile().getZoneOfControlCountOtherThan(_target.getAlliedFactions());
                    mult *= (tZocH > 0 ? 1.65 : 1.38);
                }
                else if (isEngageQuery && hasActiveHeavyMelee && _target.isArmedWithRangedWeapon()
                    && _actor.getTile().getDistanceTo(_target.getTile()) > 2)
                {
                    mult *= 0.28;
                }
            }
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
            if (sid == "actives.puncture")
            {
                if (bodyArmor < 80)
                    mult *= 0.22;
                else if (this.FeatureSwitches.G82LivingTactics && !_actor.getFlags().has("undead")
                    && !fleeing && tMorale != ::Const.MoraleState.Ignore && !_target.getFlags().has("undead")
                    && bodyArmor >= 125 && _target.getHitpoints() >= 22
                    && (_actor.getFatigueMax() - _actor.getFatigue()) >= _skill.getFatigueCost() + 15
                    && expectedHP >= 16 && hit >= 48)
                {
                    local stab = _actor.getSkills().getSkillByID("actives.stab");
                    if (stab != null)
                    {
                        local normal = stab.getExpectedDamage(_target);
                        if (normal.HitpointDamage + normal.DirectDamage < 14)
                            mult *= 1.55;
                    }
                }
            }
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
                    else if (!isArmorBreaker && targetElite >= 1.8 && hp >= 100 && bodyArmor >= 75)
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
                if (!myTile.hasLineOfSightTo(ft, ::Math.max(1, vision) + ::Math.max(0, myTile.Level - ft.Level))) continue;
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
    }
}) F[_k] <- _v;
