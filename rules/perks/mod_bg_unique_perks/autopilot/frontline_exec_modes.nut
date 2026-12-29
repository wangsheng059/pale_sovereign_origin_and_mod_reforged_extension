local A = ::BGP.Autopilot;
local F = A.Frontline;

F.frontlineOnExecute <- function( _entity )
{
        if (this.m.Mode == "wait")
        {
            this.m.Mode = null;
            if (::Tactical.TurnSequenceBar.canEntityWait(_entity))
            {
                ::Tactical.TurnSequenceBar.entityWaitTurn(_entity);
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
                local partnerEntR = (dest.IsOccupiedByActor && dest.getEntity() != null && !::MSU.isNull(dest.getEntity()))
                    ? dest.getEntity() : null;
                local partnerRotId = partnerEntR != null ? partnerEntR.getID() : -1;
                // Compute all pre/post ZoC counts BEFORE rot.use(dest): C++ switchEntities temporarily unplaces
                // both entities during the async swap animation, so calling .getTile() right after crashes natively!
                local origTileR = null;
                try { if (_entity.isPlacedOnMap()) origTileR = _entity.getTile(); } catch (eRZ0) {}
                local myPreZocR = 0, myPostZocR = 0, partnerPreZocR = 0, partnerPostZocR = 0;
                try {
                    if (origTileR != null) myPreZocR = origTileR.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                    myPostZocR = dest.getZoneOfControlCountOtherThan(_entity.getAlliedFactions());
                } catch (eRZ1) {}
                try {
                    if (partnerEntR != null)
                    {
                        partnerPreZocR = dest.getZoneOfControlCountOtherThan(partnerEntR.getAlliedFactions());
                        if (origTileR != null) partnerPostZocR = origTileR.getZoneOfControlCountOtherThan(partnerEntR.getAlliedFactions());
                    }
                } catch (eRZ2) {}
                local usedR = rot.use(dest);
                local spentR = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                    && (_entity.getActionPoints() < preApR || _entity.getFatigue() > preFatR);
                if (usedR || spentR)
                {
                    executedRot = true;
                    if (partnerRotId >= 0) this.m.LastRotPartnerID = partnerRotId;
                    try {
                        if (partnerEntR != null && !::MSU.isNull(partnerEntR) && partnerEntR.isAlive()
                            && partnerPreZocR >= 1 && partnerPostZocR == 0)
                            partnerEntR.getFlags().set("bgp_rot_rescued_round", ::Time.getRound());
                    } catch (eRR1) {}
                    try {
                        if (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive()
                            && myPreZocR >= 1 && myPostZocR == 0)
                            _entity.getFlags().set("bgp_rot_rescued_round", ::Time.getRound());
                    } catch (eRR2) {}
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

        if (this.m.Mode == "local_hold_pass")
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

        if (this.m.Mode == "shieldwall" || this.m.Mode == "indomitable" || this.m.Mode == "spearwall" || this.m.Mode == "riposte" || this.m.Mode == "take_aim" || this.m.Mode == "local_recover")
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

        if (this.m.Mode == "throw_net" || this.m.Mode == "g76_decapitate" || this.m.Mode == "local_skill_target")
        {
            local net = this.m.Skill;
            local dest = this.m.TargetTile;
            this.m.Mode = null;
            this.m.Skill = null;
            this.m.TargetTile = null;
            local executedD = false;
            if ((net != null && dest != null && net.isUsable() && net.isAffordable() && (!this.isMechTargeted(net) || net.isUsableOn(dest))))
            {
                local preApD = _entity.getActionPoints();
                local preFatD = _entity.getFatigue();
                local usedD = net.use(dest);
                // In Battle Brothers `skill.use()` returns `false` on a missed attack even though AP/Fatigue were spent and the attack executed.
                // Also recognize target death or Berserk trigger in case a 0-fat 4-AP attack + 4-AP Berserk refund leaves net AP & fatigue unchanged.
                local spentD = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                    && (_entity.getActionPoints() < preApD || _entity.getFatigue() > preFatD);
                if (usedD || spentD)
                {
                    executedD = true;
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
            if (!executedD && net != null)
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

        if (this.m.Mode == "local_stow_offhand")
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
                }
            }
            return true;
        }

        if (this.m.Mode == "unbag_net")
        {
            local net = this.m.WeaponToEquip;
            this.m.Mode = null;
            this.m.WeaponToEquip = null;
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
                }
            }
            if (!equippedOk)
                this.m.SwapFailedRound = ::Time.getRound();
            return true;
        }

        if (this.m.Mode == "switch_melee" || this.m.Mode == "out_of_ammo_melee" || this.m.Mode == "hybrid_ranged_swap" || this.m.Mode == "reequip_main")
        {
            local isHybrid = (this.m.Mode == "hybrid_ranged_swap");
            local isOutOfAmmo = (this.m.Mode == "out_of_ammo_melee");
            local w = this.m.WeaponToEquip;
            this.m.Mode = null;
            this.m.WeaponToEquip = null;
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
            if (!equippedOkM)
                this.m.SwapFailedRound = ::Time.getRound();
            return true;
        }

        if (this.m.Mode == "step_reap")
        {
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
                    this.m.Mode = null;
                    this.m.TargetTile = null;
                    this.m.ReapAimTile = null;
                    this.m.Skill = null;
                    return true;
                }
                local settings = ::BGP.Autopilot.Frontline.navSettings(_entity, navigator);
                if (!navigator.findPath(_entity.getTile(), dest, settings, 0))
                {
                    this.m.BlockedRound = ::Time.getRound();
                    this.m.Mode = null;
                    this.m.TargetTile = null;
                    this.m.ReapAimTile = null;
                    this.m.Skill = null;
                    return true;
                }
                local cost = navigator.getCostForPath(_entity, settings, _entity.getActionPoints(), _entity.getFatigueMax() - _entity.getFatigue());
                if (cost.Tiles < 1)
                {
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
            if ((skill != null && aim != null && skill.isUsable() && skill.isAffordable() && skill.isUsableOn(aim, curTile)))
            {
                local canFire = false;

                {
                    // Re-verify strict zero friendly fire from actual post-move tile before executing AoE!
                    local chk = ::BGP.Autopilot.Frontline.evaluateAoEStrike(_entity, curTile, aim, skill, null, 2);
                    canFire = (chk.AlliesHit == 0 && chk.ActiveEnemies >= 2);
                }
                if (canFire)
                {
                    local preApS = _entity.getActionPoints();
                    local preFatS = _entity.getFatigue();
                    local usedS = skill.use(aim);
                    // Battle Brothers `attackEntity` returns `false` on miss even when the attack executed and spent AP/Fatigue.
                    local spentS = (_entity != null && !::MSU.isNull(_entity) && _entity.isAlive())
                        && (_entity.getActionPoints() < preApS || _entity.getFatigue() > preFatS);
                    if (usedS || spentS)
                    {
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

        if (this.m.Mode == "vanguard_move" || this.m.Mode == "uphill_bait" || this.m.Mode == "cohesive_advance" || this.m.Mode == "ranged_bait_step" || this.m.Mode == "flat_retreat_kite" || this.m.Mode == "ranged_pre_step" || this.m.Mode == "rally_pre_step" || this.m.Mode == "reach2_pre_surround" || this.m.Mode == "dynamic_melee_move" || this.m.Mode == "wounded_retreat" || this.m.Mode == "terrain_anchor" || this.m.Mode == "opening_terrain" || this.m.Mode == "step_attack" || this.m.Mode == "backline_kite" || this.m.Mode == "hazard_step" || this.m.Mode == "caster_reposition" || this.m.Mode == "polearm_row2" || this.m.Mode == "safe_approach")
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
};
