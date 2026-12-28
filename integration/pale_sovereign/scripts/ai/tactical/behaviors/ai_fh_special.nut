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
        if (!actor.isPlacedOnMap() || actor.getMoraleState() == ::Const.MoraleState.Fleeing) return 0;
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
        if (p==null || !actor.isAlive() || !actor.isPlacedOnMap()) return true;
        if ("Swap" in p)
        {
            local check=f.planBossSwap(actor,f.bossThreats(actor,this.getAgent().getKnownOpponents()));
            if (check!=null && check.Weapon==p.Weapon && check.Swap==p.Swap)
                success=f.switchBossWeapon(actor,p.Swap,true);
            if (success) actor.getFlags().set("FH_SwapRound",::Time.getRound());
        }
        else if (p.Target.IsOccupiedByActor && p.Target.getEntity().getID()==p.TargetID &&
            p.Skill.isUsable() && p.Skill.isAffordable() && p.Skill.onVerifyTarget(actor.getTile(),p.Target) &&
            (p.TargetID==actor.getID() || p.Skill.isUsableOn(p.Target)))
            success=p.Skill.use(p.Target);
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
