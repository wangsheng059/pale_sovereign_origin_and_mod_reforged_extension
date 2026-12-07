// T3 Priest Aura Source: 4-tile Consecrated Prayer Aura (祝圣祈祷光环).
this.pale_crusader_aura_t3_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Radius = 4
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_aura_t3";
        this.m.Name = "祝圣祈祷光环";
        this.m.Description = "高诵净世圣咏，使周围 4 格内的圣教同盟决心 +18、近/远防 +6、抗恐决心 +12、对亡灵伤害 +10%，并在回合开始时止住 1 层流血（与净世圣域光环同场时取高阶，不叠加）。";
        this.m.Icon = "skills/pale_crusader_aura_t3.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsSerialized = false;
    }

    function syncReceivers()
    {
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (!a.isAlliedWith(actor))
                continue;
            if (!a.getSkills().hasSkill("effects.pale_crusader_aura_receiver"))
                a.getSkills().add(::new("scripts/skills/effects/pale_crusader_aura_receiver_effect"));
            else
                a.setDirty(true);
        }
    }

    function onCombatStarted() { this.syncReceivers(); }
    function onNewRound() { this.syncReceivers(); }
    function onTurnStart() { this.syncReceivers(); }
    function onMovementFinished( _tile ) { this.syncReceivers(); }

    function onDeath( _fatalityType )
    {
        if (!("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a != null && !::MSU.isNull(a) && a.isAlive())
                a.setDirty(true);
        }
    }
});
