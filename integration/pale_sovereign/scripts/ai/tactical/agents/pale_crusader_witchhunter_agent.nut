// Inherits Noble military_ranged_agent + Order-18 0-AP Indictment behavior targeting Necromancers first.
this.pale_crusader_witchhunter_agent <- ::inherit("scripts/ai/tactical/agents/military_ranged_agent", {
    m = {},
    function create()
    {
        this.military_ranged_agent.create();
        this.m.ID = ::Const.AI.Agent.ID.PaleCrusaderWitchHunter;
        this.m.Properties.PreferCarefulEngage = true;
        this.m.Properties.OverallDefensivenessMult = 1.25;
    }

    function onAddBehaviors()
    {
        this.military_ranged_agent.onAddBehaviors();
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_indictment"));
    }
});
