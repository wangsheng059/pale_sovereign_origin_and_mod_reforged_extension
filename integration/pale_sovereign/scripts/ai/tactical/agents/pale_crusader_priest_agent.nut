// Inherits Reforged rf_military_sergeant_agent (native command skills + backline protection) + Redemption, Blessing, Sanctify.
this.pale_crusader_priest_agent <- ::inherit("scripts/ai/tactical/agents/rf_military_sergeant_agent", {
    m = {},
    function create()
    {
        this.rf_military_sergeant_agent.create();
        this.m.ID = ::Const.AI.Agent.ID.PaleCrusaderPriest;
        this.m.Properties.PreferCarefulEngage = true;
        this.m.Properties.EngageRangeMin = 4;
        this.m.Properties.EngageRangeMax = 6;
        this.m.Properties.EngageRangeIdeal = 5;
        this.m.Properties.OverallDefensivenessMult = 1.5;
    }

    function onAddBehaviors()
    {
        this.rf_military_sergeant_agent.onAddBehaviors();
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_redemption"));
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_blessing"));
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_sanctify"));
    }

    function onUpdate()
    {
        this.rf_military_sergeant_agent.onUpdate();
        this.m.Properties.EngageRangeMin = 4;
        this.m.Properties.EngageRangeMax = 6;
        this.m.Properties.EngageRangeIdeal = 5;
    }
});
