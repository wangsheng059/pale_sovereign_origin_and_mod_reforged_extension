// Inherits Noble military_melee_agent + Flagellate (T2) and Cleanse Ally (T3) behaviors.
this.pale_crusader_monk_agent <- ::inherit("scripts/ai/tactical/agents/military_melee_agent", {
    m = {},
    function create()
    {
        this.military_melee_agent.create();
        this.m.ID = ::Const.AI.Agent.ID.PaleCrusaderMonk;
        this.m.Properties.OverallFormationMult = 0.85;
    }

    function onAddBehaviors()
    {
        this.military_melee_agent.onAddBehaviors();
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_flagellate"));
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_cleanse"));
    }
});
