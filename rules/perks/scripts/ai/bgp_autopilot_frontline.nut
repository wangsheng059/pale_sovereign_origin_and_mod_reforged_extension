// Tactical opener, shield-vanguard, kiting, hazard-escape, and rescue behavior for Autopilot-controlled player brothers.
this.bgp_autopilot_frontline <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        Mode = null,
        TargetTile = null,
        ReapAimTile = null,
        Skill = null,
        WeaponToEquip = null,
        IsMoving = false,
        MovedTileID = -1,
        BlockedRound = -1,
        BashedRound = -1,
        TerrainMovedRound = -1,
        OpeningMovedRound = -1,
        OpeningSettled = false,
        RangedBaitSteppedRound = -1,
        FlatRetreatDoneRound = -1,
        RangedPreStepRound = -1,
        Reach2PreStepRound = -1,
        CohesiveMovedRound = -1,
        UphillBaitRound = -1,
        KitedRound = -1,
        CasterReposRound = -1,
        PolearmMovedRound = -1,
        SafeApproachRound = -1,
        PlanBPullRound = -1,
        RallySteppedRound = -1,
        HybridSwapRound = -1,
        HybridSwapCount = 0,
        IsPlanBAtomic = false,
        LastPlanBCmd = null,
        PlanBBagStep2 = null,
        PlanBQueuedFollowUp = null,
        PlanBExecTrack = null,
        FailedSkillRound = -1,
        FailedSkills = null,
        SwapFailedRound = -1
    },

    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.BGP_Frontline;
        this.m.Order = ::Const.AI.Behavior.Order.BGP_Frontline;
        this.behavior.create();
    }

    function onTurnStarted()
    {
        this.m.Mode = null;
        this.m.TargetTile = null;
        this.m.ReapAimTile = null;
        this.m.Skill = null;
        this.m.WeaponToEquip = null;
        this.m.IsMoving = false;
        this.m.MovedTileID = -1;
        this.m.IsPlanBAtomic = false;
        this.m.PlanBBagStep2 = null;
        this.m.PlanBQueuedFollowUp = null;
        this.m.PlanBExecTrack = null;
        this.m.FailedSkills = {};
        this.m.FailedSkillRound = ::Time.getRound();
        this.m.SwapFailedRound = -1;
    }

    function onTurnResumed()
    {
        this.m.Mode = null;
        this.m.TargetTile = null;
        this.m.ReapAimTile = null;
        this.m.Skill = null;
        this.m.WeaponToEquip = null;
        this.m.IsMoving = false;
        this.m.MovedTileID = -1;
        this.m.IsPlanBAtomic = false;
        this.m.PlanBBagStep2 = null;
        this.m.PlanBQueuedFollowUp = null;
        this.m.PlanBExecTrack = null;
        this.m.FailedSkills = {};
        this.m.FailedSkillRound = ::Time.getRound();
        this.m.SwapFailedRound = -1;
    }

    function isMechTargeted( _skill )
    {
        if (_skill == null) return false;
        try { return _skill.m.IsTargeted; } catch (e) { return _skill.isTargeted(); }
    }

    function isSkillFailedThisRound( _skill )
    {
        return _skill != null && this.m.FailedSkills != null
            && this.m.FailedSkillRound == ::Time.getRound()
            && (_skill.getID() in this.m.FailedSkills);
    }

    function markSkillFailedThisRound( _skill )
    {
        if (_skill == null) return;
        if (this.m.FailedSkills == null || this.m.FailedSkillRound != ::Time.getRound())
        {
            this.m.FailedSkills = {};
            this.m.FailedSkillRound = ::Time.getRound();
        }
        this.m.FailedSkills[_skill.getID()] <- true;
    }

    function onEvaluate( _entity )
    {
        this.m.IsPlanBAtomic = false;
        if (!::Autopilot.isUnderAIControl(_entity) || !::Autopilot.conf("bgpSmartFrontline"))
            return ::Const.AI.Behavior.Score.Zero;
        local sc = this._onEvaluateInner(_entity);
        // Gen 88 Scheme A: Same-turn Plan B parked-tile lock forbids Plan A autonomous repositioning off a Plan B parked tile
        // (while still allowing all standing attacks, stances, nets/bombs, recover, rally, wait, rotation rescue, and Plan B atomic actions).
        if (sc > 0 && !this.m.IsPlanBAtomic && this.m.Mode != null
            && ::BGP.Autopilot.Frontline.isPlanBParkedThisTurn(_entity))
        {
            local m = this.m.Mode;
            if (m == "vanguard_move" || m == "uphill_bait" || m == "cohesive_advance"
                || m == "ranged_bait_step" || m == "flat_retreat_kite" || m == "ranged_pre_step"
                || m == "rally_pre_step" || m == "reach2_pre_surround" || m == "dynamic_melee_move"
                || m == "wounded_retreat" || m == "terrain_anchor" || m == "opening_terrain"
                || m == "step_attack" || m == "backline_kite" || m == "hazard_step"
                || m == "caster_reposition" || m == "polearm_row2" || m == "safe_approach"
                || m == "planb_cover_pull" || m == "step_reap")
            {
                this.m.Mode = null;
                this.m.TargetTile = null;
                this.m.ReapAimTile = null;
                this.m.Skill = null;
                return ::Const.AI.Behavior.Score.Zero;
            }
        }
        return sc;
    }

    function _onEvaluateInner( _entity )
    {
        this.m.Mode = null;
        this.m.TargetTile = null;
        this.m.ReapAimTile = null;
        this.m.Skill = null;
        this.m.WeaponToEquip = null;
        this.m.IsMoving = false;
        this.m.PlanBBagStep2 = null;

        if (::Tactical.State.isAutoRetreat() || _entity.getMoraleState() == ::Const.MoraleState.Fleeing)
            return ::Const.AI.Behavior.Score.Zero;
        if (_entity.getCurrentProperties().IsStunned) return ::Const.AI.Behavior.Score.Zero;
        local F = ::BGP.Autopilot.Frontline;
        if (_entity.getActionPoints() < ::Const.Movement.AutoEndTurnBelowAP)
        {
            local urgent = F.battleState().PlanBAtomicCmd;
            local urgentFireMove = urgent != null && F.isPurePlanBMoveKind(urgent.Kind) && urgent.ActorID == _entity.getID()
                && urgent.Round == ::Time.getRound() && F.planBFireExit(_entity, _entity.getTile());
            local urgentSWWait = urgent != null && urgent.Kind == "wait" && urgent.ActorID == _entity.getID()
                && urgent.Round == ::Time.getRound() && !_entity.isWaitActionSpent()
                && _entity.getSkills().hasSkill("perk.rf_second_wind");
            if (!urgentFireMove && !urgentSWWait)
                return ::Const.AI.Behavior.Score.Zero;
        }
        local agent = this.getAgent();
        local barTag = "" + ::Tactical.TurnSequenceBar;
        if (!("BGP_ParityBarTag" in _entity.m) || _entity.m.BGP_ParityBarTag != barTag)
        {
            _entity.m.BGP_ParityBarTag <- barTag;
            F.applyRoleAndBagParity(_entity, agent, false);
        }
        local decision = F.shouldActorHold(_entity, agent);
        local info = decision.Info;

        local myTile = _entity.getTile();
        local inZoC = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0;
        local isShield = ::BGP.hasShield(_entity);
        // If a former ranged brother already holds a melee weapon and has 0 ranged ammo left, ensure Autopilot treats them as melee.
        if (("_autopilot" in _entity.m) && _entity.m._autopilot.ranged && !_entity.isArmedWithRangedWeapon() && !F.hasAnyRangedAmmoLeft(_entity))
        {
            _entity.m._autopilot.ranged = false;
            local wMult = "autopilot_mults" in agent ? agent.autopilot_mults : agent.m.Properties.BehaviorMult;
            if (::Const.AI.Behavior.ID.EngageMelee < wMult.len())
                wMult[::Const.AI.Behavior.ID.EngageMelee] = 1.0;
            if (::Const.AI.Behavior.ID.Disengage < wMult.len())
                wMult[::Const.AI.Behavior.ID.Disengage] = 0.35;
        }
        local isRanged = F.isRangedRole(_entity);
        local isCaster = F.isCasterRole(_entity);
        local canWait = F.canMeaningfullyWait(_entity);
        local tacticalWait = (canWait && info.Enemies.len() > 0) ? F.evaluateTacticalWait(_entity, info, agent) : null;

        this.m.IsPlanBAtomic = false;
        this.m.PlanBExecTrack = null;
        // 0-RestoreRanged: Once a ranged brother escapes ZoC holding a backup melee Dagger/Sword and has no <=2-hex breach,
        // re-equip their primary Crossbow/Bow from bag BEFORE Plan B serializes them as a Dagger melee unit!
        if (isRanged && !inZoC && !_entity.isArmedWithRangedWeapon() && !agent.getIntentions().IsChangingWeapons
            && F.nearestLiveBacklineThreatDist(_entity, info.Enemies) > 2)
        {
            local earlyRestoreRng = F.findReequipMainWeapon(_entity, info, true);
            if (earlyRestoreRng != null)
            {
                this.m.Mode = "reequip_main";
                this.m.WeaponToEquip = earlyRestoreRng;
                return 1120.0;
            }
        }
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

        // 0-rally. Bannerman Pre-Rally Approach: step 1-2 safe tiles closer to fleeing/breaking/wavering allies BEFORE blowing Rally!
        if (!inZoC && !_entity.getCurrentProperties().IsRooted
            && this.m.RallySteppedRound != ::Time.getRound()
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1
            && _entity.getSkills().hasSkill("actives.rally_the_troops"))
        {
            local ralTile = F.findBannermanPreRallyTile(this, _entity, info);
            if (ralTile != null && ralTile.ID != myTile.ID)
            {
                this.m.Mode = "rally_pre_step";
                this.m.TargetTile = ralTile;
                return 1180.0;
            }
        }

        // 0a. Gen 43 + Gen 70 (P1v2) R1 Ranged-Bait Doctrine: when enemy ranged firepower outweighs/matches ours and enemies won't charge,
        // wait in Phase 1 (shieldbearers first step 1-2 safe tiles forward into VIP arrow-screen lanes then wait) so enemy shooters
        // fire at long range / shields before our melee wave engages in Phase 2!
        if (F.FeatureSwitches.G70R1ShieldBait && !inZoC && canWait && ::Time.getRound() == 1
            && this.m.RangedBaitSteppedRound == 1)
        {
            this.m.Mode = "wait";
            return 565.0;
        }
        if (info.Enemies.len() > 0 && !inZoC && !isRanged && !isCaster && canWait && ::Time.getRound() == 1
            && F.isRangedBaitPhase1Active(info, _entity))
        {
            if (isShield && this.m.RangedBaitSteppedRound != 1
                && !_entity.getCurrentProperties().IsRooted
                && _entity.getActionPoints() >= 6
                && this.m.BlockedRound != 1 && this.m.MovedTileID == -1)
            {
                local baitTile = F.findRangedBaitStepTile(this, _entity, info);
                if (baitTile != null && baitTile.ID != myTile.ID)
                {
                    this.m.Mode = "ranged_bait_step";
                    this.m.TargetTile = baitTile;
                    return 575.0;
                }
            }
            this.m.Mode = "wait";
            return 565.0;
        }

        // 0b. Gen 41 Cohesive R1-R2 Opening Terrain Positioning (SEIZE_FORWARD / FALLBACK_REAR)
        // plus high-priority R1-R2 terrain fixes (escaping Swamp / seizing adjacent high ground) BEFORE Hold-line Wait!
        if (!inZoC && !_entity.getCurrentProperties().IsRooted
            && ::Time.getRound() <= 2 && info.EngagedBrothers == 0 && !info.StallBroken
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && !this.hasNegativeTileEffect(myTile, _entity)
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            if (!this.m.OpeningSettled && this.m.OpeningMovedRound != ::Time.getRound()
                && info.OpeningPlan != null && info.OpeningPlan.Mode != "NONE"
                && !(info.EnemyProjectileRanged >= 3.0 && !info.RangedAdvantage))
            {
                local openPlan = F.findOpeningTerrainTile(this, _entity, info, canWait);
                if (openPlan != null)
                {
                    if (openPlan.WaitForRear)
                    {
                        this.m.Mode = "wait";
                        return openPlan.Score;
                    }
                    if (openPlan.Tile != null && openPlan.Tile.ID != myTile.ID)
                    {
                        this.m.Mode = "opening_terrain";
                        this.m.TargetTile = openPlan.Tile;
                        if (isCaster && info.OpeningPlan.Mode == "FALLBACK_REAR" && _entity.getActionPoints() >= 8)
                            return 4850.0;
                        return openPlan.Score;
                    }
                }
            }
            // When OpeningPlan == NONE (e.g. Swamp start or isolated side hill while holding line), or when standing in bad terrain,
            // allow high-priority R1-R2 terrain fixes BEFORE decision.Hold freezes the brother in place!
            // Never run generic terrain_anchor when an active OpeningPlan (SEIZE_FORWARD / FALLBACK_REAR) is coordinating the squad.
            // Gen 63 (#3): Only suppress high-priority R1-R2 terrain fixes when an Ancient Priest is actually within Miasma/Horror range
            // (and ALWAYS allow stepping out of Swamp / bad terrain even when casters are present!).
            local planActive = (info.OpeningPlan != null && info.OpeningPlan.Mode != "NONE");
            local allowPreWaitRngPerch = (F.FeatureSwitches.OpeningSlotMatch && ::Time.getRound() == 1 && isRanged && !planActive
                && myTile.Level <= 0 && F.enemyWillChargeR1(info));
            if ((decision.Hold || allowPreWaitRngPerch) && (info.EnemyMiasmaPriests == 0 || myTile.IsBadTerrain) && this.m.TerrainMovedRound != ::Time.getRound()
                && (!planActive || myTile.IsBadTerrain))
            {
                local holdTerrain = F.findTacticalTerrainTile(this, _entity, info);
                if (holdTerrain != null && holdTerrain.HighPriority && holdTerrain.Tile.ID != myTile.ID
                    && (!planActive || (myTile.IsBadTerrain && !holdTerrain.Tile.IsBadTerrain)))
                {
                    this.m.Mode = "terrain_anchor";
                    this.m.TargetTile = holdTerrain.Tile;
                    return allowPreWaitRngPerch ? 640.0 : 545.0;
                }
            }
        }

        // 0b-flat. Gen 70 (P6v3) Flat-ground R1 squad-wide 2-tile retreat kite (pure melee confirmed, !HasUndiscovered, no Necromancer):
        // ranged units with ap >= shootAP + 4 shoot first then retreat 2 tiles; Mentor retreats keeping Unleash+Summon (or Free Summon) AP!
        if (info.Enemies.len() > 0 && !F.Rollout.ServerOnline && F.FeatureSwitches.G70FlatRetreatKite && !inZoC && !_entity.getCurrentProperties().IsRooted
            && ::Time.getRound() == 1 && this.m.FlatRetreatDoneRound != 1
            && this.m.BlockedRound != 1 && this.m.MovedTileID == -1
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && F.isFlatRetreatKiteR1Active(info))
        {
            local flatPlan = F.findFlatRetreatKitePlan(this, _entity, info);
            if (flatPlan != null)
            {
                if (flatPlan.ShootFirst)
                    return ::Const.AI.Behavior.Score.Zero;
                if (("WaitForRear" in flatPlan) && flatPlan.WaitForRear)
                {
                    this.m.Mode = "wait";
                    return 575.0;
                }
                if (flatPlan.Tile != null && flatPlan.Tile.ID != myTile.ID)
                {
                    this.m.Mode = "flat_retreat_kite";
                    this.m.TargetTile = flatPlan.Tile;
                    return isCaster ? 4850.0 : 580.0;
                }
            }
            this.m.FlatRetreatDoneRound = 1;
        }

        // 0c. Gen 86.1 High-Ground Line Regroup & Shield Crest Anchor:
        //   (1) pull flat-ground brothers protruding ahead of our elevated line back onto/beside the ridge;
        //   (2) step elevated Shieldbearers forward onto the high-ground front crest in front of elevated non-shielded/ranged allies!
        if (!inZoC && !_entity.getCurrentProperties().IsRooted
            && ("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.TerrainMovedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            if (myTile.Level <= info.SquadMinLvl)
            {
                local hgRegroup = F.findHighGroundRegroupTile(this, _entity, info);
                if (hgRegroup != null && hgRegroup.Tile != null && hgRegroup.Tile.ID != myTile.ID)
                {
                    this.m.Mode = "terrain_anchor";
                    this.m.TargetTile = hgRegroup.Tile;
                    return hgRegroup.Score;
                }
            }
            else if (isShield)
            {
                local hgCrest = F.findHighGroundCrestShieldTile(this, _entity, info);
                if (hgCrest != null && hgCrest.Tile != null && hgCrest.Tile.ID != myTile.ID)
                {
                    this.m.Mode = "terrain_anchor";
                    this.m.TargetTile = hgCrest.Tile;
                    return hgCrest.Score;
                }
            }
        }

        // 1. Hold-line phase-1 Wait: hold formation when enemy has no or weaker ranged firepower.
        if (decision.Hold && !inZoC)
        {
            if (canWait && _entity.getActionPoints() >= 4)
            {
                // Lower than attacks/summons/ranged shots (~100-2500), higher than ai_idle (~1).
                this.m.Mode = "wait";
                return 45.0;
            }
            return ::Const.AI.Behavior.Score.Zero;
        }

        // Gen 86.2: When 0 enemies are currently visible (`info.Enemies.len() == 0`), opening terrain climbs (`0b`),
        // high-ground line regroup (`0c`), and hold-line wait (`1`) above already ran using `ObsEnemies` memory;
        // only fall through to fog ambush wait/shieldwall and stop before attack/engage behaviors below.
        if (info.Enemies.len() == 0)
        {
            if (F.FeatureSwitches.FoWParticles && (info.HasUndiscovered || info.FogDiscovered > 0))
            {
                local myT0 = _entity.getTile();
                local parts0 = F.getBeliefParticles(_entity, info);
                local hasCloseAmbush = false;
                local hasObsClose2 = false;
                foreach (p0 in parts0)
                {
                    local d0 = myT0 != null ? myT0.getDistanceTo(p0.Tile) : 99;
                    if ((("FromObs" in p0) && p0.FromObs) || d0 <= 5)
                        hasCloseAmbush = true;
                    if (("FromObs" in p0) && p0.FromObs && d0 <= 2)
                        hasObsClose2 = true;
                }
                if (hasCloseAmbush && myT0 != null && myT0.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) == 0)
                {
                    local isSh0 = ::BGP.hasShield(_entity);
                    if (!isSh0 && this.m.MovedTileID == -1 && canWait && _entity.getActionPoints() >= 4 && !_entity.getSkills().hasSkill("perk.rf_decisive"))
                    {
                        foreach (bro0 in info.Brothers)
                        {
                            if (bro0.getID() != _entity.getID() && !bro0.isTurnDone() && ::BGP.hasShield(bro0) && myT0.getDistanceTo(bro0.getTile()) <= 4)
                            {
                                this.m.Mode = "wait";
                                return 505.0;
                            }
                        }
                    }
                    if (isSh0 && hasObsClose2 && this.m.MovedTileID != -1 && _entity.getActionPoints() <= 5)
                    {
                        local sw0 = _entity.getSkills().getSkillByID("actives.shieldwall");
                        if (sw0 != null && !this.isSkillFailedThisRound(sw0) && !sw0.isHidden() && sw0.isUsable() && sw0.isAffordable() && !_entity.getSkills().hasSkill("effects.shieldwall"))
                        {
                            this.m.Mode = "shieldwall";
                            this.m.Skill = sw0;
                            return 850.0;
                        }
                    }
                }
            }
            // Gen 86.3: When HoldLine & High-Ground defense have released and the melee squad marches into fog (`Enemies.len() == 0`),
            // let Mentor safely follow 2-3 hexes behind the advancing melee pack instead of staying stranded on the old ridge!
            if (isCaster && !inZoC && !decision.Hold
                && !(("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef)
                && !_entity.getCurrentProperties().IsRooted
                && _entity.getActionPoints() >= 3
                && this.m.BlockedRound != ::Time.getRound()
                && this.m.KitedRound != ::Time.getRound()
                && this.m.CasterReposRound != ::Time.getRound()
                && this.m.MovedTileID == -1)
            {
                local fogFollowTile = F.findCasterRepositionTile(this, _entity, info);
                if (fogFollowTile != null && fogFollowTile.ID != myTile.ID)
                {
                    this.m.Mode = "caster_reposition";
                    this.m.TargetTile = fogFollowTile;
                    return 65.0;
                }
            }
            return ::Const.AI.Behavior.Score.Zero;
        }

        // 2. Non-shield melee brothers yield phase 1 to unacted nearby shieldbearers so tanks engage first.
        if (!isShield && !isRanged && !isCaster && !inZoC && canWait && _entity.getActionPoints() >= 4
            && F.hasUnactedShieldAlly(_entity, info))
        {
            this.m.Mode = "wait";
            return 500.0;
        }

        // 0b-g76. Gen 76 Plan A (`G76BFHeavyR12CounterWait`, 1:1 with `g76_heavy_r12_counter_wait = 2.0`):
        // Disciplined R1-R2 counter-charge Wait for unengaged Battle Forged heavy 2H melee (`bodyArmMax >= 200`)
        // when zero enemy shooters are visible and nearest visible enemy is 3..5 hexes away (O(1), zero FoW leakage!).
        if (F.FeatureSwitches.G76BFHeavyR12CounterWait && ::Time.getRound() <= 2
            && !inZoC && canWait && !isRanged && !isShield && !isCaster
            && !_entity.getFlags().has("isChief")
            && !_entity.getSkills().hasSkill("perk.rf_decisive")
            && _entity.getActionPoints() >= _entity.getActionPointsMax()
            && this.m.MovedTileID == -1
            && _entity.getSkills().hasSkill("perk.battle_forged")
            && _entity.getArmorMax(::Const.BodyPart.Body) >= 200
            && info.EnemyProjectileRanged <= 0.1)
        {
            local mh76 = _entity.getMainhandItem();
            if (mh76 != null && mh76.isItemType(::Const.Items.ItemType.TwoHanded))
            {
                local minED76 = 99;
                foreach (foe76 in info.Enemies)
                {
                    if (foe76.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local d76 = myTile.getDistanceTo(foe76.getTile());
                    if (d76 < minED76) minED76 = d76;
                }
                if (minED76 >= 3 && minED76 <= 5)
                {
                    ++F.Perf.G76BFWait;
                    this.m.Mode = "wait";
                    return 515.0;
                }
            }
        }

        // P12: Reforged Juggernaut Charge (`actives.rf_swordmaster_charge`) base policy
        if (F.FeatureSwitches.G82LivingTactics && !inZoC && !isRanged && !isCaster
            && !_entity.getCurrentProperties().IsRooted && _entity.getHitpointsPct() >= 0.55)
        {
            local chgSk = _entity.getSkills().getSkillByID("actives.rf_swordmaster_charge");
            if (chgSk != null && !this.isSkillFailedThisRound(chgSk) && !chgSk.isHidden() && chgSk.isUsable() && chgSk.isAffordable()
                && (_entity.getFatigueMax() - _entity.getFatigue()) >= chgSk.getFatigueCost() + 18)
            {
                local bestChgTile = null;
                local bestChgSc = 0.0;
                foreach (candT in F.tilesInRange(myTile, 1, 2))
                {
                    if (!candT.IsEmpty || ::Math.abs(candT.Level - myTile.Level) > 1 || this.hasNegativeTileEffect(candT, _entity))
                        continue;
                    if (!chgSk.isUsableOn(candT, myTile))
                        continue;
                    local dzC = candT.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    if (dzC == 0 || dzC > 2)
                        continue;
                    local adjFoesC = 0;
                    for (local dC = 0; dC < 6; ++dC)
                    {
                        if (!candT.hasNextTile(dC)) continue;
                        local ntC = candT.getNextTile(dC);
                        if (ntC.IsOccupiedByActor && !ntC.getEntity().isAlliedWith(_entity) && ::Math.abs(ntC.Level - candT.Level) <= 1)
                            ++adjFoesC;
                    }
                    if (adjFoesC > 0)
                    {
                        local scC = 25.0 + adjFoesC * 12.0 + candT.Level * 5.0 - ::Math.max(0, dzC - 1) * 10.0;
                        if (scC > bestChgSc) { bestChgSc = scC; bestChgTile = candT; }
                    }
                }
                if (bestChgTile != null)
                {
                    this.m.Mode = "planb_skill_target";
                    this.m.Skill = chgSk;
                    this.m.TargetTile = bestChgTile;
                    return 940.0;
                }
            }
        }

        // 0b-g76b. Gen 76 Plan A (`G76NecroDecapitate`, 1:1 with `g76_necro_decapitate = 1.0`):
        // When a visible Necromancer (or Raise Undead caster) is alive, Cleaver fighters proactively use
        // `actives.decapitate` against adjacent wounded non-skeleton undead (`hpPct <= 0.72`) to deny corpse raises!
        if (F.FeatureSwitches.G76NecroDecapitate && !isRanged && !isCaster)
        {
            local decSk76 = _entity.getSkills().getSkillByID("actives.decapitate");
            if (decSk76 != null && !this.isSkillFailedThisRound(decSk76) && !decSk76.isHidden() && decSk76.isUsable() && decSk76.isAffordable())
            {
                local hasNecro76 = false;
                foreach (eN76 in info.Enemies)
                {
                    if (eN76.ClassName == "necromancer" || eN76.getSkills().hasSkill("actives.raise_undead"))
                    {
                        hasNecro76 = true;
                        break;
                    }
                }
                if (hasNecro76)
                {
                    local bestDecTile = null;
                    local bestDecScore = -1.0;
                    foreach (eD76 in info.Enemies)
                    {
                        if (!eD76.getFlags().has("undead") || eD76.getFlags().has("skeleton")) continue;
                        if (eD76.getHitpointsPct() > 0.72) continue;
                        local ftD76 = eD76.getTile();
                        if (myTile.getDistanceTo(ftD76) > decSk76.getMaxRange()) continue;
                        if (!decSk76.isUsableOn(ftD76, myTile)) continue;
                        local scD = (1.0 - eD76.getHitpointsPct()) * 50.0 + (eD76.ClassName == "rf_zombie_hero" ? 20.0 : 0.0);
                        if (scD > bestDecScore)
                        {
                            bestDecScore = scD;
                            bestDecTile = ftD76;
                        }
                    }
                    if (bestDecTile != null)
                    {
                        ++F.Perf.G76Decap;
                        this.m.Mode = "g76_decapitate";
                        this.m.Skill = decSk76;
                        this.m.TargetTile = bestDecTile;
                        return 760.0;
                    }
                }
            }
        }

        // 2b. Player brother Role-Safe Rotation & Proactive Polearm Extraction (Gen 58):
        //   - Supports both `actives.rotation` and Reforged `actives.rf_dynamic_duo_shuffle`.
        //   - NEVER puts a 2-tile Polearm, Ranged, or Caster into enemy ZoC (`myZone > 0`), and NEVER lets a Reach-2/Ranged/Caster
        //     rotate itself into ZoC (except healthy Reach-2 emergency rescue of Mentor onto `myZone == 0`).
        //   - Proactively extracts a 2-tile Polearm or Ranged brother trapped in `allyZone >= 1` onto `myZone == 0` via an adjacent Shieldbearer!
        local rot = _entity.getSkills().getSkillByID("actives.rotation");
        if (rot == null || this.isSkillFailedThisRound(rot) || rot.isHidden() || !rot.isUsable() || !rot.isAffordable())
            rot = _entity.getSkills().getSkillByID("actives.rf_dynamic_duo_shuffle");
        local minRotHP = (isShield && info.IsPressure) ? 0.25 : 0.40;
        local canSelfEscRot = (isRanged || isCaster || (!isShield && _entity.getIdealRange() >= 2)) && inZoC;
        if (rot != null && !this.isSkillFailedThisRound(rot) && !rot.isHidden() && rot.isUsable() && rot.isAffordable()
            && (_entity.getHitpointsPct() >= minRotHP || canSelfEscRot) && !_entity.getCurrentProperties().IsRooted)
        {
            local myZone = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
            local myHP = _entity.getHitpointsPct();
            local myTotArm = 0;
            try { myTotArm = _entity.getArmor(::Const.BodyPart.Body) + _entity.getArmor(::Const.BodyPart.Head); } catch (eMArm) {}
            local selfReach2 = !isShield && _entity.getIdealRange() >= 2;
            local myHasSW = _entity.getSkills().hasSkill("effects.shieldwall");
            local bestRotTile = null;
            local bestRotScore = 0.0;
            for (local d = 0; d < 6; ++d)
            {
                if (!myTile.hasNextTile(d)) continue;
                local nt = myTile.getNextTile(d);
                if (!nt.IsOccupiedByActor || !rot.isUsableOn(nt)) continue;
                if (this.hasNegativeTileEffect(nt, _entity)) continue;
                local ally = nt.getEntity();
                if (ally == null || ::MSU.isNull(ally) || !ally.isAlive() || ally.isDying() || !ally.isAlliedWith(_entity)) continue;
                if (ally.getFaction() != ::Const.Faction.Player) continue;
                local allyZone = nt.getZoneOfControlCountOtherThan(ally.getAlliedFactions());
                local allyHP = ally.getHitpointsPct();
                local allyBodyArm = 0;
                local allyTotArm = 0;
                try {
                    allyBodyArm = ally.getArmor(::Const.BodyPart.Body);
                    allyTotArm = allyBodyArm + ally.getArmor(::Const.BodyPart.Head);
                } catch (eAArm) {}
                local isMentor = F.isCasterRole(ally);
                local allyIsRanged = F.isRangedRole(ally);
                local allyReach2 = !::BGP.hasShield(ally) && ally.getIdealRange() >= 2;
                local fragile = isMentor || allyIsRanged;
                local allyWantsZeroZoC = fragile || allyReach2;

                // Mode B (Self-Escape Rotation): engaged Ranged / Caster / threatened Reach-2 swaps out of ZoC onto an adjacent 0-ZoC
                // Shieldbearer / 1-tile frontliner, or (for Ranged / Caster) an armored healthy Reach-2 melee/banner ally!
                local allyFrontEscape = !allyIsRanged && !isMentor && !allyReach2
                    && (::BGP.hasShield(ally) || ally.getIdealRange() <= 1)
                    && allyHP >= 0.55;
                local allyArmoredReach2Escape = (isRanged || isCaster) && allyReach2
                    && !allyIsRanged && !isMentor
                    && allyHP >= 0.65 && allyTotArm >= 140;
                local selfEscapeRot = (isRanged || isCaster || (selfReach2 && (myHP < 0.65 || myZone >= 2)))
                    && myZone >= 1 && allyZone == 0
                    && (allyFrontEscape || allyArmoredReach2Escape)
                    && !ally.getSkills().hasSkill("effects.shieldwall")
                    && !ally.getSkills().hasSkill("effects.spearwall");
                if (selfEscapeRot)
                {
                    local sEsc = (isCaster ? 1260.0 : (isRanged ? 1160.0 : 960.0))
                        + (allyFrontEscape ? 0.0 : -25.0)
                        + myZone * 35.0 + allyHP * 40.0;
                    if (sEsc > bestRotScore) { bestRotScore = sEsc; bestRotTile = nt; }
                    continue;
                }

                // Never cancel our own active Shieldwall unless rescuing Mentor from immediate ZoC onto 0-ZoC!
                if (myHasSW && !(isMentor && allyZone >= 1 && myZone == 0))
                    continue;
                // Strictly require moving `ally` into a strictly safer tile (`myZone < allyZone`) — never swap 1-ZoC with 1-ZoC or pull Row-2 into ZoC!
                if (myZone >= allyZone)
                    continue;
                // Target Role Safety: NEVER put a 2-tile Polearm, Ranged, or Caster into `myZone > 0` (except emergency Mentor ZoC reduction)!
                if (allyWantsZeroZoC && myZone > 0 && !isMentor)
                    continue;
                // Self Role Safety: Ranged, Caster, and 2-tile Polearms never rotate themselves into `allyZone > 0`
                // except a healthy Reach-2 brother (`>= 65%` HP) at `myZone == 0` rescuing Mentor, or a healthy armored Reach-2 ally
                // (`>= 70%` HP, total armor >= 150) at `myZone == 0` extracting an adjacent `allyZone == 1` Ranged/Mentor ally!
                local reach2ExtractFragile = selfReach2 && myZone == 0 && myHP >= 0.70 && myTotArm >= 150
                    && allyZone == 1 && (allyIsRanged || isMentor);
                if ((isRanged || isCaster || selfReach2)
                    && !(selfReach2 && isMentor && myZone == 0 && myHP >= 0.65)
                    && !reach2ExtractFragile)
                    continue;
                // Do not pull an allied Shieldwall/Spearwall anchor out of position unless critically hurt (`< 38%` HP).
                if ((ally.getSkills().hasSkill("effects.shieldwall") || ally.getSkills().hasSkill("effects.spearwall")) && allyHP >= 0.38)
                    continue;

                local availFatRot = _entity.getFatigueMax() - _entity.getFatigue();
                local allyArmorCracked = allyBodyArm <= 35 && allyHP <= 0.65 && (allyZone >= 2 || !::BGP.hasShield(ally));
                local trueEmergRot = isMentor || allyIsRanged || allyHP < 0.42
                    || allyArmorCracked
                    || (!::BGP.hasShield(ally) && allyHP < 0.52 && (allyZone >= 2 || allyBodyArm < 60));
                local canDirectWalkStrikeSame = false;
                if (!trueEmergRot && myZone == 0 && !isRanged && !isCaster)
                {
                    local atkRot = F.cheapestMeleeSkill(_entity, true);
                    if (atkRot != null && !atkRot.isHidden() && atkRot.isUsable())
                    {
                        local curAPRot = _entity.getActionPoints();
                        local atkAPRot = ::Math.max(1, atkRot.getActionPointCost());
                        local rotSwings = (curAPRot >= rot.getActionPointCost() + atkAPRot)
                            ? ::Math.min(2, (curAPRot - rot.getActionPointCost()) / atkAPRot)
                            : 0;
                        local needSwings = ::Math.max(1, rotSwings);
                        local maxWalkAP = ::Math.min(4, curAPRot - atkAPRot);
                        if (maxWalkAP >= 2)
                        {
                            local navR = ::Tactical.getNavigator();
                            local navStR = F.navSettings(_entity, navR);
                            for (local df = 0; df < 6 && !canDirectWalkStrikeSame; ++df)
                            {
                                if (!nt.hasNextTile(df)) continue;
                                local ftR = nt.getNextTile(df);
                                if (!ftR.IsOccupiedByActor || ::Math.abs(nt.Level - ftR.Level) > 1) continue;
                                local feR = ftR.getEntity();
                                if (feR == null || ::MSU.isNull(feR) || !feR.isAlive() || feR.isDying()
                                    || feR.isAlliedWith(_entity) || feR.getMoraleState() == ::Const.MoraleState.Fleeing)
                                    continue;
                                for (local dw = 0; dw < 6; ++dw)
                                {
                                    if (!ftR.hasNextTile(dw)) continue;
                                    local wtR = ftR.getNextTile(dw);
                                    if (!wtR.IsEmpty || wtR.ID == myTile.ID || ::Math.abs(wtR.Level - ftR.Level) > 1) continue;
                                    if (this.hasNegativeTileEffect(wtR, _entity)) continue;
                                    if (!isShield && wtR.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 2) continue;
                                    if (!navR.findPath(myTile, wtR, navStR, 0)) continue;
                                    local cW = navR.getCostForPath(_entity, navStR, maxWalkAP, availFatRot);
                                    if (!cW.IsComplete || cW.End == null || cW.End.ID != wtR.ID || cW.ActionPointsRequired > maxWalkAP) continue;
                                    local effW = F.previewSkillCostsAfterMove(_entity, atkRot, cW);
                                    local apRemW = curAPRot - cW.ActionPointsRequired;
                                    if (apRemW >= effW.AP && availFatRot - cW.FatigueRequired >= effW.Fat)
                                    {
                                        local wSwings = ::Math.min(2, apRemW / ::Math.max(1, effW.AP));
                                        if (wSwings >= needSwings)
                                        {
                                            canDirectWalkStrikeSame = true;
                                            break;
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                if (!trueEmergRot && canDirectWalkStrikeSame)
                    continue;

                local proactivePoleExtract = isShield && myZone == 0 && myHP >= 0.50 && allyZone >= 1 && (
                    allyIsRanged
                    || (allyReach2 && (allyHP < 0.62 || allyBodyArm < 90 || allyZone >= 2)
                        && !canDirectWalkStrikeSame && availFatRot >= rot.getFatigueCost() + 18)
                );
                local tankSwapDying = isShield && myZone < allyZone && !::BGP.hasShield(ally) && allyZone >= 1
                    && ((myHP >= (info.IsPressure ? 0.30 : 0.60) && allyHP <= (info.IsPressure ? 0.52 : 0.45))
                        || (myZone == 0 && myHP >= 0.72 && allyArmorCracked));
                local favSaveTank = myHP >= 0.72 && myZone == 0 && allyZone >= 1
                    && ((!info.IsPressure && ::BGP.hasShield(ally) && allyHP <= 0.38 && allyZone >= 2)
                        || allyArmorCracked);

                if (isMentor || proactivePoleExtract || reach2ExtractFragile || tankSwapDying || favSaveTank || (myHP >= 0.58 && allyHP <= 0.46))
                {
                    local s = (isMentor ? 1250.0 : (fragile ? 980.0 : (proactivePoleExtract ? 945.0 : 900.0)))
                        + (1.0 - allyHP) * 180.0 + (allyZone - myZone) * 35.0;
                    if (s > bestRotScore) { bestRotScore = s; bestRotTile = nt; }
                }
            }
            if (bestRotTile != null)
            {
                this.m.Mode = "rotate_rescue";
                this.m.Skill = rot;
                this.m.TargetTile = bestRotTile;
                return bestRotScore;
            }
        }

        // 2b-1. Smart Throwing Net on high-threat elites, Mentor-breachers, or flanking melee threats.
        local netPlan = F.findBestNetTarget(_entity, info);
        if (netPlan != null && !this.isSkillFailedThisRound(netPlan.Skill))
        {
            this.m.Mode = "throw_net";
            this.m.Skill = netPlan.Skill;
            this.m.TargetTile = netPlan.Tile;
            return 1650.0;
        }

        // 2b-1b. Immediately re-equip primary weapon from bag if Mainhand is empty (e.g. right after a 2H backliner threw a backpack Net)
        // BEFORE considering unbagging a second net, so backliners never stay bare-handed or dump both nets without shooting!
        if (_entity.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) == null && this.m.SwapFailedRound != ::Time.getRound())
        {
            local reequipWep = F.findReequipMainWeapon(_entity, info);
            if (reequipWep != null)
            {
                this.m.Mode = "reequip_main";
                this.m.WeaponToEquip = reequipWep;
                return 1100.0;
            }
        }

        // 2b-1c. Smart backpack Throwing Net unbagging (including 2H Crossbow/Bow/Polearm backliners) when a high-threat target is in same-turn range!
        local bagNetPlan = (this.m.SwapFailedRound != ::Time.getRound()) ? F.findBagNetPlan(_entity, info) : null;
        if (bagNetPlan != null)
        {
            this.m.Mode = "unbag_net";
            this.m.WeaponToEquip = bagNetPlan.Net;
            return bagNetPlan.Score;
        }
        // 2b-1d. P8 (`Quick Hands` 0-AP stow offhand net -> `Double Grip` `+25%` melee damage when engaged with no net target!)
        if (F.FeatureSwitches.G82LivingTactics && inZoC && !isRanged && !isCaster && _entity.getActionPoints() >= 4
            && !(("BGP_StowTriedRound" in _entity.m) && _entity.m.BGP_StowTriedRound == ::Time.getRound()))
        {
            local itStow = _entity.getItems();
            local mhStow = itStow.getItemAtSlot(::Const.ItemSlot.Mainhand);
            local ohStow = itStow.getItemAtSlot(::Const.ItemSlot.Offhand);
            if (mhStow != null && mhStow.isItemType(::Const.Items.ItemType.MeleeWeapon) && !mhStow.isItemType(::Const.Items.ItemType.TwoHanded)
                && ohStow != null && (ohStow.getID() == "tool.throwing_net" || ohStow.getID() == "tool.reinforced_throwing_net")
                && F.emptyBagSlots(itStow) > 0 && itStow.getActionCost([ohStow]) == 0)
            {
                this.m.Mode = "planb_stow_offhand";
                this.m.WeaponToEquip = ohStow;
                return 895.0;
            }
        }

        // 2b-2. Step out of Miasma / Fire / negative tile effects (2-3 AP) for unengaged living brothers before shooting/casting/attacking!
        if (!inZoC && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1
            && this.hasNegativeTileEffect(myTile, _entity))
        {
            local cleanTile = F.findHazardEscapeTile(this, _entity, info);
            if (cleanTile != null && cleanTile.ID != myTile.ID)
            {
                this.m.Mode = "hazard_step";
                this.m.TargetTile = cleanTile;
                return isCaster ? 1500.0 : (isRanged ? 950.0 : 890.0);
            }
        }

        // 2c. Backline kiting retreat for Mentor (caster) or Ranged brothers when a live melee threat closes to <= 2 tiles or Mentor is exposed to heavy archers.
        if ((isCaster || isRanged) && !inZoC && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1)
        {
            local safeTile = F.findBacklineSafeTile(this, _entity, info);
            if (safeTile != null && safeTile.ID != myTile.ID)
            {
                this.m.Mode = "backline_kite";
                this.m.TargetTile = safeTile;
                if (isCaster)
                {
                    local threat = F.assessBacklineThreat(_entity, info);
                    local curArch = F.nearestEnemyArcherDist(myTile, info.Enemies);
                    local isGoblinPoisoned = _entity.getSkills().hasSkill("effects.goblin_poison");
                    local lowHpSniper = (_entity.getHitpointsPct() < 0.58 || (isGoblinPoisoned && _entity.getHitpointsPct() < 0.70))
                        && info.EnemyProjectileRanged >= 2.0
                        && curArch <= (info.EnemyProjectileRanged >= 5.0 ? 9 : 7);
                    local deepVolleyZone = (info.EnemyProjectileRanged >= 10.0 && curArch <= 6)
                        || (info.EnemyProjectileRanged >= 5.0 && curArch <= 5)
                        || (info.EnemyProjectileRanged >= 5.0 && curArch <= 7 && !F.hasRangedCoverAt(myTile, _entity, info.Enemies, 8));
                    // Threat-tiered Mentor kiting priority:
                    // - Urgent high melee threat (dist <= 2, swarm, or fragile/hurt) OR Mentor HP < 55% (or goblin-poisoned < 78%) inside sniper range:
                    //   2550-2600 (below Lich King & emergency reserve summon, ABOVE routine Curse/CE/Raise so wounded Mentor actually retreats!).
                    // - Inside 6 tiles of 5+ enemy shooters (saturated soft cover like Goblin24): 1750 (cheap 2-AP step back before casting Curse/Raise!).
                    // - Unscreened high melee threat at dist 3 OR healthy Mentor exposed without adjacent ranged cover: 1400.
                    // - Lone low-threat fodder at dist 2 (healthy armored/Nimble Mentor): 950 (cast impactful spells first, sidestep with leftover AP).
                    if (threat.UrgentHigh)
                        return 2600.0;
                    if (lowHpSniper)
                        return 2550.0;
                    if (deepVolleyZone)
                        return 1750.0;
                    if (threat.LowThreatClose && !threat.UnscreenedHigh3)
                        return 950.0;
                    return 1400.0;
                }
                local rThreat = F.assessBacklineThreat(_entity, info);
                return rThreat.UrgentHigh ? 960.0 : 820.0;
            }
        }

        // 2c-1. Gen 62 (`mentor_pre_summon_step`): R1-R2 safe 1-tile Mentor step toward the Frontline Threat Hotspot BEFORE summoning
        // when forward summon hexes are blocked OR on hilly maps (`curHd >= 6 && EnemyChargers < 2`), preserving full Unleash+Summon AP!
        if (isCaster && !inZoC && !_entity.getCurrentProperties().IsRooted && ::Time.getRound() <= 2
            && _entity.getActionPoints() >= _entity.getActionPointsMax()
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.KitedRound != ::Time.getRound()
            && this.m.CasterReposRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local preStepTile = F.findMentorPreSummonStepTile(this, _entity, info);
            if (preStepTile != null && preStepTile.ID != myTile.ID)
            {
                this.m.Mode = "caster_reposition";
                this.m.TargetTile = preStepTile;
                return 4800.0;
            }
        }

        // 2c-2. Critically wounded unshielded melee bro (<= 28% HP, free of ZoC) retreats behind healthy allies to survive!
        if (!inZoC && F.shouldWoundedRetreat(_entity, info)
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1)
        {
            local retreatTile = F.findWoundedRetreatTile(this, _entity, info);
            if (retreatTile != null && retreatTile.ID != myTile.ID)
            {
                this.m.Mode = "wounded_retreat";
                this.m.TargetTile = retreatTile;
                return 820.0;
            }
        }

        // 2d. Emergency Switch-to-Melee for ranged brothers caught in melee ZoC with a backup melee weapon in bag.
        if (isRanged && inZoC && _entity.isArmedWithRangedWeapon() && this.m.SwapFailedRound != ::Time.getRound()
            && !_entity.getSkills().hasSkill("actives.footwork") && !_entity.getSkills().hasSkill("actives.rf_move_under_cover"))
        {
            local backup = F.findBestBagMeleeWeapon(_entity);
            if (backup != null)
            {
                local itemsSM = _entity.getItems();
                local curMain = itemsSM.getItemAtSlot(::Const.ItemSlot.Mainhand);
                local curOff = itemsSM.getItemAtSlot(::Const.ItemSlot.Offhand);
                local needDropOff = (curOff != null && backup.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                local swapList = [];
                if (curMain != null) swapList.push(curMain);
                if (needDropOff) swapList.push(curOff);
                swapList.push(backup);
                if (itemsSM.isActionAffordable(swapList) && (curMain == null || !needDropOff || F.emptyBagSlots(itemsSM) > 0))
                {
                    this.m.Mode = "switch_melee";
                    this.m.WeaponToEquip = backup;
                    return 780.0;
                }
            }
        }

        // 2d-0. Restore primary ranged weapon from bag once out of ZoC and safe (after backline_kite already cleared dist <= 2 threats!),
        // preventing Vanilla SwitchToRanged (`isOpponentTooClose` + `EngageMelee=0`) from stranding archers with a 1H backup sword!
        if (isRanged && !inZoC && !_entity.isArmedWithRangedWeapon() && !agent.getIntentions().IsChangingWeapons
            && this.m.SwapFailedRound != ::Time.getRound())
        {
            local restoreRng = F.findReequipMainWeapon(_entity, info, true);
            if (restoreRng != null)
            {
                this.m.Mode = "reequip_main";
                this.m.WeaponToEquip = restoreRng;
                return 795.0;
            }
        }

        // 2d-0b. Out-of-Range Safe Reload: when a safe ranged brother holds an UNLOADED Crossbow/Handgonne out of firing range,
        // reload immediately (4 AP) so leftover AP can step forward into range instead of idling unloaded!
        if (isRanged && !inZoC && _entity.isArmedWithRangedWeapon() && !F.hasRangedShotAvailable(_entity, info.Enemies))
        {
            local rwOut = _entity.getMainhandItem();
            local isUnloadedOut = false;
            try { if (rwOut != null && ("isLoaded" in rwOut) && !rwOut.isLoaded()) isUnloadedOut = true; } catch (eRO) {}
            if (isUnloadedOut)
            {
                local relOut = _entity.getSkills().getSkillByID("actives.reload_bolt");
                if (relOut == null) relOut = _entity.getSkills().getSkillByID("actives.reload_handgonne");
                if (relOut != null && !this.isSkillFailedThisRound(relOut) && !relOut.isHidden() && relOut.isUsable() && relOut.isAffordable())
                {
                    this.m.Mode = "planb_recover";
                    this.m.Skill = relOut;
                    return 785.0;
                }
            }
        }

        // 2d-1b. Late-battle Out-of-Ammo Melee Join: when a ranged brother has 0 ranged ammo left anywhere
        // and enemies are wounded/routing/late-battle, swap to backup melee weapon and join the surround!
        if (isRanged && !inZoC && _entity.isArmedWithRangedWeapon() && this.m.SwapFailedRound != ::Time.getRound()
            && F.shouldOutOfAmmoJoinMelee(_entity, info))
        {
            local backup = F.findBestBagMeleeWeapon(_entity);
            if (backup != null)
            {
                local items = _entity.getItems();
                local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
                local curOff = items.getItemAtSlot(::Const.ItemSlot.Offhand);
                local needDropOff = (curOff != null && backup.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                local swapList = [];
                if (curMain != null) swapList.push(curMain);
                if (needDropOff) swapList.push(curOff);
                swapList.push(backup);
                if (items.isActionAffordable(swapList) && (!needDropOff || F.emptyBagSlots(items) > 0))
                {
                    this.m.Mode = "out_of_ammo_melee";
                    this.m.WeaponToEquip = backup;
                    return 720.0;
                }
            }
        }

        // 2d-2. Smart Crossbow/Bow <-> Throwing weapon swap for hybrid ranged brothers (perk.rf_hybridization / Quick Hands).
        if (isRanged && !inZoC && this.m.SwapFailedRound != ::Time.getRound())
        {
            if (this.m.HybridSwapRound != ::Time.getRound())
            {
                this.m.HybridSwapRound = ::Time.getRound();
                this.m.HybridSwapCount = 0;
            }
            if (this.m.HybridSwapCount < 2)
            {
                local hSwap = F.findHybridRangedSwap(_entity, info);
                if (hSwap != null && (hSwap.EmptyBundle || this.m.HybridSwapCount == 0))
                {
                    this.m.Mode = "hybrid_ranged_swap";
                    this.m.WeaponToEquip = hSwap.Weapon;
                    return hSwap.Score;
                }
            }
        }

        // 2e. Gen 56.1+ Sniper Crossbow Take Aim (zeroes cover penalty & friendly fire):
        // Allow whenever AP-lossless: either full `Take Aim + Shoot + Reload` (>= 9 AP) OR post-Reload `Take Aim + Shoot` (5..6 AP, where a 2nd Reload cannot fit),
        // keeping `+ 24` stamina headroom, skipping Hybrid Crossbow+Thrower 2..3-tile Javelin sweet spot, and targeting obstructed HVTs (including armored 2H/polearms!).
        if (isRanged && !inZoC && _entity.getActionPoints() >= 5 && !_entity.getSkills().hasSkill("effects.rf_take_aim")
            && F.nearestLiveBacklineThreatDist(_entity, info.Enemies) > 2)
        {
            local skipHybridBurst = false;
            if (_entity.getSkills().hasSkill("perk.rf_hybridization") || _entity.getSkills().hasSkill("perk.quick_hands"))
            {
                local hasBagThrow = false;
                foreach (bi in _entity.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                {
                    if (bi == null) continue;
                    try {
                        if (bi.isWeaponType(::Const.Items.WeaponType.Throwing) && bi.getAmmo() > 0)
                        {
                            hasBagThrow = true;
                            break;
                        }
                    } catch (e) {}
                }
                if (hasBagThrow)
                {
                    local vis = _entity.getCurrentProperties().getVision();
                    foreach (foe in info.Enemies)
                    {
                        if (foe.getMoraleState() == ::Const.MoraleState.Fleeing || foe.getFlags().has("skeleton")) continue;
                        local ft = foe.getTile();
                        local d = myTile.getDistanceTo(ft);
                        if (d >= 2 && d <= 3 && myTile.hasLineOfSightTo(ft, vis))
                        {
                            skipHybridBurst = true;
                            break;
                        }
                    }
                }
            }
            local takeAim = skipHybridBurst ? null : _entity.getSkills().getSkillByID("actives.rf_take_aim");
            local shoot = _entity.getSkills().getSkillByID("actives.shoot_bolt");
            local relBolt = _entity.getSkills().getSkillByID("actives.reload_bolt");
            local relAP = relBolt != null ? relBolt.getActionPointCost() : 4;
            local curAPTA = _entity.getActionPoints();
            local taAP = takeAim != null ? takeAim.getActionPointCost() : 2;
            local shAP = shoot != null ? shoot.getActionPointCost() : 3;
            local taApLossless = (curAPTA >= taAP + shAP) && (curAPTA >= taAP + shAP + relAP || curAPTA < shAP + relAP);
            local availFat = _entity.getFatigueMax() - _entity.getFatigue();
            if (taApLossless && takeAim != null && shoot != null && !this.isSkillFailedThisRound(takeAim) && !takeAim.isHidden() && takeAim.isUsable() && takeAim.isAffordable()
                && !shoot.isHidden() && shoot.isUsable() && shoot.isAffordable()
                && availFat >= takeAim.getFatigueCost() + shoot.getFatigueCost() + 24)
            {
                local hasBlockedHVT = false;
                local hasCleanHVT = false;
                local maxRng = shoot.getMaxRange();
                foreach (foe in info.Enemies)
                {
                    if (foe.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    local ft = foe.getTile();
                    local dist = myTile.getDistanceTo(ft);
                    if (dist < 2 || dist > maxRng + ::Math.max(0, myTile.Level - ft.Level) || !shoot.isUsableOn(ft, myTile)) continue;
                    local fs = foe.getSkills();
                    local isPriest = fs.hasSkill("actives.horror") || fs.hasSkill("actives.miasma");
                    if (foe.getFlags().has("skeleton") && !isPriest) continue;
                    if (foe.ClassName == "rf_banshee" || foe.ClassName == "ghost") continue;
                    local foeProf = F.getUnitDynamicProfile(foe);
                    local isSniperHVT = isPriest || foe.isArmedWithRangedWeapon() || foeProf.HasProjectileRanged
                        || foeProf.IsCaster || foeProf.IsCommandSupport
                        || foe.getHitpointsPct() <= 0.50
                        || (!foe.isArmedWithShield() && (foeProf.Has2HMelee || foeProf.MaxMeleeReach >= 2 || foe.getIdealRange() >= 2 || F.isFragileHighThreat(foe, info)));
                    if (!isSniperHVT) continue;
                    local blocked = false;
                    try {
                        blocked = ::Const.Tactical.Common.getBlockedTiles(myTile, ft, _entity.getFaction()).len() > 0;
                    } catch (e) {
                        for (local d = 0; d < 6; ++d)
                        {
                            if (!ft.hasNextTile(d)) continue;
                            local bt = ft.getNextTile(d);
                            if (bt.IsOccupiedByActor && bt.getDistanceTo(myTile) < dist) { blocked = true; break; }
                        }
                    }
                    if (blocked) hasBlockedHVT = true;
                    else hasCleanHVT = true;
                }
                if (hasBlockedHVT && !hasCleanHVT)
                {
                    this.m.Mode = "take_aim";
                    this.m.Skill = takeAim;
                    return 620.0;
                }
            }
        }

        // 2f. Gen 70 (P2v5): Pure O(1) zero-shot-loss safe 1-tile step before shooting for ranged units
        // (climb hill +10%, clear cover +18%, outer-range close, or thrower d=4->3 sweet spot), scored strictly above AttackBow (~100-450).
        if (F.FeatureSwitches.G70RangedMoveThenShoot && isRanged && !isCaster && !inZoC
            && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.RangedPreStepRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local rPreTile = F.findRangedMoveThenShootTile(this, _entity, info);
            if (rPreTile != null && rPreTile.ID != myTile.ID)
            {
                this.m.Mode = "ranged_pre_step";
                this.m.TargetTile = rPreTile;
                return 610.0;
            }
        }

        // 3. Shieldbearer urgent Mentor/backline peel intercept ONLY (routine frontline engagement uses Vanilla+Reforged `ai_engage_melee`!).
        local interceptPlan = null;
        if (isShield && !inZoC && !_entity.getCurrentProperties().IsRooted
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound()
            && F.hasBacklineBreach(info))
        {
            interceptPlan = F.findShieldInterceptTile(this, _entity, info);
        }

        if (interceptPlan != null && interceptPlan.Urgent
            && interceptPlan.Tile.ID != myTile.ID && interceptPlan.Tile.ID != this.m.MovedTileID)
        {
            this.m.Mode = "vanguard_move";
            this.m.TargetTile = interceptPlan.Tile;
            return 885.0;
        }

        // 3a. Early Spearwall opener against approaching unengaged, unscreened non-charger melee enemies.
        if (isShield && !inZoC && !info.IsCrushing && !_entity.getSkills().hasSkill("effects.spearwall") && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !F.isFlatRetreatKiteR1Active(info) && !F.isOpeningFallbackActiveFor(_entity, info)
            && this.m.FlatRetreatDoneRound != ::Time.getRound()
            && info.EnemyProjectileRanged < 3.0 && ::Time.getRound() <= 3)
        {
            local spw = _entity.getSkills().getSkillByID("actives.spearwall");
            if (spw != null && !this.isSkillFailedThisRound(spw) && !spw.isHidden() && spw.isUsable() && spw.isAffordable())
            {
                local spwPot = F.evaluateSpearwallPotential(_entity, info);
                local localChargers = F.countLocalUnengagedChargers(_entity, info.Enemies, 5);
                local availFat = _entity.getFatigueMax() - _entity.getFatigue();
                if (spwPot.OpenFacingHexes >= 1 && spwPot.UnscreenedTotal >= 2
                    && (info.EngagedBrothers == 0 || spwPot.UnscreenedDist2 >= 1)
                    && localChargers <= 1 && availFat >= spw.getFatigueCost() + 24)
                {
                    this.m.Mode = "spearwall";
                    this.m.Skill = spw;
                    return 870.0;
                }
            }
        }

        // 3b. Uphill-bait stand-off & Initiative-aware Shieldbearer Wait:
        // When no equal-elevation intercept exists and uphill melee/polearm enemies sit above us:
        //   - If enemy archers already shot in Phase 1 (wait_shield_read), wait first so uphill enemies step down before we commit!
        //   - Otherwise step cleanly to dist 2 from uphill 1-tile melee (dist 3 from uphill 2-tile polearms) retaining Shieldwall AP!
        local uphillBaitPlan = null;
        if (!inZoC && !isRanged && !isCaster && !info.IsCrushing && !_entity.getCurrentProperties().IsRooted
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound())
        {
            uphillBaitPlan = F.findUphillBaitTile(this, _entity, info);
        }

        // If Shieldbearer can safely wait in Phase 1 (0 unacted enemy archers left!) before moving/shieldwalling, read enemy movement first!
        if (isShield && !inZoC && tacticalWait != null && tacticalWait.Reason == "wait_shield_read")
        {
            this.m.Mode = "wait";
            return tacticalWait.Score;
        }

        // Shieldbearer uphill-bait step (move to dist 2 vs 1-tile uphill melee / dist 3 vs uphill polearm, then follow up with Shieldwall!).
        if (isShield && uphillBaitPlan != null && !uphillBaitPlan.HoldHere
            && uphillBaitPlan.Tile.ID != myTile.ID && uphillBaitPlan.Tile.ID != this.m.MovedTileID
            && this.m.UphillBaitRound != ::Time.getRound())
        {
            this.m.Mode = "uphill_bait";
            this.m.TargetTile = uphillBaitPlan.Tile;
            return 840.0;
        }

        // 3c. Reforged Shield Bash on undazed heavy melee threats (once per round).
        if (isShield && inZoC && _entity.getHitpointsPct() >= 0.45 && this.m.BashedRound != ::Time.getRound())
        {
            local bash = _entity.getSkills().getSkillByID("actives.rf_shield_bash");
            if (bash != null && !this.isSkillFailedThisRound(bash) && !bash.isHidden() && bash.isUsable() && bash.isAffordable())
            {
                local sw = _entity.getSkills().getSkillByID("actives.shieldwall");
                local hasSW = _entity.getSkills().hasSkill("effects.shieldwall");
                local meleeAdj = F.countDangerousMeleeAdjacent(_entity, info.Enemies);
                local availFat = _entity.getFatigueMax() - _entity.getFatigue();
                local canFollowSW = hasSW
                    || (meleeAdj <= 1 && availFat >= bash.getFatigueCost() + 18)
                    || (sw != null && !sw.isHidden() && sw.isUsable()
                        && _entity.getActionPoints() >= bash.getActionPointCost() + sw.getActionPointCost()
                        && availFat >= bash.getFatigueCost() + sw.getFatigueCost() + 14);
                if (canFollowSW)
                {
                    local bestBashTile = null;
                    local bestBashScore = 0.0;
                    foreach (foe in info.Enemies)
                    {
                        if (!F.isHeavyMeleeThreat(foe)) continue;
                        if (foe.getCurrentProperties().IsImmuneToDaze || foe.getSkills().hasSkill("effects.dazed")) continue;
                        if (!foe.getSkills().hasSkill("racial.champion") && foe.getHitpointsPct() < 0.35) continue;
                        local ft = foe.getTile();
                        if (myTile.getDistanceTo(ft) != 1 || !bash.isUsableOn(ft, myTile)) continue;
                        local hit = 0;
                        try { hit = bash.getHitchance(foe); } catch (e) {}
                        if (hit < 50) continue;
                        local stB = F.enemyLiveStats(foe);
                        local sc = hit + (foe.getSkills().hasSkill("racial.champion") ? 45.0 : 20.0) + (foe.getHitpointsPct() >= 0.50 ? 15.0 : 0.0);
                        // Prioritize dazing enemies BEFORE they act this round, especially high relative hit-chance attackers!
                        if (stB.CanActThisRound) sc += (stB.TurnsUntil <= 3 ? 28.0 : 18.0);
                        else sc -= 20.0;
                        if (F.enemyEffectiveHitOn(foe, _entity) >= 50) sc += 14.0;
                        if (sc > bestBashScore) { bestBashScore = sc; bestBashTile = ft; }
                    }
                    if (bestBashTile != null)
                    {
                        this.m.Mode = "shield_bash";
                        this.m.Skill = bash;
                        this.m.TargetTile = bestBashTile;
                        // Higher than Shieldwall (900) when we still have AP to Bash (4 AP) + Shieldwall (4 AP) in the same turn!
                        return 915.0;
                    }
                }
            }
        }

        // 4. Gen 42 Expected-Damage Shieldwall (accounts for enemy target selection toward lowest-MDef allies in reach,
        // 5% hit-chance floor, weapon expected damage, and opportunity cost of skipping attacks!).
        // Skipped when peeling an enemy currently engaged in melee with Mentor so the shieldbearer attacks immediately.
        if (isShield && !_entity.getSkills().hasSkill("effects.shieldwall") && !F.isPeelingMentorMelee(_entity, info))
        {
            local sw = _entity.getSkills().getSkillByID("actives.shieldwall");
            if (sw != null && !this.isSkillFailedThisRound(sw) && !sw.isHidden() && sw.isUsable() && sw.isAffordable())
            {
                local meleeAdj = F.countDangerousMeleeAdjacent(_entity, info.Enemies);
                local meleeWithin2 = F.countDangerousMeleeWithin(_entity, info.Enemies, 2);
                local zone = myTile.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                local lowHP = _entity.getHitpointsPct() <= 0.45;
                local lowArm = _entity.getArmor(::Const.BodyPart.Body) <= 45;
                local justIntercepted = this.m.MovedTileID != -1;
                local rootedUnderFire = _entity.getCurrentProperties().IsRooted && meleeAdj == 0 && info.EnemyProjectileRanged >= 4.0 && _entity.getActionPoints() <= 5;
                local isHeavyShieldBruiser = (_entity.getHitpointsMax() >= 150);
                local uphillBaitSW = (zone == 0 && uphillBaitPlan != null && uphillBaitPlan.HoldHere && uphillBaitPlan.NeedsShieldwall);

                local swEV = F.evaluateShieldwallEV(_entity, sw, info);
                local atkSW = F.cheapestMeleeSkill(_entity);
                local canAtkNow = (atkSW != null && F.hasAdjacentTarget(_entity, atkSW, info.Enemies));
                local availFatSW = _entity.getFatigueMax() - _entity.getFatigue();
                local canComboSW = canAtkNow
                    && _entity.getActionPoints() >= atkSW.getActionPointCost() + sw.getActionPointCost()
                    && availFatSW >= atkSW.getFatigueCost() + sw.getFatigueCost();

                local needSW = false;
                if (rootedUnderFire || uphillBaitSW)
                {
                    needSW = (swEV.DmgSaved >= 6.0 || info.EnemyProjectileRanged >= 4.0);
                }
                else if (zone == 0)
                {
                    // Gen 70 (P1v2): Shieldbearer who stepped forward as R1 arrow-bait raises Shieldwall in Phase 2 to absorb ranged volleys!
                    if (F.FeatureSwitches.G70R1ShieldBait && ::Time.getRound() == 1
                        && this.m.RangedBaitSteppedRound == 1 && _entity.isWaitActionSpent()
                        && availFatSW >= sw.getFatigueCost() + 18
                        && info.EnemyProjectileRanged >= 2.5
                        && (info.HoldLine || info.EnemyProjectileRanged >= 4.0 || _entity.getActionPoints() <= 5))
                    {
                        needSW = true;
                    }
                    // Pre-contact Shieldwall ONLY when meaningful incoming damage is actually expected on THIS shieldbearer
                    // (never burn 4 AP + 20 Fat on Round 1 when enemy melee is far away and enemy crossbows cannot even reach!).
                    else if (!isHeavyShieldBruiser)
                    {
                        if ((info.HoldLine && meleeWithin2 >= 2)
                            || (meleeWithin2 >= 1 && swEV.DmgSaved >= 9.0)
                            || swEV.DmgSaved >= 12.0
                            || swEV.RangedDmgSaved >= 7.5)
                            needSW = true;
                    }
                    else if (meleeWithin2 >= 2 && swEV.DmgSaved >= 16.0)
                    {
                        needSW = true;
                    }
                }
                else if (meleeAdj > 0)
                {
                    // Engaged in melee: decide strictly by Expected Damage Saved (accounting for enemy aggro diversion
                    // onto lower-MDef allies and the 5% hit-chance floor!).
                    local curHP = ::Math.maxf(1.0, _entity.getHitpoints().tofloat());
                    local lethalRisk = (swEV.DmgNoSW >= curHP * 0.42) || ((lowHP || lowArm) && swEV.DmgSaved >= 10.0);
                    if (lethalRisk && swEV.DmgSaved >= 8.0)
                    {
                        needSW = true;
                    }
                    else if (isHeavyShieldBruiser)
                    {
                        // Heavy-HP offensive shield bruiser (e.g. Orc Warrior): only Shieldwall when enemies are actually focused on us
                        // and Shieldwall saves high expected damage (higher bar when fatigued and sacrificing our ONLY attack!).
                        local bar = canComboSW ? 24.0 : 34.0;
                        if (swEV.DmgSaved >= bar || (swEV.FocusedThreats >= 2 && swEV.DmgSaved >= 18.0))
                            needSW = true;
                    }
                    else
                    {
                        // Standard shield tank: require genuine expected damage saved (if adjacent enemies will hit a softer ally
                        // or our MDef already floors them at 5%, DmgSaved drops below threshold -> swing twice instead!).
                        local bar = canComboSW ? 13.0 : 19.0;
                        if (info.IsPressure && !_entity.getFlags().has("undead")
                            && (("AllyFragileMorale" in info && info.AllyFragileMorale >= 0.28)
                                || (!("HasNecroMentor" in info && info.HasNecroMentor) && _entity.getHitpointsPct() < 0.75)))
                            bar *= 0.85;
                        if (swEV.DmgSaved >= bar || (swEV.FocusedThreats >= 2 && swEV.DmgSaved >= 10.0))
                            needSW = true;
                    }
                }

                // Skip Shieldwall in CRUSHING blitz mode when healthy facing <= 2 enemies,
                // or in a 1v1 last-enemy duel (breaks Knight vs Knight Shieldwall stalemates!).
                if (needSW && info.IsCrushing && _entity.getHitpointsPct() >= 0.50 && meleeAdj <= 2)
                    needSW = false;
                if (needSW && inZoC && info.ActiveEnemies == 1 && meleeAdj == 1
                    && _entity.getHitpointsPct() >= 0.45 && _entity.getArmor(::Const.BodyPart.Body) >= 40)
                    needSW = false;
                if (needSW && inZoC && meleeAdj == 1 && _entity.getHitpointsPct() >= 0.78
                    && (_entity.getArmor(::Const.BodyPart.Body) + _entity.getArmor(::Const.BodyPart.Head) >= 180
                        || (_entity.getArmorMax(::Const.BodyPart.Body) > 0
                            && _entity.getArmor(::Const.BodyPart.Body) >= _entity.getArmorMax(::Const.BodyPart.Body) * 0.70)))
                {
                    local soleFoeF = null;
                    local myTF = _entity.getTile();
                    foreach (fF in info.Enemies)
                    {
                        if (!F.isDangerousMeleeEnemy(fF)) continue;
                        if (myTF.getDistanceTo(fF.getTile()) == 1 && ::Math.abs(myTF.Level - fF.getTile().Level) <= 1)
                        { soleFoeF = fF; break; }
                    }
                    if (soleFoeF != null)
                    {
                        local fSksF = soleFoeF.getSkills();
                        local fWepF = soleFoeF.getMainhandItem();
                        local isBurstF = fSksF.hasSkill("racial.champion")
                            || fSksF.hasSkill("effects.berserker_rage")
                            || fSksF.hasSkill("racial.unhold")
                            || (!::BGP.hasShield(soleFoeF) && fWepF != null && fWepF.isItemType(::Const.Items.ItemType.TwoHanded)
                                && (fWepF.m.RegularDamage + fWepF.m.RegularDamageMax) >= 115);
                        if (!isBurstF && F.enemyEffectiveHitOn(soleFoeF, _entity) <= 45)
                            needSW = false;
                    }
                }
                if (needSW && inZoC && !canComboSW && meleeAdj <= 2 && !lowHP && ::Time.getRound() >= 8)
                {
                    local unshieldedAllies = 0;
                    foreach (bro in info.Brothers)
                        if (bro.getID() != _entity.getID() && !::BGP.hasShield(bro)) ++unshieldedAllies;
                    if ((unshieldedAllies == 0 && swEV.DmgSaved < 42.0) || (unshieldedAllies <= 1 && swEV.DmgSaved < 28.0))
                        needSW = false;
                }

                if (needSW)
                {
                    local attackFirst = meleeAdj > 0 && !lowHP && F.shouldShieldbearerAttackFirst(_entity, sw, info.Enemies, meleeAdj);
                    if (!attackFirst)
                    {
                        this.m.Mode = "shieldwall";
                        this.m.Skill = sw;
                        return 900.0;
                    }
                }
            }
        }

        // 4b. Indomitable under heavy melee pressure or incoming chargers.
        if (!isRanged && !isCaster && !_entity.getSkills().hasSkill("effects.indomitable"))
        {
            local indom = _entity.getSkills().getSkillByID("actives.indomitable");
            if (indom != null && !this.isSkillFailedThisRound(indom) && !indom.isHidden() && indom.isUsable() && indom.isAffordable())
            {
                if (inZoC)
                {
                    local meleeAdj = F.countDangerousMeleeAdjacent(_entity, info.Enemies);
                    local heavyAdj = F.hasHeavyMeleeAdjacent(_entity, info.Enemies);
                    local atk = F.cheapestMeleeSkill(_entity);
                    local hasSW = _entity.getSkills().hasSkill("effects.shieldwall");
                    // Only combine attack + Indomitable when weapon AP and Indomitable AP fit in one turn.
                    local canComboWithAtk = atk != null && (_entity.getActionPointsMax() >= atk.getActionPointCost() + indom.getActionPointCost());
                    local lowHP = _entity.getHitpointsPct() <= (isShield ? 0.50 : (canComboWithAtk ? 0.65 : 0.45));
                    local needIndom = lowHP || (hasSW ? meleeAdj >= 3 : (canComboWithAtk ? (meleeAdj >= 2 || (heavyAdj && _entity.getHitpointsPct() <= 0.80))
                                                                                         : (meleeAdj >= 3 && _entity.getHitpointsPct() <= 0.70)));
                    if (needIndom && !(info.EnemyProjectileRanged >= 4.0 && _entity.getHitpointsPct() <= 0.55))
                    {
                        if (F.hasThreatBeforeNextTurn(_entity, info.Enemies).Count == 0)
                            needIndom = false;
                    }
                    if (needIndom)
                    {
                        local attackFirst = false;
                        if (!lowHP && !hasSW && atk != null)
                        {
                            local availFat = _entity.getFatigueMax() - _entity.getFatigue();
                            if (F.hasAdjacentTarget(_entity, atk, info.Enemies)
                                && _entity.getActionPoints() >= atk.getActionPointCost() + indom.getActionPointCost()
                                && availFat >= atk.getFatigueCost() + indom.getFatigueCost())
                                attackFirst = true;
                        }
                        if (!attackFirst)
                        {
                            this.m.Mode = "indomitable";
                            this.m.Skill = indom;
                            return 880.0;
                        }
                    }
                }
                else if ((info.HoldLine || (isShield && _entity.getActionPoints() <= 5))
                    && F.hasIncomingChargerWithin(_entity, info.Enemies, 3))
                {
                    // Pre-cast Indomitable ONLY while holding line or with leftover <= 5 AP on a Shieldbearer (never paralyze unengaged 2H/Duelist DPS from walking in to kill Orcs!).
                    local atk = F.cheapestMeleeSkill(_entity);
                    local canHitNow = atk != null && F.hasAdjacentTarget(_entity, atk, info.Enemies);
                    if (!canHitNow)
                    {
                        this.m.Mode = "indomitable";
                        this.m.Skill = indom;
                        return 860.0;
                    }
                }
            }
        }

        // 4b-2. Initiative & Turn-Order Tactical Wait (safe in-ZoC armor-strip/surround combo wait, buff-expire wait,
        // unengaged surround/focus-fire wait, first-strike/uphill bait wait, or ranged wait-for-range):
        // Runs strictly AFTER rescues, nets, kiting, Mentor peels, Shield Bash, Shieldwall, Indomitable, and Spearwall!
        if (tacticalWait != null)
        {
            this.m.Mode = "wait";
            return tacticalWait.Score;
        }
        // Anti-Riposte in-ZoC Wait / Hold-Pass fallback: when every reachable melee target is an active Riposte trap
        // at unsafe hit chance (and no higher-priority rescue/Shieldwall/stance-breaker fired), Wait in Phase 1 or
        // cleanly end turn in place in Phase 2 instead of swinging into Riposte or walking out of ZoC into AoO!
        if (inZoC && !isRanged && !isCaster && F.allInRangeMeleeBlockedByRiposte(_entity, info))
        {
            if (canWait && !_entity.getSkills().hasSkill("perk.rf_decisive"))
            {
                this.m.Mode = "wait";
                return 545.0;
            }
            this.m.Mode = "planb_hold_pass";
            this.m.Skill = null;
            return 540.0;
        }

        // 4c. High-priority terrain positioning (climb high ground or leave Swamp/bad terrain) BEFORE waiting/holding (at most once per round).
        // Gen 44: Never hijack an actor who already moved this turn (unless escaping Swamp), never hijack mid-battle R3+ melee out of combat,
        // and never interrupt a ranged actor needing Reload or already shooting from high ground!
        local terrainPlan = null;
        local allowTerrainAnchor = !inZoC && !_entity.getCurrentProperties().IsRooted
            && (info.EnemyMiasmaPriests == 0 || myTile.IsBadTerrain) && ::Time.getRound() < 10
            && (_entity.getActionPoints() >= _entity.getActionPointsMax() || myTile.IsBadTerrain)
            && ((!info.IsCrushing && !(("EndgameMopUp" in info) && info.EndgameMopUp)) || myTile.IsBadTerrain)
            && !(::Time.getRound() <= 2 && info.OpeningPlan != null && info.OpeningPlan.Mode != "NONE" && !myTile.IsBadTerrain)
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.TerrainMovedRound != ::Time.getRound()
            && this.m.MovedTileID == -1;
        if (allowTerrainAnchor && !isRanged && !isCaster && (::Time.getRound() >= 3 || info.EngagedBrothers > 0) && !myTile.IsBadTerrain && !info.HoldLine)
            allowTerrainAnchor = false;
        if (allowTerrainAnchor && isRanged && !myTile.IsBadTerrain)
        {
            local rw = _entity.getMainhandItem();
            local unloaded = false;
            try { if (rw != null && ("isLoaded" in rw) && !rw.isLoaded()) unloaded = true; } catch (e) {}
            if (unloaded || (myTile.Level >= 1 && F.hasRangedShotAvailable(_entity, info.Enemies)))
                allowTerrainAnchor = false;
        }
        if (allowTerrainAnchor)
        {
            terrainPlan = F.findTacticalTerrainTile(this, _entity, info);
            if (terrainPlan != null && terrainPlan.HighPriority && terrainPlan.Tile.ID != myTile.ID)
            {
                this.m.Mode = "terrain_anchor";
                this.m.TargetTile = terrainPlan.Tile;
                return 545.0;
            }
        }

        // 4d. Zero-friendly-fire Step-and-Reap for 2-tile polearms (Warscythe / Swordlance / Scythe):
        // steps 1-2 safe non-ZoC tiles (using dynamic previewSkillCostsAfterMove for Polearm Mastery / Vigorous Assault)
        // to line up a clean 2-3 enemy Reap arc with ZERO allied hits!
        if (!inZoC && !isRanged && !isCaster && !_entity.getCurrentProperties().IsRooted
            && _entity.getSkills().hasSkill("actives.reap")
            && this.m.BlockedRound != ::Time.getRound())
        {
            local reapPlan = F.findBestReapPlan(this, _entity, info);
            if (reapPlan != null && reapPlan.NeedsMove
                && reapPlan.OriginTile.ID != myTile.ID && reapPlan.OriginTile.ID != this.m.MovedTileID)
            {
                this.m.Mode = "step_reap";
                this.m.TargetTile = reapPlan.OriginTile;
                this.m.ReapAimTile = reapPlan.AimTile;
                this.m.Skill = reapPlan.Skill;
                return reapPlan.Score;
            }
        }

        // 4e. Gen 70 (P5v2): Pure O(1) one-shot-safe 1-tile pre-surround step for 2-tile polearms when net hitchance strictly increases.
        // Scored at 630.0 (strictly above AttackDefault ~150-550, strictly below emergency Rotate/Net/Kite/Shieldwall ~820+).
        if (F.FeatureSwitches.G70Reach2PreSurround && !isShield && !isRanged && !isCaster && !inZoC
            && _entity.getIdealRange() >= 2 && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.Reach2PreStepRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local r2PreTile = F.findReach2PreSurroundTile(this, _entity, info);
            if (r2PreTile != null && r2PreTile.ID != myTile.ID)
            {
                this.m.Mode = "reach2_pre_surround";
                this.m.TargetTile = r2PreTile;
                return 630.0;
            }
        }

        // 4e-0. Reach-2 Polearm Pre-Attack 1-Hex AoE Sidestep (score 635.0, above AttackDefault/StepNHit):
        // If standing on an enemy 2H Greatsword Split / Reap AoE ray at dist == 2, step 1 hex off-axis BEFORE attacking while preserving full swings!
        if (!isShield && !isRanged && !isCaster && !inZoC && _entity.getIdealRange() >= 2
            && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local curAoE4e = F.evaluateEnemyAoEReach2Risk(_entity, myTile, info);
            if (curAoE4e >= 34.0)
            {
                local atk4e = F.cheapestMeleeSkill(_entity, true);
                if (atk4e != null && !atk4e.isHidden() && atk4e.isUsable())
                {
                    local ap4e = _entity.getActionPoints();
                    local fat4e = _entity.getFlags().has("undead") ? 999 : ::Math.max(0, _entity.getFatigueMax() - _entity.getFatigue());
                    local atkAP4e = ::Math.max(1, atk4e.getActionPointCost());
                    local swingsHere = 0;
                    if (ap4e >= atkAP4e && fat4e >= atk4e.getFatigueCost())
                    {
                        foreach (fe4 in info.Enemies)
                        {
                            if (fe4.getMoraleState() == ::Const.MoraleState.Fleeing && info.ActiveEnemies > 0) continue;
                            if (atk4e.isUsableOn(fe4.getTile(), myTile))
                            {
                                swingsHere = ::Math.min(2, ap4e / atkAP4e);
                                break;
                            }
                        }
                    }
                    local nav4e = ::Tactical.getNavigator();
                    local navSt4e = F.navSettings(_entity, nav4e);
                    local myInit4e = 0;
                    try { myInit4e = _entity.getInitiative(); } catch (eI4) {}
                    local bestNt4e = null;
                    local bestSc4e = -9999.0;
                    for (local d4 = 0; d4 < 6; ++d4)
                    {
                        if (!myTile.hasNextTile(d4)) continue;
                        local nt4 = myTile.getNextTile(d4);
                        if (!nt4.IsEmpty || nt4.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0) continue;
                        if (this.hasNegativeTileEffect(nt4, _entity)) continue;
                        local up4 = F.isUphillMeleeTrap(nt4, _entity, info);
                        if (up4.IsTrap || up4.PolearmTrap) continue;
                        if (!nav4e.findPath(myTile, nt4, navSt4e, 0)) continue;
                        local c4 = nav4e.getCostForPath(_entity, navSt4e, ap4e, fat4e);
                        if (!c4.IsComplete || c4.End == null || c4.End.ID != nt4.ID) continue;
                        local eff4 = F.previewSkillCostsAfterMove(_entity, atk4e, c4);
                        local apRem4 = ap4e - c4.ActionPointsRequired;
                        local fatRem4 = fat4e - c4.FatigueRequired;
                        if (apRem4 < eff4.AP || fatRem4 < eff4.Fat) continue;
                        local swingsAfter = ::Math.min(2, apRem4 / ::Math.max(1, eff4.AP));
                        if (swingsAfter < ::Math.max(1, swingsHere)) continue;
                        local hasTgt4 = false;
                        local unactUnscr4 = false;
                        foreach (fe4 in info.Enemies)
                        {
                            if (fe4.getMoraleState() == ::Const.MoraleState.Fleeing && info.ActiveEnemies > 0) continue;
                            local ft4 = fe4.getTile();
                            if (atk4e.isUsableOn(ft4, nt4)) hasTgt4 = true;
                            if (nt4.getDistanceTo(ft4) == 2 && ::Math.abs(nt4.Level - ft4.Level) <= 1
                                && F.isDangerousMeleeEnemy(fe4)
                                && ft4.getZoneOfControlCountOtherThan(fe4.getAlliedFactions()) == 0)
                            {
                                local fInit4 = 0;
                                try { fInit4 = fe4.getInitiative(); } catch (eFI4) {}
                                if ((!fe4.isTurnDone() || fInit4 > myInit4e)
                                    && F.countScreenBlockersBetween(nt4, _entity, ft4).Blockers == 0)
                                    unactUnscr4 = true;
                            }
                        }
                        if (!hasTgt4 || unactUnscr4) continue;
                        local dstAoE4e = F.evaluateEnemyAoEReach2Risk(_entity, nt4, info);
                        if (curAoE4e - dstAoE4e < 25.0) continue;
                        local sc4 = (curAoE4e - dstAoE4e) + nt4.Level * 6.0 - c4.ActionPointsRequired * 1.5;
                        if (sc4 > bestSc4e) { bestSc4e = sc4; bestNt4e = nt4; }
                    }
                    if (bestNt4e != null)
                    {
                        this.m.Mode = "step_attack";
                        this.m.TargetTile = bestNt4e;
                        return 635.0;
                    }
                }
            }
        }

        // 5. Urgent Chief Mentor peel & HoldLine same-turn strike (all routine melee/polearm flanking uses Vanilla+Reforged `ai_engage_melee` + `autopilot_step_n_hit`!).
        if (!isShield && !isRanged && !isCaster && !inZoC && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1)
        {
            if (F.hasBacklineBreach(info))
            {
                local smartPlan = F.findSmartDpsMeleeTile(this, _entity, info);
                if (smartPlan != null && smartPlan.ChiefPeel && smartPlan.Tile != null && smartPlan.Tile.ID != myTile.ID)
                {
                    this.m.Mode = "dynamic_melee_move";
                    this.m.TargetTile = smartPlan.Tile;
                    return 780.0;
                }
            }
            if (info.HoldLine && decision.StrikePlan != null
                && decision.StrikePlan.Tile != null && decision.StrikePlan.Tile.ID != myTile.ID
                && !F.isSuicidalDiveV2(_entity, decision.StrikePlan.Tile, info, decision.StrikePlan.APAfter, decision.StrikePlan.EffAP))
            {
                this.m.Mode = "step_attack";
                this.m.TargetTile = decision.StrikePlan.Tile;
                return 320.0;
            }
        }

        // 5b. No-ranged melee discipline: when enemy has ZERO ranged units (no archers/crossbows/javelins) and no Miasma/Horror priests,
        // wait in Phase 1 during early/mid engagements whenever an unengaged melee brother cannot strike this turn (lets Zombies/melee walk into OUR first-strike range!).
        if (info.NoEnemyRanged && !isRanged && !isCaster && !inZoC && canWait && ::Time.getRound() <= 8
            && _entity.getActionPoints() >= 4 && !F.hasBacklineBreach(info))
        {
            local strikeNow = F.findSameTurnStrikePlan(_entity, info.Enemies);
            if (strikeNow == null)
            {
                this.m.Mode = "wait";
                return 480.0;
            }
        }

        // 5c-0. Unshielded melee uphill-bait stand-off (stop at dist 2 from uphill 1-tile melee / dist 3 from uphill polearms).
        if (!isShield && uphillBaitPlan != null && !uphillBaitPlan.HoldHere
            && uphillBaitPlan.Tile.ID != myTile.ID && uphillBaitPlan.Tile.ID != this.m.MovedTileID
            && this.m.UphillBaitRound != ::Time.getRound())
        {
            this.m.Mode = "uphill_bait";
            this.m.TargetTile = uphillBaitPlan.Tile;
            return 430.0;
        }

        // 5c. Cohesive R1 advance against hybrid heavy-ranged + strong-melee armies (Nomads/Nobles/Southern armies):
        // Gen 46: Restrict to Round 1 ONLY so Round 2 charges full speed into Nomad Archers / Crossbows instead of crawling at 4-5 AP Idle!
        if (!inZoC && !isRanged && !isCaster && !_entity.getCurrentProperties().IsRooted
            && ::Time.getRound() == 1 && info.HybridRangedHeavyMelee && !info.HoldLine && !info.IsCrushing
            && (info.IsPressure || info.EnemyProjectileRanged >= 8.0)
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.BlockedRound != ::Time.getRound() && this.m.MovedTileID == -1)
        {
            local advTile = F.findCohesiveAdvanceTile(this, _entity, info);
            if (advTile != null && advTile.ID != myTile.ID)
            {
                this.m.Mode = "cohesive_advance";
                this.m.TargetTile = advTile;
                return 410.0;
            }
        }

        // 5c-2. Gen 39 2-Tile Polearm Row-2 Idle-Breaker: score 25 sits strictly BELOW autopilot_step_n_hit / Attack.Default / EngageMelee
        // and strictly ABOVE ai_idle (1), so it NEVER interrupts attacks while eliminating high-AP Polearm idles!
        if (!isShield && !isRanged && !isCaster && !inZoC && _entity.getIdealRange() >= 2
            && !_entity.getCurrentProperties().IsRooted
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.PolearmMovedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local poleTile = F.findSmartPolearmTile(this, _entity, info);
            if (poleTile != null && poleTile.ID != myTile.ID)
            {
                this.m.Mode = "polearm_row2";
                this.m.TargetTile = poleTile;
                return 25.0;
            }
        }

        // 5d. Gen 37 + Gen 86.3 Safe Caster Squad-Cohesion Follow: when a healthy Mentor / Necromancer has no immediate spell in range
        // and the squad is advancing (NOT holding line/high ground), follow 2-3 hexes behind the advancing melee pack (up to 3-4 hexes / 8 AP).
        // Score 65 sits strictly below ALL spell-casting / raise / possess behaviors (>= 130) and kite (1750), strictly above ai_idle (1).
        if (isCaster && !inZoC && !decision.Hold
            && !(("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef)
            && !_entity.getCurrentProperties().IsRooted
            && _entity.getActionPoints() >= 3
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.KitedRound != ::Time.getRound()
            && this.m.CasterReposRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local reposTile = F.findCasterRepositionTile(this, _entity, info);
            if (reposTile != null && reposTile.ID != myTile.ID)
            {
                this.m.Mode = "caster_reposition";
                this.m.TargetTile = reposTile;
                return 65.0;
            }
        }

        // 6. Lower-priority terrain anchor (R1-R2 opening chokepoint / flank anchoring ONLY when otherwise idle; never double-move polearms or hijack ranged).
        if (terrainPlan != null && terrainPlan.Tile.ID != myTile.ID && F.countLocalUnengagedChargers(_entity, info.Enemies, 6) <= 1 && ::Time.getRound() <= 2
            && !isRanged && _entity.getActionPoints() >= _entity.getActionPointsMax()
            && this.m.PolearmMovedRound != ::Time.getRound())
        {
            this.m.Mode = "terrain_anchor";
            this.m.TargetTile = terrainPlan.Tile;
            return 90.0;
        }

        // 7. Gen 44 Universal Safe Melee Approach Fallback: score 18 sits strictly BELOW all attacks/Waits/EngageMelee/polearm_row2
        // and strictly ABOVE ai_idle (1), preventing veto-induced 9/9 AP Idle freezes (e.g. Marshal/Footman/Berserker behind frontline)!
        if (!inZoC && !isRanged && !isCaster && !_entity.getCurrentProperties().IsRooted
            && _entity.getActionPoints() >= 4
            && !decision.Hold && !F.shouldWoundedRetreat(_entity, info)
            && this.m.FlatRetreatDoneRound != ::Time.getRound()
            && !(::Time.getRound() == 1 && F.isFlatRetreatKiteR1Active(info))
            && !_entity.getSkills().hasSkill("effects.shieldwall")
            && !_entity.getSkills().hasSkill("effects.spearwall")
            && this.m.SafeApproachRound != ::Time.getRound()
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1)
        {
            local apprTile = F.findSafeApproachFallbackTile(this, _entity, info);
            if (apprTile != null && apprTile.ID != myTile.ID)
            {
                this.m.Mode = "safe_approach";
                this.m.TargetTile = apprTile;
                return 18.0;
            }
        }

        // 7b. Out-of-Range Ranged Advance Fallback (score 16.0, strictly below EngageRanged/Attack/Wait/Reload, strictly above ai_idle 1):
        // Prevents loaded Crossbows/Bows parked out of range (or fleeing-cleanup shooters & unloaded shooters below reload AP)
        // from idling or falling through to vanilla melee-charge when Vanilla EngageRanged returns 0 due to bushes/LoS!
        if (isRanged && !inZoC && !_entity.getCurrentProperties().IsRooted && _entity.isArmedWithRangedWeapon()
            && F.hasAnyRangedAmmoLeft(_entity)
            && _entity.getActionPoints() >= 2
            && !decision.Hold
            && (info.ActiveEnemies == 0 || !(("HoldingHighGroundDef" in info) && info.HoldingHighGroundDef))
            && this.m.SafeApproachRound != ::Time.getRound()
            && this.m.BlockedRound != ::Time.getRound()
            && this.m.MovedTileID == -1
            && !F.hasRangedShotAvailable(_entity, info.Enemies))
        {
            local rwAdv = _entity.getMainhandItem();
            local isLoadedAdv = true;
            try { if (rwAdv != null && ("isLoaded" in rwAdv) && !rwAdv.isLoaded()) isLoadedAdv = false; } catch (eRA) {}
            local canReloadFirst = false;
            if (!isLoadedAdv)
            {
                local relAdv = _entity.getSkills().getSkillByID("actives.reload_bolt");
                if (relAdv == null) relAdv = _entity.getSkills().getSkillByID("actives.reload_handgonne");
                if (relAdv != null && !relAdv.isHidden() && relAdv.isUsable() && relAdv.isAffordable()
                    && _entity.getActionPoints() >= relAdv.getActionPointCost())
                    canReloadFirst = true;
            }
            if (isLoadedAdv || !canReloadFirst)
            {
                local validFoesR = [];
                local curMinDR = 99;
                foreach (foeR in info.Enemies)
                {
                    if (info.ActiveEnemies > 0 && foeR.getMoraleState() == ::Const.MoraleState.Fleeing) continue;
                    if (F.isUnreachableFleeingTarget(_entity, foeR, info)) continue;
                    validFoesR.push(foeR);
                    local dr0 = myTile.getDistanceTo(foeR.getTile());
                    if (dr0 < curMinDR) curMinDR = dr0;
                }
                local canAdvR = validFoesR.len() > 0 && (
                    curMinDR > 5
                    || (info.ActiveEnemies == 0 && curMinDR > 2)
                    || (!isLoadedAdv && !canReloadFirst && curMinDR > 4)
                );
                if (canAdvR)
                {
                    local maxMoveR = ::Math.min(_entity.getActionPoints(), 6);
                    local availFatRA = _entity.getFlags().has("undead") ? 999 : ::Math.max(0, _entity.getFatigueMax() - _entity.getFatigue());
                    local navRA = ::Tactical.getNavigator();
                    local navStRA = F.navSettings(_entity, navRA);
                    local bestRngTile = null;
                    local bestRngSc = 0.0;
                    foreach (destR in F.tilesInRange(myTile, 1, 2))
                    {
                        if (!destR.IsEmpty || destR.ID == myTile.ID) continue;
                        if (destR.getZoneOfControlCountOtherThan(_entity.getAlliedFactions()) > 0) continue;
                        if (this.hasNegativeTileEffect(destR, _entity)) continue;
                        local safeM = true;
                        foreach (feM in info.Enemies)
                        {
                            if (!F.isDangerousMeleeEnemy(feM)) continue;
                            local ftM = feM.getTile();
                            local dmR = destR.getDistanceTo(ftM);
                            local isFreeM = (ftM.getZoneOfControlCountOtherThan(feM.getAlliedFactions()) == 0);
                            if ((isFreeM && dmR < 4) || (!isFreeM && dmR < 3)) { safeM = false; break; }
                        }
                        if (!safeM) continue;
                        local newMinDR = 99;
                        foreach (vf in validFoesR)
                        {
                            local dnR = destR.getDistanceTo(vf.getTile());
                            if (dnR < newMinDR) newMinDR = dnR;
                        }
                        if (newMinDR >= curMinDR) continue;
                        if (!navRA.findPath(myTile, destR, navStRA, 0)) continue;
                        local cRA = navRA.getCostForPath(_entity, navStRA, maxMoveR, availFatRA);
                        if (!cRA.IsComplete || cRA.End == null || cRA.End.ID != destR.ID || cRA.ActionPointsRequired > maxMoveR) continue;
                        local apLeftRA = _entity.getActionPoints() - cRA.ActionPointsRequired;
                        local scR = (curMinDR - newMinDR) * 12.0
                            + (newMinDR <= 6 && apLeftRA >= 3 ? 25.0 : 0.0)
                            + destR.Level * 5.0
                            - cRA.ActionPointsRequired * 0.8;
                        if (scR > bestRngSc) { bestRngSc = scR; bestRngTile = destR; }
                    }
                    if (bestRngTile != null)
                    {
                        this.m.Mode = "safe_approach";
                        this.m.TargetTile = bestRngTile;
                        return 16.0;
                    }
                }
            }
        }

        // 8. Round-1 Phase-1 Caster Wait Fallback (score 40.0, strictly below all spells/unleash/summons ~100-4800 and above ai_idle 1):
        // When Fog/HoldLine delays R1 flat-retreat until Phase 2 and Mentor has leftover AP with no immediate spell in range,
        // Wait instead of Idling so Mentor retreats cohesively with the melee line in Phase 2 instead of being stranded ahead!
        if (isCaster && !inZoC && ::Time.getRound() == 1 && info.EngagedBrothers == 0
            && canWait && _entity.getActionPoints() >= 4
            && (info.HeavyFogUnknown || info.HoldLine || info.NoEnemyRanged))
        {
            this.m.Mode = "wait";
            return 40.0;
        }

        return ::Const.AI.Behavior.Score.Zero;
    }

    function onExecute( _entity )
    {
        if (this.m.IsPlanBAtomic)
        {
            this.m.IsPlanBAtomic = false;
            local pbSt = ::BGP.Autopilot.Frontline.battleState();
            local isBagStep1 = (this.m.PlanBBagStep2 != null);
            if (!isBagStep1)
            {
                local execCmd = this.m.LastPlanBCmd;
                if (execCmd == null && pbSt.PlanBAtomicCmd != null && pbSt.PlanBAtomicCmd.ActorID == _entity.getID())
                    execCmd = pbSt.PlanBAtomicCmd;
                local actSid = "";
                try { if (this.m.Skill != null) actSid = this.m.Skill.getID(); } catch (eAud1) {}
                if (actSid == "" && this.m.Mode == "wait") actSid = "wait";
                else if (actSid == "" && this.m.Mode == "planb_hold_pass") actSid = "hold_pass";
                else if (actSid == "" && this.m.Mode == "planb_cover_pull") actSid = "move";
                else if (actSid == "" && (this.m.Mode == "switch_melee" || this.m.Mode == "hybrid_ranged_swap" || this.m.Mode == "planb_stow_offhand")) actSid = "qh_swap";
                local audTile = (this.m.Mode == "planb_step_attack" && this.m.ReapAimTile != null) ? this.m.ReapAimTile : this.m.TargetTile;
                local actTgtId = -1, actX = -1, actY = -1;
                local tgtEnt = null;
                try {
                    if (audTile != null)
                    {
                        actX = audTile.SquareCoords.X;
                        actY = audTile.SquareCoords.Y;
                        if (audTile.IsOccupiedByActor)
                        {
                            local ae = audTile.getEntity();
                            if (ae != null && !::MSU.isNull(ae))
                            {
                                actTgtId = ae.getID();
                                tgtEnt = ae;
                            }
                        }
                    }
                    if (tgtEnt == null && execCmd != null && ("TargetExtID" in execCmd) && execCmd.TargetExtID >= 0)
                        tgtEnt = ::Tactical.getEntityByID(execCmd.TargetExtID);
                } catch (eAud2) {}
                this.m.PlanBExecTrack = {
                    Cmd = execCmd,
                    ActSid = actSid,
                    ActTgtId = actTgtId,
                    ActX = actX,
                    ActY = actY,
                    TgtEnt = tgtEnt,
                    Failure = "",
                    Executed = false,
                    ModeUsed = this.m.Mode,
                    Pre = ::BGP.Autopilot.Frontline.capturePlanBExecSnap(_entity, tgtEnt)
                };
                if (execCmd != null && ("FromFollowUp" in execCmd) && execCmd.FromFollowUp == true)
                {
                    // Already counted cleanly in `PlanBFollowUpHits`; do not double-count in overrides/base_materialized.
                }
                else if (execCmd != null && ("BaseMaterialized" in execCmd) && execCmd.BaseMaterialized == true)
                    ++::BGP.Autopilot.Frontline.Perf.PlanBBaseMaterialized;
                else
                    ++::BGP.Autopilot.Frontline.Perf.PlanBAtomicOverrides;
                // Stage optional same-turn PV follow-up to be promoted right after step 1 finishes cleanly
                this.m.PlanBQueuedFollowUp = null;
                if (execCmd != null && ("FollowUp" in execCmd) && execCmd.FollowUp != null && this.m.PlanBBagStep2 == null)
                {
                    local expX = -1, expY = -1;
                    if (this.m.Mode == "planb_cover_pull" && this.m.TargetTile != null)
                    {
                        expX = this.m.TargetTile.SquareCoords.X;
                        expY = this.m.TargetTile.SquareCoords.Y;
                    }
                    else if (this.m.Mode == "planb_step_attack" && this.m.TargetTile != null)
                    {
                        expX = this.m.TargetTile.SquareCoords.X;
                        expY = this.m.TargetTile.SquareCoords.Y;
                    }
                    else if (_entity.isPlacedOnMap() && _entity.getTile() != null)
                    {
                        expX = _entity.getTile().SquareCoords.X;
                        expY = _entity.getTile().SquareCoords.Y;
                    }
                    this.m.PlanBQueuedFollowUp = {
                        ActorID = _entity.getID(),
                        Round = ::Time.getRound(),
                        WaitSpent = _entity.isWaitActionSpent() ? 1 : 0,
                        ExpectedX = expX,
                        ExpectedY = expY,
                        VisEnemySig = ("VisEnemySig" in execCmd && execCmd.VisEnemySig != null) ? execCmd.VisEnemySig : ::BGP.Autopilot.Frontline.planBVisEnemySig(),
                        Cmd = execCmd.FollowUp
                    };
                }
            }
            this.m.LastPlanBCmd = null;
            if (pbSt.PlanBAtomicCmd != null && pbSt.PlanBAtomicCmd.ActorID == _entity.getID())
                pbSt.PlanBAtomicCmd = null;
        }
        local beforeUse = this.m.PlanBExecTrack;
        local ucAction = beforeUse != null && beforeUse.Cmd != null && beforeUse.Cmd.Kind.find("uc_") == 0;
        if (ucAction)
        {
            local ucNow = ::BGP.Autopilot.Frontline.resolvePlanBUC(_entity, beforeUse.Cmd);
            if (ucNow.Error != "" || ucNow.Skill != this.m.Skill || ucNow.Tile.ID != this.m.TargetTile.ID)
            {
                beforeUse.Failure = ucNow.Error != "" ? ucNow.Error : "uc_target_changed";
                this.m.Mode = null;
                this.m.Skill = null;
                this.m.TargetTile = null;
            }
        }
        local done = (ucAction && beforeUse.Failure != "") || this._onExecuteInner(_entity);
        if (ucAction && done && !beforeUse.Executed && beforeUse.Failure == "")
            beforeUse.Failure = "uc_skill_use_failed";
        if (done && this.m.PlanBExecTrack != null)
        {
            local trk = this.m.PlanBExecTrack;
            if (::BGP.Autopilot.Frontline.activeNavAudit == trk.Cmd)
                ::BGP.Autopilot.Frontline.activeNavAudit = null;
            this.m.PlanBExecTrack = null;
            local qFu = this.m.PlanBQueuedFollowUp;
            this.m.PlanBQueuedFollowUp = null;
            local post = ::BGP.Autopilot.Frontline.capturePlanBExecSnap(_entity, trk.TgtEnt);
            // Gen 88 Scheme A: Activate same-turn parked-tile lock after pure positioning moves (or park_after_move=true),
            // and promote queued PV follow_up ONLY when step 1 progressed cleanly.
            local pbStPost = ::BGP.Autopilot.Frontline.battleState();
            local didMoveOk = (post.tile_id >= 0 && trk.Pre.tile_id >= 0 && post.tile_id != trk.Pre.tile_id);
            local endX = -1, endY = -1;
            if (post.tile_id >= 0 && _entity != null && !::MSU.isNull(_entity) && _entity.isPlacedOnMap())
            {
                local endPos = _entity.getTile().SquareCoords;
                endX = endPos.X;
                endY = endPos.Y;
            }
            local pureTravel = trk.ModeUsed == "planb_cover_pull";
            local hasDest = trk.Cmd != null && (pureTravel || trk.ModeUsed == "planb_step_attack");
            local arrived = hasDest && endX >= 0 && endX == trk.Cmd.DestX && endY == trk.Cmd.DestY;
            if (pureTravel && !didMoveOk && trk.Failure == "") trk.Failure = "move_no_progress";
            local cmdCk = (trk.Cmd != null && ("Kind" in trk.Cmd)) ? trk.Cmd.Kind : "";
            local cmdPark = (trk.Cmd != null && ("ParkAfterMove" in trk.Cmd) && trk.Cmd.ParkAfterMove == true);
            local isPurePosMove = (cmdCk == "move_cover" || cmdCk == "move_screen" || cmdCk == "move_retreat"
                || cmdCk == "move_anti_charge" || cmdCk == "move_occupy_corpse");
            if (didMoveOk && arrived && (isPurePosMove || (cmdPark && trk.ModeUsed == "planb_cover_pull")))
                ::BGP.Autopilot.Frontline.markPlanBParkedTile(_entity, post.tile_id);
            if (qFu != null && hasDest && !arrived)
            {
                ++::BGP.Autopilot.Frontline.Perf.PlanBFollowUpDrops;
                ::BGP.Autopilot.Frontline.recordPlanBExecAudit(pbStPost, "followup_dropped", qFu.Cmd, "", -1, -1, -1,
                    "move_destination_mismatch|replan=1");
                qFu = null;
            }
            if (trk.Failure == "" && qFu != null && pbStPost != null && _entity != null && !::MSU.isNull(_entity) && _entity.isAlive() && _entity.isPlacedOnMap())
            {
                local s1Dead = (trk.Pre.tgt_alive == 1 && (post.tgt_alive == 0 || post.tgt_alive == -1));
                local bskFired = (trk.Pre.bsk_spent == 0 && post.bsk_spent == 1);
                // Do NOT judge Step-1 completion solely by net AP delta: a stationary 4-AP kill with a 4-AP Berserk
                // refund ends with `post.ap == trk.Pre.ap` (e.g. 9 -> 9), and 0-AP Quick Hands / free skills also have
                // zero net AP delta. Trust explicit execution confirmation, kill/Berserk events, fatigue, or movement.
                local step1Ok = (trk.ModeUsed == "planb_cover_pull")
                    ? didMoveOk
                    : (trk.Executed || didMoveOk || s1Dead || bskFired || post.ap != trk.Pre.ap || post.fat != trk.Pre.fat);
                if (step1Ok)
                {
                    qFu.Step1PreAp <- trk.Pre.ap;
                    qFu.Step1PostAp <- post.ap;
                    qFu.Step1ObsApDelta <- post.ap - trk.Pre.ap;
                    qFu.Step1PostFat <- post.fat;
                    qFu.Step1Killed <- s1Dead ? 1 : 0;
                    qFu.Step1KilledID <- s1Dead
                        ? (trk.ActTgtId >= 0 ? trk.ActTgtId : ((trk.Cmd != null && ("TargetExtID" in trk.Cmd)) ? trk.Cmd.TargetExtID : -1))
                        : -1;
                    qFu.BerserkFired <- bskFired ? 1 : 0;
                    pbStPost.PlanBFollowUp = qFu;
                }
                else
                {
                    ++::BGP.Autopilot.Frontline.Perf.PlanBFollowUpDrops;
                    ::BGP.Autopilot.Frontline.recordPlanBExecAudit(pbStPost, "followup_dropped", qFu.Cmd, "", -1, -1, -1,
                        "step1_no_progress[pre_ap=" + trk.Pre.ap + ",post_ap=" + post.ap
                        + ",exec=" + (trk.Executed ? 1 : 0) + ",kill=" + (s1Dead ? 1 : 0) + ",bsk=" + (bskFired ? 1 : 0) + "]");
                }
            }
            local deltas = {
                ap_before = trk.Pre.ap,
                ap_after = post.ap,
                fat_before = trk.Pre.fat,
                fat_after = post.fat,
                tile_before = trk.Pre.tile_id,
                tile_after = post.tile_id,
                actor_tile_x = endX, actor_tile_y = endY,
                aim_tile_x = pureTravel ? -1 : trk.ActX, aim_tile_y = pureTravel ? -1 : trk.ActY,
                move_complete = hasDest ? (arrived ? 1 : 0) : -1,
                tgt_hp_before = trk.Pre.tgt_hp,
                tgt_hp_after = post.tgt_hp,
                tgt_barm_before = trk.Pre.tgt_barm,
                tgt_barm_after = post.tgt_barm,
                tgt_harm_before = trk.Pre.tgt_harm,
                tgt_harm_after = post.tgt_harm,
                tgt_bleed_before = trk.Pre.tgt_bleed,
                tgt_bleed_after = post.tgt_bleed,
                tgt_inj_before = trk.Pre.tgt_inj,
                tgt_inj_after = post.tgt_inj
            };
            if (trk.Failure != "")
            {
                ++::BGP.Autopilot.Frontline.Perf.PlanBAtomicFallbacks;
                ::BGP.Autopilot.Frontline.recordPlanBExecAudit(pbStPost, "rejected", trk.Cmd, "", -1, -1, -1, trk.Failure, deltas);
            }
            else
            {
                ::BGP.Autopilot.Frontline.recordPlanBExecAudit(pbStPost, "executed", trk.Cmd, trk.ActSid, trk.ActTgtId,
                    pureTravel ? endX : trk.ActX, pureTravel ? endY : trk.ActY,
                    hasDest && !arrived ? "move_partial" : "", deltas);
            }
        }
        return done;
    }

    // A completed movement is not proof that its requested attack landed or was attempted.
    function stepAttackIssue( _entity, _skill, _aim )
    {
        if (_skill == null || _skill.isHidden()) return "step_post_skill_missing";
        if (_aim == null || !_aim.IsOccupiedByActor) return "step_post_target_missing";
        local target = _aim.getEntity();
        local tr = this.m.PlanBExecTrack;
        if (target == null || ::MSU.isNull(target) || !target.isAlive()) return "step_post_target_missing";
        if (tr != null && tr.Cmd != null)
        {
            if (target.getID() != tr.Cmd.TargetExtID) return "step_post_target_changed";
            if (("SkillID" in tr.Cmd) && tr.Cmd.SkillID != null && tr.Cmd.SkillID != "" && tr.Cmd.SkillID != _skill.getID())
                return "step_post_skill_changed";
        }
        if (tr != null && tr.Cmd != null && "NavAudit" in tr.Cmd)
        {
            local d = tr.Cmd.NavAudit;
            d.arrival_ap <- _entity.getActionPoints();
            d.arrival_fat <- _entity.getFatigue();
            d.arrival_skill_ap <- _skill.getActionPointCost();
            d.arrival_skill_fat <- _skill.getFatigueCost();
        }
        if (_entity.getActionPoints() < _skill.getActionPointCost()) return "step_post_ap";
        if (!_skill.isAffordable())
            return _entity.getFatigue() + _skill.getFatigueCost() > _entity.getFatigueMax() ? "step_post_fatigue" : "step_post_unaffordable";
        if (!_skill.isUsable()) return "step_post_skill_unusable";
        if (!_skill.isUsableOn(_aim, _entity.getTile())) return "step_post_target_illegal";
        return "";
    }

    function _onExecuteInner( _entity )
    {
        if (this.m.Mode == "wait")
        {
            this.m.Mode = null;
            if (::Tactical.TurnSequenceBar.canEntityWait(_entity))
            {
                ::Tactical.TurnSequenceBar.entityWaitTurn(_entity);
                if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;
            }
            else if (this.m.PlanBExecTrack != null)
            {
                this.m.PlanBExecTrack.Failure = "wait_unusable";
            }
            return true;
        }

        if (this.m.Mode == "rotate_rescue")
        {
            local rot = this.m.Skill;
            local dest = this.m.TargetTile;
            this.m.Mode = null;
            this.m.Skill = null;
            this.m.TargetTile = null;
            local executedRot = false;
            if (rot != null && dest != null && rot.isUsable() && rot.isAffordable() && rot.isUsableOn(dest))
            {
                local preApR = _entity.getActionPoints();
                local preFatR = _entity.getFatigue();
                local usedR = rot.use(dest);
                local spentR = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                    && (_entity.getActionPoints() < preApR || _entity.getFatigue() > preFatR);
                if (usedR || spentR)
                {
                    executedRot = true;
                    if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;
                    local agPost = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive()) ? this.getAgent() : null;
                    if (agPost != null && !::MSU.isNull(agPost))
                    {
                        if (!_entity.isHiddenToPlayer())
                            agPost.declareAction();
                        if (rot.getDelay() != 0)
                            agPost.declareEvaluationDelay(rot.getDelay());
                    }
                }
            }
            if (!executedRot)
                this.markSkillFailedThisRound(rot);
            return true;
        }

        if (this.m.Mode == "planb_hold_pass")
        {
            this.m.Mode = null;
            this.m.Skill = null;
            local ag = this.getAgent();
            if (ag != null)
            {
                try { ag.setFinished(true); } catch (eHP1) { try { ag.m.IsFinished = true; } catch (eHP2) {} }
            }
            return true;
        }

        if (this.m.Mode == "shieldwall" || this.m.Mode == "indomitable" || this.m.Mode == "spearwall" || this.m.Mode == "riposte" || this.m.Mode == "take_aim" || this.m.Mode == "planb_recover")
        {
            local sw = this.m.Skill;
            this.m.Mode = null;
            this.m.Skill = null;
            local executedSw = false;
            if (sw != null && sw.isUsable() && sw.isAffordable())
            {
                local preApSw = _entity.getActionPoints();
                local preFatSw = _entity.getFatigue();
                local usedSw = sw.use(_entity.getTile());
                local spentSw = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                    && (_entity.getActionPoints() < preApSw || _entity.getFatigue() > preFatSw);
                if (usedSw || spentSw)
                {
                    executedSw = true;
                    if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;
                    local agPost = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive()) ? this.getAgent() : null;
                    if (agPost != null && !::MSU.isNull(agPost))
                    {
                        if (!_entity.isHiddenToPlayer())
                            agPost.declareAction();
                        if (sw.getDelay() != 0)
                            agPost.declareEvaluationDelay(sw.getDelay());
                    }
                }
            }
            if (!executedSw)
                this.markSkillFailedThisRound(sw);
            return true;
        }

        if (this.m.Mode == "throw_net" || this.m.Mode == "g76_decapitate" || this.m.Mode == "planb_skill_target")
        {
            local net = this.m.Skill;
            local dest = this.m.TargetTile;
            this.m.Mode = null;
            this.m.Skill = null;
            this.m.TargetTile = null;
            local isDirectStep = this.m.PlanBExecTrack != null && this.m.PlanBExecTrack.Cmd != null
                && this.m.PlanBExecTrack.Cmd.Kind == "step_and_attack";
            if (isDirectStep)
            {
                this.m.PlanBExecTrack.Failure = this.stepAttackIssue(_entity, net, dest);
                if (this.m.PlanBExecTrack.Failure != "") return true;
                this.m.PlanBExecTrack.Failure = "step_skill_use_failed";
            }
            local executedD = false;
            if (isDirectStep || (net != null && dest != null && net.isUsable() && net.isAffordable() && (!this.isMechTargeted(net) || net.isUsableOn(dest))))
            {
                local preApD = _entity.getActionPoints();
                local preFatD = _entity.getFatigue();
                local usedD = net.use(dest);
                // In Battle Brothers `skill.use()` returns `false` on a missed attack even though AP/Fatigue were spent and the attack executed.
                // Also recognize target death or Berserk trigger in case a 0-fat 4-AP attack + 4-AP Berserk refund leaves net AP & fatigue unchanged.
                local spentD = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                    && (_entity.getActionPoints() < preApD || _entity.getFatigue() > preFatD);
                local killedOrBskD = false;
                if (this.m.PlanBExecTrack != null)
                {
                    local trD = this.m.PlanBExecTrack;
                    if (trD.Pre.tgt_alive == 1 && (trD.TgtEnt == null || ::MSU.isNull(trD.TgtEnt) || !trD.TgtEnt.isAlive()))
                        killedOrBskD = true;
                    if (!killedOrBskD && trD.Pre.bsk_spent == 0 && _entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                    {
                        try {
                            local bskD = _entity.getSkills().getSkillByID("perk.berserk");
                            if (bskD != null && ("IsSpent" in bskD.m) && bskD.m.IsSpent)
                                killedOrBskD = true;
                        } catch (eBskD) {}
                    }
                }
                if (usedD || spentD || killedOrBskD)
                {
                    executedD = true;
                    if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;
                    if (isDirectStep) this.m.PlanBExecTrack.Failure = "";
                    local agPost = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive()) ? this.getAgent() : null;
                    if (agPost != null && !::MSU.isNull(agPost))
                    {
                        if (!_entity.isHiddenToPlayer())
                            agPost.declareAction();
                        if (net.getDelay() != 0)
                            agPost.declareEvaluationDelay(net.getDelay());
                    }
                }
            }
            if (!executedD && !isDirectStep && net != null)
            {
                // Guard against infinite evaluate->no-op loops if a skill unexpectedly fails legality/use at execution time.
                this.markSkillFailedThisRound(net);
            }
            return true;
        }

        if (this.m.Mode == "shield_bash")
        {
            local bash = this.m.Skill;
            local dest = this.m.TargetTile;
            this.m.Mode = null;
            this.m.Skill = null;
            this.m.TargetTile = null;
            this.m.BashedRound = ::Time.getRound();
            if (bash != null && dest != null && bash.isUsable() && bash.isAffordable() && bash.isUsableOn(dest))
            {
                local preApB = _entity.getActionPoints();
                local preFatB = _entity.getFatigue();
                local usedB = bash.use(dest);
                local spentB = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                    && (_entity.getActionPoints() < preApB || _entity.getFatigue() > preFatB);
                if (usedB || spentB)
                {
                    if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;
                    local agPost = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive()) ? this.getAgent() : null;
                    if (agPost != null && !::MSU.isNull(agPost))
                    {
                        if (!_entity.isHiddenToPlayer())
                            agPost.declareAction();
                        if (bash.getDelay() != 0)
                            agPost.declareEvaluationDelay(bash.getDelay());
                    }
                }
            }
            return true;
        }

        if (this.m.Mode == "planb_stow_offhand")
        {
            local offIt = this.m.WeaponToEquip;
            this.m.Mode = null;
            this.m.WeaponToEquip = null;
            _entity.m.BGP_StowTriedRound <- ::Time.getRound();
            local items = _entity.getItems();
            if (offIt == null)
            {
                local curOh = items.getItemAtSlot(::Const.ItemSlot.Offhand);
                if (curOh != null && (curOh.getID() == "tool.throwing_net" || curOh.getID() == "tool.reinforced_throwing_net"))
                    offIt = curOh;
            }
            if (offIt != null)
            {
                if (::BGP.Autopilot.Frontline.emptyBagSlots(items) > 0 && items.isActionAffordable([offIt]))
                {
                    items.unequip(offIt);
                    items.addToBag(offIt);
                    items.payForAction([offIt]);
                    this.getAgent().getIntentions().IsChangingWeapons = true;
                    if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;
                }
            }
            return true;
        }

        if (this.m.Mode == "unbag_net")
        {
            local net = this.m.WeaponToEquip;
            local step2 = this.m.PlanBBagStep2;
            this.m.Mode = null;
            this.m.WeaponToEquip = null;
            this.m.PlanBBagStep2 = null;
            local equippedOk = false;
            if (net != null)
            {
                local items = _entity.getItems();
                local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
                local curOff = items.getItemAtSlot(::Const.ItemSlot.Offhand);
                local needDropMain = (curMain != null && curMain.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                local swapList = [];
                if (needDropMain) swapList.push(curMain);
                if (curOff != null) swapList.push(curOff);
                swapList.push(net);
                if (items.isActionAffordable(swapList) && (!needDropMain || curOff == null || ::BGP.Autopilot.Frontline.emptyBagSlots(items) > 0))
                {
                    items.removeFromBag(net);
                    if (needDropMain)
                    {
                        items.unequip(curMain);
                        items.addToBag(curMain);
                    }
                    if (curOff != null)
                    {
                        items.unequip(curOff);
                        items.addToBag(curOff);
                    }
                    items.equip(net);
                    items.payForAction(swapList);
                    this.getAgent().getIntentions().IsChangingWeapons = true;
                    equippedOk = true;
                    if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;
                }
            }
            if (!equippedOk && step2 == null)
                this.m.SwapFailedRound = ::Time.getRound();
            if (step2 != null)
            {
                local pbSt2 = ::BGP.Autopilot.Frontline.battleState();
                local resolvedSid = "";
                if (equippedOk)
                {
                    local wl = [];
                    if (step2.OrigSkillID == "bag:throw_net") wl = ["actives.throw_net"];
                    else if (step2.OrigSkillID == "bag:fire_bomb") wl = ["actives.throw_fire_bomb", "actives.sling_fire_bomb", "actives.rf_sling_fire_bomb"];
                    else if (step2.OrigSkillID == "bag:daze_bomb") wl = ["actives.throw_daze_bomb", "actives.sling_daze_bomb", "actives.rf_sling_daze_bomb"];
                    else if (step2.OrigSkillID == "bag:smoke_bomb") wl = ["actives.throw_smoke_bomb", "actives.sling_smoke_bomb", "actives.rf_sling_smoke_bomb"];
                    else if (step2.OrigSkillID == "bag:acid_flask") wl = ["actives.throw_acid_flask", "actives.sling_acid_flask", "actives.rf_sling_acid_flask"];
                    else if (step2.OrigSkillID == "bag:holy_water") wl = ["actives.throw_holy_water", "actives.sling_holy_water", "actives.rf_sling_holy_water"];
                    else if (step2.OrigSkillID == "bag:grave_chill_bomb") wl = ["actives.rf_throw_grave_chill_bomb"];
                    local sksPost = _entity.getSkills();
                    foreach (candSid in wl)
                    {
                        if (sksPost.getSkillByID(candSid) != null)
                        {
                            resolvedSid = candSid;
                            break;
                        }
                    }
                }
                if (equippedOk && resolvedSid != "")
                {
                    pbSt2.PlanBAtomicCmd = {
                        ActorID = _entity.getID(),
                        Round = step2.Round,
                        Kind = step2.Kind,
                        SkillID = resolvedSid,
                        TargetExtID = step2.TargetExtID,
                        DestX = step2.DestX,
                        DestY = step2.DestY,
                        Gap = step2.Gap,
                        ReqID = step2.ReqID,
                        FromBagStep2 = true,
                        OrigSkillID = step2.OrigSkillID,
                        StepKey = (step2.OrigCmd != null && ("StepKey" in step2.OrigCmd)) ? step2.OrigCmd.StepKey : "",
                        PrevStepKey = (step2.OrigCmd != null && ("PrevStepKey" in step2.OrigCmd)) ? step2.OrigCmd.PrevStepKey : ""
                    };
                }
                else
                {
                    ::BGP.Autopilot.Frontline.recordPlanBExecAudit(pbSt2, "rejected", step2.OrigCmd, "", -1, -1, -1, "bag_step1_equip_failed");
                }
            }
            return true;
        }

        if (this.m.Mode == "switch_melee" || this.m.Mode == "out_of_ammo_melee" || this.m.Mode == "hybrid_ranged_swap" || this.m.Mode == "reequip_main")
        {
            local isHybrid = (this.m.Mode == "hybrid_ranged_swap");
            local isOutOfAmmo = (this.m.Mode == "out_of_ammo_melee");
            local w = this.m.WeaponToEquip;
            local step2M = this.m.PlanBBagStep2;
            this.m.Mode = null;
            this.m.WeaponToEquip = null;
            this.m.PlanBBagStep2 = null;
            local equippedOkM = false;
            if (w != null)
            {
                local items = _entity.getItems();
                local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
                local curOff = items.getItemAtSlot(::Const.ItemSlot.Offhand);
                local needDropOff = (curOff != null && w.getBlockedSlotType() == ::Const.ItemSlot.Offhand);
                local swapList = [];
                if (curMain != null) swapList.push(curMain);
                if (needDropOff) swapList.push(curOff);
                swapList.push(w);
                if (items.isActionAffordable(swapList) && (curMain == null || !needDropOff || ::BGP.Autopilot.Frontline.emptyBagSlots(items) > 0))
                {
                    items.removeFromBag(w);
                    if (curMain != null)
                    {
                        items.unequip(curMain);
                        items.addToBag(curMain);
                    }
                    if (needDropOff)
                    {
                        items.unequip(curOff);
                        items.addToBag(curOff);
                    }
                    items.equip(w);
                    items.payForAction(swapList);
                    local ag = this.getAgent();
                    ag.getIntentions().IsChangingWeapons = true;
                    equippedOkM = true;
                    if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;
                    if (isOutOfAmmo)
                    {
                        if ("_autopilot" in _entity.m)
                            _entity.m._autopilot.ranged = false;
                        local wMult = "autopilot_mults" in ag ? ag.autopilot_mults : ag.m.Properties.BehaviorMult;
                        if (::Const.AI.Behavior.ID.EngageMelee < wMult.len())
                            wMult[::Const.AI.Behavior.ID.EngageMelee] = 1.0;
                        if (::Const.AI.Behavior.ID.Disengage < wMult.len())
                            wMult[::Const.AI.Behavior.ID.Disengage] = 0.35;
                        if (ag.getBehavior(::Const.AI.Behavior.ID.EngageMelee) == null)
                        {
                            ag.addBehavior(::new("scripts/ai/tactical/behaviors/ai_engage_melee"));
                            ag.finalizeBehaviors();
                        }
                    }
                    if (isHybrid)
                    {
                        if (this.m.HybridSwapRound != ::Time.getRound())
                        {
                            this.m.HybridSwapRound = ::Time.getRound();
                            this.m.HybridSwapCount = 0;
                        }
                        ++this.m.HybridSwapCount;
                        // Gen 36: when swapping off an empty Crossbow/Bow to loaded Throwing weapons, ensure EngageRanged can walk into 4-tile throw range
                        // (keep _autopilot.throwing unchanged so isRangedRole stays true for empty-bundle replacement & out_of_ammo_melee!).
                        local swappedToThrow = false;
                        try { swappedToThrow = w.isWeaponType(::Const.Items.WeaponType.Throwing); } catch (e) {}
                        if (swappedToThrow && curMain != null && !::BGP.Autopilot.Frontline.hasUsableRangedAmmo(_entity, curMain))
                        {
                            local wMult = "autopilot_mults" in ag ? ag.autopilot_mults : ag.m.Properties.BehaviorMult;
                            if (::Const.AI.Behavior.ID.EngageRanged < wMult.len())
                                wMult[::Const.AI.Behavior.ID.EngageRanged] = 1.0;
                            if (ag.getBehavior(::Const.AI.Behavior.ID.EngageRanged) == null)
                            {
                                ag.addBehavior(::new("scripts/ai/tactical/behaviors/ai_engage_ranged"));
                                ag.finalizeBehaviors();
                            }
                        }
                    }
                }
            }
            if (!equippedOkM && step2M == null)
                this.m.SwapFailedRound = ::Time.getRound();
            if (step2M != null)
            {
                local pbSt2M = ::BGP.Autopilot.Frontline.battleState();
                local resolvedSidM = "";
                if (equippedOkM && step2M.OrigSkillID == "bag:disarm")
                {
                    if (_entity.getSkills().getSkillByID("actives.disarm") != null)
                        resolvedSidM = "actives.disarm";
                }
                if (equippedOkM && resolvedSidM != "")
                {
                    pbSt2M.PlanBAtomicCmd = {
                        ActorID = _entity.getID(),
                        Round = step2M.Round,
                        Kind = step2M.Kind,
                        SkillID = resolvedSidM,
                        TargetExtID = step2M.TargetExtID,
                        DestX = step2M.DestX,
                        DestY = step2M.DestY,
                        Gap = step2M.Gap,
                        ReqID = step2M.ReqID,
                        FromBagStep2 = true,
                        OrigSkillID = step2M.OrigSkillID,
                        StepKey = (step2M.OrigCmd != null && ("StepKey" in step2M.OrigCmd)) ? step2M.OrigCmd.StepKey : "",
                        PrevStepKey = (step2M.OrigCmd != null && ("PrevStepKey" in step2M.OrigCmd)) ? step2M.OrigCmd.PrevStepKey : ""
                    };
                }
                else
                {
                    ::BGP.Autopilot.Frontline.recordPlanBExecAudit(pbSt2M, "rejected", step2M.OrigCmd, "", -1, -1, -1, "bag_step1_equip_failed");
                }
            }
            return true;
        }

        if (this.m.Mode == "step_reap" || this.m.Mode == "planb_step_attack")
        {
            local isStepAtk = (this.m.Mode == "planb_step_attack");
            local navigator = ::Tactical.getNavigator();
            if (this.m.IsFirstExecuted)
            {
                this.m.IsFirstExecuted = false;
                local dest = this.m.TargetTile;
                if (dest == null || dest.ID == _entity.getTile().ID)
                {
                    this.m.IsMoving = false;
                    return false;
                }
                if (!dest.IsEmpty)
                {
                    if (isStepAtk && this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Failure = "step_destination_occupied";
                    this.m.Mode = null;
                    this.m.TargetTile = null;
                    this.m.ReapAimTile = null;
                    this.m.Skill = null;
                    return true;
                }
                local settings = ::BGP.Autopilot.Frontline.navSettings(_entity, navigator);
                if (!navigator.findPath(_entity.getTile(), dest, settings, 0))
                {
                    if (isStepAtk && this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Failure = "step_path_not_found";
                    this.m.BlockedRound = ::Time.getRound();
                    this.m.Mode = null;
                    this.m.TargetTile = null;
                    this.m.ReapAimTile = null;
                    this.m.Skill = null;
                    return true;
                }
                local cost = navigator.getCostForPath(_entity, settings, _entity.getActionPoints(), _entity.getFatigueMax() - _entity.getFatigue());
                if (this.m.PlanBExecTrack != null) {
                    local front = ::BGP.Autopilot.Frontline;
                    local auditCmd = this.m.PlanBExecTrack.Cmd;
                    front.traceNavCost(_entity, auditCmd, cost);
                    if (auditCmd != null && "NavAudit" in auditCmd) front.activeNavAudit = auditCmd;
                }
                if (cost.Tiles < 1)
                {
                    if (isStepAtk && this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Failure = "step_path_over_budget";
                    this.m.BlockedRound = ::Time.getRound();
                    this.m.Mode = null;
                    this.m.TargetTile = null;
                    this.m.ReapAimTile = null;
                    this.m.Skill = null;
                    return true;
                }
                this.getAgent().adjustCameraToTarget(dest);
                this.m.MovedTileID = _entity.getTile().ID;
                this.m.IsMoving = true;
                return false;
            }

            if (this.m.IsMoving)
            {
                if (!navigator.travel(_entity, _entity.getActionPoints(), _entity.getFatigueMax() - _entity.getFatigue()))
                {
                    this.m.IsMoving = false;
                    if (_entity.getTile().ID == this.m.MovedTileID)
                    {
                        if (isStepAtk && this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Failure = "step_travel_no_progress";
                        this.m.BlockedRound = ::Time.getRound();
                        this.m.Mode = null;
                        this.m.TargetTile = null;
                        this.m.ReapAimTile = null;
                        this.m.Skill = null;
                        return true;
                    }
                    return false;
                }
                return false;
            }

            local skill = this.m.Skill;
            local aim = this.m.ReapAimTile;
            local curTile = _entity.getTile();
            this.m.Mode = null;
            this.m.TargetTile = null;
            this.m.ReapAimTile = null;
            this.m.Skill = null;
            if (isStepAtk)
            {
                local issue = this.stepAttackIssue(_entity, skill, aim);
                if (issue != "")
                {
                    if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Failure = issue;
                    return true;
                }
            }
            if (isStepAtk || (skill != null && aim != null && skill.isUsable() && skill.isAffordable() && skill.isUsableOn(aim, curTile)))
            {
                local canFire = isStepAtk;
                if (!isStepAtk)
                {
                    // Re-verify strict zero friendly fire from actual post-move tile before executing AoE!
                    local chk = ::BGP.Autopilot.Frontline.evaluateAoEStrike(_entity, curTile, aim, skill, null, 2);
                    canFire = (chk.AlliesHit == 0 && chk.ActiveEnemies >= 2);
                }
                if (canFire)
                {
                    if (isStepAtk && this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Failure = "step_skill_use_failed";
                    local preApS = _entity.getActionPoints();
                    local preFatS = _entity.getFatigue();
                    local usedS = skill.use(aim);
                    // Battle Brothers `attackEntity` returns `false` on miss even when the attack executed and spent AP/Fatigue.
                    local spentS = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                        && (_entity.getActionPoints() < preApS || _entity.getFatigue() > preFatS);
                    local killedOrBskS = false;
                    if (this.m.PlanBExecTrack != null)
                    {
                        local trS = this.m.PlanBExecTrack;
                        if (trS.Pre.tgt_alive == 1 && (trS.TgtEnt == null || ::MSU.isNull(trS.TgtEnt) || !trS.TgtEnt.isAlive()))
                            killedOrBskS = true;
                        if (!killedOrBskS && trS.Pre.bsk_spent == 0 && _entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                        {
                            try {
                                local bskS = _entity.getSkills().getSkillByID("perk.berserk");
                                if (bskS != null && ("IsSpent" in bskS.m) && bskS.m.IsSpent)
                                    killedOrBskS = true;
                            } catch (eBskS) {}
                        }
                    }
                    if (usedS || spentS || killedOrBskS)
                    {
                        if (this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Executed = true;
                        if (isStepAtk && this.m.PlanBExecTrack != null) this.m.PlanBExecTrack.Failure = "";
                        local agPost = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive()) ? this.getAgent() : null;
                        if (agPost != null && !::MSU.isNull(agPost))
                        {
                            if (!_entity.isHiddenToPlayer())
                                agPost.declareAction();
                            if (skill.getDelay() != 0)
                                agPost.declareEvaluationDelay(skill.getDelay());
                        }
                    }
                }
            }
            return true;
        }

        if (this.m.Mode == "vanguard_move" || this.m.Mode == "uphill_bait" || this.m.Mode == "cohesive_advance" || this.m.Mode == "ranged_bait_step" || this.m.Mode == "flat_retreat_kite" || this.m.Mode == "ranged_pre_step" || this.m.Mode == "rally_pre_step" || this.m.Mode == "reach2_pre_surround" || this.m.Mode == "dynamic_melee_move" || this.m.Mode == "wounded_retreat" || this.m.Mode == "terrain_anchor" || this.m.Mode == "opening_terrain" || this.m.Mode == "step_attack" || this.m.Mode == "backline_kite" || this.m.Mode == "hazard_step" || this.m.Mode == "caster_reposition" || this.m.Mode == "polearm_row2" || this.m.Mode == "safe_approach" || this.m.Mode == "planb_cover_pull")
        {
            local navigator = ::Tactical.getNavigator();
            if (this.m.IsFirstExecuted)
            {
                this.m.IsFirstExecuted = false;
                local dest = this.m.TargetTile;
                if (dest == null || !dest.IsEmpty || dest.ID == _entity.getTile().ID)
                {
                    this.m.Mode = null;
                    this.m.TargetTile = null;
                    return true;
                }
                local settings = ::BGP.Autopilot.Frontline.navSettings(_entity, navigator);
                if (!navigator.findPath(_entity.getTile(), dest, settings, 0))
                {
                    this.m.BlockedRound = ::Time.getRound();
                    this.m.Mode = null;
                    this.m.TargetTile = null;
                    return true;
                }
                local cost = navigator.getCostForPath(_entity, settings, _entity.getActionPoints(), _entity.getFatigueMax() - _entity.getFatigue());
                if (this.m.PlanBExecTrack != null) {
                    local front = ::BGP.Autopilot.Frontline;
                    local auditCmd = this.m.PlanBExecTrack.Cmd;
                    front.traceNavCost(_entity, auditCmd, cost);
                    if (auditCmd != null && "NavAudit" in auditCmd) front.activeNavAudit = auditCmd;
                }
                if (cost.Tiles < 1)
                {
                    this.m.BlockedRound = ::Time.getRound();
                    this.m.Mode = null;
                    this.m.TargetTile = null;
                    return true;
                }
                this.getAgent().adjustCameraToTarget(dest);
                this.m.MovedTileID = _entity.getTile().ID;
                if (this.m.Mode == "terrain_anchor")
                    this.m.TerrainMovedRound = ::Time.getRound();
                else if (this.m.Mode == "opening_terrain")
                    this.m.OpeningMovedRound = ::Time.getRound();
                else if (this.m.Mode == "cohesive_advance")
                    this.m.CohesiveMovedRound = ::Time.getRound();
                else if (this.m.Mode == "uphill_bait")
                    this.m.UphillBaitRound = ::Time.getRound();
                else if (this.m.Mode == "backline_kite" || this.m.Mode == "hazard_step")
                    this.m.KitedRound = ::Time.getRound();
                else if (this.m.Mode == "caster_reposition")
                    this.m.CasterReposRound = ::Time.getRound();
                else if (this.m.Mode == "polearm_row2")
                    this.m.PolearmMovedRound = ::Time.getRound();
                else if (this.m.Mode == "safe_approach")
                    this.m.SafeApproachRound = ::Time.getRound();
                else if (this.m.Mode == "planb_cover_pull")
                    this.m.PlanBPullRound = ::Time.getRound();
                this.m.IsMoving = true;
                return false;
            }

            if (this.m.IsMoving)
            {
                if (!navigator.travel(_entity, _entity.getActionPoints(), _entity.getFatigueMax() - _entity.getFatigue()))
                {
                    this.m.IsMoving = false;
                    if (_entity.getTile().ID == this.m.MovedTileID)
                    {
                        this.m.BlockedRound = ::Time.getRound();
                        if (this.m.Mode == "opening_terrain")
                            this.m.OpeningMovedRound = -1;
                    }
                    else if (this.m.Mode == "opening_terrain")
                    {
                        // Gen 86.2: On 3-4 hex rear ridges (`FALLBACK_REAR`), keep `OpeningSettled` open after Round 1
                        // for brothers still on flat ground (`Level < TargetLvl`) so they finish climbing in Round 2.
                        local oPlanDone = true;
                        try {
                            local stOp = ::BGP.Autopilot.Frontline.battleState().OpeningPlan;
                            if (stOp != null && stOp.Mode == "FALLBACK_REAR" && ::Time.getRound() == 1
                                && _entity.getTile().Level < stOp.TargetLvl)
                                oPlanDone = false;
                        } catch (eOp) {}
                        if (oPlanDone)
                            this.m.OpeningSettled = true;
                        if (::BGP.Autopilot.Frontline.isRangedRole(_entity) && _entity.getTile().Level >= 1)
                            _entity.m.BGP_PerchRound <- ::Time.getRound();
                    }
                    else if (this.m.Mode == "terrain_anchor")
                    {
                        if (::BGP.Autopilot.Frontline.isRangedRole(_entity) && _entity.getTile().Level >= 1)
                            _entity.m.BGP_PerchRound <- ::Time.getRound();
                    }
                    else if (this.m.Mode == "ranged_bait_step")
                    {
                        this.m.RangedBaitSteppedRound = ::Time.getRound();
                        ++::BGP.Autopilot.Frontline.Perf.G70P1Triggers;
                    }
                    else if (this.m.Mode == "flat_retreat_kite")
                    {
                        this.m.FlatRetreatDoneRound = ::Time.getRound();
                        this.m.OpeningMovedRound = ::Time.getRound();
                        ++::BGP.Autopilot.Frontline.Perf.G70P6Triggers;
                    }
                    else if (this.m.Mode == "ranged_pre_step")
                    {
                        this.m.RangedPreStepRound = ::Time.getRound();
                        ++::BGP.Autopilot.Frontline.Perf.G70P2Triggers;
                    }
                    else if (this.m.Mode == "rally_pre_step")
                    {
                        this.m.RallySteppedRound = ::Time.getRound();
                    }
                    else if (this.m.Mode == "reach2_pre_surround")
                    {
                        this.m.Reach2PreStepRound = ::Time.getRound();
                        ++::BGP.Autopilot.Frontline.Perf.G70P5Triggers;
                    }
                    this.m.Mode = null;
                    this.m.TargetTile = null;
                    return true;
                }
                return false;
            }
        }

        this.m.Mode = null;
        this.m.TargetTile = null;
        this.m.Skill = null;
        return true;
    }
});
