this.ai_fh_special <- ::inherit("scripts/ai/tactical/behavior",{
    m = { Plan = null },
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
        if (!actor.isPlacedOnMap() || actor.getMoraleState() == ::Const.MoraleState.Fleeing || actor.getActionPoints() < 4) return 0;
        this.m.Plan = ::PaleSovereign.FH.bestSkill(actor,this.getAgent().getKnownOpponents());
        return this.m.Plan == null ? 0 : this.m.Plan.Score * this.getProperties().BehaviorMult[this.m.ID];
    }
    function onExecute( actor )
    {
        local p = this.m.Plan;
        this.m.Plan = null;
        if (p != null && p.Skill.isUsable() && p.Skill.isAffordable() && p.Skill.onVerifyTarget(actor.getTile(),p.Target))
        {
            p.Skill.use(p.Target);
            if (!actor.isHiddenToPlayer())
            {
                this.getAgent().declareAction();
                this.getAgent().declareEvaluationDelay();
            }
        }
        return true;
    }
});
