    // Test-only event stream. Measure the actual turn bar separately from AI intent.
    local waitNext = 0, waitCast = {};
    local tacticalReasons = {};
    if ("skipIdleEngageWait" in PF) {
        local idleCheck = PF.skipIdleEngageWait;
        PF.skipIdleEngageWait = function(actor,behavior) {
            local drop = idleCheck.call(this,actor,behavior);
            if (drop && bench.Active && actor.getID() in bench.Units)
                ::logInfo("[PrivatePB] skippedIdle " + ::Time.getRound() + " " + actor.getID() + " " + behavior.ClassName);
            return drop;
        };
    }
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
        if (bench.Units[u.getID()] && (event == "request" || event == "resume" || event == "end")
            && u.isAlive() && !u.isDying() && u.isPlacedOnMap())
            ::logInfo("[PrivatePB] waitTile " + ::Time.getRound() + " " + u.getID()
                + " " + event + " " + u.getTile().ID);
    }
    mod.hook("scripts/skills/effects/bgp_command_link_effect",function(q) {
        q.onAnySkillUsed = @(__original) function(skill, target, properties) {
            local observed = bench.Active && skill != null && skill.isAttack() && this.m.Flaws
                && this.m.WaitRound == ::BGP.getRound() && this.getContainer() != null
                && this.getContainer().getActor().getFlags().has("TestFangs");
            if (!observed) return __original(skill,target,properties);
            local m = properties.MeleeSkill, r = properties.RangedSkill, h = properties.HitChance[::Const.BodyPart.Head];
            local result = __original(skill,target,properties);
            local who = this.getContainer().getActor(), key = "link " + who.getID() + "/" + ::Time.getRound();
            if (!(key in tacticalReasons)) {
                tacticalReasons[key] <- true;
                waitLog(who,"fangs","" + (properties.MeleeSkill-m) + "/" + (properties.RangedSkill-r)
                    + "/" + (properties.HitChance[::Const.BodyPart.Head]-h));
            }
            return result;
        };
        q.consumeWaitBonus = @(__original) function(skill) {
            local ready = this.m.WaitRound == ::BGP.getRound();
            local result = __original(skill);
            if (bench.Active && ready && this.m.WaitRound == -1 && this.getContainer() != null)
                waitLog(this.getContainer().getActor(),"fangsUsed",skill.getID());
            return result;
        };
    });
    mod.hook("scripts/entity/tactical/actor", function(q) {
        q.onTurnStart = @(__original) function() {
            if (bench.Active && "Order" in bench && ::Time.getRound()==1 && this.getID() in bench.Units)
                bench.Order.Started[this.getID()] <- true;
            local ret = __original();
            if (bench.Active && ::Time.getRound() == 1 && this.getID() in bench.Units) {
                if (this.getFlags().has("WaitBenchDone")) this.setActionPoints(0);
                if (this.getFlags().has("WaitBenchLast")) {
                    this.setActionPoints(1);
                    this.setFatigue(19);
                }
            }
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
            local ret = __original();
            // Separate boundary fixtures only. Set the *ending* fatigue of both
            // participants, leaving queue construction and recovery to the engine.
            if (bench.Active && "Order" in bench && ::Time.getRound()==1 && !bench.Order.Applied
                && this.getID() in bench.Order.Started && this.getID() in bench.Units) {
                local test = bench.Order;
                test.Seen[this.getID()] <- true;
                if (test.Seen.len() == 2) {
                    test.Applied = true;
                    foreach (u in [test.Us,test.Them]) {
                        local own = u.getID()==test.Us.getID();
                        u.setFatigue(0);
                        u.getSkills().update();
                        u.getBaseProperties().Initiative += (own ? test.Base : test.Foe) - u.getInitiative();
                        u.setFatigue(own ? test.Fat : 0);
                        u.getSkills().update();
                        waitLog(u,"boundary",""+u.getTurnOrderInitiative()+"/"+test.Waited);
                    }
                }
            }
            return ret;
        };
    });
    mod.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q) {
        q.entityWaitTurn = @(__original) function(_entity) {
            if (!bench.Active || _entity == null) return __original(_entity);
            if (_entity.getID() in bench.Units && bench.Units[_entity.getID()]) {
                local path = "";
                for (local level=2; level<=7; ++level) {
                    local frame = ::getstackinfos(level);
                    if (frame == null) break;
                    path += " " + frame.src + "/" + frame.func;
                }
                ::logInfo("[PrivatePB] waitSource " + ::Time.getRound() + " " + _entity.getID()
                    + " " + _entity.getActionPoints() + " " + ::Const.Movement.AutoEndTurnBelowAP + path);
                if (_entity.getActionPoints() == 1) {
                    local agent = _entity.getAIAgent();
                    local state = "" + _entity.getFaction() + "/" + _entity.isPlayerControlled()
                        + "/" + ::Autopilot.isUnderAIControl(_entity);
                    foreach (id in [::Const.AI.Behavior.ID.EngageMelee,::Const.AI.Behavior.ID.EngageRanged]) {
                        local behavior = agent.getBehavior(id);
                        if (behavior == null) continue;
                        local pre = null, post = null;
                        try { pre = behavior.m.IsWaitingBeforeMove; } catch (e) {}
                        try { post = behavior.m.IsWaitingAfterMove; } catch (e) {}
                        state += " " + behavior.ClassName + "/" + pre + "/" + post;
                    }
                    local costs = _entity.getActionPointCosts(), here = _entity.getTile();
                    for (local d=0; d<6; ++d)
                        if (here.hasNextTile(d)) state += " " + costs[here.getNextTile(d).Type];
                    foreach (sk in _entity.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
                        if (!sk.isHidden() && sk.getActionPointCost() <= 1 && sk.isUsable() && sk.isAffordable())
                            state += " " + sk.getID();
                    if ("idleOnePointWait" in PF) state += " idle=" + PF.idleOnePointWait(_entity);
                    ::logInfo("[PrivatePB] lowWait " + ::Time.getRound() + " " + _entity.getID() + " " + state);
                }
            }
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
                // Measure only the order accessor with the battle flag set.
                // Restore the exact arena context before any further action.
                if (last && S.Battle == null) {
                    local value = null;
                    S.Battle = { CompanyContact = false };
                    try { value = _entity.getTurnOrderInitiative(); }
                    catch (e) { S.Battle = null; throw e; }
                    S.Battle = null;
                    waitLog(_entity, "tierContext", "" + value);
                }
            }
            return ret;
        };
    });
