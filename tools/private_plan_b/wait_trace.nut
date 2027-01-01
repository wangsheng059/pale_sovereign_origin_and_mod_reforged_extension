    // Test-only event stream. Measure the actual turn bar separately from AI intent.
    local waitNext = 0, waitCast = {};
    local tacticalReasons = {};
    if ("evaluateTacticalWait" in PF) {
        local original = PF.evaluateTacticalWait;
        PF.evaluateTacticalWait = function(actor, info, agent) {
            local pick = original.call(this,actor,info,agent);
            if (bench.Active && pick != null && actor != null && actor.getID() in bench.Units) {
                local key = ::Time.getRound()+" "+actor.getID()+" "+actor.getActionPoints()+" "+pick.Reason;
                if (!(key in tacticalReasons)) {
                    tacticalReasons[key] <- true;
                    ::logInfo("[PrivatePB] localWait "+key);
                }
            }
            return pick;
        };
    }
    local function waitLog(u, event, detail = "-")
    {
        if (!bench.Active || u == null || !(u.getID() in bench.Units)) return;
        ::logInfo("[PrivatePB] wt " + ::Time.getRound() + " " + u.getID() + " " + bench.Units[u.getID()]
            + " " + event + " " + u.getActionPoints() + " " + u.getFatigue() + " " + u.getInitiative()
            + " " + u.getHitpoints() + " " + u.isWaitActionSpent() + " " + detail);
    }
    mod.hook("scripts/entity/tactical/actor", function(q) {
        q.onTurnStart = @(__original) function() {
            local ret = __original();
            waitLog(this, "start");
            return ret;
        };
        q.onTurnResumed = @(__original) function() {
            local ret = __original();
            waitLog(this, "resume");
            return ret;
        };
        q.onTurnEnd = @(__original) function() {
            waitLog(this, "end");
            return __original();
        };
    });
    mod.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q) {
        q.entityWaitTurn = @(__original) function(_entity) {
            if (!bench.Active || _entity == null) return __original(_entity);
            local seq = "";
            foreach (u in this.m.CurrentEntities)
                if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isTurnDone()) seq += u.getID() + ",";
            local p = _entity.getCurrentProperties();
            waitLog(_entity, "request", "" + this.canEntityWait(_entity) + "/" + seq + "/"
                + p.InitiativeAfterWaitMult + "/" + p.InitiativeForTurnOrderAdditional + "/"
                + _entity.getSkills().hasSkill("perk.rf_second_wind") + "/" + _entity.getSkills().hasSkill("perk.relentless"));
            local order = _entity.getTurnOrderInitiative();
            local ret = __original(_entity);
            waitLog(_entity, "wait", "" + ret);
            waitLog(_entity, "order", "" + order + "/" + _entity.getTurnOrderInitiative()
                + "/" + _entity.getCurrentProperties().InitiativeAfterWaitMult
                + "/" + _entity.getCurrentProperties().InitiativeForTurnOrderAdditional);
            if (ret && _entity.getFlags().has("TestStaggerAfterWait")) {
                local started = _entity.isTurnStarted();
                S.applyTierStagger(_entity);
                local effect = _entity.getSkills().getSkillByID("effects.staggered");
                local last = effect != null && "PaleLastRound" in effect.m;
                waitLog(_entity, "tier", "" + started + "/" + last + "/" + _entity.getTurnOrderInitiative()
                    + "/" + (S.Battle != null));
            }
            return ret;
        };
    });
