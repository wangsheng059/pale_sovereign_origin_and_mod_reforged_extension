// Plan B HTTP client, navigation/execution auditing, follow-up validation, agent/UI hooks, and tactical HUD.
local A = ::BGP.Autopilot;
local F = A.Frontline;

// Keep navigation telemetry on the command, including rejections before travel.
F.activeNavAudit <- null;
F.traceNavCost <- function(actor, cmd, cost, skill = null, preview = null)
{
    if (cmd == null || !this.PlanB.Audit4Table) return;
    try {
        local d = ("NavAudit" in cmd) ? cmd.NavAudit : {path = [], climbs = 0};
        cmd.NavAudit <- d;
        local t = actor.getTile();
        d.start_x <- t.SquareCoords.X;
        d.start_y <- t.SquareCoords.Y;
        d.start_level <- t.Level;
        d.ap <- actor.getActionPoints();
        d.fat <- actor.getFatigue();
        d.fat_room <- actor.getFatigueMax() - actor.getFatigue();
        local phase = preview == null ? "travel_" : "preview_";
        d[phase+"tiles"] <- cost.Tiles;
        d[phase+"ap"] <- cost.ActionPointsRequired;
        d[phase+"fat"] <- cost.FatigueRequired;
        if (cost.End != null) {
            d[phase+"x"] <- cost.End.SquareCoords.X;
            d[phase+"y"] <- cost.End.SquareCoords.Y;
        }
        if (preview != null) {
            d.skill_ap <- skill.getActionPointCost();
            d.skill_fat <- skill.getFatigueCost();
            d.after_ap <- preview.AP;
            d.after_fat <- preview.Fat;
            local va = actor.getSkills().getSkillByID("perk.rf_vigorous_assault");
            d.va_tiles <- va == null ? -1 : va.m.NumTilesMoved;
        }
    } catch (ignoreNav) {}
};

F.recordPlanBExecAudit <- function( _pbState, _status, _cmd, _actualSkillId, _actualTargetExtId, _actualTileX, _actualTileY, _reason, _deltas = null )
{
    if (_pbState == null) return;
    local reqId = (_cmd != null && ("ReqID" in _cmd)) ? _cmd.ReqID : -1;
    local actorId = (_cmd != null && ("ActorID" in _cmd)) ? _cmd.ActorID : -1;
    local fromBag = (_cmd != null && ("FromBagStep2" in _cmd) && _cmd.FromBagStep2 == true);
    local reqSid = (_cmd != null && ("OrigSkillID" in _cmd) && _cmd.OrigSkillID != null && _cmd.OrigSkillID != "")
        ? _cmd.OrigSkillID
        : ((_cmd != null && ("SkillID" in _cmd) && _cmd.SkillID != null) ? _cmd.SkillID : "");
    local stepKeyStr = (_cmd != null && ("StepKey" in _cmd) && _cmd.StepKey != null) ? _cmd.StepKey : "";
    local prevStepKeyStr = (_cmd != null && ("PrevStepKey" in _cmd) && _cmd.PrevStepKey != null) ? _cmd.PrevStepKey : "";
    local rec = {
        ReqID = reqId,
        ActorID = actorId,
        Round = ::Time.getRound(),
        Status = _status != null ? _status : "",
        FromBag = fromBag,
        StepKey = stepKeyStr,
        PrevStepKey = prevStepKeyStr,
        ReqKind = (_cmd != null && ("Kind" in _cmd) && _cmd.Kind != null) ? _cmd.Kind : "",
        ReqSkillID = reqSid,
        ReqTargetExtID = (_cmd != null && ("TargetExtID" in _cmd)) ? _cmd.TargetExtID : -1,
        ReqDestX = (_cmd != null && ("DestX" in _cmd)) ? _cmd.DestX : -1,
        ReqDestY = (_cmd != null && ("DestY" in _cmd)) ? _cmd.DestY : -1,
        ActualSkillID = _actualSkillId != null ? _actualSkillId : "",
        ActualTargetExtID = _actualTargetExtId,
        ActualTileX = _actualTileX,
        ActualTileY = _actualTileY,
        Reason = _reason != null ? _reason : ""
    };
    _pbState.PlanBLastExecAudit <- rec;
    if (this.PlanB.Audit4Table)
    {
        local deltaJson = "";
        if (_deltas != null && typeof _deltas == "table")
        {
            foreach (dk in [
                "ap_before", "ap_after", "fat_before", "fat_after", "tile_before", "tile_after", "actor_tile_x", "actor_tile_y", "aim_tile_x", "aim_tile_y", "move_complete",
                "tgt_hp_before", "tgt_hp_after", "tgt_barm_before", "tgt_barm_after",
                "tgt_harm_before", "tgt_harm_after", "tgt_bleed_before", "tgt_bleed_after",
                "tgt_inj_before", "tgt_inj_after"
            ])
            {
                if (dk in _deltas)
                    deltaJson += ",\"" + dk + "\":" + _deltas[dk];
            }
        }
        if (_cmd != null && "NavAudit" in _cmd)
        {
            local nav = _cmd.NavAudit;
            local pathJson = "";
            foreach (i,step in nav.path) pathJson += (i ? "," : "") + step;
            deltaJson += ",\"nav\":{\"path\":[" + pathJson + "]";
            foreach (k,v in nav)
                if (k != "path" && typeof v == "integer") deltaJson += ",\"" + k + "\":" + v;
            deltaJson += "}";
        }
        local audJson = "{\"req_id\":" + rec.ReqID
            + ",\"actor_id\":" + rec.ActorID
            + ",\"round\":" + rec.Round
            + ",\"status\":\"" + rec.Status + "\""
            + ",\"from_bag\":" + (rec.FromBag ? "true" : "false")
            + ",\"step_key\":\"" + rec.StepKey + "\""
            + ",\"prev_step_key\":\"" + rec.PrevStepKey + "\""
            + ",\"req_kind\":\"" + rec.ReqKind + "\""
            + ",\"req_skill_id\":\"" + rec.ReqSkillID + "\""
            + ",\"req_target_ext_id\":" + rec.ReqTargetExtID
            + ",\"req_dest_x\":" + rec.ReqDestX
            + ",\"req_dest_y\":" + rec.ReqDestY
            + ",\"actual_skill_id\":\"" + rec.ActualSkillID + "\""
            + ",\"actual_target_ext_id\":" + rec.ActualTargetExtID
            + ",\"actual_tile_x\":" + rec.ActualTileX
            + ",\"actual_tile_y\":" + rec.ActualTileY
            + ",\"reason\":\"" + rec.Reason + "\""
            + deltaJson + "}";
        ::Time.scheduleEvent(::TimeUnit.Real, 1, function( _payload ) {
            try {
                if (::Tactical.State == null || ::MSU.isNull(::Tactical.State)) return;
                local tscr = ::Tactical.State.m.TacticalScreen;
                if (tscr == null || tscr.m.JSHandle == null) return;
                tscr.m.JSHandle.asyncCall("bgpPlanBAudit", _payload);
            } catch (eAudSend) {}
        }, audJson);
    }
};

// #119: Honest follow-up resource & real Berserk observation formatter (zero guessed `act_ref`).
F.formatPlanBFollowUpDiag <- function( _actor, _cmd, _fuMeta, _reason, _replan )
{
    local isCond = (_cmd != null && ("Conditional" in _cmd) && _cmd.Conditional == true) ? 1 : 0;
    local diag = _reason + "|fu_cond=" + isCond + "|replan=" + (_replan ? 1 : 0);
    try {
        if (_actor != null && !::MSU.isNull(_actor) && _actor.isAlive())
        {
            local apNow = _actor.getActionPoints();
            local fatNow = _actor.getFatigue();
            local expBase = (_cmd != null && ("ExpBaseAp" in _cmd)) ? _cmd.ExpBaseAp : -1;
            local expDef = (_cmd != null && ("ExpApDeficit" in _cmd)) ? _cmd.ExpApDeficit : 0;
            local skAp = (_cmd != null && ("ReqAp" in _cmd)) ? _cmd.ReqAp : -1;
            local skFat = (_cmd != null && ("ReqFat" in _cmd)) ? _cmd.ReqFat : -1;
            local skU = -1, skA = -1;
            if (_cmd != null && ("SkillID" in _cmd) && _cmd.SkillID != "" && _cmd.SkillID.find("bag:") != 0)
            {
                local sObj = _actor.getSkills().getSkillByID(_cmd.SkillID);
                if (sObj != null)
                {
                    skAp = sObj.getActionPointCost();
                    skFat = sObj.getFatigueCost();
                    skU = sObj.isUsable() ? 1 : 0;
                    skA = sObj.isAffordable() ? 1 : 0;
                }
            }
            local obsSrc = (_fuMeta != null) ? _fuMeta : ((_cmd != null && ("Step1Obs" in _cmd)) ? _cmd.Step1Obs : null);
            local s1Kill = (obsSrc != null && ("Step1Killed" in obsSrc)) ? obsSrc.Step1Killed : -1;
            local bskFired = (obsSrc != null && ("BerserkFired" in obsSrc)) ? obsSrc.BerserkFired : -1;
            local preAp = (obsSrc != null && ("Step1PreAp" in obsSrc)) ? obsSrc.Step1PreAp : -1;
            local apDelta = (obsSrc != null && ("Step1ObsApDelta" in obsSrc)) ? obsSrc.Step1ObsApDelta : 0;
            diag += "|fu_obs[s1_kill=" + s1Kill + ",bsk_fired=" + bskFired + ",pre_ap=" + preAp
                + ",act_ap=" + apNow + ",ap_delta=" + apDelta + ",exp_base_ap=" + expBase
                + ",exp_def=" + expDef + ",act_fat=" + fatNow + ",sk_ap=" + skAp
                + ",sk_fat=" + skFat + ",sk_u=" + skU + ",sk_a=" + skA + "]";
        }
    } catch (eFuFmt) {}
    return diag;
};

F.planBVisEnemySigMatches <- function( _beforeSig, _nowSig, _killedId )
{
    if (_beforeSig == _nowSig)
        return true;
    if (_killedId == null || _killedId < 0 || _beforeSig == null || _beforeSig == "")
        return false;
    local kStr = "" + _killedId;
    local parts = split(_beforeSig, ",");
    local filtered = "";
    local removed = false;
    foreach (p in parts)
    {
        if (!removed && p == kStr)
        {
            removed = true;
            continue;
        }
        filtered += (filtered.len() > 0 ? "," : "") + p;
    }
    return removed && filtered == _nowSig;
};

// #119: Re-judge a queued (conditional or unconditional) follow-up strictly against actual post-step1
// live AP, Fatigue, skill usability/affordability, and target state BEFORE promotion or execution.
F.validatePlanBFollowUpLive <- function( _actor, _fu, _myTile )
{
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || !_actor.isPlacedOnMap() || _myTile == null)
        return { Ok = false, Reason = "fu_actor_invalid" };
    if (_fu == null || _fu.Cmd == null)
        return { Ok = false, Reason = "fu_missing_cmd" };
    local cmd = _fu.Cmd;
    local ck = ("Kind" in cmd) ? cmd.Kind : "";
    local killedIdF = ("Step1KilledID" in _fu) ? _fu.Step1KilledID : -1;
    local sigOkF = this.planBVisEnemySigMatches(_fu.VisEnemySig, this.planBVisEnemySig(), killedIdF);
    if (!sigOkF && ck == "wait")
    {
        // Distant fog-of-war enemy reveals after a forward Step->Pin move MUST NOT abort a planned Wait follow-up,
        // unless an unacted hostile melee threat is now immediately within strike reach (d==1 or Reach-2 at d==2).
        local hasImmUnactedMeleeF = false;
        try {
            local allF = ::Tactical.Entities.getAllInstances();
            foreach (facF in allF)
            {
                foreach (entF in facF)
                {
                    if (entF == null || ::MSU.isNull(entF) || !entF.isAlive() || entF.isDying()
                        || !entF.isPlacedOnMap() || entF.isAlliedWith(_actor)
                        || entF.getMoraleState() == ::Const.MoraleState.Fleeing
                        || entF.isTurnDone() || entF.getCurrentProperties().IsStunned
                        || entF.isArmedWithRangedWeapon())
                        continue;
                    local ftF = entF.getTile();
                    if (ftF == null || ::Math.abs(ftF.Level - _myTile.Level) > 1)
                        continue;
                    local dF = _myTile.getDistanceTo(ftF);
                    if (dF == 1 || (dF == 2 && entF.getIdealRange() >= 2))
                    {
                        hasImmUnactedMeleeF = true;
                        break;
                    }
                }
                if (hasImmUnactedMeleeF) break;
            }
        } catch (eSigW) {}
        if (!hasImmUnactedMeleeF)
            sigOkF = true;
    }
    if (_fu.ActorID != _actor.getID()
        || _fu.Round != ::Time.getRound()
        || _fu.WaitSpent != (_actor.isWaitActionSpent() ? 1 : 0)
        || !sigOkF
        || (_fu.ExpectedX >= 0 && (_myTile.SquareCoords.X != _fu.ExpectedX || _myTile.SquareCoords.Y != _fu.ExpectedY)))
    {
        return { Ok = false, Reason = "fu_state_mismatch" };
    }
    local apF = _actor.getActionPoints();
    local fatLeft = ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
    local usesFat = this.planBUsesFatigue(_actor.getCurrentProperties());
    local isCond = ("Conditional" in cmd) && cmd.Conditional == true;
    local reqKillRef = ("ReqKillRefund" in cmd) && cmd.ReqKillRefund == true;
    local bskFired = ("BerserkFired" in _fu) ? _fu.BerserkFired : -1;

    local fuTgt = null;
    if (("TargetExtID" in cmd) && cmd.TargetExtID >= 0 && ck != "throw_bomb")
    {
        fuTgt = ::Tactical.getEntityByID(cmd.TargetExtID);
        if (fuTgt == null || ::MSU.isNull(fuTgt) || !fuTgt.isAlive() || fuTgt.isDying() || !fuTgt.isPlacedOnMap())
            return { Ok = false, Reason = "fu_target_gone" };
    }
    local canSWF = (!_actor.isWaitActionSpent() && _actor.getSkills().hasSkill("perk.rf_second_wind")
        && apF < ::Math.min(4, _actor.getActionPointsMax()));
    if (ck == "wait")
    {
        if (_actor.isWaitActionSpent())
            return { Ok = false, Reason = "fu_wait_spent" };
        if (!canSWF && (apF < 2 || !this.canMeaningfullyWait(_actor)))
            return { Ok = false, Reason = "fu_wait_unusable" };
        return { Ok = true, Reason = "" };
    }
    if (ck == "hold_pass")
    {
        local inZocF = _myTile.getZoneOfControlCountOtherThan(_actor.getAlliedFactions()) > 0;
        if (inZocF && apF >= 4)
            return { Ok = false, Reason = "fu_hold_pass_in_zoc_high_ap" };
        return { Ok = true, Reason = "" };
    }
    if (apF < 2)
        return { Ok = false, Reason = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : "fu_low_ap" };

    local hasSid = ("SkillID" in cmd) && cmd.SkillID != "" && cmd.SkillID.find("bag:") != 0;
    if (ck == "step_and_attack")
    {
        local saSk = hasSid ? _actor.getSkills().getSkillByID(cmd.SkillID) : null;
        if (saSk == null || saSk.isHidden() || !saSk.isUsable())
            return { Ok = false, Reason = "fu_step_skill_unusable:" + (hasSid ? cmd.SkillID : "") };
        local skAp = saSk.getActionPointCost();
        local skFat = usesFat ? saSk.getFatigueCost() : 0;
        local dTile = (cmd.DestX >= 0 && cmd.DestY >= 0 && ::Tactical.isValidTileSquare(cmd.DestX, cmd.DestY))
            ? ::Tactical.getTileSquare(cmd.DestX, cmd.DestY) : null;
        if (dTile == null || (!dTile.IsEmpty && dTile.ID != _myTile.ID))
            return { Ok = false, Reason = "fu_step_dest_blocked" };
        local mvAp = 0, mvFat = 0;
        if (dTile.ID != _myTile.ID)
        {
            local nav = ::Tactical.getNavigator();
            local set = this.navSettings(_actor, nav);
            if (!nav.findPath(_myTile, dTile, set, 0))
                return { Ok = false, Reason = "fu_step_no_path" };
            local cost = nav.getCostForPath(_actor, set, apF, fatLeft);
            if (!cost.IsComplete || cost.End == null || cost.End.ID != dTile.ID)
                return { Ok = false, Reason = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : "fu_step_unreachable" };
            mvAp = cost.ActionPointsRequired;
            mvFat = usesFat ? cost.FatigueRequired : 0;
        }
        if (apF < mvAp + skAp || (usesFat && fatLeft < mvFat + skFat))
            return { Ok = false, Reason = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : ("fu_step_unaffordable:" + cmd.SkillID) };
        return { Ok = true, Reason = "" };
    }
    if (hasSid)
    {
        local fuSk = _actor.getSkills().getSkillByID(cmd.SkillID);
        if (fuSk == null || fuSk.isHidden() || !fuSk.isUsable())
            return { Ok = false, Reason = "fu_skill_unusable:" + cmd.SkillID };
        local skAp = fuSk.getActionPointCost();
        local skFat = usesFat ? fuSk.getFatigueCost() : 0;
        if (!fuSk.isAffordable() || apF < skAp || (usesFat && fatLeft < skFat))
        {
            local rsn = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : ("fu_skill_unaffordable:" + cmd.SkillID);
            return { Ok = false, Reason = rsn };
        }
        if (fuTgt != null)
        {
            local okOn = false;
            try { okOn = fuSk.isUsableOn(fuTgt.getTile(), _myTile); } catch (eFuOn) { okOn = false; }
            if (!okOn)
                return { Ok = false, Reason = "fu_target_unusable:" + cmd.SkillID };
        }
    }
    else if (("ReqAp" in cmd) && cmd.ReqAp > 0 && apF < cmd.ReqAp)
    {
        return { Ok = false, Reason = (isCond && reqKillRef && bskFired == 0) ? "fu_cond_no_kill_refund" : "fu_req_ap_short" };
    }
    return { Ok = true, Reason = "" };
};

// Gen 88 Round 5.2: Reject unusable Plan B commands cleanly without silent skill/target substitution,
// record structured audit, and trigger at most 1 loop-guarded re-search per (round, actor, AP, tile).
F.handlePlanBCommandRejected <- function( _actor, _agent, _pbState, _cmd, _reason )
{
    local isMat = (_cmd != null && ("BaseMaterialized" in _cmd) && _cmd.BaseMaterialized == true);
    local isFu = (_cmd != null && ("FromFollowUp" in _cmd) && _cmd.FromFollowUp == true);
    if (_pbState != null)
    {
        _pbState.PlanBAtomicCmd = null;
        if (!isFu)
            _pbState.PlanBFollowUp = null;
    }
    if (isFu)
    {
        if (this.Perf.PlanBFollowUpHits > 0)
            --this.Perf.PlanBFollowUpHits;
        ++this.Perf.PlanBFollowUpDrops;
        local fuDiag = this.formatPlanBFollowUpDiag(_actor, _cmd, null, _reason, true);
        this.recordPlanBExecAudit(_pbState, "followup_dropped", _cmd, "", -1, -1, -1, fuDiag);
    }
    else if (isMat)
    {
        // Materialized `base (kind=0)` fell back cleanly to Squirrel Plan A without wasting a retry HTTP roundtrip.
        this.recordPlanBExecAudit(_pbState, "base_delegated", _cmd, "", -1, -1, -1, "mat_fallback:" + _reason);
        return false;
    }
    else
    {
        this.recordPlanBExecAudit(_pbState, "rejected", _cmd, "", -1, -1, -1, _reason);
    }
    if (_actor == null || ::MSU.isNull(_actor) || !_actor.isAlive() || !_actor.isPlacedOnMap())
        return false;
    local myT = _actor.getTile();
    if (myT == null) return false;
    local rKey = ::Time.getRound() + ":" + _actor.getID() + ":" + _actor.getActionPoints() + ":" + myT.ID + ":" + this.planBStateSig(_actor);
    if (!("PlanBRejectRetryKey" in _pbState) || _pbState.PlanBRejectRetryKey != rKey)
    {
        _pbState.PlanBRejectRetryKey <- rKey;
        _pbState.PlanBRejectRetryCount <- 0;
    }
    _pbState.PlanBRejectRetryCount += 1;
    if (_pbState.PlanBRejectRetryCount <= 1 && this.Rollout.ServerOnline && this.PlanB.InFlightKey == "" && _agent != null && !::MSU.isNull(_agent))
    {
        local retryKey = "retry1:" + rKey;
        if (!(retryKey in this.PlanB.DoneKeys))
            return this.requestPlanBDecide(_actor, _agent, false, retryKey);
    }
    return false;
};

F.requestPlanBDecide <- function( _actor, _agent, _modeMacro, _stepKey )
{
    try {
        local ts = ::Tactical.State.m.TacticalScreen;
        if (ts == null || ts.m.JSHandle == null) return false;
        local reqID = ++this.PlanB.NextReqID;
        local jsonStr = this.serializePublicLiveJsonStr(_actor, _agent, _modeMacro, reqID);
        if (jsonStr == null || jsonStr.len() < 16) return false;
        local st = this.battleState();
        local curRound = ::Time.getRound();
        if (_modeMacro)
        {
            st.PlanBMacroRounds[curRound] <- true;
        }
        else
        {
            local curAP1 = _actor.getActionPoints();
            local myT1 = _actor.getTile();
            local curTileID1 = myT1 != null ? myT1.ID : -1;
            local equipSig1 = this.planBStateSig(_actor);
            local segKey = curRound + ":" + _actor.getID() + ":" + (_actor.isWaitActionSpent() ? 1 : 0);
            local nextCnt = 1;
            local nextPaidCnt = 1;
            local bskUsed = false;
            if ((segKey in st.PlanBAtomicDone) && typeof st.PlanBAtomicDone[segKey] == "table")
            {
                local pv = st.PlanBAtomicDone[segKey];
                local pvPaid = ("PaidCount" in pv) ? pv.PaidCount : pv.Count;
                if (curAP1 > pv.AP && !pv.BskUsed)
                {
                    nextCnt = 1;
                    nextPaidCnt = 1;
                    bskUsed = true;
                }
                else
                {
                    nextCnt = pv.Count + 1;
                    nextPaidCnt = (curAP1 < pv.AP) ? (pvPaid + 1) : pvPaid;
                    bskUsed = pv.BskUsed;
                }
            }
            st.PlanBAtomicDone[segKey] <- {
                Count = nextCnt,
                PaidCount = nextPaidCnt,
                AP = curAP1,
                TileID = curTileID1,
                EquipSig = equipSig1,
                BskUsed = bskUsed
            };
        }
        local aidInf = _actor.getID();
        local prevSK = "";
        if (!("PlanBLastStepKeyByActor" in st)) st.PlanBLastStepKeyByActor <- {};
        if (aidInf in st.PlanBLastStepKeyByActor) prevSK = st.PlanBLastStepKeyByActor[aidInf];
        st.PlanBLastStepKeyByActor[aidInf] <- _stepKey;
        local myTInf = _actor.getTile();
        this.PlanB.InFlightKey = _stepKey;
        this.PlanB.InFlightPrevKey = prevSK;
        this.PlanB.InFlightReqID = reqID;
        this.PlanB.InFlightStart = ::Time.getExactTime();
        this.PlanB.InFlightActorID = aidInf;
        this.PlanB.InFlightMacro = _modeMacro;
        this.PlanB.InFlightRound = curRound;
        this.PlanB.InFlightAP = _actor.getActionPoints();
        this.PlanB.InFlightTileID = myTInf != null ? myTInf.ID : -1;
        this.PlanB.InFlightStateSig = this.planBStateSig(_actor);
        ++this.Perf.PlanBCalls;
        // Dispatch via TimeUnit.Real (1 ms) outside onProcessAI/agent.think so CoherentUIGT never
        // re-enters JS synchronously on the AI evaluation stack (prevents native CoherentGT AV).
        local dispatchTag = { reqId = reqID, raw = jsonStr };
        ::Time.scheduleEvent(::TimeUnit.Real, 1, function( _tag ) {
            try {
                if (::BGP.Autopilot.Frontline.PlanB.InFlightReqID != _tag.reqId) return;
                if (::Tactical.State == null || ::MSU.isNull(::Tactical.State)) return;
                local tscr = ::Tactical.State.m.TacticalScreen;
                if (tscr == null || tscr.m.JSHandle == null) return;
                tscr.m.JSHandle.asyncCall("bgpPlanBRequest", _tag);
            } catch (eD) {
                ::BGP.Autopilot.Frontline.PlanB.InFlightKey = "";
            }
        }, dispatchTag);
        return true;
    } catch (e) {
        ::logError("[PlanB] requestPlanBDecide error: " + e);
        this.PlanB.InFlightKey = "";
        return false;
    }
};

// Gen 77 Plan B non-blocking frame-yield gate on `scripts/ai/tactical/agent.think`.
// When Plan B coprocessor is offline (`!F.Rollout.ServerOnline`), exits in 1 boolean check (0.000 ms overhead!).
// When online, fires `/plan_b_decide` via CoherentUI and yields render frames until delivery (hard <= 285ms timeout).
::BGP.HooksMod.hook("scripts/ai/tactical/agent", function(q) {
    q.think = @(__original) function( _evaluateOnly = false ) {
        if (F.Rollout.ServerOnline && ::Autopilot.conf("bgpSmartFrontline"))
        {
            if (F.isAirborneFallbackActive())
            {
                local stFb = F.battleState();
                if (stFb != null)
                {
                    stFb.PlanBAtomicCmd = null;
                    stFb.PlanBFollowUp = null;
                }
                F.PlanB.InFlightKey = "";
                return __original(_evaluateOnly);
            }
            local actor = this.getActor();
            if (actor != null && !::MSU.isNull(actor) && actor.isAlive() && actor.isPlacedOnMap()
                && ::Autopilot.isUnderAIControl(actor)
                && this.m.ActiveBehavior == null
                && (!this.m.IsEvaluating || this.m.NextBehaviorToEvaluate <= -2)
                && !::Tactical.TurnSequenceBar.m.IsLocked && !::Tactical.getNavigator().IsTravelling)
            {
                local myT = actor.getTile();
                if (myT != null)
                {
                    F.recordPlanBTurnTile(actor);
                    local stateSigS = F.planBStateSig(actor);
                    local stepKey = ::Time.getRound() + ":" + actor.getID() + ":" + actor.getActionPoints() + ":" + myT.ID + ":" + (actor.isWaitActionSpent() ? 1 : 0) + ":" + stateSigS;
                    local inFlightMatches = (F.PlanB.InFlightKey == ("macro:" + stepKey)
                        || F.PlanB.InFlightKey == ("atomic:" + stepKey)
                        || (F.PlanB.InFlightKey != "" && F.PlanB.InFlightActorID == actor.getID()
                            && F.PlanB.InFlightRound == ::Time.getRound()
                            && F.PlanB.InFlightAP == actor.getActionPoints()
                            && F.PlanB.InFlightTileID == myT.ID
                            && (F.PlanB.InFlightStateSig == "" || F.PlanB.InFlightStateSig == stateSigS)));
                    local planBTimeoutMs = ("ClientTimeoutMs" in F.PlanB) ? F.PlanB.ClientTimeoutMs : 1500.0;
                    if (inFlightMatches)
                    {
                        local waitMs = (::Time.getExactTime() - F.PlanB.InFlightStart) * 1000.0;
                        if (waitMs < planBTimeoutMs)
                            return;
                        // Safety timeout fallback to Plan A (guarantees <= ClientTimeoutMs HTTP cap & zero deadlock)
                        F.PlanB.DoneKeys[F.PlanB.InFlightKey] <- true;
                        F.PlanB.InFlightKey = "";
                        ++F.Perf.PlanBTimeouts;
                        if (F.Perf.PlanBSamplesMs.len() < 1024)
                            F.Perf.PlanBSamplesMs.push(waitMs);
                        if (waitMs > F.Perf.PlanBMaxMs)
                            F.Perf.PlanBMaxMs = waitMs;
                    }
                    else
                    {
                        if (F.PlanB.InFlightKey != "" && ((::Time.getExactTime() - F.PlanB.InFlightStart) * 1000.0 >= planBTimeoutMs || F.PlanB.InFlightActorID != actor.getID()))
                            F.PlanB.InFlightKey = "";
                        if (F.PlanB.InFlightKey == "")
                        {
                            local stPendPB = F.battleState();
                            local hasPendingCmd = (stPendPB != null && stPendPB.PlanBAtomicCmd != null
                                && stPendPB.PlanBAtomicCmd.ActorID == actor.getID()
                                && stPendPB.PlanBAtomicCmd.Round == ::Time.getRound());
                            // Gen 88 Scheme A + #119: Re-judge queued (conditional or unconditional) PV `follow_up`
                            // strictly against live post-step1 AP, Fatigue, and skill costs; if unaffordable, drop cleanly
                            // and re-select a fresh action (Plan B re-query or Plan A) instead of executing stale commands!
                            if (!hasPendingCmd && stPendPB != null && ("PlanBFollowUp" in stPendPB) && stPendPB.PlanBFollowUp != null)
                            {
                                local fu = stPendPB.PlanBFollowUp;
                                stPendPB.PlanBFollowUp = null;
                                local vRes = F.validatePlanBFollowUpLive(actor, fu, myT);
                                if (vRes.Ok && fu.Cmd != null)
                                {
                                    fu.Cmd.Step1Obs <- {
                                        Step1Killed = ("Step1Killed" in fu) ? fu.Step1Killed : -1,
                                        BerserkFired = ("BerserkFired" in fu) ? fu.BerserkFired : -1,
                                        Step1PreAp = ("Step1PreAp" in fu) ? fu.Step1PreAp : -1,
                                        Step1ObsApDelta = ("Step1ObsApDelta" in fu) ? fu.Step1ObsApDelta : 0
                                    };
                                    stPendPB.PlanBAtomicCmd = fu.Cmd;
                                    hasPendingCmd = true;
                                    ++F.Perf.PlanBFollowUpHits;
                                }
                                else if (fu.ActorID == actor.getID() && fu.Round == ::Time.getRound())
                                {
                                    ++F.Perf.PlanBFollowUpDrops;
                                    if (fu.Cmd != null)
                                    {
                                        local dropDiag = F.formatPlanBFollowUpDiag(actor, fu.Cmd, fu, vRes.Reason, true);
                                        F.recordPlanBExecAudit(stPendPB, "followup_dropped", fu.Cmd, "", -1, -1, -1, dropDiag);
                                    }
                                }
                            }
                            if (!hasPendingCmd)
                            {
                                local qKind = F.shouldQueryPlanB(actor, this);
                                if (qKind != null)
                                {
                                    local typedKey = qKind + ":" + stepKey;
                                    if (!(typedKey in F.PlanB.DoneKeys))
                                    {
                                        if (F.requestPlanBDecide(actor, this, qKind == "macro", typedKey))
                                            return;
                                        F.PlanB.DoneKeys[typedKey] <- true;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        local thinkRet = __original(_evaluateOnly);
        if (F.PlanB.Audit4Table && !_evaluateOnly)
        {
            try {
                local actorB = this.getActor();
                local stB = F.battleState();
                if (actorB != null && !::MSU.isNull(actorB) && stB != null
                    && ("PlanBPendingBaseAudit" in stB) && stB.PlanBPendingBaseAudit != null
                    && stB.PlanBPendingBaseAudit.ActorID == actorB.getID()
                    && this.m.ActiveBehavior != null)
                {
                    local baseCmd = stB.PlanBPendingBaseAudit;
                    stB.PlanBPendingBaseAudit = null;
                    local ab = this.m.ActiveBehavior;
                    local actSidB = "";
                    try { if (ab.m.Skill != null) actSidB = ab.m.Skill.getID(); } catch (eBA1) {}
                    if (actSidB == "")
                    {
                        try { actSidB = "beh:" + ab.getName(); } catch (eBA2) { actSidB = "base"; }
                    }
                    local actTgtB = -1, actXB = -1, actYB = -1;
                    try {
                        local bt = ab.m.TargetTile;
                        if (bt != null)
                        {
                            actXB = bt.SquareCoords.X;
                            actYB = bt.SquareCoords.Y;
                            if (bt.IsOccupiedByActor)
                            {
                                local be = bt.getEntity();
                                if (be != null && !::MSU.isNull(be)) actTgtB = be.getID();
                            }
                        }
                    } catch (eBA3) {}
                    F.recordPlanBExecAudit(stB, "base_delegated", baseCmd, actSidB, actTgtB, actXB, actYB, "");
                }
            } catch (eBA) {}
        }
        return thinkRet;
    };

    // Round 9b (#110): Prevent BB's weighted-random `pickBehavior()` from rolling BGP_Tactics or any
    // Plan A behavior ahead of an already-validated Plan B atomic command (`IsPlanBAtomic == true`).
    // When Plan B is rejected (`IsPlanBAtomic == false`), other behaviors keep their full Plan A scores.
    q.sortBehaviors = @(__original) function() {
        if (F.Rollout.ServerOnline && ::Autopilot.conf("bgpSmartFrontline"))
        {
            local actorSB = this.getActor();
            if (actorSB != null && !::MSU.isNull(actorSB) && ::Autopilot.isUnderAIControl(actorSB))
            {
                local fl = this.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline);
                if (fl != null && ("IsPlanBAtomic" in fl.m) && fl.m.IsPlanBAtomic && fl.getScore() > 0)
                {
                    foreach (b in this.m.Behaviors)
                    {
                        if (b != fl && b.getScore() > 0)
                            b.m.Score = 0;
                    }
                }
            }
        }
        __original();
    };
});

// Plan B CoherentUI <-> Squirrel bridge on `TacticalScreen` (pure new `<-` slots + probe on show!).
::BGP.HooksMod.hook("scripts/ui/screens/tactical/tactical_screen", function(q) {
    q.show = @(__original) function() {
        __original();
        try {
            if (this.m.JSHandle != null)
                this.m.JSHandle.asyncCall("bgpRolloutProbe", null);
        } catch (eP) {}
    };
    q.bgpRolloutSetStatus <- function( _data ) {
        try {
            local isOn = (_data != null && ("online" in _data) && _data.online == true);
            F.Rollout.ServerOnline = isOn;
            F.PlanB.Audit4Table = (isOn && _data != null && ("audit_4table" in _data) && _data.audit_4table == true);
            F.PlanB.WideBudget = (isOn && _data != null && ("wide_budget" in _data) && _data.wide_budget == true);
            local hasFl1 = false;
            if (isOn && _data != null)
            {
                if (("cap_flight1" in _data) && _data.cap_flight1 == true)
                    hasFl1 = true;
                else if (("caps" in _data) && typeof _data.caps == "array" && _data.caps.find("flight1") != null)
                    hasFl1 = true;
                else if (("caps_csv" in _data) && typeof _data.caps_csv == "string" && ("," + _data.caps_csv + ",").find(",flight1,") != null)
                    hasFl1 = true;
            }
            F.Rollout.HasFlight1 = hasFl1;
            F.PlanB.HasFlight1 = hasFl1;
            local fh = isOn && _data != null && (("cap_faction1" in _data && _data.cap_faction1 == true)
                || ("caps" in _data && typeof _data.caps == "array" && _data.caps.find("faction1") != null)
                || ("caps_csv" in _data && typeof _data.caps_csv == "string" && ("," + _data.caps_csv + ",").find(",faction1,") != null));
            F.PlanB.HasFaction1 = fh;
            F.Rollout.HasFaction1 = fh;
            if (_data != null && ("client_timeout_ms" in _data) && _data.client_timeout_ms != null && _data.client_timeout_ms.tofloat() >= 1500.0)
                F.PlanB.ClientTimeoutMs = _data.client_timeout_ms.tofloat();
            else
                F.PlanB.ClientTimeoutMs = F.PlanB.WideBudget ? 5000.0 : 1500.0;
        } catch (e) {
            F.Rollout.ServerOnline = false;
            F.Rollout.HasFlight1 = false;
            F.PlanB.Audit4Table = false;
            F.PlanB.WideBudget = false;
            F.PlanB.HasFlight1 = false;
            F.PlanB.HasFaction1 = false;
            F.Rollout.HasFaction1 = false;
            F.PlanB.ClientTimeoutMs = 1500.0;
        }
    };
    q.bgpRolloutDeliver <- function( _data ) {
        try {
            if (_data != null && ("ok" in _data) && _data.ok)
                F.Rollout.CachedDeliver = _data;
        } catch (e) {}
    };
    q.bgpPlanBDeliver <- function( _data ) {
        try {
            if (_data == null) return;
            local reqId = ("req_id" in _data) ? _data.req_id : -1;
            local isMac = ("mode_macro" in _data) && _data.mode_macro == true;
            local st = F.battleState();
            // Gen 88 Round 6 (A8): Strictly drop stale async responses BEFORE mutating DoneKeys/Regime/Squad/Cmd!
            if (reqId != F.PlanB.InFlightReqID || F.PlanB.InFlightKey == "")
            {
                ++F.Perf.PlanBStaleDrops;
                local staleCmd0 = {
                    ReqID = reqId,
                    ActorID = ("actor_id" in _data) ? _data.actor_id.tointeger() : F.PlanB.InFlightActorID,
                    Kind = ("action_kind" in _data && _data.action_kind != null) ? _data.action_kind : (isMac ? "macro" : ""),
                    SkillID = ("skill_id" in _data && _data.skill_id != null) ? _data.skill_id : "",
                    TargetExtID = ("target_ext_id" in _data) ? _data.target_ext_id.tointeger() : -1,
                    DestX = ("dest_x" in _data) ? _data.dest_x.tointeger() : -1,
                    DestY = ("dest_y" in _data) ? _data.dest_y.tointeger() : -1,
                    StepKey = F.PlanB.InFlightKey,
                    PrevStepKey = F.PlanB.InFlightPrevKey
                };
                F.recordPlanBExecAudit(st, "stale_dropped", staleCmd0, "", -1, -1, -1, "req_id_mismatch");
                return;
            }
            local rttMs = (::Time.getExactTime() - F.PlanB.InFlightStart) * 1000.0;
            if (rttMs < 0.0) rttMs = 0.0;
            local deliveredKey = F.PlanB.InFlightKey;
            local deliveredPrevKey = F.PlanB.InFlightPrevKey;
            F.PlanB.InFlightKey = "";
            if (F.Perf.PlanBSamplesMs.len() < 1024)
                F.Perf.PlanBSamplesMs.push(rttMs);
            if (rttMs > F.Perf.PlanBMaxMs)
                F.Perf.PlanBMaxMs = rttMs;
            if (!("ok" in _data) || !_data.ok)
            {
                F.PlanB.DoneKeys[deliveredKey] <- true;
                if (("timeout" in _data) && _data.timeout)
                    ++F.Perf.PlanBTimeouts;
                return;
            }
            local staleReason = "";
            if (::Tactical.State == null || ::MSU.isNull(::Tactical.State) || ::Tactical.State.isBattleEnded())
            {
                staleReason = "battle_ended";
            }
            else if (::Time.getRound() != F.PlanB.InFlightRound)
            {
                staleReason = "round_mismatch";
            }
            else if (!isMac)
            {
                local actLive = (::Tactical.TurnSequenceBar != null) ? ::Tactical.TurnSequenceBar.getActiveEntity() : null;
                if (actLive == null || ::MSU.isNull(actLive) || !actLive.isAlive() || !actLive.isPlacedOnMap()
                    || actLive.getID() != F.PlanB.InFlightActorID)
                {
                    staleReason = "actor_mismatch";
                }
                else if (("resolved_root_id" in _data) && _data.resolved_root_id != null && _data.resolved_root_id.tointeger() >= 0
                    && _data.resolved_root_id.tointeger() != F.PlanB.InFlightActorID)
                {
                    staleReason = "resolved_root_mismatch";
                    F.PlanB.DoneKeys[deliveredKey] <- true;
                }
                else if (actLive.getActionPoints() != F.PlanB.InFlightAP)
                {
                    staleReason = "ap_mismatch";
                }
                else
                {
                    local curTL = actLive.getTile();
                    if (curTL == null || curTL.ID != F.PlanB.InFlightTileID)
                        staleReason = "tile_mismatch";
                    else if (F.PlanB.InFlightStateSig != "" && F.planBStateSig(actLive) != F.PlanB.InFlightStateSig)
                        staleReason = "state_sig_mismatch";
                }
            }
            if (staleReason != "")
            {
                ++F.Perf.PlanBStaleDrops;
                local staleCmd = {
                    ReqID = reqId,
                    ActorID = F.PlanB.InFlightActorID,
                    Kind = ("action_kind" in _data && _data.action_kind != null) ? _data.action_kind : (isMac ? "macro" : ""),
                    SkillID = ("skill_id" in _data && _data.skill_id != null) ? _data.skill_id : "",
                    TargetExtID = ("target_ext_id" in _data) ? _data.target_ext_id.tointeger() : -1,
                    DestX = ("dest_x" in _data) ? _data.dest_x.tointeger() : -1,
                    DestY = ("dest_y" in _data) ? _data.dest_y.tointeger() : -1,
                    StepKey = deliveredKey,
                    PrevStepKey = deliveredPrevKey
                };
                F.recordPlanBExecAudit(st, "stale_dropped", staleCmd, "", -1, -1, -1, staleReason);
                return;
            }
            F.PlanB.DoneKeys[deliveredKey] <- true;
            ++F.Perf.PlanBHits;
            if (!isMac && ("consensus_top1" in _data) && _data.consensus_top1 == true)
                ++F.Perf.PlanBConsensusTop1;
            if (isMac)
            {
                if (("active_regime" in _data) && ("regime_idx" in _data))
                {
                    local newRg = _data.active_regime;
                    local newIdx = _data.regime_idx.tointeger();
                    if (newIdx != st.PlanBRegimeIdx)
                        ++F.Perf.PlanBRegimeSwitches;
                    st.PlanBActiveRegime = newRg;
                    st.PlanBRegimeIdx = newIdx;
                }
            }
            else if (((("override_active" in _data) && _data.override_active == true)
                || (("base_materialized" in _data) && _data.base_materialized == true))
                && ("action_kind" in _data))
            {
                local actKind = _data.action_kind;
                local isOvCmd = ("override_active" in _data) && _data.override_active == true;
                local isMatCmd = !isOvCmd && ("base_materialized" in _data) && _data.base_materialized == true;
                local parkAfter = ("park_after_move" in _data) && _data.park_after_move == true;
                local dRound = ("round" in _data) ? _data.round.tointeger() : ::Time.getRound();
                local dActorId = ("actor_id" in _data) ? _data.actor_id.tointeger() : F.PlanB.InFlightActorID;
                if (st.PlanBSquadRound != dRound)
                {
                    st.PlanBSquadRound = dRound;
                    st.PlanBSquadFocusID = -1;
                    st.PlanBSquadLineAnchor = 0;
                }
                if (("focus_target_id" in _data) && _data.focus_target_id.tointeger() >= 0)
                    st.PlanBSquadFocusID = _data.focus_target_id.tointeger();
                if (("line_anchor" in _data) && _data.line_anchor.tointeger() != 0)
                    st.PlanBSquadLineAnchor = _data.line_anchor.tointeger();
                if (actKind != "base")
                {
                    local fuTbl = null;
                    if (("fu_has" in _data) && _data.fu_has == true && ("fu_kind" in _data) && _data.fu_kind != "" && _data.fu_kind != "base")
                    {
                        fuTbl = {
                            ReqID = reqId,
                            ActorID = dActorId,
                            Round = dRound,
                            Kind = _data.fu_kind,
                            SkillID = ("fu_skill_id" in _data && _data.fu_skill_id != null) ? _data.fu_skill_id : "",
                            TargetExtID = ("fu_target_ext_id" in _data) ? _data.fu_target_ext_id.tointeger() : -1,
                            DestX = ("fu_dest_x" in _data) ? _data.fu_dest_x.tointeger() : -1,
                            DestY = ("fu_dest_y" in _data) ? _data.fu_dest_y.tointeger() : -1,
                            Gap = ("gap" in _data) ? _data.gap.tofloat() : 0.0,
                            BaseMaterialized = isMatCmd,
                            ParkAfterMove = ("fu_park" in _data) && _data.fu_park == true,
                            FromFollowUp = true,
                            Conditional = ("fu_conditional" in _data) && _data.fu_conditional == true,
                            ReqKillRefund = ("fu_req_kill_refund" in _data) && _data.fu_req_kill_refund == true,
                            ExpBaseAp = ("fu_exp_base_ap" in _data) ? _data.fu_exp_base_ap.tointeger() : -1,
                            ExpApDeficit = ("fu_exp_ap_deficit" in _data) ? _data.fu_exp_ap_deficit.tointeger() : 0,
                            ReqAp = ("fu_req_ap" in _data) ? _data.fu_req_ap.tointeger() : -1,
                            ReqFat = ("fu_req_fat" in _data) ? _data.fu_req_fat.tointeger() : -1,
                            ProbeBsk = ("fu_probe_bsk" in _data) && _data.fu_probe_bsk == true,
                            StepKey = deliveredKey,
                            PrevStepKey = deliveredPrevKey
                        };
                    }
                    st.PlanBAtomicCmd = {
                        ReqID = reqId,
                        ActorID = dActorId,
                        Round = dRound,
                        Kind = actKind,
                        SkillID = ("skill_id" in _data && _data.skill_id != null) ? _data.skill_id : "",
                        TargetExtID = ("target_ext_id" in _data) ? _data.target_ext_id.tointeger() : -1,
                        DestX = ("dest_x" in _data) ? _data.dest_x.tointeger() : -1,
                        DestY = ("dest_y" in _data) ? _data.dest_y.tointeger() : -1,
                        Gap = ("gap" in _data) ? _data.gap.tofloat() : 0.0,
                        BaseMaterialized = isMatCmd,
                        ParkAfterMove = parkAfter,
                        VisEnemySig = F.planBVisEnemySig(),
                        FollowUp = fuTbl,
                        StepKey = deliveredKey,
                        PrevStepKey = deliveredPrevKey
                    };
                }
                else if (F.PlanB.Audit4Table)
                {
                    st.PlanBPendingBaseAudit <- {
                        ReqID = reqId,
                        ActorID = dActorId,
                        Round = dRound,
                        Kind = "base",
                        SkillID = "",
                        TargetExtID = -1,
                        DestX = -1,
                        DestY = -1,
                        StepKey = deliveredKey,
                        PrevStepKey = deliveredPrevKey
                    };
                }
            }
            else if (!isMac && F.PlanB.Audit4Table)
            {
                local dRoundB = ("round" in _data) ? _data.round.tointeger() : ::Time.getRound();
                local dActorIdB = ("actor_id" in _data) ? _data.actor_id.tointeger() : F.PlanB.InFlightActorID;
                st.PlanBPendingBaseAudit <- {
                    ReqID = reqId,
                    ActorID = dActorIdB,
                    Round = dRoundB,
                    Kind = "base",
                    SkillID = "",
                    TargetExtID = -1,
                    DestX = -1,
                    DestY = -1,
                    StepKey = deliveredKey,
                    PrevStepKey = deliveredPrevKey
                };
            }
        } catch (e) {
            F.PlanB.InFlightKey = "";
        }
    };
});

// Live Autopilot bottom-left real-time computation HUD telemetry (auto-opens on Autopilot ON, auto-hides on OFF/battle end;
// zero overhead during manual play and yields automatically to temporary recording script when active).
F.Hud <- {
    Visible = false,
    LastTurnKey = "",
    BattleTag = "",
    PMax = 0,
    EMax = 0,
    LastReprobeAt = 0.0
};

local function bgpHudEscJson( _val )
{
    if (_val == null) return "";
    local s = "" + _val;
    local out = "";
    for (local i = 0; i < s.len(); ++i)
    {
        local c = s.slice(i, i + 1);
        if (c == "\\") out += "\\\\";
        else if (c == "\"") out += "\\\"";
        else if (c == "\n" || c == "\r" || c == "\t") out += " ";
        else out += c;
    }
    return out;
}

local function bgpHudIsRecordingMode()
{
    try {
        local rt = ::getroottable();
        return ("__BGP_NobleRec" in rt) && rt.__BGP_NobleRec != null
            && ("CombatActive" in rt.__BGP_NobleRec) && rt.__BGP_NobleRec.CombatActive;
    } catch (eRM) {}
    return false;
}

local function bgpHudSpeed()
{
    try {
        local rt = ::getroottable();
        if ("Quicker" in rt && rt.Quicker != null && ("TacticalSpeed" in rt.Quicker))
        {
            local sp = rt.Quicker.TacticalSpeed.tofloat();
            if (sp > 0.1) return sp;
        }
    } catch (eHS) {}
    return 1.0;
}

local function bgpHudPushRaw( _jsonStr )
{
    try {
        if (::Tactical.State != null && ::Tactical.State.m.TacticalScreen != null
            && ::Tactical.State.m.TacticalScreen.m.JSHandle != null)
        {
            ::Tactical.State.m.TacticalScreen.m.JSHandle.asyncCall("bgpHudJson", _jsonStr);
        }
    } catch (eHP) {}
}

local function bgpHudTotalsJson()
{
    local pAlive = 0, eAlive = 0;
    local pHp = 0, pHpMax = 0, pArm = 0, pArmMax = 0;
    local eHp = 0, eHpMax = 0, eArm = 0, eArmMax = 0;
    try {
        foreach (fi, fList in ::Tactical.Entities.getAllInstances())
        {
            if (fList == null || fList.len() == 0) continue;
            local isPlayerSide = (fi == ::Const.Faction.Player || fi == ::Const.Faction.PlayerAnimals);
            foreach (e in fList)
            {
                if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isDying() || !e.isPlacedOnMap()) continue;
                if (e.isNonCombatant()) continue;
                if (isPlayerSide || e.isAlliedWith(::Const.Faction.Player))
                {
                    ++pAlive;
                    pHp += ::Math.max(0, e.getHitpoints());
                    pHpMax += ::Math.max(1, e.getHitpointsMax());
                    pArm += ::Math.max(0, e.getArmor(::Const.BodyPart.Head) + e.getArmor(::Const.BodyPart.Body));
                    pArmMax += ::Math.max(0, e.getArmorMax(::Const.BodyPart.Head) + e.getArmorMax(::Const.BodyPart.Body));
                }
                else
                {
                    if (e.isHiddenToPlayer()) continue;
                    local et = e.getTile();
                    if (et != null && !et.IsVisibleForPlayer) continue;
                    ++eAlive;
                    eHp += ::Math.max(0, e.getHitpoints());
                    eHpMax += ::Math.max(1, e.getHitpointsMax());
                    eArm += ::Math.max(0, e.getArmor(::Const.BodyPart.Head) + e.getArmor(::Const.BodyPart.Body));
                    eArmMax += ::Math.max(0, e.getArmorMax(::Const.BodyPart.Head) + e.getArmorMax(::Const.BodyPart.Body));
                }
            }
        }
    } catch (eHT) {}
    if (pAlive > F.Hud.PMax) F.Hud.PMax = pAlive;
    if (eAlive > F.Hud.EMax) F.Hud.EMax = eAlive;
    return "\"pAlive\":" + pAlive + ",\"pMax\":" + F.Hud.PMax
        + ",\"eAlive\":" + eAlive + ",\"eMax\":" + F.Hud.EMax
        + ",\"pHp\":" + pHp + ",\"pHpMax\":" + ::Math.max(1, pHpMax)
        + ",\"pArm\":" + pArm + ",\"pArmMax\":" + ::Math.max(1, pArmMax)
        + ",\"eHp\":" + eHp + ",\"eHpMax\":" + ::Math.max(1, eHpMax)
        + ",\"eArm\":" + eArm + ",\"eArmMax\":" + ::Math.max(1, eArmMax);
}

::BGP.HooksMod.hook("scripts/states/tactical_state", function(q) {
    q.onUpdate = @(__original) function() {
        __original();
        if (bgpHudIsRecordingMode()) return;
        local bar = ::Tactical.TurnSequenceBar;
        local wantVis = false;
        if (!this.isInLoadingScreen() && !this.isBattleEnded() && bar != null && ("IsOnAI" in bar.m) && bar.m.IsOnAI)
        {
            local cfgOn = true;
            try { cfgOn = ::Autopilot.conf("bgpShowPlanBHud"); } catch (eHC) { cfgOn = true; }
            if (cfgOn) wantVis = true;
        }
        local bTag = bar != null ? ("" + bar) : "";
        local newBattle = (bTag != "" && F.Hud.BattleTag != bTag);
        if (newBattle)
        {
            F.Hud.BattleTag = bTag;
            F.Hud.PMax = 0;
            F.Hud.EMax = 0;
            F.Hud.LastTurnKey = "";
        }
        if (wantVis != F.Hud.Visible)
        {
            F.Hud.Visible = wantVis;
            F.Hud.LastTurnKey = "";
            if (wantVis)
            {
                if (!F.Rollout.ServerOnline && this.m.TacticalScreen != null && this.m.TacticalScreen.m.JSHandle != null)
                {
                    try { this.m.TacticalScreen.m.JSHandle.asyncCall("bgpRolloutProbe", null); } catch (eHPb) {}
                }
                local active = bar.getActiveEntity();
                local aid = -1, side = 0, apNow = 0, zoc = 0, aname = "";
                if (active != null && !::MSU.isNull(active) && active.isAlive() && active.isPlacedOnMap())
                {
                    aid = active.getID();
                    aname = bgpHudEscJson(active.getName());
                    side = active.isAlliedWith(::Const.Faction.Player) ? 0 : 1;
                    apNow = active.getActionPoints();
                    local mt0 = active.getTile();
                    if (mt0 != null) zoc = mt0.getZoneOfControlCountOtherThan(active.getAlliedFactions());
                }
                local fbInit = F.isAirborneFallbackActive();
                bgpHudPushRaw("{\"hudMethod\":\"bgpHudAutopilotState\",\"visible\":true,\"reset\":" + (newBattle ? "true" : "false")
                    + ",\"online\":" + (F.Rollout.ServerOnline ? "true" : "false")
                    + ",\"flightFallback\":" + (fbInit ? "true" : "false")
                    + ",\"speed\":" + bgpHudSpeed()
                    + ",\"round\":" + ::Math.max(1, ::Time.getRound())
                    + ",\"activeId\":" + aid + ",\"aname\":\"" + aname + "\",\"side\":" + side
                    + ",\"ap\":" + apNow + ",\"zoc\":" + zoc + "," + bgpHudTotalsJson() + "}");
            }
            else
            {
                bgpHudPushRaw("{\"hudMethod\":\"bgpHudAutopilotState\",\"visible\":false,\"reset\":" + (this.isBattleEnded() ? "true" : "false") + "}");
            }
            return;
        }
        if (!F.Hud.Visible || bar == null) return;
        if (!F.Rollout.ServerOnline && this.m.TacticalScreen != null && this.m.TacticalScreen.m.JSHandle != null)
        {
            local nowProbe = ::Time.getExactTime();
            if (nowProbe - F.Hud.LastReprobeAt >= 6.0)
            {
                F.Hud.LastReprobeAt = nowProbe;
                try { this.m.TacticalScreen.m.JSHandle.asyncCall("bgpRolloutProbe", null); } catch (eHPb2) {}
            }
        }
        local active = bar.getActiveEntity();
        if (active == null || ::MSU.isNull(active) || !active.isAlive() || !active.isPlacedOnMap()) return;
        local rNow = ::Math.max(1, ::Time.getRound());
        local apNow = active.getActionPoints();
        local mt = active.getTile();
        local tx = mt != null ? mt.SquareCoords.X : -1;
        local ty = mt != null ? mt.SquareCoords.Y : -1;
        local fbNow = F.isAirborneFallbackActive();
        local tKey = rNow + ":" + active.getID() + ":" + apNow + ":" + tx + ":" + ty + ":" + (F.Rollout.ServerOnline ? 1 : 0) + ":" + (fbNow ? 1 : 0);
        if (tKey != F.Hud.LastTurnKey)
        {
            F.Hud.LastTurnKey = tKey;
            local side = active.isAlliedWith(::Const.Faction.Player) ? 0 : 1;
            local zoc = mt != null ? mt.getZoneOfControlCountOtherThan(active.getAlliedFactions()) : 0;
            bgpHudPushRaw("{\"hudMethod\":\"bgpHudTurn\",\"round\":" + rNow
                + ",\"online\":" + (F.Rollout.ServerOnline ? "true" : "false")
                + ",\"flightFallback\":" + (fbNow ? "true" : "false")
                + ",\"speed\":" + bgpHudSpeed()
                + ",\"activeId\":" + active.getID()
                + ",\"aname\":\"" + bgpHudEscJson(active.getName()) + "\""
                + ",\"side\":" + side + ",\"ap\":" + apNow + ",\"zoc\":" + zoc
                + ",\"pCalls\":" + F.Perf.PlanBCalls
                + ",\"pOverrides\":" + F.Perf.PlanBAtomicOverrides
                + ",\"pFallbacks\":" + F.Perf.PlanBAtomicFallbacks
                + "," + bgpHudTotalsJson() + "}");
        }
    };
});

::BGP.HooksMod.hook("scripts/skills/skill", function(q) {
    q.use = @(__original) function( _targetTile, _forFree = false ) {
        if (!F.Hud.Visible || bgpHudIsRecordingMode())
            return __original(_targetTile, _forFree);
        local actor = null, sid = "", sname = "", side = -1, aid = -1, aname = "", tid = -1, tname = "";
        try {
            sid = this.getID();
            sname = this.getName();
            local c = this.getContainer();
            if (c != null && !::MSU.isNull(c)) actor = c.getActor();
            if (actor != null && !::MSU.isNull(actor) && actor.isPlacedOnMap())
            {
                aid = actor.getID();
                aname = actor.getName();
                side = actor.isAlliedWith(::Const.Faction.Player) ? 0 : 1;
                if (_targetTile != null && _targetTile.IsOccupiedByActor)
                {
                    local te = _targetTile.getEntity();
                    if (te != null && !::MSU.isNull(te) && te.getID() != aid)
                    {
                        tid = te.getID();
                        tname = te.getName();
                    }
                }
            }
        } catch (eHS0) { actor = null; }
        local ret = __original(_targetTile, _forFree);
        if (ret && actor != null && F.Hud.Visible && !bgpHudIsRecordingMode())
        {
            bgpHudPushRaw("{\"hudMethod\":\"bgpHudAction\",\"round\":" + ::Math.max(1, ::Time.getRound())
                + ",\"side\":" + side + ",\"aid\":" + aid
                + ",\"aname\":\"" + bgpHudEscJson(aname) + "\""
                + ",\"tid\":" + tid + ",\"tname\":\"" + bgpHudEscJson(tname) + "\""
                + ",\"sid\":\"" + bgpHudEscJson(sid) + "\""
                + ",\"sname\":\"" + bgpHudEscJson(sname) + "\"}");
        }
        return ret;
    };
});

::BGP.HooksMod.hook("scripts/entity/tactical/actor", function(q) {
    // Record actual AP/fatigue around each engine step, including allied pass-through.
    q.onMovementStep = @(__original) function(tile, levelDifference) {
        local cmd = F.activeNavAudit;
        if (cmd == null) return __original(tile, levelDifference);
        local track = false, ap = 0, fat = 0;
        try {
            if (cmd.ActorID == this.getID() && cmd.Round == ::Time.getRound()) {
                ap = this.getActionPoints();
                fat = this.getFatigue();
                track = true;
            }
        } catch (ignoredBefore) {}
        local ok = __original(tile, levelDifference);
        if (track) {
            try {
                local d = cmd.NavAudit;
                d.path.push("[" + tile.SquareCoords.X + "," + tile.SquareCoords.Y + "," + tile.Level + "," + tile.Type + "," + levelDifference + "," + ap + "," + this.getActionPoints() + "," + fat + "," + this.getFatigue() + "," + (ok ? 1 : 0) + "]");
                d.climbs += ::Math.abs(levelDifference);
            } catch (ignoredStep) {}
        }
        return ok;
    };
    q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo ) {
        if (!F.Hud.Visible || bgpHudIsRecordingMode())
            return __original(_attacker, _skill, _hitInfo);
        local preHP = this.getHitpoints();
        local preArm = this.getArmor(::Const.BodyPart.Head) + this.getArmor(::Const.BodyPart.Body);
        local ret = __original(_attacker, _skill, _hitInfo);
        try {
            local killed = (!this.isAlive() || this.isDying()) ? 1 : 0;
            local postArm = this.getArmor(::Const.BodyPart.Head) + this.getArmor(::Const.BodyPart.Body);
            if (killed == 1 || preHP != this.getHitpoints() || preArm != postArm)
            {
                local aid = -1, aname = "";
                if (_attacker != null && !::MSU.isNull(_attacker))
                {
                    aid = _attacker.getID();
                    aname = _attacker.getName();
                }
                bgpHudPushRaw("{\"hudMethod\":\"bgpHudDmg\",\"round\":" + ::Math.max(1, ::Time.getRound())
                    + ",\"aid\":" + aid + ",\"aname\":\"" + bgpHudEscJson(aname) + "\""
                    + ",\"vid\":" + this.getID() + ",\"vname\":\"" + bgpHudEscJson(this.getName()) + "\""
                    + ",\"killed\":" + killed + "," + bgpHudTotalsJson() + "}");
            }
        } catch (eHD) {}
        return ret;
    };
});
