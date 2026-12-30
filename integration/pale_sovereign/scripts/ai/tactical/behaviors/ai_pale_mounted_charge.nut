// Unified tactical heuristic AI behavior for Pale Sovereign Cavalry & Anti-Cavalry (Section 6.4 & 10.3).
// Evaluates via ::PaleSovereign.Mounts.AI and performs strict pre-execution re-validation with anti-freeze guards.
this.ai_pale_mounted_charge <- ::inherit("scripts/ai/tactical/behavior", {
    m = {
        Mode = null,
        Key = "",
        Skill = null,
        SkillID = "",
        TargetID = -1,
        TargetTile = null,
        StepTile = null,
        LandingTile = null,
        SwapItem = null,
        Priority = "normal",
        Phase = "idle",
        IsMoving = false,
        StartTileID = -1,
        MoveStartTime = 0.0,
        PhaseSteps = 0,
        WaitTicks = 0,
        TurnActions = 0,
        FailedRound = -1,
        FailedKeys = null,
        Hold = false,           // 本回合不让原版接敌行为把骑手走进控制区
        HoldRound = -1
    },

    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.PaleMountedCharge;
        this.m.Order = ::Const.AI.Behavior.Order.PaleMountedCharge;
        this.m.FailedKeys = {};
        this.behavior.create();
    }

    function resetPlan()
    {
        this.m.Mode = null;
        this.m.Key = "";
        this.m.Skill = null;
        this.m.SkillID = "";
        this.m.TargetID = -1;
        this.m.TargetTile = null;
        this.m.StepTile = null;
        this.m.LandingTile = null;
        this.m.SwapItem = null;
        this.m.Priority = "normal";
        this.m.Phase = "idle";
        this.m.IsMoving = false;
        this.m.StartTileID = -1;
        this.m.MoveStartTime = 0.0;
        this.m.PhaseSteps = 0;
        this.m.WaitTicks = 0;
    }

    function onTurnStarted()
    {
        this.resetPlan();
        this.m.Hold = false;
        this.m.TurnActions = 0;
        this.m.FailedRound = ::Time.getRound();
        this.m.FailedKeys = {};
    }

    function onTurnResumed()
    {
        this.resetPlan();
        this.m.TurnActions = 0;
        if (this.m.FailedRound != ::Time.getRound() || this.m.FailedKeys == null)
        {
            this.m.FailedRound = ::Time.getRound();
            this.m.FailedKeys = {};
        }
    }

    function markFailed( _key )
    {
        if (_key == null || _key == "")
            return;
        if (this.m.FailedKeys == null || this.m.FailedRound != ::Time.getRound())
        {
            this.m.FailedRound = ::Time.getRound();
            this.m.FailedKeys = {};
        }
        this.m.FailedKeys[_key] <- true;
    }

    function onEvaluate( _entity )
    {
        this.resetPlan();
        this.m.Hold = false;
        local M = ::PaleSovereign.Mounts;
        local AI = M.AI;
        if (!AI.isEntityValid(_entity))
            return ::Const.AI.Behavior.Score.Zero;
        if (this.m.TurnActions >= 6)
            return ::Const.AI.Behavior.Score.Zero;
        if (AI.isNavigating())
            return ::Const.AI.Behavior.Score.Zero;
        if (this.m.FailedRound != ::Time.getRound() || this.m.FailedKeys == null)
        {
            this.m.FailedRound = ::Time.getRound();
            this.m.FailedKeys = {};
        }

        local plan = AI.evaluateActor(this, _entity, this.m.FailedKeys);
        local id = _entity.getID();
        if (id in AI.LastDecisions && AI.LastDecisions[id].Round == ::Time.getRound())
        {
            this.m.Hold = AI.LastDecisions[id].Hold;
            this.m.HoldRound = ::Time.getRound();
        }
        if (plan == null || plan.Score <= 0.0)
            return ::Const.AI.Behavior.Score.Zero;

        // Hard safety check: mounted/cavalry units can never hold a slay_mount plan.
        if (plan.Mode == "slay_mount" && (!M.isWalker(_entity) || M.isCavalry(_entity)))
            return ::Const.AI.Behavior.Score.Zero;

        this.m.Mode = plan.Mode;
        this.m.Key = plan.Key;
        this.m.Skill = plan.Skill;
        this.m.SkillID = plan.SkillID;
        this.m.TargetID = plan.TargetID;
        this.m.TargetTile = plan.TargetTile;
        this.m.StepTile = plan.StepTile;
        this.m.LandingTile = plan.LandingTile;
        this.m.SwapItem = ("SwapItem" in plan) ? plan.SwapItem : null;
        this.m.Priority = plan.Priority;
        this.m.Phase = (plan.Mode == "move_charge" || plan.Mode == "move_only") ? "move" : (plan.Mode == "switch_lance" ? "swap" : "use");

        local mult = 1.0;
        try
        {
            local bm = this.getProperties().BehaviorMult;
            if (bm != null && this.m.ID >= 0 && this.m.ID < bm.len())
                mult = bm[this.m.ID];
        }
        catch (e) { mult = 1.0; }
        if (mult <= 0.0)
            mult = 1.0;

        return plan.Score * mult;
    }

    // Re-validate actor, target, visibility, mount state, and skill legality right before calling skill.use().
    function revalidateBeforeUse( _entity )
    {
        local M = ::PaleSovereign.Mounts;
        local AI = M.AI;
        if (!AI.isEntityValid(_entity))
            return false;
        if (AI.isNavigating())
            return false;

        local props = _entity.getCurrentProperties();
        if (props.IsStunned)
            return false;

        local mode = this.m.Mode;
        local tile = this.m.TargetTile;
        if (mode == null || tile == null)
            return false;

        // Refresh skill reference from actor container so stale/removed skills are caught immediately.
        local skill = this.m.SkillID != "" ? _entity.getSkills().getSkillByID(this.m.SkillID) : this.m.Skill;
        if (skill == null || skill.isHidden() || !skill.isUsable() || !skill.isAffordable())
            return false;
        if (M.getSkillBlock(skill) != null)
            return false;

        // Visibility check: NEVER call skill.use() on a tile invisible to the acting entity!
        if (!AI.isTileVisibleForAI(_entity, tile))
            return false;

        if (mode == "charge")
        {
            if (!M.isMounted(_entity) || props.IsRooted || _entity.isDisarmed())
                return false;
            if (M.getChargeBlock(_entity) != null)
                return false;
            local st = M.getState(_entity);
            if (st != null && "RaisedNoChargeRound" in st && st.RaisedNoChargeRound == ::Time.getRound())
                return false;
            if (st != null && st.Family.IsHorse && M.isStartledAt(_entity, _entity.getTile()))
                return false;
            if (!tile.IsOccupiedByActor)
                return false;
            local tgt = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID || tgt.isAlliedWith(_entity))
                return false;

            // Re-run shared P1 planCharge from current tile to verify legal path & landing.
            local plans = M.planCharge(_entity, tile, _entity.getTile());
            if (plans.len() == 0)
                return false;
            local chosen = null;
            if (this.m.LandingTile != null)
            {
                foreach (pl in plans)
                {
                    if (pl.Landing.ID == this.m.LandingTile.ID)
                    {
                        chosen = pl;
                        break;
                    }
                }
            }
            // 选定的落点没了就重新评估，不拿一个没算过风险的落点凑数
            if (chosen == null && this.m.LandingTile != null)
                return false;
            if (chosen == null)
                chosen = plans[0];
            if (chosen == null || chosen.Landing == null)
                return false;
            this.m.LandingTile = chosen.Landing;
            skill.m.PreferredLanding = chosen.Landing.ID;
            if (!skill.isUsableOn(tile))
            {
                skill.m.PreferredLanding = null;
                return false;
            }
            this.m.Skill = skill;
            return true;
        }

        if (mode == "spectral_charge")
        {
            if (!M.isMounted(_entity) || props.IsRooted || _entity.isDisarmed())
                return false;
            local specBlock = ("Content" in M && M.Content != null && "getSpectralChargeBlock" in M.Content)
                ? M.Content.getSpectralChargeBlock(_entity) : M.getChargeBlock(_entity);
            if (specBlock != null)
                return false;
            local st = M.getState(_entity);
            if (st != null && "RaisedNoChargeRound" in st && st.RaisedNoChargeRound == ::Time.getRound())
                return false;
            if (st != null && st.Family.IsHorse && M.isStartledAt(_entity, _entity.getTile()))
                return false;
            if (!tile.IsOccupiedByActor)
                return false;
            local tgt = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID || tgt.isAlliedWith(_entity))
                return false;

            // Re-run spectral charge planning from current tile to verify landing legality.
            local plans = null;
            try { plans = skill.getPlans(tile, _entity.getTile()); }
            catch (e)
            {
                try
                {
                    local pl = skill.getPlan(tile, _entity.getTile());
                    if (pl != null) plans = [pl];
                }
                catch (e2) { plans = null; }
            }
            if (plans == null || plans.len() == 0)
                return false;
            local chosen = null;
            if (this.m.LandingTile != null)
            {
                foreach (pl in plans)
                {
                    if ("Landing" in pl && pl.Landing != null && pl.Landing.ID == this.m.LandingTile.ID)
                    {
                        chosen = pl;
                        break;
                    }
                }
            }
            if (chosen == null && this.m.LandingTile != null)
                return false;
            if (chosen == null)
                chosen = plans[0];
            if (chosen == null || !("Landing" in chosen) || chosen.Landing == null)
                return false;
            this.m.LandingTile = chosen.Landing;
            try { skill.m.PreferredLanding = chosen.Landing.ID; }
            catch (e3) {}
            if (!skill.isUsableOn(tile))
            {
                try { skill.m.PreferredLanding = null; }
                catch (e4) {}
                return false;
            }
            this.m.Skill = skill;
            return true;
        }

        if (mode == "wheel_about")
        {
            if (!M.isMounted(_entity) || props.IsRooted)
                return false;
            local st = M.getState(_entity);
            if (st == null || st.Turn.Charged || st.Turn.Wheeled || st.Turn.Disengaged)
                return false;
            if (!tile.IsEmpty || tile.hasZoneOfControlOtherThan(_entity.getAlliedFactions()))
                return false;
            if (!skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "mount_bite")
        {
            if (!M.isMounted(_entity) || !tile.IsOccupiedByActor)
                return false;
            local tgt = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID || tgt.isAlliedWith(_entity))
                return false;
            if (!skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "mount_devour")
        {
            if (!M.isMounted(_entity) || !tile.IsCorpseSpawned)
                return false;
            if (!skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "mount_web")
        {
            if (!M.isMounted(_entity) || !tile.IsOccupiedByActor)
                return false;
            local tgt = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID || tgt.isAlliedWith(_entity))
                return false;
            if (M.getNetBlock(tgt) != null || tgt.getCurrentProperties().IsRooted)
                return false;
            if (!skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        // 圣教军骑手的主动技能：crusader_strike 打敌人，crusader_aid 帮队友；archer_shot 是骑射手选定的射法
        if (mode == "crusader_strike" || mode == "crusader_aid" || mode == "archer_shot" || mode == "strike")
        {
            if (mode != "strike" && !M.isMounted(_entity) || !tile.IsOccupiedByActor)
                return false;
            local tgt = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID || tgt.isAlliedWith(_entity) != (mode == "crusader_aid") || !skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "spearwall")
        {
            if (!M.isWalker(_entity) || _entity.isDisarmed() || _entity.getTile().ID != tile.ID || _entity.getSkills().hasSkill("effects.spearwall"))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "unhorse")
        {
            if (!M.isWalker(_entity) || !tile.IsOccupiedByActor)
                return false;
            local tgt = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID || tgt.isAlliedWith(_entity) || !M.hasPhysicalMount(tgt) || !skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        if (mode == "slay_mount")
        {
            // Hard double-check: never allow mounted/cavalry units to execute Slay Mount!
            if (!M.isWalker(_entity) || M.isCavalry(_entity) || _entity.isDisarmed())
                return false;
            if (!tile.IsOccupiedByActor)
                return false;
            local tgt = AI.unwrap(tile.getEntity());
            if (!AI.isEntityValid(tgt) || tgt.getID() != this.m.TargetID || tgt.isAlliedWith(_entity))
                return false;
            if (!M.hasPhysicalMount(tgt))
                return false;
            if (!skill.isUsableOn(tile))
                return false;
            this.m.Skill = skill;
            return true;
        }

        return false;
    }

    function clearPreferredLanding()
    {
        if (this.m.Skill != null)
        {
            try { this.m.Skill.m.PreferredLanding = null; }
            catch (e) {}
        }
    }

    function abortAndFinish()
    {
        this.clearPreferredLanding();
        this.markFailed(this.m.Key);
        this.resetPlan();
        return true;
    }

    function onExecute( _entity )
    {
        local M = ::PaleSovereign.Mounts;
        local AI = M.AI;

        if (!AI.isEntityValid(_entity) || this.m.Mode == null)
            return this.abortAndFinish();

        // 等待：让出先手，本轮末尾再回来判断
        if (this.m.Mode == "wait")
        {
            this.markFailed(this.m.Key);
            this.resetPlan();
            if (!_entity.isWaitActionSpent() && ::Tactical.TurnSequenceBar.canEntityWait(_entity))
                ::Tactical.TurnSequenceBar.entityWaitTurn(_entity);
            return true;
        }

        local nav = ::Tactical.getNavigator();

        // Phase 0: Lance <-> Backup weapon swap (zero-freeze, max once per round per actor).
        if (this.m.Phase == "swap" && this.m.Mode == "switch_lance")
        {
            if (nav.IsTravelling)
            {
                ++this.m.WaitTicks;
                if (this.m.WaitTicks > 180)
                    return this.abortAndFinish();
                return false;
            }
            local swap = this.m.SwapItem;
            local items = _entity.getItems();
            if (swap == null || ::MSU.isNull(swap) || items == null)
                return this.abortAndFinish();
            local bag = items.getAllItemsAtSlot(::Const.ItemSlot.Bag);
            if (bag == null || bag.find(swap) == null)
                return this.abortAndFinish();
            local swAP = AI.getItemSwitchAP(_entity);
            if (_entity.getActionPoints() < swAP)
                return this.abortAndFinish();

            local curMain = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
            // payForAction 只扣行动点，没有返回值；能不能付要先问 isActionAffordable
            if (!items.isActionAffordable([curMain, swap]))
                return this.abortAndFinish();
            items.payForAction([curMain, swap]);
            if (curMain != null && curMain != -1)
                items.unequip(curMain);
            items.removeFromBag(swap);
            local condition = swap.getCondition();
            items.equip(swap);
            if (M.isLance(swap))
                swap.setCondition(condition);   // 原版给非玩家装上满耐久武器时会随机磨旧，骑枪靠耐久吃饭，不能白掉
            if (curMain != null && curMain != -1 && items.hasEmptySlot(::Const.ItemSlot.Bag))
                items.addToBag(curMain);

            AI.LanceSwitchRound[_entity.getID()] <- ::Time.getRound();
            M.refreshMountFatigue(_entity);
            _entity.getSkills().update();
            _entity.setDirty(true);
            ++this.m.TurnActions;
            local agent = this.getAgent();
            if (agent != null && !::MSU.isNull(agent))
            {
                if (!_entity.isHiddenToPlayer())
                    agent.declareAction();
                agent.declareEvaluationDelay(220);
            }
            this.resetPlan();
            return true;
        }

        // The navigator needs a moment to settle. Handing over earlier makes onEvaluate skip this behavior
        // (AI.isNavigating), and the vanilla advance takes the action points meant for the next step.
        if (this.m.Phase == "arrived")
        {
            if (nav.IsTravelling && ++this.m.WaitTicks <= 180)
                return false;
            if (this.m.SkillID == "move_wall_step")
                M.Battle.WallPosts[_entity.getID()] <- ::Time.getRound();
            ++this.m.TurnActions;
            this.resetPlan();
            return true;
        }

        // Phase 1: Movement (for move_only or step-then-charge).
        if (this.m.Phase == "move")
        {
            if (!this.m.IsMoving)
            {
                if (nav.IsTravelling)
                {
                    ++this.m.WaitTicks;
                    if (this.m.WaitTicks > 180)
                        return this.abortAndFinish();
                    return false;
                }
                ++this.m.PhaseSteps;
                if (this.m.PhaseSteps > 6)
                    return this.abortAndFinish();

                local dest = this.m.StepTile;
                local origin = _entity.getTile();
                if (dest == null || !dest.IsEmpty || dest.ID == origin.ID || _entity.getCurrentProperties().IsRooted
                    || _entity.getCurrentProperties().IsStunned)
                    return this.abortAndFinish();
                // For move_charge, verify the charge target is still alive, visible, and hostile before stepping!
                if (this.m.Mode == "move_charge")
                {
                    local cTile = this.m.TargetTile;
                    if (cTile == null || !cTile.IsOccupiedByActor || !AI.isTileVisibleForAI(_entity, cTile))
                        return this.abortAndFinish();
                    local cTgt = AI.unwrap(cTile.getEntity());
                    if (!AI.isEntityValid(cTgt) || cTgt.getID() != this.m.TargetID || cTgt.isAlliedWith(_entity))
                        return this.abortAndFinish();
                    if (!M.isMounted(_entity) || M.getChargeBlock(_entity) != null)
                        return this.abortAndFinish();
                }

                local settings = AI.buildNavSettings(_entity);
                if (!nav.findPath(origin, dest, settings, 0))
                    return this.abortAndFinish();
                local cost = nav.getCostForPath(_entity, settings, _entity.getActionPoints(), _entity.getFatigueMax() - _entity.getFatigue());
                if (!cost.IsComplete || cost.End == null || cost.End.ID != dest.ID || cost.Tiles < 1)
                    return this.abortAndFinish();

                if (this.m.SkillID == "move_fh_reaver")
                {
                    local tile = this.m.TargetTile;
                    if (tile == null || !tile.IsOccupiedByActor || tile.getEntity().getID() != this.m.TargetID
                        || !::PaleSovereign.FH.reaverLane(_entity,this.m.Skill,tile.getEntity(),dest,cost.Tiles,cost.ActionPointsRequired))
                        return this.abortAndFinish();
                }
                if (this.m.SkillID == "move_frontier_rush")
                {
                    local sk = this.m.Skill, tile = this.m.TargetTile;
                    if (sk == null || ::MSU.isNull(sk) || sk.isGarbage() || !sk.isUsable() || !tile.IsOccupiedByActor
                        || !AI.isEntityValid(tile.getEntity()) || tile.getEntity().getID() != this.m.TargetID
                        || tile.getEntity().isAlliedWith(_entity) || !AI.isTileVisibleForAI(_entity,tile)
                        || cost.ActionPointsRequired + sk.getActionPointCost() + _entity.getCurrentProperties().AdditionalActionPointCost > _entity.getActionPoints()
                        || ::PaleSovereign.FH.rushLanding(_entity,tile,sk.m.Key,dest) == null) return this.abortAndFinish();
                }
                this.m.StartTileID = origin.ID;
                this.m.MoveStartTime = ::Time.getExactTime();
                if (!_entity.isHiddenToPlayer() || dest.IsVisibleForPlayer)
                {
                    local camAgent = this.getAgent();
                    if (camAgent != null && !::MSU.isNull(camAgent))
                        camAgent.adjustCameraToTarget(dest);
                }
                this.m.IsMoving = true;
                this.m.WaitTicks = 0;
                return false;
            }

            if (nav.travel(_entity, _entity.getActionPoints(), _entity.getFatigueMax() - _entity.getFatigue()))
            {
                if (::Time.getExactTime() - this.m.MoveStartTime > 10.0)
                    return this.abortAndFinish();
                return false;
            }

            this.m.IsMoving = false;
            if (!AI.isEntityValid(_entity))
            {
                this.resetPlan();
                return true;
            }

            local curTile = _entity.getTile();
            if (curTile.ID == this.m.StartTileID)
                return this.abortAndFinish();

            if (this.m.Mode == "move_only")
            {
                this.m.Phase = "arrived";
                this.m.WaitTicks = 0;
                return false;
            }

            // Transition move_charge -> charge cleanly after navigator finishes travel.
            this.m.Mode = "charge";
            this.m.Phase = "use";
            this.m.IsFirstExecuted = false;
            this.m.WaitTicks = 0;
            return false;
        }

        // Phase 2: Execute skill (wait cleanly if navigator is still finishing an animation frame).
        if (nav.IsTravelling)
        {
            ++this.m.WaitTicks;
            if (this.m.WaitTicks > 180)
                return this.abortAndFinish();
            return false;
        }

        ++this.m.PhaseSteps;
        if (this.m.PhaseSteps > 6)
            return this.abortAndFinish();

        if (!this.revalidateBeforeUse(_entity))
            return this.abortAndFinish();

        local tile = this.m.TargetTile;
        local skill = this.m.Skill;
        local mode = this.m.Mode;
        local targetID = this.m.TargetID;

        // First frame camera/visibility polish for direct skill uses (matching vanilla/crusader behavior).
        if (this.m.IsFirstExecuted)
        {
            this.m.IsFirstExecuted = false;
            if (tile.IsVisibleForPlayer && _entity.isHiddenToPlayer())
            {
                _entity.setDiscovered(true);
                _entity.getTile().addVisibilityForFaction(::Const.Faction.Player);
            }
            if (!_entity.isHiddenToPlayer() || tile.IsVisibleForPlayer)
            {
                local camAgent = this.getAgent();
                if (camAgent != null && !::MSU.isNull(camAgent))
                {
                    camAgent.adjustCameraToTarget(tile);
                    return false;
                }
            }
        }

        local preAP = _entity.getActionPoints();
        local preFat = _entity.getFatigue();
        local preTileID = _entity.getTile().ID;
        local used = false;
        try
        {
            used = skill.use(tile);
        }
        catch (e)
        {
            ::logError("[亡灵主宰·骑兵AI] 执行技能 " + this.m.SkillID + " 异常：" + e);
            return this.abortAndFinish();
        }
        this.clearPreferredLanding();

        // Attack skills return false on miss even when validly executed and AP/Fatigue were spent.
        local progressed = used;
        if (!progressed && AI.isEntityValid(_entity))
        {
            if (_entity.getActionPoints() < preAP || _entity.getFatigue() > preFat || _entity.getTile().ID != preTileID)
                progressed = true;
            else if (targetID >= 0 && (!tile.IsOccupiedByActor || !AI.isEntityValid(tile.getEntity()) || tile.getEntity().getID() != targetID))
                progressed = true;
        }

        if (!progressed)
            return this.abortAndFinish();

        ++this.m.TurnActions;
        if (AI.isEntityValid(_entity))
        {
            local agent = this.getAgent();
            if (agent != null && !::MSU.isNull(agent))
            {
                if (!_entity.isHiddenToPlayer() || tile.IsVisibleForPlayer)
                    agent.declareAction();
                if (mode == "charge" || mode == "spectral_charge" || mode == "wheel_about")
                    agent.declareEvaluationDelay(450);
                else if (skill.getDelay() != 0)
                    agent.declareEvaluationDelay(skill.getDelay());
            }
        }
        this.resetPlan();
        return true;
    }
});
