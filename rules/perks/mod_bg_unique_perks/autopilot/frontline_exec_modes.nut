// Execution dispatch modes for BGP_Frontline: Plan B atomic executor, step-attack validator, and Plan A mode handlers.
local A = ::BGP.Autopilot;
local F = A.Frontline;

F.frontlineOnExecute <- function( _entity )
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
};

// A completed movement is not proof that its requested attack landed or was attempted.
F.frontlineStepAttackIssue <- function( _entity, _skill, _aim )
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
};

F.frontlineOnExecuteInner <- function( _entity )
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
};
