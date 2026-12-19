// T4 High Priest (6 tiles; 7 tiles if Champion) & Boss Cardinal (99 tiles full battlefield) Sanctuary Aura Source.
this.pale_crusader_aura_t4_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Radius = 6
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_aura_t4";
        this.m.Name = "净世圣域光环";
        this.m.Description = "展开威严圣域，庇护范围内的圣教同盟：决心 +28、近战防御与远程防御各 +9、受到的总伤害 −12%、士气检定失败时 50% 重掷、对亡灵伤害 +15%。范围内敌方亡灵的不死再生、吸血与钢铁回甲效率 −35%。";
        this.m.Icon = "skills/pale_crusader_aura_t4.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsSerialized = false;
    }

    function getEffectiveRadius()
    {
        return this.m.Radius;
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
