// Inherits Noble military_melee_agent (strong formation & priest bodyguard) + Mercy, Holy Smite, Inspiration, Devastating Blow.
this.pale_crusader_paladin_agent <- ::inherit("scripts/ai/tactical/agents/military_melee_agent", {
    m = {},
    function create()
    {
        this.military_melee_agent.create();
        this.m.ID = ::Const.AI.Agent.ID.PaleCrusaderPaladin;
        this.m.Properties.OverallFormationMult = 1.35;
        this.m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Protect] = 1.35;
    }

    function onAddBehaviors()
    {
        this.military_melee_agent.onAddBehaviors();
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_mercy"));
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_holy_smite"));
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_inspiration"));
        this.addBehavior(::new("scripts/ai/tactical/behaviors/ai_pale_crusader_devastating_blow"));
    }
});
