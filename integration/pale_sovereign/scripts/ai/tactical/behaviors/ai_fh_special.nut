this.ai_fh_special <- ::inherit("scripts/ai/tactical/behavior",{
    m = { Plan = null, FailedRound = -1, FailedAP = -1 },
    function create()
    {
        this.m.ID = ::Const.AI.Behavior.ID.FH_Special;
        this.m.Order = ::Const.AI.Behavior.Order.FH_Special;
        this.m.IsThreaded = false;
        this.behavior.create();
    }
    function onEvaluate( actor )
    {
        this.m.Plan = null;
        if (!::PaleSovereign.Mounts.AI.isEntityValid(actor) || actor.getMoraleState() == ::Const.MoraleState.Fleeing) return 0;
        local f=::PaleSovereign.FH, foes=this.getAgent().getKnownOpponents();
        if (this.m.FailedRound==::Time.getRound() && actor.getActionPoints()==this.m.FailedAP) return 0;
        this.m.Plan=f.commandPlan(actor,foes);
        return this.m.Plan == null ? 0 : this.m.Plan.Score * this.getProperties().BehaviorMult[this.m.ID];
    }
    function onExecute( actor )
    {
        local p = this.m.Plan;
        this.m.Plan = null;
        local f=::PaleSovereign.FH, success=false;
        local ai=::PaleSovereign.Mounts.AI;
        if (p==null || !ai.isEntityValid(actor)) return true;
        if (actor.getCurrentProperties().IsStunned || actor.getMoraleState()==::Const.MoraleState.Fleeing || ai.isNavigating()) return true;
        if ("Swap" in p)
        {
            local check=f.planBossSwap(actor,f.bossThreats(actor,this.getAgent().getKnownOpponents()));
            if (check!=null && check.Weapon==p.Weapon && check.Swap==p.Swap)
                success=f.switchBossWeapon(actor,p.Swap,true);
            if (success) actor.getFlags().set("FH_SwapRound",::Time.getRound());
        }
        else if (p.Target!=null && p.Target.IsOccupiedByActor && ai.isEntityValid(p.Target.getEntity())
            && p.Target.getEntity().getID()==p.TargetID && p.Skill!=null && !::MSU.isNull(p.Skill) && !p.Skill.isGarbage()
            && !p.Skill.isHidden() && p.Skill.isUsable() && p.Skill.isAffordable()
            && (p.TargetID==actor.getID() || ai.isTileVisibleForAI(actor,p.Target) && p.Skill.isUsableOn(p.Target))
            && p.Skill.onVerifyTarget(actor.getTile(),p.Target))
        {
            local id=p.Skill.getID();
            // Check last-moment death or displacement in the impact lane before committing.
            local safe=true;
            if (id=="actives.mammoth_wild_charge")
            {
                local landing=f.rushLanding(actor,p.Target,"mammoth_wild_charge");
                local line=landing==null?null:f.mammothLine(actor,p.Target.getEntity(),landing,true);
                safe=line!=null && (line.Other==null || !line.Other.isAlliedWith(actor));
            }
            if (safe) success=p.Skill.use(p.Target);
        }
        if (!ai.isEntityValid(actor)) return true;
        if (!success)
        {
            this.m.FailedRound=::Time.getRound();
            this.m.FailedAP=actor.getActionPoints();
        }
        else if (!actor.isHiddenToPlayer())
        {
            this.getAgent().declareAction();
            this.getAgent().declareEvaluationDelay();
        }
        return true;
    }
});
