// BGP_Frontline Phase A evaluation: Live Plan B atomic command materialization, safety verification, and follow-up dispatch.
local A = ::BGP.Autopilot;
local F = A.Frontline;

F.frontlineEvalPlanBAtomic <- function( _entity, F, agent, decision, info, myTile, inZoC, isShield, isRanged, isCaster, canWait, tacticalWait )
{
        // 0-PlanB. Gen 78 Live Plan B Coprocessor Executor (ZERO overhead when server offline or R0_gen75_default!).
        if (info.Enemies.len() > 0 && F.Rollout.ServerOnline && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local pbState = F.battleState();
            // Discard stale commands belonging to another round or actor
            if (pbState.PlanBAtomicCmd != null
                && (pbState.PlanBAtomicCmd.Round != ::Time.getRound() || pbState.PlanBAtomicCmd.ActorID != _entity.getID()))
            {
                if (pbState.PlanBAtomicCmd.Round != ::Time.getRound())
                    pbState.PlanBAtomicCmd = null;
            }
            // (A) One-shot Atomic Action Override from `/plan_b_decide` (strictly verifies Reforged 0.9.3 legality!
            //     Cleared & counted strictly in `onExecute`; decisive score 5600-5800 prevents BGP_Tactics outscoring!)
            if (pbState.PlanBAtomicCmd != null
                && pbState.PlanBAtomicCmd.ActorID == _entity.getID()
                && pbState.PlanBAtomicCmd.Round == ::Time.getRound())
            {
                local cmd = pbState.PlanBAtomicCmd;
                local ck = cmd.Kind;
                local sks = _entity.getSkills();
                local matched = false;
                local rejectReason = ck == "step_and_attack" ? "step_invalid_command" : "cmd_unexecutable";
                local hasExactSid = ("SkillID" in cmd) && cmd.SkillID != null && cmd.SkillID != "";
                local isBagCmd = hasExactSid && cmd.SkillID.len() > 4 && cmd.SkillID.slice(0, 4) == "bag:";
                this.m.LastPlanBCmd = cmd;
                local canSecondWindWait = (!_entity.isWaitActionSpent() && sks.hasSkill("perk.rf_second_wind")
                    && _entity.getActionPoints() < ::Math.min(4, _entity.getActionPointsMax()));
                if (ck == "wait" && (canWait || canSecondWindWait))
                {
                    this.m.IsPlanBAtomic = true;
                    this.m.Mode = "wait";
                    return 5600.0;
                }
                else if (ck.find("uc_") == 0 || (hasExactSid && cmd.SkillID.find("actives.uc_") == 0))
                {
                    local uc = F.resolvePlanBUC(_entity, cmd);
                    if (uc.Error == "")
                    {
                        this.m.IsPlanBAtomic = true;
                        this.m.Mode = uc.SelfCast ? "planb_recover" : "planb_skill_target";
                        this.m.Skill = uc.Skill;
                        this.m.TargetTile = uc.Tile;
                        return 5800.0;
                    }
                    rejectReason = uc.Error;
                }
                else if (ck == "pale_banshee_wail")
                {
                    local skill = sks.getSkillByID("actives.pale_banshee_wail");
                    if (skill != null && skill.isUsable() && skill.isAffordable())
                    {
                        this.m.IsPlanBAtomic = true;
                        this.m.Mode = "planb_skill_target";
                        this.m.Skill = skill;
                        this.m.TargetTile = myTile;
                        return 5800.0;
                    }
                }
                else if (ck == "recover" && this.m.MovedTileID == -1 && _entity.getActionPoints() >= _entity.getActionPointsMax())
                {
                    local rSk = sks.getSkillByID("actives.recover");
                    if (rSk != null && !rSk.isHidden() && rSk.isUsable() && rSk.isAffordable())
                    {
                        this.m.IsPlanBAtomic = true;
                        this.m.Mode = "planb_recover";
                        this.m.Skill = rSk;
                        return 5800.0;
                    }
                }
                else if (ck == "hold_pass" && (!inZoC || F.allInRangeMeleeBlockedByRiposte(_entity, info)
                    || (("FromFollowUp" in cmd) && cmd.FromFollowUp == true && _entity.getActionPoints() < 4)))
                {
                    this.m.IsPlanBAtomic = true;
                    this.m.Mode = "planb_hold_pass";
                    this.m.Skill = null;
                    return 5650.0;
                }
                else if (ck == "indomitable" || ck == "adrenaline" || ck == "shieldwall" || ck == "spearwall" || ck == "riposte" || ck == "take_aim")
                {
                    local sidSelf = ck == "take_aim" ? "actives.rf_take_aim" : ("actives." + ck);
                    local effSelf = ck == "take_aim" ? "effects.rf_take_aim" : ("effects." + ck);
                    local sSelf = sks.getSkillByID(sidSelf);
                    local allowSelf = (sSelf != null && !sSelf.isHidden() && sSelf.isUsable() && sSelf.isAffordable() && !sks.hasSkill(effSelf));
                    // Gen 87 Pillar 0B: Client-side geometric guard prevents blocked/screened backrow Spearwall overrides.
                    if (allowSelf && ck == "spearwall")
                    {
                        local spPot = F.evaluateSpearwallPotential(_entity, info);
                        local chargersNear = F.countLocalUnengagedChargers(_entity, info.Enemies, 3);
                        local hasThreat = (spPot != null && spPot.OpenFacingHexes >= 1
                            && (spPot.UnscreenedTotal >= 1 || chargersNear >= 1)
                            && (info.EngagedBrothers == 0 || spPot.UnscreenedDist2 >= 1 || chargersNear >= 1));
                        if (!hasThreat)
                        {
                            allowSelf = false;
                            rejectReason = "spearwall_no_threat";
                        }
                    }
                    // Client-side Riposte timing guard: skip manual 4-AP/25-Fat Riposte when En Garde grants it for free
                    // or when enemies will not melee-attack `_entity` before `_entity`'s next turn.
                    if (allowSelf && ck == "riposte")
                    {
                        local ripWinPB = F.evaluateRiposteThreatWindow(_entity, info);
                        if (!ripWinPB.Allow)
                        {
                            allowSelf = false;
                            rejectReason = "riposte_window:" + ripWinPB.Reason;
                        }
                    }
                    // Client-side AP & Fatigue guard on Take Aim (effect expires on turn end; Crossbows must stay AP/Fat-lossless w.r.t. same-turn Reload!).
                    if (allowSelf && ck == "take_aim")
                    {
                        local fireSk = sks.getSkillByID("actives.fire_handgonne");
                        if (fireSk == null) fireSk = sks.getSkillByID("actives.shoot_bolt");
                        local availFatTA = _entity.getFlags().has("undead") ? 999 : ::Math.max(0, _entity.getFatigueMax() - _entity.getFatigue());
                        if (fireSk == null || fireSk.isHidden() || !fireSk.isUsable()
                            || _entity.getActionPoints() < sSelf.getActionPointCost() + fireSk.getActionPointCost()
                            || availFatTA < sSelf.getFatigueCost() + fireSk.getFatigueCost())
                        {
                            allowSelf = false;
                            rejectReason = "take_aim_unaffordable";
                        }
                        else if (fireSk.getID() == "actives.shoot_bolt")
                        {
                            local rlSkTA = sks.getSkillByID("actives.reload_bolt");
                            if (rlSkTA != null && F.hasAnyRangedAmmoLeft(_entity)
                                && _entity.getActionPoints() >= fireSk.getActionPointCost() + 4
                                && availFatTA >= fireSk.getFatigueCost() + 15)
                            {
                                if (_entity.getActionPoints() < sSelf.getActionPointCost() + fireSk.getActionPointCost() + 4
                                    || availFatTA < sSelf.getFatigueCost() + fireSk.getFatigueCost() + 15)
                                {
                                    allowSelf = false;
                                    rejectReason = "take_aim_crossbow_reload";
                                }
                            }
                        }
                    }
                    if (allowSelf)
                    {
                        this.m.IsPlanBAtomic = true;
                        this.m.Mode = (ck == "adrenaline") ? "planb_recover" : ck;
                        this.m.Skill = sSelf;
                        return 5800.0;
                    }
                }
                else if (ck == "reload" || ck == "hold_steady" || ck == "break_free" || ck == "rally"
                    || ck == "sm_stance" || ck == "company_order" || ck == "tactical_buff"
                    || (ck == "mon_crusader" && (cmd.DestX == 9 || cmd.DestX == 10)))
                {
                    local candsSelf = [];
                    if (ck == "reload") candsSelf = ["actives.reload_bolt", "actives.reload_handgonne"];
                    else if (ck == "hold_steady") candsSelf = ["actives.rf_hold_steady"];
                    else if (ck == "break_free") candsSelf = ["actives.break_free"];
                    else if (ck == "rally") candsSelf = ["actives.rally_the_troops"];
                    else if (ck == "mon_crusader")
                    {
                        if (cmd.DestX == 9) candsSelf = ["actives.pale_crusader_flagellate"];
                        else candsSelf = ["actives.rf_ancestral_summons"];
                    }
                    else if (ck == "sm_stance")
                    {
                        if (cmd.DestX == 1) candsSelf = ["actives.rf_swordmaster_stance_half_swording"];
                        else if (cmd.DestX == 2) candsSelf = ["actives.rf_swordmaster_stance_reverse_grip"];
                        else if (cmd.DestX == 3) candsSelf = ["actives.rf_swordmaster_stance_meisterhau"];
                    }
                    else if (ck == "company_order")
                    {
                        if (cmd.DestX == 1) candsSelf = ["actives.rf_blitzkrieg"];
                        else if (cmd.DestX == 2) candsSelf = ["actives.rf_onslaught"];
                        else if (cmd.DestX == 3) candsSelf = ["actives.bgp_hunting_hour"];
                        else if (cmd.DestX == 4) candsSelf = ["actives.voice_of_davkul"];
                        else if (cmd.DestX == 5) candsSelf = ["actives.sb_miracle_skill"];
                    }
                    else if (ck == "tactical_buff")
                    {
                        if (cmd.DestX == 1) candsSelf = ["actives.rf_between_the_eyes"];
                        else if (cmd.DestX == 2) candsSelf = ["actives.rf_cheap_trick"];
                        else if (cmd.DestX == 3) candsSelf = ["actives.rf_sprint"];
                        else if (cmd.DestX == 4) candsSelf = ["actives.taunt"];
                        else if (cmd.DestX == 5) candsSelf = ["actives.release_falcon"];
                        else if (cmd.DestX == 6) candsSelf = ["actives.berserker_mushrooms", "actives.eat_mushrooms"];
                        else if (cmd.DestX == 7) candsSelf = ["actives.drink_antidote"];
                        else if (cmd.DestX == 8) candsSelf = ["actives.rf_adjust_dented_armor"];
                        else if (cmd.DestX == 9) candsSelf = ["actives.rf_bearded_blade"];
                        else if (cmd.DestX == 10) candsSelf = ["actives.rf_follow_up"];
                        else if (cmd.DestX == 11) candsSelf = ["actives.rf_bestial_vigor"];
                        else if (cmd.DestX == 12) candsSelf = ["actives.coat_poison"];
                        else if (cmd.DestX == 13) candsSelf = ["actives.coat_spider_poison"];
                    }
                    // Gen 88 Round 5.2: Strict SkillID execution — never substitute another self skill when SkillID is specified!
                    if (hasExactSid)
                        candsSelf = [cmd.SkillID];
                    foreach (csid in candsSelf)
                    {
                        local cSk = sks.getSkillByID(csid);
                        if (cSk == null || cSk.isHidden() || !cSk.isUsable() || !cSk.isAffordable())
                        {
                            rejectReason = "self_skill_unusable:" + csid;
                            continue;
                        }
                        if (csid == "actives.rf_ancestral_summons" && this.isMechTargeted(cSk))
                        {
                            local bestBarrowTile = null;
                            try {
                                local barrows = cSk.getBarrows();
                                if (barrows != null)
                                {
                                    foreach (barObj in barrows)
                                    {
                                        if (barObj == null || ::MSU.isNull(barObj) || barObj.isSpent()) continue;
                                        local bt = barObj.getTile();
                                        if (bt != null && cSk.isUsableOn(bt, myTile))
                                        {
                                            bestBarrowTile = bt;
                                            break;
                                        }
                                    }
                                }
                            } catch (eBar) {}
                            if (bestBarrowTile != null)
                            {
                                this.m.IsPlanBAtomic = true;
                                this.m.Mode = "planb_skill_target";
                                this.m.Skill = cSk;
                                this.m.TargetTile = bestBarrowTile;
                                return 5800.0;
                            }
                            rejectReason = "ancestral_summons_no_barrow";
                            continue;
                        }
                        if (csid == "actives.taunt" && this.isMechTargeted(cSk) && !cSk.isUsableOn(myTile, myTile))
                        {
                            local bestTauntTile = null;
                            if (cmd.TargetExtID >= 0)
                            {
                                foreach (feExact in info.Enemies)
                                {
                                    if (feExact != null && !::MSU.isNull(feExact) && feExact.isAlive() && feExact.isPlacedOnMap()
                                        && feExact.getID() == cmd.TargetExtID
                                        && cSk.isUsableOn(feExact.getTile(), myTile))
                                    {
                                        bestTauntTile = feExact.getTile();
                                        break;
                                    }
                                }
                                if (bestTauntTile == null)
                                    rejectReason = "taunt_target_unusable:" + cmd.TargetExtID;
                            }
                            else
                            {
                                foreach (feT in info.Enemies)
                                {
                                    if (feT != null && !::MSU.isNull(feT) && feT.isAlive() && feT.isPlacedOnMap()
                                        && feT.getMoraleState() != ::Const.MoraleState.Fleeing
                                        && cSk.isUsableOn(feT.getTile(), myTile))
                                    {
                                        bestTauntTile = feT.getTile();
                                        break;
                                    }
                                }
                            }
                            if (bestTauntTile != null)
                            {
                                this.m.IsPlanBAtomic = true;
                                this.m.Mode = "planb_skill_target";
                                this.m.Skill = cSk;
                                this.m.TargetTile = bestTauntTile;
                                return 5800.0;
                            }
                            continue;
                        }
                        if (!this.isMechTargeted(cSk) || cSk.isUsableOn(myTile, myTile))
                        {
                            this.m.IsPlanBAtomic = true;
                            this.m.Mode = "planb_recover";
                            this.m.Skill = cSk;
                            return 5800.0;
                        }
                        rejectReason = "self_skill_not_usable_on_self:" + csid;
                    }
                }
                else if (ck == "qh_swap" && cmd.DestX <= -2 && !isShield)
                {
                    local subM = cmd.DestX;
                    local itemsQH = _entity.getItems();
                    if (subM == -2)
                    {
                        local curOffQH = itemsQH.getItemAtSlot(::Const.ItemSlot.Offhand);
                        if (curOffQH != null && (curOffQH.getID() == "tool.throwing_net" || curOffQH.getID() == "tool.reinforced_throwing_net")
                            && F.emptyBagSlots(itemsQH) > 0 && itemsQH.isActionAffordable([curOffQH]))
                        {
                            this.m.IsPlanBAtomic = true;
                            this.m.Mode = "planb_stow_offhand";
                            this.m.WeaponToEquip = curOffQH;
                            return 5800.0;
                        }
                    }
                    else
                    {
                        local pickedBag = null;
                        local useHybridMode = false;
                        try {
                            foreach (bi in itemsQH.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                            {
                                if (bi == null) continue;
                                local bid = bi.getID();
                                if (subM == -3 && (bid.find("billhook") != null || bid.find("pike") != null || bid.find("pole") != null || bi.isWeaponType(::Const.Items.WeaponType.Polearm)))
                                {
                                    pickedBag = bi;
                                    break;
                                }
                                if (subM == -4 && (bid.find("dagger") != null || bid.find("rondel") != null || bid.find("qatal") != null || bi.isWeaponType(::Const.Items.WeaponType.Dagger)))
                                {
                                    pickedBag = bi;
                                    break;
                                }
                                if (subM == -5 && bi.isWeaponType(::Const.Items.WeaponType.Throwing) && F.hasUsableRangedAmmo(_entity, bi))
                                {
                                    pickedBag = bi;
                                    useHybridMode = true;
                                    break;
                                }
                                if (subM == -6 && (bid.find("handgonne") != null || bid.find("firelance") != null || bi.isWeaponType(::Const.Items.WeaponType.Firearm)))
                                {
                                    local okLd = false;
                                    try { okLd = bi.isLoaded(); } catch (eLd) {}
                                    if (okLd)
                                    {
                                        pickedBag = bi;
                                        useHybridMode = true;
                                        break;
                                    }
                                }
                            }
                        } catch (eQHB) {}
                        if (pickedBag != null)
                        {
                            local curMainQH = itemsQH.getItemAtSlot(::Const.ItemSlot.Mainhand);
                            local curOffQH2 = itemsQH.getItemAtSlot(::Const.ItemSlot.Offhand);
                            local needDropOffQH = (curOffQH2 != null && pickedBag.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                            local swapListQH = [];
                            if (curMainQH != null) swapListQH.push(curMainQH);
                            if (needDropOffQH) swapListQH.push(curOffQH2);
                            swapListQH.push(pickedBag);
                            if (itemsQH.isActionAffordable(swapListQH) && (curMainQH == null || !needDropOffQH || F.emptyBagSlots(itemsQH) > 0))
                            {
                                this.m.IsPlanBAtomic = true;
                                this.m.Mode = useHybridMode ? "hybrid_ranged_swap" : "switch_melee";
                                this.m.WeaponToEquip = pickedBag;
                                return 5800.0;
                            }
                        }
                    }
                }
                else if (ck == "step_and_attack" && cmd.DestX >= 0 && cmd.DestY >= 0 && cmd.TargetExtID >= 0)
                {
                    local destTileSA = null;
                    try {
                        local mszSA = ::Tactical.getMapSize();
                        if (cmd.DestX < mszSA.X && cmd.DestY < mszSA.Y)
                            destTileSA = ::Tactical.getTileSquare(cmd.DestX, cmd.DestY);
                    } catch (eDTSA) {}
                    local tgtActorSA = null;
                    foreach (candSA in info.Enemies)
                    {
                        if (candSA != null && !::MSU.isNull(candSA) && candSA.isAlive() && candSA.getID() == cmd.TargetExtID)
                        {
                            tgtActorSA = candSA;
                            break;
                        }
                    }
                    local priSA = null;
                    local saSkillDiag = "";
                    if (hasExactSid)
                    {
                        local exactSA = sks.getSkillByID(cmd.SkillID);
                        if (exactSA == null)
                            saSkillDiag = "step_attack_skill_unusable:" + cmd.SkillID + "[found=0,h=0,u=0,a=0]";
                        else
                        {
                            local saH = exactSA.isHidden() ? 1 : 0;
                            local saU = exactSA.isUsable() ? 1 : 0;
                            local saA = exactSA.isAffordable() ? 1 : 0;
                            if (saH == 0 && saU == 1 && saA == 1)
                                priSA = exactSA;
                            else
                                saSkillDiag = "step_attack_skill_unusable:" + cmd.SkillID + "[found=1,h=" + saH + ",u=" + saU + ",a=" + saA + "]";
                        }
                    }
                    else
                    {
                        priSA = F.primaryRolloutSkill(_entity);
                        if (priSA == null)
                            saSkillDiag = "step_attack_skill_unusable:primary[found=0,h=0,u=0,a=0]";
                        else
                        {
                            local saH2 = priSA.isHidden() ? 1 : 0;
                            local saU2 = priSA.isUsable() ? 1 : 0;
                            local saA2 = priSA.isAffordable() ? 1 : 0;
                            if (saH2 != 0 || saU2 == 0 || saA2 == 0)
                            {
                                saSkillDiag = "step_attack_skill_unusable:" + priSA.getID() + "[found=1,h=" + saH2 + ",u=" + saU2 + ",a=" + saA2 + "]";
                                priSA = null;
                            }
                        }
                    }
                    if (destTileSA == null) rejectReason = "step_destination_invalid";
                    else if (!destTileSA.IsDiscovered) rejectReason = "step_destination_undiscovered";
                    else if (tgtActorSA == null || !tgtActorSA.isPlacedOnMap()) rejectReason = "step_target_missing";
                    else if (priSA == null) rejectReason = (saSkillDiag != "" ? saSkillDiag : "step_attack_skill_unusable[found=0,h=0,u=0,a=0]");
                    else
                    {
                        local tTileSA = tgtActorSA.getTile();
                        if (destTileSA.ID == myTile.ID)
                        {
                            if (_entity.getActionPoints() < priSA.getActionPointCost()) rejectReason = "step_attack_ap";
                            else if (!priSA.isAffordable()) rejectReason = "step_attack_unaffordable";
                            else if (!priSA.isUsableOn(tTileSA, myTile)) rejectReason = "step_attack_target_illegal";
                            else
                            {
                                this.m.IsPlanBAtomic = true;
                                this.m.Mode = "planb_skill_target";
                                this.m.Skill = priSA;
                                this.m.TargetTile = tTileSA;
                                return 5800.0;
                            }
                        }
                        else
                        {
                            // Reforged `effects.rf_covered_by_ally` grants 1-hex `actives.rf_move_under_cover`, not free navigator walking out of ZoC.
                            local freeMoveSA = !inZoC || sks.hasSkill("racial.pale_ghost");
                            local hasActiveStanceSA = sks.hasSkill("effects.spearwall") || sks.hasSkill("effects.shieldwall") || sks.hasSkill("effects.riposte");
                            local allowSA = freeMoveSA && !hasActiveStanceSA && !_entity.getCurrentProperties().IsRooted && destTileSA.IsEmpty;
                            if (!freeMoveSA) rejectReason = "step_origin_zoc";
                            else if (hasActiveStanceSA) rejectReason = "step_active_stance";
                            else if (_entity.getCurrentProperties().IsRooted) rejectReason = "step_rooted";
                            else if (!destTileSA.IsEmpty) rejectReason = "step_destination_occupied";
                            // High-ground descent guard: never let non-lethal Plan B step_and_attack pull melee downhill off defended high ground!
                            if (allowSA && !isRanged && !isCaster && !inZoC
                                && ("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef
                                && destTileSA.Level <= info.SquadMinLvl
                                && tgtActorSA.getHitpoints() > 25 && tgtActorSA.getHitpointsPct() > 0.40)
                            {
                                allowSA = false;
                                rejectReason = "step_high_ground_guard";
                            }
                            // Ranged anti-overrun guard: allow stepping into safe Row 2 (dAnyM == 2) when EVERY <=2 melee foe
                            // is ZoC-pinned (dFreeM > 3), lacks Footwork/Line Breaker, and destTileSA is directly behind an engaged ally!
                            // At dmSA == 3, only count an unengaged (ezSA == 0) melee foe as a free-melee threat if it has Charge/
                            // Line Breaker/Reach >= 2 or can actually reach an empty passable neighbor of destTileSA within AP/Fatigue.
                            if (allowSA && isRanged && !isCaster && !inZoC)
                            {
                                local dAnyM = 99, dFreeM = 99;
                                local dm2Unsafe = false;
                                local navPinSA = null;
                                foreach (efSA in info.Enemies)
                                {
                                    if (efSA.getMoraleState() == ::Const.MoraleState.Fleeing || efSA.isArmedWithRangedWeapon()) continue;
                                    local eftSA = efSA.getTile();
                                    local dmSA = destTileSA.getDistanceTo(eftSA);
                                    if (dmSA < dAnyM) dAnyM = dmSA;
                                    local ezSA = eftSA.getZoneOfControlCountOtherThan(efSA.getAlliedFactions());
                                    if (ezSA == 0 && dmSA <= 2)
                                    {
                                        if (dmSA < dFreeM) dFreeM = dmSA;
                                    }
                                    else if (ezSA == 0 && dmSA == 3)
                                    {
                                        local efSkSA = efSA.getSkills();
                                        local dm3Threat = efSkSA.hasSkill("actives.charge")
                                            || efSkSA.hasSkill("actives.rf_swordmaster_charge")
                                            || efSkSA.hasSkill("actives.line_breaker")
                                            || efSkSA.hasSkill("actives.rf_line_breaker")
                                            || efSA.getIdealRange() >= 2;
                                        if (!dm3Threat)
                                        {
                                            local efApSA = 0;
                                            try {
                                                efApSA = efSA.isTurnDone() ? efSA.getActionPointsMax() : efSA.getActionPoints();
                                                if (!efSA.isTurnDone() && efSA.getCurrentProperties().IsRooted)
                                                    efApSA = 0;
                                            } catch (eEfAp) {
                                                try { efApSA = efSA.getActionPoints(); } catch (eEfAp2) {}
                                            }
                                            if (efApSA >= 2)
                                            {
                                                local efFatSA = 9999;
                                                try {
                                                    if (F.planBUsesFatigue(efSA.getCurrentProperties()))
                                                        efFatSA = ::Math.max(0, efSA.getFatigueMax() - efSA.getFatigue());
                                                } catch (eEfFat) {}
                                                for (local pdSA = 0; pdSA < 6; ++pdSA)
                                                {
                                                    if (!destTileSA.hasNextTile(pdSA)) continue;
                                                    local nbSA = destTileSA.getNextTile(pdSA);
                                                    if (!nbSA.IsEmpty || ::Math.abs(nbSA.Level - destTileSA.Level) > 1) continue;
                                                    if (nbSA.getDistanceTo(eftSA) > 2) continue;
                                                    try {
                                                        if (navPinSA == null) navPinSA = ::Tactical.getNavigator();
                                                        local navStEf = F.navSettings(efSA, navPinSA);
                                                        if (navPinSA.findPath(eftSA, nbSA, navStEf, 0))
                                                        {
                                                            local cEf = navPinSA.getCostForPath(efSA, navStEf, efApSA, efFatSA);
                                                            if (cEf != null && cEf.IsComplete && cEf.End != null && cEf.End.ID == nbSA.ID)
                                                            {
                                                                dm3Threat = true;
                                                                break;
                                                            }
                                                        }
                                                    } catch (ePinNav) {}
                                                }
                                            }
                                        }
                                        if (dm3Threat && dmSA < dFreeM) dFreeM = dmSA;
                                    }
                                    if (dmSA == 2)
                                    {
                                        local efSkSA = efSA.getSkills();
                                        if (ezSA == 0 || efSkSA.hasSkill("actives.footwork") || efSkSA.hasSkill("actives.line_breaker")
                                            || efSkSA.hasSkill("actives.rf_line_breaker") || efSkSA.hasSkill("actives.rf_swordmaster_push_through"))
                                            dm2Unsafe = true;
                                    }
                                }
                                local destAdjEngAllySA = false;
                                if (dAnyM == 2 && !dm2Unsafe && dFreeM > 3)
                                {
                                    for (local daSA = 0; daSA < 6; ++daSA)
                                    {
                                        if (!destTileSA.hasNextTile(daSA)) continue;
                                        local ntSA = destTileSA.getNextTile(daSA);
                                        if (!ntSA.IsOccupiedByActor) continue;
                                        local alSA = ntSA.getEntity();
                                        if (alSA != null && !::MSU.isNull(alSA) && alSA.isAlive() && alSA.getID() != _entity.getID()
                                            && alSA.isAlliedWith(_entity) && !F.isRangedRole(alSA) && !F.isCasterRole(alSA)
                                            && ntSA.getZoneOfControlCountOtherThan(alSA.getAlliedFactions()) > 0)
                                        {
                                            destAdjEngAllySA = true;
                                            break;
                                        }
                                    }
                                }
                                if (dAnyM <= 1 || dFreeM <= 3 || (dAnyM == 2 && (dm2Unsafe || !destAdjEngAllySA)))
                                {
                                    allowSA = false;
                                    rejectReason = dAnyM <= 2 ? "step_ranged_close_melee" : "step_ranged_free_melee";
                                }
                            }
                            // Round 7: Pre-verify post-move legality and path AP/Fat affordability BEFORE walking so
                            // `step_and_attack` never burns 5 AP moving onto a tile where the attack is illegal (e.g. ranged ZoC/LoS)!
                            if (allowSA)
                            {
                                if (priSA.isRanged() && destTileSA.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0)
                                {
                                    allowSA = false;
                                    rejectReason = "step_ranged_dest_zoc";
                                }
                                else if (!priSA.isUsableOn(tTileSA, destTileSA)
                                    || (priSA.isRanged() && !destTileSA.hasLineOfSightTo(tTileSA, _entity.getCurrentProperties().getVision() + ::Math.max(0, destTileSA.Level - tTileSA.Level))))
                                {
                                    allowSA = false;
                                    rejectReason = "step_dest_target_illegal";
                                }
                                else
                                {
                                    try {
                                        local navSA = ::Tactical.getNavigator();
                                        local navStSA = F.navSettings(_entity, navSA);
                                        if (!navSA.findPath(myTile, destTileSA, navStSA, 0))
                                        {
                                            allowSA = false;
                                            rejectReason = "step_path_not_found";
                                        }
                                        else
                                        {
                                            local curApSA = _entity.getActionPoints();
                                            local availFatSA = F.planBUsesFatigue(_entity.getCurrentProperties())
                                                ? ::Math.max(0, _entity.getFatigueMax() - _entity.getFatigue())
                                                : 9999;
                                            local cSA = navSA.getCostForPath(_entity, navStSA, curApSA, availFatSA);
                                            if (!cSA.IsComplete || cSA.End == null || cSA.End.ID != destTileSA.ID)
                                            {
                                                allowSA = false;
                                                rejectReason = "step_path_unaffordable";
                                            }
                                            else
                                            {
                                                local effSA = F.previewSkillCostsAfterMove(_entity, priSA, cSA);
                                                F.traceNavCost(_entity, cmd, cSA, priSA, effSA);
                                                if (curApSA - cSA.ActionPointsRequired < effSA.AP
                                                    || availFatSA - cSA.FatigueRequired < effSA.Fat)
                                                {
                                                    allowSA = false;
                                                    local shortAP = curApSA - cSA.ActionPointsRequired < effSA.AP;
                                                    local shortFat = availFatSA - cSA.FatigueRequired < effSA.Fat;
                                                    rejectReason = shortAP ? (shortFat ? "step_post_ap_and_fatigue" : "step_post_ap") : "step_post_fatigue";
                                                }
                                            }
                                        }
                                    } catch (eSAPre) {}
                                }
                            }
                            if (allowSA)
                            {
                                this.m.IsPlanBAtomic = true;
                                this.m.Mode = "planb_step_attack";
                                this.m.TargetTile = destTileSA;
                                this.m.ReapAimTile = tTileSA;
                                this.m.Skill = priSA;
                                return 5800.0;
                            }
                        }
                    }
                }
                else if (cmd.TargetExtID >= 0 && (ck == "throw_net" || ck == "net_pull" || ck == "disarm" || ck == "stun" || ck == "push" || ck == "hook" || ck == "shield_bash"
                    || ck == "split_shield" || ck == "pocket_sand" || ck == "puncture"
                    || ck == "decapitate" || ck == "aimed_shot" || ck == "attack_alt" || ck == "attack_primary" || ck == "arrow_knee"
                    || ck == "hook_shield" || ck == "line_breaker" || ck == "sm_tackle"
                    || ck == "pale_nether_step" || ck == "pale_horrific_wail" || ck == "pale_ghost_touch"
                    || ck == "pale_corpse_shot" || ck == "pale_soul_strike" || ck == "pale_soul_chain"
                    || ck == "rotation" || ck == "dynamic_duo_shuffle" || ck == "dynamic_duo_select"
                    || ck == "rf_sanguine_curse" || ck == "rf_wail" || ck == "schrat_small_root" || ck == "vampire_bite"
                    || ck == "bgp_feint" || ck == "cover_ally" || ck == "officer_cmd" || ck == "ally_rescue"
                    || (ck == "mon_crusader" && cmd.DestX >= 1 && cmd.DestX <= 8)
                    || ck == "mentor_curse" || ck == "mentor_weaken" || ck == "mentor_infuse" || ck == "mentor_possess" || ck == "mentor_reforge"))
                {
                    local tgtActor = null;
                    local isAllyCmd = (ck == "rotation" || ck == "dynamic_duo_shuffle" || ck == "dynamic_duo_select"
                        || ck == "bgp_feint" || ck == "cover_ally" || ck == "officer_cmd" || ck == "ally_rescue"
                        || (ck == "mon_crusader" && (cmd.DestX == 4 || cmd.DestX == 5 || cmd.DestX == 6 || cmd.DestX == 8))
                        || ck == "mentor_infuse" || ck == "mentor_possess" || ck == "mentor_reforge");
                    if (isAllyCmd)
                    {
                        // Search BOTH Faction.Player AND Faction.PlayerAnimals (Lich King, Bound Fallen Knight, Zombies, Skeletons!)
                        foreach (fId in [::Const.Faction.Player, ::Const.Faction.PlayerAnimals])
                        {
                            foreach (candA in ::Tactical.Entities.getInstancesOfFaction(fId))
                            {
                                if (candA != null && !::MSU.isNull(candA) && candA.isAlive() && candA.getID() == cmd.TargetExtID)
                                {
                                    tgtActor = candA;
                                    break;
                                }
                            }
                            if (tgtActor != null) break;
                        }
                    }
                    else
                    {
                        foreach (candA in info.Enemies)
                        {
                            if (candA != null && !::MSU.isNull(candA) && candA.isAlive() && candA.getID() == cmd.TargetExtID)
                            {
                                tgtActor = candA;
                                break;
                            }
                        }
                    }
                    if (tgtActor != null && tgtActor.isPlacedOnMap())
                    {
                        local tTile = tgtActor.getTile();
                        local useSk = null;
                        // Gen 88 Round 5.3: Strict exact-SkillID execution for equipped skills;
                        // explicit two-step `bag:*` protocol ONLY for matching bag:throw_net / bag:disarm!
                        if (isBagCmd)
                        {
                            if (ck == "throw_net" && cmd.SkillID == "bag:throw_net")
                            {
                                local eqNet = sks.getSkillByID("actives.throw_net");
                                if (eqNet != null && !eqNet.isHidden() && eqNet.isUsable() && eqNet.isAffordable() && eqNet.isUsableOn(tTile, myTile))
                                {
                                    useSk = eqNet;
                                }
                                else
                                {
                                    local maxNetR = sks.hasSkill("perk.rf_angler") ? 3 : 2;
                                    local dNet = myTile.getDistanceTo(tTile);
                                    local tPropsN = tgtActor.getCurrentProperties();
                                    if (dNet >= 1 && dNet <= maxNetR && ::Math.abs(myTile.Level - tTile.Level) <= 1
                                        && !tPropsN.IsRooted && !tPropsN.IsImmuneToRoot)
                                    {
                                        try {
                                            local itemsBN = _entity.getItems();
                                            local curMainBN = itemsBN.getItemAtSlot(::Const.ItemSlot.Mainhand);
                                            local curOffBN = itemsBN.getItemAtSlot(::Const.ItemSlot.Offhand);
                                            local needDropMainBN = (curMainBN != null && curMainBN.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                                            local bagCapOkBN = (!needDropMainBN || curOffBN == null || F.emptyBagSlots(itemsBN) > 0);
                                            local estNetAp = F.planBBagActionAP(sks);
                                            local hasFreeOffTrBN = false;
                                            try {
                                                local otBN = sks.getSkillByID("perk.rf_offhand_training");
                                                if (otBN != null && !otBN.m.IsSpent) hasFreeOffTrBN = true;
                                            } catch (eOTBN) {}
                                            local bestNetItem = null;
                                            local bestNetTotAp = 999;
                                            foreach (bi in itemsBN.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                                            {
                                                if (bagCapOkBN && bi != null && (bi.getID() == "tool.throwing_net" || bi.getID() == "tool.reinforced_throwing_net"))
                                                {
                                                    local biLightBN = false;
                                                    try { biLightBN = (bi.getStaminaModifier().tointeger() > -10); } catch (eLBN) {}
                                                    local effNetAp = (hasFreeOffTrBN && biLightBN && !needDropMainBN && curOffBN == null) ? 0 : estNetAp;
                                                    local swapListBN = [];
                                                    if (needDropMainBN) swapListBN.push(curMainBN);
                                                    if (curOffBN != null) swapListBN.push(curOffBN);
                                                    swapListBN.push(bi);
                                                    local totNetAp = itemsBN.getActionCost(swapListBN) + effNetAp;
                                                    if (itemsBN.isActionAffordable(swapListBN) && _entity.getActionPoints() >= totNetAp && totNetAp < bestNetTotAp)
                                                    {
                                                        bestNetTotAp = totNetAp;
                                                        bestNetItem = bi;
                                                    }
                                                }
                                            }
                                            if (bestNetItem != null)
                                            {
                                                this.m.IsPlanBAtomic = true;
                                                this.m.Mode = "unbag_net";
                                                this.m.WeaponToEquip = bestNetItem;
                                                this.m.PlanBBagStep2 = {
                                                    ActorID = _entity.getID(),
                                                    Round = cmd.Round,
                                                    Kind = ck,
                                                    BKey = "",
                                                    TargetExtID = cmd.TargetExtID,
                                                    DestX = cmd.DestX,
                                                    DestY = cmd.DestY,
                                                    Gap = cmd.Gap,
                                                    ReqID = ("ReqID" in cmd) ? cmd.ReqID : -1,
                                                    OrigSkillID = cmd.SkillID,
                                                    OrigCmd = cmd
                                                };
                                                return 5800.0;
                                            }
                                        } catch (eBN) {}
                                    }
                                    rejectReason = "bag_cmd_unusable:" + cmd.SkillID;
                                }
                            }
                            else if (ck == "disarm" && cmd.SkillID == "bag:disarm")
                            {
                                local eqDis = sks.getSkillByID("actives.disarm");
                                if (eqDis != null && !eqDis.isHidden() && eqDis.isUsable() && eqDis.isAffordable() && eqDis.isUsableOn(tTile, myTile))
                                {
                                    useSk = eqDis;
                                }
                                else
                                {
                                    local dDis = myTile.getDistanceTo(tTile);
                                    local tPropsD = tgtActor.getCurrentProperties();
                                    if (!_entity.isDisarmed() && !sks.hasSkill("effects.disarmed")
                                        && !tgtActor.isDisarmed() && !tPropsD.IsImmuneToDisarm
                                        && !tgtActor.getSkills().hasSkill("effects.disarmed")
                                        && tgtActor.getMainhandItem() != null
                                        && dDis >= 1 && dDis <= 3
                                        && ::Math.abs(myTile.Level - tTile.Level) <= 1
                                        && myTile.hasLineOfSightTo(tTile, _entity.getCurrentProperties().getVision()))
                                    {
                                        try {
                                            local itemsBW = _entity.getItems();
                                            local curMainBW = itemsBW.getItemAtSlot(::Const.ItemSlot.Mainhand);
                                            local curOffBW = itemsBW.getItemAtSlot(::Const.ItemSlot.Offhand);
                                            local estDisAp = F.planBBagActionAP(sks);
                                            foreach (bi in itemsBW.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                                            {
                                                if (bi != null && bi.getID().find("whip") != null)
                                                {
                                                    local needDropOffBW = (curOffBW != null && bi.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                                                    local swapListBW = [];
                                                    if (curMainBW != null) swapListBW.push(curMainBW);
                                                    if (needDropOffBW) swapListBW.push(curOffBW);
                                                    swapListBW.push(bi);
                                                    if (itemsBW.isActionAffordable(swapListBW)
                                                        && (curMainBW == null || !needDropOffBW || F.emptyBagSlots(itemsBW) > 0)
                                                        && _entity.getActionPoints() >= itemsBW.getActionCost(swapListBW) + estDisAp
                                                        && _entity.getFatigue() + F.planBWhipFatigue(_entity.getCurrentProperties(), sks, bi,
                                                            needDropOffBW ? null : curOffBW) <= _entity.getFatigueMax())
                                                    {
                                                        this.m.IsPlanBAtomic = true;
                                                        this.m.Mode = "switch_melee";
                                                        this.m.WeaponToEquip = bi;
                                                        this.m.PlanBBagStep2 = {
                                                            ActorID = _entity.getID(),
                                                            Round = cmd.Round,
                                                            Kind = ck,
                                                            BKey = "",
                                                            TargetExtID = cmd.TargetExtID,
                                                            DestX = cmd.DestX,
                                                            DestY = cmd.DestY,
                                                            Gap = cmd.Gap,
                                                            ReqID = ("ReqID" in cmd) ? cmd.ReqID : -1,
                                                            OrigSkillID = cmd.SkillID,
                                                            OrigCmd = cmd
                                                        };
                                                        return 5800.0;
                                                    }
                                                }
                                            }
                                        } catch (eBW) {}
                                    }
                                    rejectReason = "bag_cmd_unusable:" + cmd.SkillID;
                                }
                            }
                            else
                            {
                                rejectReason = "bag_cmd_mismatch:" + cmd.SkillID;
                            }
                        }
                        else if (hasExactSid)
                        {
                            local exactSk = sks.getSkillByID(cmd.SkillID);
                            if (ck == "pale_corpse_shot" && cmd.SkillID != "actives.pale_corpse_shot")
                            rejectReason = "corpse_shot_skill_mismatch";
                        else if (exactSk != null && !exactSk.isHidden() && exactSk.isUsable() && exactSk.isAffordable() && exactSk.isUsableOn(tTile, myTile))
                                useSk = exactSk;
                            else
                            {
                                local dDbgT = exactSk == null ? "null"
                                    : ("h=" + (exactSk.isHidden() ? 1 : 0) + ",u=" + (exactSk.isUsable() ? 1 : 0)
                                        + ",a=" + (exactSk.isAffordable() ? 1 : 0) + ",on=" + (exactSk.isUsableOn(tTile, myTile) ? 1 : 0));
                                rejectReason = "targeted_skill_unusable:" + cmd.SkillID + "[" + dDbgT + "]";
                            }
                        }
                        if (hasExactSid) {}
                        else if (ck == "throw_net") useSk = sks.getSkillByID("actives.throw_net");
                        else if (ck == "net_pull") useSk = sks.getSkillByID("actives.rf_net_pull");
                        else if (ck == "disarm") useSk = sks.getSkillByID("actives.disarm");
                        else if (ck == "stun")
                        {
                            useSk = sks.getSkillByID("actives.strike_down");
                            if (useSk == null || !useSk.isUsable()) useSk = sks.getSkillByID("actives.knock_out");
                            if (useSk == null || !useSk.isUsable()) useSk = sks.getSkillByID("actives.pale_heavy_stomp");
                        }
                        else if (ck == "shield_bash") useSk = sks.getSkillByID("actives.rf_shield_bash");
                        else if (ck == "split_shield") useSk = sks.getSkillByID("actives.split_shield");
                        else if (ck == "puncture") useSk = sks.getSkillByID("actives.puncture");
                        else if (ck == "pocket_sand")
                        {
                            useSk = sks.getSkillByID("actives.rf_pocket_sand_skill");
                            if (useSk == null || !useSk.isUsable()) useSk = sks.getSkillByID("actives.throw_dirt");
                        }
                        else if (ck == "hook") useSk = sks.getSkillByID("actives.hook");
                        else if (ck == "push")
                        {
                            foreach (psSid in ["actives.knock_back", "actives.repel", "actives.rf_pummel", "actives.rf_swordmaster_kick", "actives.rf_shield_bash"])
                            {
                                local psCand = sks.getSkillByID(psSid);
                                if (psCand != null && !psCand.isHidden() && psCand.isUsable() && psCand.isAffordable() && psCand.isUsableOn(tTile, myTile))
                                {
                                    useSk = psCand;
                                    break;
                                }
                            }
                        }
                        else if (ck == "decapitate") useSk = sks.getSkillByID("actives.decapitate");
                        else if (ck == "aimed_shot") useSk = sks.getSkillByID("actives.aimed_shot");
                        else if (ck == "arrow_knee") useSk = sks.getSkillByID("actives.rf_arrow_to_the_knee");
                        else if (ck == "hook_shield") useSk = sks.getSkillByID("actives.rf_hook_shield");
                        else if (ck == "line_breaker")
                        {
                            foreach (lbSid in ["actives.rf_line_breaker", "actives.line_breaker", "actives.rf_line_breaker_onslaught", "actives.rf_swordmaster_push_through"])
                            {
                                local lbCand = sks.getSkillByID(lbSid);
                                if (lbCand != null && !lbCand.isHidden() && lbCand.isUsable() && lbCand.isAffordable() && lbCand.isUsableOn(tTile, myTile))
                                {
                                    useSk = lbCand;
                                    break;
                                }
                            }
                        }
                        else if (ck == "sm_tackle") useSk = sks.getSkillByID("actives.rf_swordmaster_tackle");
                        else if (ck == "rotation")
                        {
                            foreach (rtSid in ["actives.rf_dynamic_duo_shuffle", "actives.rotation", "actives.barbarian_fury"])
                            {
                                local rtCand = sks.getSkillByID(rtSid);
                                if (rtCand != null && !rtCand.isHidden() && rtCand.isUsable() && rtCand.isAffordable() && rtCand.isUsableOn(tTile, myTile))
                                {
                                    useSk = rtCand;
                                    break;
                                }
                            }
                        }
                        else if (ck == "dynamic_duo_shuffle") useSk = sks.getSkillByID("actives.rf_dynamic_duo_shuffle");
                        else if (ck == "dynamic_duo_select") useSk = sks.getSkillByID("actives.rf_dynamic_duo_select_partner");
                        else if (ck == "rf_sanguine_curse") useSk = sks.getSkillByID("actives.rf_sanguine_curse");
                        else if (ck == "rf_wail") useSk = sks.getSkillByID("actives.rf_wail");
                        else if (ck == "schrat_small_root") useSk = sks.getSkillByID("actives.rf_schrat_small_root");
                        else if (ck == "vampire_bite") useSk = sks.getSkillByID("actives.rf_vampire_bite");
                        else if (ck == "bgp_feint") useSk = sks.getSkillByID("actives.bgp_feint");
                        else if (ck == "pale_corpse_shot") useSk = sks.getSkillByID("actives.pale_corpse_shot");
                        else if (ck == "pale_soul_strike") useSk = sks.getSkillByID("actives.pale_soul_strike");
                        else if (ck == "pale_soul_chain") useSk = sks.getSkillByID("actives.pale_soul_chain");
                        else if (ck == "cover_ally") useSk = sks.getSkillByID("actives.rf_cover_ally");
                        else if (ck == "officer_cmd")
                        {
                            local offSids = [];
                            if (cmd.DestX == 1) offSids = ["actives.rf_command"];
                            else if (cmd.DestX == 2) offSids = ["actives.rf_encourage"];
                            else if (cmd.DestX == 3) offSids = ["actives.bgp_discerning"];
                            else if (cmd.DestX == 4) offSids = ["actives.bgp_seal_vanguard"];
                            else if (cmd.DestX == 5) offSids = ["actives.bgp_seal_center"];
                            else if (cmd.DestX == 6) offSids = ["actives.bgp_seal_shadow"];
                            foreach (oSid in offSids)
                            {
                                local oCand = sks.getSkillByID(oSid);
                                if (oCand != null && !oCand.isHidden() && oCand.isUsable() && oCand.isAffordable() && oCand.isUsableOn(tTile, myTile))
                                {
                                    useSk = oCand;
                                    break;
                                }
                            }
                        }
                        else if (ck == "ally_rescue")
                        {
                            local resSids = [];
                            if (cmd.DestX == 1) resSids = (tgtActor.getID() == _entity.getID()) ? ["actives.break_free"] : ["actives.break_ally_free"];
                            else if (cmd.DestX == 2) resSids = ["actives.wake_ally"];
                            else if (cmd.DestX == 3) resSids = ["actives.bandage_ally", "actives.bandage"];
                            else if (cmd.DestX == 4) resSids = (tgtActor.getID() == _entity.getID()) ? ["actives.rf_adjust_dented_armor"] : ["actives.rf_adjust_dented_armor_ally"];
                            else if (cmd.DestX == 5) resSids = ["actives.sb_heal_skill"];
                            else if (cmd.DestX == 6) resSids = ["actives.pale_marrow_paste"];
                            foreach (rSid in resSids)
                            {
                                local rCand = sks.getSkillByID(rSid);
                                if (rCand != null && !rCand.isHidden() && rCand.isUsable() && rCand.isAffordable() && rCand.isUsableOn(tTile, myTile))
                                {
                                    useSk = rCand;
                                    break;
                                }
                            }
                        }
                        else if (ck == "mon_crusader")
                        {
                            local crSids = [];
                            if (cmd.DestX == 1) crSids = ["actives.pale_crusader_sanctify"];
                            else if (cmd.DestX == 2) crSids = ["actives.pale_crusader_holy_smite"];
                            else if (cmd.DestX == 3) crSids = ["actives.pale_crusader_indictment"];
                            else if (cmd.DestX == 4) crSids = ["actives.pale_crusader_redemption"];
                            else if (cmd.DestX == 5) crSids = ["actives.pale_crusader_blessing"];
                            else if (cmd.DestX == 6) crSids = ["actives.pale_crusader_inspiration"];
                            else if (cmd.DestX == 7) crSids = ["actives.pale_crusader_mercy"];
                            else if (cmd.DestX == 8) crSids = ["actives.sb_puri_skill", "actives.pale_crusader_cleanse_ally"];
                            foreach (clSid in crSids)
                            {
                                local clCand = sks.getSkillByID(clSid);
                                if (clCand != null && !clCand.isHidden() && clCand.isUsable() && clCand.isAffordable() && clCand.isUsableOn(tTile, myTile))
                                {
                                    useSk = clCand;
                                    break;
                                }
                            }
                        }
                        else if (ck == "mentor_curse") useSk = sks.getSkillByID("actives.bgp_necro_curse_of_ages");
                        else if (ck == "mentor_weaken") useSk = sks.getSkillByID("actives.pale_weaken");
                        else if (ck == "mentor_infuse") useSk = sks.getSkillByID("actives.bgp_necro_infusion");
                        else if (ck == "mentor_possess") useSk = sks.getSkillByID("actives.possess_undead");
                        else if (ck == "mentor_reforge") useSk = sks.getSkillByID("actives.bgp_necro_flesh_reforge");
                        else if (ck == "pale_nether_step" || ck == "pale_horrific_wail" || ck == "pale_ghost_touch")
                            useSk = sks.getSkillByID("actives." + ck);
                        else if (ck == "attack_alt")
                        {
                            // Strict secondary-attack execution (never silently fall back to primaryRolloutSkill!)
                            useSk = F.secondaryRolloutSkill(_entity);
                        }
                        else if (ck == "attack_primary") useSk = F.primaryRolloutSkill(_entity);

                        if (useSk != null && !useSk.isHidden() && useSk.isUsable() && useSk.isAffordable() && useSk.isUsableOn(tTile, myTile))
                        {
                            this.m.IsPlanBAtomic = true;
                            this.m.Mode = (ck == "rotation") ? "rotate_rescue" : "planb_skill_target";
                            this.m.Skill = useSk;
                            this.m.TargetTile = tTile;
                            return 5800.0;
                        }
                    }
                }
                else if (cmd.DestX >= 0 && cmd.DestY >= 0 && (ck == "footwork" || ck == "passing_step" || ck == "move_cover" || ck == "move_flank"
                    || ck == "move_engage" || ck == "move_retreat" || ck == "move_screen" || ck == "move_anti_charge" || ck == "move_occupy_corpse" || ck == "juggernaut_charge"
                    || ck == "aoe_swing" || ck == "aoe_split" || ck == "aoe_reap_thresh" || ck == "aoe_thresh" || ck == "pale_arrow_rain" || ck == "fire_handgonne" || ck == "bgp_devastating_sweep"
                    || ck == "throw_bomb" || ck == "unleash_pet"
                    || ck == "mentor_summon" || ck == "mentor_raise" || ck == "mentor_ce" || ck == "mentor_curse" || ck == "pale_soul_bind"))
                {
                    local destTile = null;
                    try {
                        local msz = ::Tactical.getMapSize();
                        if (cmd.DestX < msz.X && cmd.DestY < msz.Y)
                            destTile = ::Tactical.getTileSquare(cmd.DestX, cmd.DestY);
                    } catch (eDT) {}
                    if (destTile != null && destTile.IsDiscovered)
                    {
                        if (ck == "move_cover" || ck == "move_flank" || ck == "move_engage" || ck == "move_retreat" || ck == "move_screen" || ck == "move_anti_charge" || ck == "move_occupy_corpse")
                        {
                            local coveredZoCMv = inZoC && !sks.hasSkill("racial.pale_ghost") && sks.hasSkill("effects.rf_covered_by_ally");
                            local freeMove = !inZoC || coveredZoCMv || sks.hasSkill("racial.pale_ghost");
                            local hasActiveStanceMv = sks.hasSkill("effects.spearwall") || sks.hasSkill("effects.shieldwall") || sks.hasSkill("effects.riposte");
                            local origFire = (myTile != null && myTile.Properties != null && F.isFireTileEffect(myTile.Properties.Effect));
                            local inFireMv = origFire || (myTile != null && myTile.Properties != null && F.isMiasmaTileEffect(myTile.Properties.Effect));
                            local allowMv = freeMove && (!hasActiveStanceMv || inFireMv) && !_entity.getCurrentProperties().IsRooted && destTile.IsEmpty && destTile.ID != myTile.ID;
                            local mcSkMv = null;
                            if (allowMv && coveredZoCMv)
                            {
                                if (myTile.getDistanceTo(destTile) == 1)
                                    mcSkMv = sks.getSkillByID("actives.rf_move_under_cover");
                                if (mcSkMv == null || mcSkMv.isHidden() || !mcSkMv.isUsable() || !mcSkMv.isAffordable() || !mcSkMv.isUsableOn(destTile, myTile))
                                {
                                    allowMv = false;
                                    rejectReason = "move_covered_zoc_unusable";
                                }
                            }
                            // A completed escape route from a burning tile may override positioning preferences, never movement legality.
                            local fireVulnerable = origFire && !_entity.getCurrentProperties().IsImmuneToFire;
                            local safeFireExit = fireVulnerable && F.planBFireExit(_entity, myTile, destTile);
                            if (fireVulnerable && destTile.Properties != null && F.isFireTileEffect(destTile.Properties.Effect))
                            {
                                rejectReason = "move_destination_burning";
                                allowMv = false;
                            }
                            if (allowMv && !safeFireExit && !inZoC && !isRanged && !isCaster
                                && ("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef
                                && destTile.Level <= info.SquadMinLvl)
                            {
                                rejectReason = "move_high_ground_guard";
                                allowMv = false;
                            }
                            // Crossbow/Ranged anti-wander guard: when healthy and all melee foes are >=3 hexes (unpinned >3),
                            // refuse move_retreat / move_cover overrides that waste an in-range shot or starve Reload!
                            if (allowMv && !safeFireExit && isRanged && !isCaster && !inZoC && (ck == "move_retreat" || ck == "move_cover")
                                && _entity.getHitpointsPct() > 0.50 && destTile.Level <= myTile.Level)
                            {
                                local curAnyM = 99, curFreeM = 99;
                                local hasFastRusherNear = false;
                                foreach (efMv in info.Enemies)
                                {
                                    if (efMv.getMoraleState() == ::Const.MoraleState.Fleeing || efMv.isArmedWithRangedWeapon()) continue;
                                    local eftMv = efMv.getTile();
                                    local dmMv = myTile.getDistanceTo(eftMv);
                                    if (dmMv < curAnyM) curAnyM = dmMv;
                                    if (eftMv.getZoneOfControlCountOtherThan(efMv.getAlliedFactions()) == 0)
                                    {
                                        if (dmMv < curFreeM) curFreeM = dmMv;
                                        if (dmMv <= 4)
                                        {
                                            local efApMaxMv = 9;
                                            try { efApMaxMv = efMv.getActionPointsMax(); } catch (eApMv) {}
                                            if (efApMaxMv >= 10) hasFastRusherNear = true;
                                        }
                                    }
                                }
                                if (curAnyM >= 3 && curFreeM > 3 && !(ck == "move_retreat" && hasFastRusherNear))
                                {
                                    local hasShotCur = F.hasRangedShotAvailable(_entity, info.Enemies);
                                    local starvesRel = false;
                                    local rwMv = _entity.getMainhandItem();
                                    try {
                                        if (rwMv != null && !rwMv.isLoaded())
                                        {
                                            local rlMv = sks.getSkillByID("actives.reload_bolt");
                                            if (rlMv == null) rlMv = sks.getSkillByID("actives.reload_handgonne");
                                            if (rlMv != null && !rlMv.isHidden() && rlMv.isUsable() && rlMv.isAffordable())
                                            {
                                                if (_entity.getActionPoints() - myTile.getDistanceTo(destTile) * 2 < rlMv.getActionPointCost())
                                                    starvesRel = true;
                                            }
                                        }
                                    } catch (eRelMv) {}
                                    // Permit proactive Row-2 advance (`move_cover` stepping directly behind an engaged friendly melee
                                    // unit from a non-adjacent rear tile) so ranged units can shoot over allies' shoulders!
                                    local isRow2Adv = false;
                                    if (ck == "move_cover" && !starvesRel)
                                    {
                                        local curAdjEngMv = false, dstAdjEngMv = false;
                                        for (local dR2 = 0; dR2 < 6; ++dR2)
                                        {
                                            if (myTile.hasNextTile(dR2))
                                            {
                                                local ntM = myTile.getNextTile(dR2);
                                                if (ntM.IsOccupiedByActor)
                                                {
                                                    local alM = ntM.getEntity();
                                                    if (alM != null && !::MSU.isNull(alM) && alM.isAlive() && alM.getID() != _entity.getID()
                                                        && alM.isAlliedWith(_entity) && !F.isRangedRole(alM) && !F.isCasterRole(alM)
                                                        && ntM.getZoneOfControlCountOtherThan(alM.getAlliedFactions()) > 0)
                                                        curAdjEngMv = true;
                                                }
                                            }
                                            if (destTile.hasNextTile(dR2))
                                            {
                                                local ntD = destTile.getNextTile(dR2);
                                                if (ntD.IsOccupiedByActor)
                                                {
                                                    local alD = ntD.getEntity();
                                                    if (alD != null && !::MSU.isNull(alD) && alD.isAlive() && alD.getID() != _entity.getID()
                                                        && alD.isAlliedWith(_entity) && !F.isRangedRole(alD) && !F.isCasterRole(alD)
                                                        && ntD.getZoneOfControlCountOtherThan(alD.getAlliedFactions()) > 0)
                                                        dstAdjEngMv = true;
                                                }
                                            }
                                        }
                                        if (!curAdjEngMv && dstAdjEngMv)
                                            isRow2Adv = true;
                                    }
                                    if ((hasShotCur && !isRow2Adv) || starvesRel)
                                    {
                                        allowMv = false;
                                        rejectReason = "ranged_anti_wander_guard";
                                    }
                                }
                            }
                            // Strict enemy corpse-threat guard: only execute `move_occupy_corpse` when the tile holds
                            // a non-guard corpse pending self-resurrection or an alive enemy can raise/feast on it.
                            if (allowMv && ck == "move_occupy_corpse")
                            {
                                local cpMv = ::BGP.Necro.getCorpse(destTile);
                                local hasCorpseThreat = (cpMv != null && !::BGP.Necro.isGuardCorpse(cpMv) && ::BGP.Necro.isPendingResurrection(cpMv));
                                if (!hasCorpseThreat && cpMv != null && !::BGP.Necro.isGuardCorpse(cpMv))
                                {
                                    foreach (efCp in info.Enemies)
                                    {
                                        if (efCp == null || ::MSU.isNull(efCp) || !efCp.isAlive()) continue;
                                        local efSk = efCp.getSkills();
                                        if (efSk != null && (efSk.hasSkill("actives.raise_undead")
                                            || efSk.hasSkill("actives.bgp_necro_raise")
                                            || efSk.hasSkill("actives.gruesome_feast")))
                                        {
                                            hasCorpseThreat = true;
                                            break;
                                        }
                                    }
                                }
                                if (!hasCorpseThreat)
                                    allowMv = false;
                            }
                            if (allowMv)
                            {
                                if (coveredZoCMv && mcSkMv != null)
                                {
                                    this.m.IsPlanBAtomic = true;
                                    this.m.Mode = "planb_skill_target";
                                    this.m.Skill = mcSkMv;
                                    this.m.TargetTile = destTile;
                                    return 5800.0;
                                }
                                this.m.IsPlanBAtomic = true;
                                this.m.Mode = "planb_cover_pull";
                                this.m.TargetTile = destTile;
                                return 5600.0;
                            }
                        }
                        else if (ck == "bgp_devastating_sweep")
                        {
                            local dsSk = sks.getSkillByID("actives.bgp_devastating_sweep");
                            if (dsSk != null && !dsSk.isHidden() && dsSk.isUsable() && dsSk.isAffordable() && dsSk.isUsableOn(destTile, myTile))
                            {
                                this.m.IsPlanBAtomic = true;
                                this.m.Mode = "planb_skill_target";
                                this.m.Skill = dsSk;
                                this.m.TargetTile = destTile;
                                return 5800.0;
                            }
                        }
                        else if (ck == "aoe_swing" || ck == "aoe_split" || ck == "aoe_reap_thresh" || ck == "aoe_thresh" || ck == "pale_arrow_rain" || ck == "fire_handgonne")
                        {
                            local aoeCands = [];
                            if (ck == "aoe_swing") aoeCands = ["actives.swing", "actives.rf_cleaving_swing", "actives.shatter", "actives.sweep", "actives.rf_voulge_cleave", "actives.censer_castigate"];
                            else if (ck == "aoe_split") aoeCands = ["actives.split", "actives.rf_cleaving_split", "actives.split_axe", "actives.ignite_firelance"];
                            else if (ck == "aoe_reap_thresh") aoeCands = ["actives.reap"];
                            else if (ck == "aoe_thresh") aoeCands = ["actives.thresh", "actives.round_swing"];
                            else if (ck == "pale_arrow_rain") aoeCands = ["actives.pale_arrow_rain"];
                            else aoeCands = ["actives.fire_handgonne"];
                            // Gen 88 Round 5.2: Strict SkillID execution — never substitute another AoE skill!
                            if (hasExactSid)
                                aoeCands = [cmd.SkillID];
                            foreach (asid in aoeCands)
                            {
                                local ask = sks.getSkillByID(asid);
                                if (ask == null || ask.isHidden() || !ask.isUsable() || !ask.isAffordable())
                                {
                                    rejectReason = "aoe_skill_unusable:" + asid;
                                    continue;
                                }
                                local useAim = destTile;
                                if (!ask.isUsableOn(useAim, myTile) && (asid == "actives.thresh" || asid == "actives.round_swing") && ask.isUsableOn(myTile, myTile))
                                    useAim = myTile;
                                if (ask.isUsableOn(useAim, myTile))
                                {
                                    local aoeSafe = false;
                                    if (asid == "actives.pale_arrow_rain")
                                    {
                                        local arAllies = 0, arFoes = 0;
                                        local checkTiles = [useAim];
                                        for (local dAr = 0; dAr < 6; ++dAr)
                                            if (useAim.hasNextTile(dAr)) checkTiles.push(useAim.getNextTile(dAr));
                                        foreach (ctAr in checkTiles)
                                        {
                                            if (!ctAr.IsOccupiedByActor) continue;
                                            local entAr = ctAr.getEntity();
                                            if (entAr == null || ::MSU.isNull(entAr) || !entAr.isAlive()) continue;
                                            if (entAr.isAlliedWith(_entity)) ++arAllies;
                                            else ++arFoes;
                                        }
                                        aoeSafe = (arAllies == 0 && arFoes >= 1);
                                    }
                                    else
                                    {
                                        local chkA = F.evaluateAoEStrike(_entity, myTile, useAim, ask, null, 1);
                                        aoeSafe = (chkA.AlliesHit == 0 && chkA.ActiveEnemies >= 1);
                                    }
                                    if (aoeSafe)
                                    {
                                        this.m.IsPlanBAtomic = true;
                                        this.m.Mode = "planb_skill_target";
                                        this.m.Skill = ask;
                                        this.m.TargetTile = useAim;
                                        return 5800.0;
                                    }
                                    rejectReason = "aoe_ff_or_empty:" + asid;
                                }
                                else
                                {
                                    rejectReason = "aoe_target_unusable:" + asid;
                                }
                            }
                        }
                        else
                        {
                            local tileSk = null;
                            if (ck != "footwork" && isBagCmd)
                            {
                                if (ck == "throw_bomb")
                                {
                                    local bSubB = cmd.TargetExtID;
                                    local bKeyB = "";
                                    local bEqSids = [];
                                    if (bSubB == 0) { bKeyB = "fire_bomb"; bEqSids = ["actives.throw_fire_bomb", "actives.sling_fire_bomb", "actives.rf_sling_fire_bomb"]; }
                                    else if (bSubB == 1) { bKeyB = "daze_bomb"; bEqSids = ["actives.throw_daze_bomb", "actives.sling_daze_bomb", "actives.rf_sling_daze_bomb"]; }
                                    else if (bSubB == 2) { bKeyB = "smoke_bomb"; bEqSids = ["actives.throw_smoke_bomb", "actives.sling_smoke_bomb", "actives.rf_sling_smoke_bomb"]; }
                                    else if (bSubB == 3) { bKeyB = "acid_flask"; bEqSids = ["actives.throw_acid_flask", "actives.sling_acid_flask", "actives.rf_sling_acid_flask"]; }
                                    else if (bSubB == 4) { bKeyB = "holy_water"; bEqSids = ["actives.throw_holy_water", "actives.sling_holy_water", "actives.rf_sling_holy_water"]; }
                                    else if (bSubB == 5) { bKeyB = "grave_chill_bomb"; bEqSids = ["actives.rf_throw_grave_chill_bomb"]; }
                                    if (bKeyB != "" && cmd.SkillID == ("bag:" + bKeyB))
                                    {
                                        foreach (eqBSid in bEqSids)
                                        {
                                            local eqBC = sks.getSkillByID(eqBSid);
                                            if (eqBC != null && !eqBC.isHidden() && eqBC.isUsable() && eqBC.isAffordable() && eqBC.isUsableOn(destTile, myTile))
                                            {
                                                tileSk = eqBC;
                                                break;
                                            }
                                        }
                                        if (tileSk == null)
                                        {
                                            local dBm = myTile.getDistanceTo(destTile);
                                            local tgtOkBm = (dBm >= 1 && dBm <= 3 && myTile.hasLineOfSightTo(destTile, _entity.getCurrentProperties().getVision()));
                                            if (tgtOkBm && bSubB == 5)
                                                tgtOkBm = (destTile.Level <= myTile.Level && ::Math.abs(myTile.Level - destTile.Level) <= 3 && destTile.IsOccupiedByActor);
                                            else if (tgtOkBm && (bSubB == 3 || bSubB == 4))
                                                tgtOkBm = destTile.IsOccupiedByActor;
                                            else if (!tgtOkBm && bSubB == 2 && dBm == 0)
                                                tgtOkBm = true;
                                            if (tgtOkBm)
                                            {
                                                try {
                                                    local itemsBB = _entity.getItems();
                                                    local curMainBB = itemsBB.getItemAtSlot(::Const.ItemSlot.Mainhand);
                                                    local curOffBB = itemsBB.getItemAtSlot(::Const.ItemSlot.Offhand);
                                                    local needDropMainBB = (curMainBB != null && curMainBB.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                                                    local bagCapOkBB = (!needDropMainBB || curOffBB == null || F.emptyBagSlots(itemsBB) > 0);
                                                    local estBmAp = F.planBBagActionAP(sks);
                                                    local hasFreeOffTrBB = false;
                                                    try {
                                                        local otBB = sks.getSkillByID("perk.rf_offhand_training");
                                                        if (otBB != null && !otBB.m.IsSpent) hasFreeOffTrBB = true;
                                                    } catch (eOTBB) {}
                                                    local bestBmItem = null;
                                                    local bestBmTotAp = 999;
                                                    foreach (biBm in itemsBB.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                                                    {
                                                        if (bagCapOkBB && biBm != null && biBm.getID().find(bKeyB) != null)
                                                        {
                                                            local biLightBB = false;
                                                            try { biLightBB = (biBm.getStaminaModifier().tointeger() > -10); } catch (eLBB) {}
                                                            local effBmAp = (hasFreeOffTrBB && biLightBB && !needDropMainBB && curOffBB == null) ? 0 : estBmAp;
                                                            local swapListBB = [];
                                                            if (needDropMainBB) swapListBB.push(curMainBB);
                                                            if (curOffBB != null) swapListBB.push(curOffBB);
                                                            swapListBB.push(biBm);
                                                            local totBmAp = itemsBB.getActionCost(swapListBB) + effBmAp;
                                                            if (itemsBB.isActionAffordable(swapListBB) && _entity.getActionPoints() >= totBmAp && totBmAp < bestBmTotAp)
                                                            {
                                                                bestBmTotAp = totBmAp;
                                                                bestBmItem = biBm;
                                                            }
                                                        }
                                                    }
                                                    if (bestBmItem != null)
                                                    {
                                                        this.m.IsPlanBAtomic = true;
                                                        this.m.Mode = "unbag_net";
                                                        this.m.WeaponToEquip = bestBmItem;
                                                        this.m.PlanBBagStep2 = {
                                                            ActorID = _entity.getID(),
                                                            Round = cmd.Round,
                                                            Kind = ck,
                                                            BKey = bKeyB,
                                                            TargetExtID = cmd.TargetExtID,
                                                            DestX = cmd.DestX,
                                                            DestY = cmd.DestY,
                                                            Gap = cmd.Gap,
                                                            ReqID = ("ReqID" in cmd) ? cmd.ReqID : -1,
                                                            OrigSkillID = cmd.SkillID,
                                                            OrigCmd = cmd
                                                        };
                                                        return 5800.0;
                                                    }
                                                } catch (eBBm2) {}
                                            }
                                            rejectReason = "bag_cmd_unusable:" + cmd.SkillID;
                                        }
                                    }
                                    else
                                    {
                                        rejectReason = "bag_bomb_mismatch:" + cmd.SkillID;
                                    }
                                }
                                else
                                {
                                    rejectReason = "bag_cmd_mismatch:" + cmd.SkillID;
                                }
                            }
                            else if (ck != "footwork" && hasExactSid)
                            {
                                local exactTileSk = sks.getSkillByID(cmd.SkillID);
                                local sumFreeOk = true;
                                if (ck == "mentor_summon" && exactTileSk != null)
                                {
                                    local remFreeEx = 0;
                                    try { remFreeEx = ::Math.max(0, exactTileSk.getFreeUses() - exactTileSk.m.FreeUsed); } catch (eSEx) {}
                                    if (remFreeEx <= 0)
                                    {
                                        sumFreeOk = false;
                                        rejectReason = "summon_no_free_uses:" + cmd.SkillID;
                                    }
                                }
                                if (sumFreeOk)
                                {
                                    if (exactTileSk != null && !exactTileSk.isHidden() && exactTileSk.isUsable() && exactTileSk.isAffordable() && exactTileSk.isUsableOn(destTile, myTile))
                                        tileSk = exactTileSk;
                                    else
                                    {
                                        local dDbgTile = exactTileSk == null ? "null"
                                            : ("h=" + (exactTileSk.isHidden() ? 1 : 0) + ",u=" + (exactTileSk.isUsable() ? 1 : 0)
                                                + ",a=" + (exactTileSk.isAffordable() ? 1 : 0) + ",on=" + (exactTileSk.isUsableOn(destTile, myTile) ? 1 : 0));
                                        rejectReason = "tile_skill_unusable:" + cmd.SkillID + "[" + dDbgTile + "]";
                                    }
                                }
                            }
                            if (ck != "footwork" && hasExactSid) {}
                            else if (ck == "footwork")
                            {
                                tileSk = sks.getSkillByID("actives.footwork");
                                // Client-side guard: healthy 1-tile melee frontliners must not abandon frontline ZoC via Footwork.
                                if (tileSk != null && !isRanged && !isCaster && !(!isShield && _entity.getIdealRange() >= 2))
                                {
                                    local myZocFW = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                                    local hpFW = _entity.getHitpointsPct();
                                    local bArmFW = _entity.getArmor(::Const.BodyPart.Body);
                                    local endangeredFW = hpFW < 0.55
                                        || (bArmFW < 45 && hpFW < 0.72)
                                        || (myZocFW >= 3 && hpFW < 0.80)
                                        || (!isShield && myZocFW >= 2 && hpFW < 0.68)
                                        || (!_entity.getFlags().has("undead") && _entity.getMoraleState() <= ::Const.MoraleState.Breaking);
                                    if (!endangeredFW && destTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0)
                                        tileSk = null;
                                }
                            }
                            else if (ck == "passing_step")
                            {
                                foreach (psSid2 in ["actives.rf_gain_ground", "actives.rf_passing_step", "actives.rf_move_under_cover"])
                                {
                                    local psC2 = sks.getSkillByID(psSid2);
                                    if (psC2 != null && !psC2.isHidden() && psC2.isUsable() && psC2.isAffordable() && psC2.isUsableOn(destTile, myTile))
                                    {
                                        tileSk = psC2;
                                        break;
                                    }
                                }
                            }
                            else if (ck == "unleash_pet")
                            {
                                local upList = [
                                    "actives.unleash_companion",
                                    "actives.unleash_wardog",
                                    "actives.unleash_armored_wardog",
                                    "actives.unleash_heavy_wardog",
                                    "actives.unleash_heavily_armored_wardog",
                                    "actives.unleash_hound",
                                    "actives.unleash_warhound",
                                    "actives.unleash_armored_warhound",
                                    "actives.unleash_heavy_warhound",
                                    "actives.unleash_heavily_armored_warhound",
                                    "actives.unleash_wolf",
                                    "actives.unleash_warwolf",
                                    "actives.unleash_wolfhound",
                                    "actives.unleash_direwolf",
                                    "actives.unleash_hyena"
                                ];
                                foreach (upSid in upList)
                                {
                                    local upC = sks.getSkillByID(upSid);
                                    if (upC != null && !upC.isHidden() && upC.isUsable() && upC.isAffordable() && upC.isUsableOn(destTile, myTile))
                                    {
                                        tileSk = upC;
                                        break;
                                    }
                                }
                            }
                            else if (ck == "throw_bomb")
                            {
                                local bSub = cmd.TargetExtID;
                                local bSids = [];
                                local bKey = "";
                                if (bSub == 0) { bSids = ["actives.throw_fire_bomb", "actives.sling_fire_bomb", "actives.rf_sling_fire_bomb"]; bKey = "fire_bomb"; }
                                else if (bSub == 1) { bSids = ["actives.throw_daze_bomb", "actives.sling_daze_bomb", "actives.rf_sling_daze_bomb"]; bKey = "daze_bomb"; }
                                else if (bSub == 2) { bSids = ["actives.throw_smoke_bomb", "actives.sling_smoke_bomb", "actives.rf_sling_smoke_bomb"]; bKey = "smoke_bomb"; }
                                else if (bSub == 3) { bSids = ["actives.throw_acid_flask", "actives.sling_acid_flask", "actives.rf_sling_acid_flask"]; bKey = "acid_flask"; }
                                else if (bSub == 4) { bSids = ["actives.throw_holy_water", "actives.sling_holy_water", "actives.rf_sling_holy_water"]; bKey = "holy_water"; }
                                else if (bSub == 5) { bSids = ["actives.rf_throw_grave_chill_bomb"]; bKey = "grave_chill_bomb"; }
                                foreach (bSid in bSids)
                                {
                                    local bC = sks.getSkillByID(bSid);
                                    if (bC != null && !bC.isHidden() && bC.isUsable() && bC.isAffordable() && bC.isUsableOn(destTile, myTile))
                                    {
                                        tileSk = bC;
                                        break;
                                    }
                                }
                            }
                            else if (ck == "juggernaut_charge") tileSk = sks.getSkillByID("actives.rf_swordmaster_charge");
                            else if (ck == "mentor_ce") tileSk = sks.getSkillByID("actives.bgp_corpse_explosion");
                            else if (ck == "mentor_curse") tileSk = sks.getSkillByID("actives.bgp_necro_curse_of_ages");
                            else if (ck == "pale_soul_bind") tileSk = sks.getSkillByID("actives.pale_soul_bind");
                            else if (ck == "mentor_raise")
                            {
                                tileSk = sks.getSkillByID("actives.bgp_necro_raise");
                                if (tileSk == null || !tileSk.isUsable()) tileSk = sks.getSkillByID("actives.raise_undead");
                            }
                            else if (ck == "mentor_summon")
                            {
                                local skelSk = sks.getSkillByID("actives.pale_summon_skeleton");
                                local zombSk = sks.getSkillByID("actives.pale_summon_zombie");
                                local skFree = 0, zbFree = 0;
                                try { if (skelSk != null) skFree = ::Math.max(0, skelSk.getFreeUses() - skelSk.m.FreeUsed); } catch (eS1) {}
                                try { if (zombSk != null) zbFree = ::Math.max(0, zombSk.getFreeUses() - zombSk.m.FreeUsed); } catch (eS2) {}
                                // Round 7 P0: NEVER fall back to a paid extra summon when free uses for that skill are exhausted!
                                if (cmd.TargetExtID == 1)
                                {
                                    if (zbFree > 0 && zombSk != null && !zombSk.isHidden() && zombSk.isUsable() && zombSk.isAffordable())
                                        tileSk = zombSk;
                                    else
                                        rejectReason = "summon_no_free_uses:actives.pale_summon_zombie";
                                }
                                else if (cmd.TargetExtID == 0)
                                {
                                    if (skFree > 0 && skelSk != null && !skelSk.isHidden() && skelSk.isUsable() && skelSk.isAffordable())
                                        tileSk = skelSk;
                                    else
                                        rejectReason = "summon_no_free_uses:actives.pale_summon_skeleton";
                                }
                                else if (skFree > 0 && skelSk != null && !skelSk.isHidden() && skelSk.isUsable() && skelSk.isAffordable())
                                    tileSk = skelSk;
                                else if (zbFree > 0 && zombSk != null && !zombSk.isHidden() && zombSk.isUsable() && zombSk.isAffordable())
                                    tileSk = zombSk;
                                else
                                    rejectReason = "summon_no_free_uses";
                            }
                            if (tileSk != null && !tileSk.isHidden() && tileSk.isUsable() && tileSk.isAffordable() && tileSk.isUsableOn(destTile, myTile))
                            {
                                this.m.IsPlanBAtomic = true;
                                this.m.Mode = "planb_skill_target";
                                this.m.Skill = tileSk;
                                this.m.TargetTile = destTile;
                                return 5800.0;
                            }
                        }
                    }
                }
                // Command was not legally executable under Reforged 0.9.3 rules: reject cleanly without silent
                // skill/target substitution, record structured audit, and trigger at most 1 loop-guarded re-search!
                if (!matched)
                {
                    if (!(("BaseMaterialized" in cmd) && cmd.BaseMaterialized == true)
                        && !(("FromFollowUp" in cmd) && cmd.FromFollowUp == true))
                        ++F.Perf.PlanBAtomicFallbacks;
                    F.handlePlanBCommandRejected(_entity, agent, pbState, cmd, rejectReason);
                }
            }

            // (B) Coordinated Macro Team Regime Overlay (`R1_cover_screen` / `R2_aggressive_hvt` / `R3_counter_control`)
            local pbReg = pbState.PlanBActiveRegime;
            if (pbReg != "R0_gen75_default")
            {
                local sksR = _entity.getSkills();
                // Shared across R1/R2/R3: (1) Legal TurnStart/Wait->Recover at fatigue >= 62% (non-Mentor)
                if (!isCaster && this.m.MovedTileID == -1 && _entity.getActionPoints() >= _entity.getActionPointsMax()
                    && (!inZoC || _entity.getActionPoints() >= 9)
                    && _entity.getFatigue().tofloat() >= _entity.getFatigueMax().tofloat() * 0.62)
                {
                    local recR = sksR.getSkillByID("actives.recover");
                    if (recR != null && !this.isSkillFailedThisRound(recR) && !recR.isHidden() && recR.isUsable() && recR.isAffordable())
                    {
                        this.m.Mode = "planb_recover";
                        this.m.Skill = recR;
                        return 930.0;
                    }
                }
                // Shared across R1/R2/R3: (2) Crisis Rotation rescue of <48% HP ally or <75% Mentor
                if (!inZoC && !isRanged && !isCaster && _entity.getHitpointsPct() >= 0.72 && !_entity.getCurrentProperties().IsRooted)
                {
                    local rotR = sksR.getSkillByID("actives.rotation");
                    if (rotR != null && !this.isSkillFailedThisRound(rotR) && !rotR.isHidden() && rotR.isUsable() && rotR.isAffordable())
                    {
                        for (local dr = 0; dr < 6; ++dr)
                        {
                            if (!myTile.hasNextTile(dr)) continue;
                            local ntr = myTile.getNextTile(dr);
                            if (!ntr.IsOccupiedByActor || !rotR.isUsableOn(ntr)) continue;
                            local alr = ntr.getEntity();
                            if (alr != null && !::MSU.isNull(alr) && alr.isAlive() && alr.getFaction() == ::Const.Faction.Player
                                && ntr.getZoneOfControlCountOtherThan(alr.getAlliedFactions()) >= 1
                                && (alr.getHitpointsPct() < 0.48 || (F.isCasterRole(alr) && alr.getHitpointsPct() < 0.75)))
                            {
                                this.m.Mode = "rotate_rescue";
                                this.m.Skill = rotR;
                                this.m.TargetTile = ntr;
                                return 1280.0;
                            }
                        }
                    }
                }

                // R1_cover_screen: coordinated R1-R2 anti-ranged pull-back & shield screen
                if (pbReg == "R1_cover_screen" && ::Time.getRound() <= 2)
                {
                    local eRanged = [];
                    foreach (ef in info.Enemies)
                    {
                        if (ef.getMoraleState() != ::Const.MoraleState.Fleeing && ef.isArmedWithRangedWeapon())
                            eRanged.push(ef);
                    }
                    if (eRanged.len() >= 2 && !inZoC && !_entity.getCurrentProperties().IsRooted
                        && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1
                        && this.m.PlanBPullRound != ::Time.getRound())
                    {
                        local curMinR = 99;
                        foreach (er in eRanged)
                        {
                            local drE = myTile.getDistanceTo(er.getTile());
                            if (drE < curMinR) curMinR = drE;
                        }
                        local skipShortRngPull = false;
                        if (isRanged && _entity.getIdealRange() <= 6)
                        {
                            local frontMeleeR = 99;
                            foreach (broP in info.Brothers)
                            {
                                if (broP.getID() == _entity.getID() || F.isRangedRole(broP) || F.isCasterRole(broP)) continue;
                                foreach (er in eRanged)
                                {
                                    local dbE = broP.getTile().getDistanceTo(er.getTile());
                                    if (dbE < frontMeleeR) frontMeleeR = dbE;
                                }
                            }
                            if (curMinR >= 8 || curMinR > frontMeleeR)
                                skipShortRngPull = true;
                        }
                        if (::Time.getRound() == 1 && !isShield && !isCaster && !skipShortRngPull && curMinR <= 9)
                        {
                            local bestPull = null;
                            local bestPullSc = -9999.0;
                            local mapSzP = ::Tactical.getMapSize();
                            local mx = myTile.SquareCoords.X;
                            local my = myTile.SquareCoords.Y;
                            for (local dx = -3; dx <= 3; ++dx)
                            {
                                for (local dy = -3; dy <= 3; ++dy)
                                {
                                    local nx = mx + dx;
                                    local ny = my + dy;
                                    if (nx < 0 || nx >= mapSzP.X || ny < 0 || ny >= mapSzP.Y) continue;
                                    local candT = ::Tactical.getTileSquare(nx, ny);
                                    if (candT == null || !candT.IsEmpty || candT.ID == myTile.ID) continue;
                                    local stepD = myTile.getDistanceTo(candT);
                                    if (stepD < 2 || stepD > (isRanged ? 2 : 3)) continue;
                                    if (candT.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0) continue;
                                    if (this.hasNegativeTileEffect(candT, _entity)) continue;
                                    local nr = 99;
                                    foreach (er in eRanged)
                                    {
                                        local dce = candT.getDistanceTo(er.getTile());
                                        if (dce < nr) nr = dce;
                                    }
                                    if (nr < curMinR + 2) continue;
                                    local hasCov = false;
                                    for (local dc = 0; dc < 6; ++dc)
                                    {
                                        if (!candT.hasNextTile(dc)) continue;
                                        local ntC = candT.getNextTile(dc);
                                        if (ntC.IsOccupiedByActor && ntC.getEntity().isAlliedWith(_entity) && ntC.getEntity().getID() != _entity.getID())
                                        {
                                            foreach (er in eRanged)
                                            {
                                                if (ntC.getDistanceTo(er.getTile()) < nr) { hasCov = true; break; }
                                            }
                                            if (hasCov) break;
                                        }
                                    }
                                    local scP = (nr - curMinR) * 20.0 + (hasCov ? 32.0 : 0.0) + (nr >= 10 ? 18.0 : 0.0) + candT.Level * 6.0 - stepD * 2.0;
                                    if (scP > bestPullSc) { bestPullSc = scP; bestPull = candT; }
                                }
                            }
                            if (bestPull != null)
                            {
                                this.m.Mode = "planb_cover_pull";
                                this.m.TargetTile = bestPull;
                                return 890.0;
                            }
                        }
                        else if (isShield && !sksR.hasSkill("effects.shieldwall") && curMinR <= 8)
                        {
                            local swR1 = sksR.getSkillByID("actives.shieldwall");
                            if (swR1 != null && !this.isSkillFailedThisRound(swR1) && !swR1.isHidden() && swR1.isUsable() && swR1.isAffordable())
                            {
                                local swR1EV = F.evaluateShieldwallEV(_entity, swR1, info);
                                if (F.countDangerousMeleeWithin(_entity, info.Enemies, 2) >= 1
                                    || swR1EV.RangedDmgSaved >= 6.5
                                    || swR1EV.DmgSaved >= 10.0)
                                {
                                    this.m.Mode = "shieldwall";
                                    this.m.Skill = swR1;
                                    return 905.0;
                                }
                            }
                        }
                    }
                }
                // R2_aggressive_hvt: HVT sniper Take Aim / Aimed Shot & Necromancer Cleaver Decapitate
                else if (pbReg == "R2_aggressive_hvt")
                {
                    local hvts = [];
                    local hasNecroR2 = false;
                    foreach (ef in info.Enemies)
                    {
                        if (ef.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                        if (ef.ClassName == "necromancer" || ef.getSkills().hasSkill("actives.raise_undead")) hasNecroR2 = true;
                        if (F.isPlanBHvtCasterOrSniper(ef) || ef.getSkills().hasSkill("racial.champion")) hvts.push(ef);
                    }
                    if (isRanged && !inZoC && hvts.len() > 0)
                    {
                        local taR2 = sksR.getSkillByID("actives.rf_take_aim");
                        local sbR2 = sksR.getSkillByID("actives.shoot_bolt");
                        local rlR2 = sksR.getSkillByID("actives.reload_bolt");
                        local availFatR2 = _entity.getFlags().has("undead") ? 999 : ::Math.max(0, _entity.getFatigueMax() - _entity.getFatigue());
                        local taR2Lossless = true;
                        if (taR2 != null && sbR2 != null && rlR2 != null && F.hasAnyRangedAmmoLeft(_entity)
                            && _entity.getActionPoints() >= sbR2.getActionPointCost() + 4
                            && availFatR2 >= sbR2.getFatigueCost() + 15)
                        {
                            if (_entity.getActionPoints() < taR2.getActionPointCost() + sbR2.getActionPointCost() + 4
                                || availFatR2 < taR2.getFatigueCost() + sbR2.getFatigueCost() + 15)
                                taR2Lossless = false;
                        }
                        if (taR2 != null && sbR2 != null && taR2Lossless && !this.isSkillFailedThisRound(taR2) && !sksR.hasSkill("effects.rf_take_aim")
                            && !taR2.isHidden() && taR2.isUsable() && taR2.isAffordable()
                            && !sbR2.isHidden() && sbR2.isUsable()
                            && _entity.getActionPoints() >= taR2.getActionPointCost() + sbR2.getActionPointCost()
                            && availFatR2 >= taR2.getFatigueCost() + sbR2.getFatigueCost())
                        {
                            foreach (hf in hvts)
                            {
                                local ht = hf.getTile();
                                local dh = myTile.getDistanceTo(ht);
                                if (dh >= sbR2.getMinRange() && dh <= sbR2.getMaxRange() + ::Math.max(0, myTile.Level - ht.Level) && sbR2.isUsableOn(ht, myTile))
                                {
                                    this.m.Mode = "take_aim";
                                    this.m.Skill = taR2;
                                    return 920.0;
                                }
                            }
                        }
                        local aimR2 = sksR.getSkillByID("actives.aimed_shot");
                        local priR2 = F.primaryRolloutSkill(_entity);
                        local useR2 = (aimR2 != null && !this.isSkillFailedThisRound(aimR2) && !aimR2.isHidden() && aimR2.isUsable() && aimR2.isAffordable()) ? aimR2 : priR2;
                        if (useR2 != null && !this.isSkillFailedThisRound(useR2) && useR2.isRanged() && !useR2.isHidden() && useR2.isUsable() && useR2.isAffordable())
                        {
                            local bestHT = null;
                            local bestHSc = -1.0;
                            foreach (hf in hvts)
                            {
                                local ht = hf.getTile();
                                local dh = myTile.getDistanceTo(ht);
                                if (dh < useR2.getMinRange() || dh > useR2.getMaxRange() + ::Math.max(0, myTile.Level - ht.Level)) continue;
                                if (!useR2.isUsableOn(ht, myTile)) continue;
                                local hSc = (F.isPlanBHvtCasterOrSniper(hf) ? 100.0 : 60.0) + (1.0 - hf.getHitpointsPct()) * 30.0;
                                if (hSc > bestHSc) { bestHSc = hSc; bestHT = ht; }
                            }
                            if (bestHT != null)
                            {
                                this.m.Mode = "planb_skill_target";
                                this.m.Skill = useR2;
                                this.m.TargetTile = bestHT;
                                return 915.0;
                            }
                        }
                    }
                    if (hasNecroR2 && !isRanged && !isCaster)
                    {
                        local decR2 = sksR.getSkillByID("actives.decapitate");
                        if (decR2 != null && !this.isSkillFailedThisRound(decR2) && !decR2.isHidden() && decR2.isUsable() && decR2.isAffordable())
                        {
                            local bestDecT = null;
                            local bestDecSc = -1.0;
                            foreach (ef in info.Enemies)
                            {
                                if (!ef.getFlags().has("undead") || ef.getFlags().has("skeleton") || ef.getHitpointsPct() > 0.72) continue;
                                local ft = ef.getTile();
                                if (myTile.getDistanceTo(ft) > decR2.getMaxRange() || !decR2.isUsableOn(ft, myTile)) continue;
                                local dSc = (1.0 - ef.getHitpointsPct()) * 50.0 + (ef.ClassName == "rf_zombie_hero" ? 25.0 : 0.0);
                                if (dSc > bestDecSc) { bestDecSc = dSc; bestDecT = ft; }
                            }
                            if (bestDecT != null)
                            {
                                this.m.Mode = "g76_decapitate";
                                this.m.Skill = decR2;
                                this.m.TargetTile = bestDecT;
                                return 910.0;
                            }
                        }
                    }
                }
                // R3_counter_control: proactive Net / Stun / Disarm on high-threat melee + R1-R2 heavy counter-charge Wait
                else if (pbReg == "R3_counter_control")
                {
                    // (3a) Proactive Throw Net on unrooted high-threat non-ranged melee within dist 1..2
                    local netR3 = sksR.getSkillByID("actives.throw_net");
                    if (netR3 != null && !this.isSkillFailedThisRound(netR3) && !netR3.isHidden() && netR3.isUsable() && netR3.isAffordable())
                    {
                        local bestNT = null;
                        foreach (ef in info.Enemies)
                        {
                            if (ef.getMoraleState() == ::Const.MoraleState.Fleeing || ef.isArmedWithRangedWeapon()) continue;
                            if (ef.getCurrentProperties().IsRooted || ef.getCurrentProperties().IsImmuneToRoot || !F.isPlanBHighThreat(ef)) continue;
                            local ft = ef.getTile();
                            local dn = myTile.getDistanceTo(ft);
                            if (dn >= 1 && dn <= 2 && netR3.isUsableOn(ft, myTile))
                            {
                                bestNT = ft;
                                break;
                            }
                        }
                        if (bestNT != null)
                        {
                            this.m.Mode = "throw_net";
                            this.m.Skill = netR3;
                            this.m.TargetTile = bestNT;
                            return 1660.0;
                        }
                    }
                    // (3b) Proactive Stun / Disarm on high-threat melee
                    foreach (ctrlSid in ["actives.strike_down", "actives.knock_out", "actives.disarm"])
                    {
                        local cSk = sksR.getSkillByID(ctrlSid);
                        if (cSk == null || this.isSkillFailedThisRound(cSk) || cSk.isHidden() || !cSk.isUsable() || !cSk.isAffordable()) continue;
                        local isDis = (ctrlSid == "actives.disarm");
                        foreach (ef in info.Enemies)
                        {
                            if (ef.getMoraleState() == ::Const.MoraleState.Fleeing || ef.isArmedWithRangedWeapon() || !F.isPlanBHighThreat(ef)) continue;
                            local ecp = ef.getCurrentProperties();
                            if (ecp.IsStunned || ef.getSkills().hasSkill("effects.indomitable") || ef.getSkills().hasSkill("effects.disarmed")) continue;
                            if (isDis ? ecp.IsImmuneToDisarm : ecp.IsImmuneToStun) continue;
                            local ft = ef.getTile();
                            local dc = myTile.getDistanceTo(ft);
                            if (dc >= cSk.getMinRange() && dc <= cSk.getMaxRange() && cSk.isUsableOn(ft, myTile))
                            {
                                this.m.Mode = "planb_skill_target";
                                this.m.Skill = cSk;
                                this.m.TargetTile = ft;
                                return 925.0;
                            }
                        }
                    }
                    // (3c) R1-R2 counter-charge Wait for unengaged heavy melee DPS (`is2H` or bodyArmMax >= 140 or Battle Forged) at dist 3..5
                    if (::Time.getRound() <= 2 && !inZoC && canWait && !isRanged && !isShield && !isCaster
                        && !sksR.hasSkill("perk.rf_decisive") && this.m.MovedTileID == -1)
                    {
                        local mhR3 = _entity.getMainhandItem();
                        local isHeavy = (mhR3 != null && mhR3.isItemType(::Const.Items.ItemType.TwoHanded))
                            || _entity.getArmorMax(::Const.BodyPart.Body) >= 140
                            || sksR.hasSkill("perk.battle_forged");
                        if (isHeavy)
                        {
                            local minD3 = 99;
                            foreach (ef in info.Enemies)
                            {
                                if (ef.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                                local d3 = myTile.getDistanceTo(ef.getTile());
                                if (d3 < minD3) minD3 = d3;
                            }
                            if (minD3 >= 3 && minD3 <= 5)
                            {
                                this.m.Mode = "wait";
                                return 590.0;
                            }
                        }
                    }
                }
            }
        }

        if (info.Enemies.len() > 0 && _entity.getSkills().hasSkill("racial.pale_ghost"))
        {
            local failedGhostSkills = (this.m.FailedSkillRound == ::Time.getRound()) ? this.m.FailedSkills : null;
            local ghostAction = F.pickPaleGhostAction(_entity, info, failedGhostSkills);
            if (ghostAction != null)
            {
                this.m.Mode = "planb_skill_target";
                this.m.Skill = ghostAction.Skill;
                this.m.TargetTile = ghostAction.Tile;
                return 1850.0;
            }
        }
    return null;
};
