// Receiver effect for Soul #19 (圣职裁决之魂): +5 MeleeSkill & -5% DamageReceived for allied undead within 3 tiles of the Soul-infused Champion.
this.pale_soul_cleric_aura_effect <- ::inherit("scripts/skills/skill", {
    m = { Active = false },
    function create()
    {
        this.m.ID = "effects.pale_soul_cleric_aura";
        this.m.Name = "死寂裁决";
        this.m.Description = "受不朽勇士体内【圣职裁决之魂】笼罩：近战技能 +5、受到的总伤害 -5%。";
        this.m.Icon = "skills/pale_soul_crusader_cleric.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function isHidden()
    {
        return !this.m.Active;
    }

    function checkActive()
    {
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return false;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying() || !actor.isPlacedOnMap())
            return false;
        if (!::PaleSovereign.isUndeadTarget(actor))
            return false;
        local myTile = actor.getTile();
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap() || !a.isAlliedWith(actor))
                continue;
            if (a.getSkills().hasSkill("trait.pale_soul_19") && a.getTile().getDistanceTo(myTile) <= 3)
                return true;
        }
        return false;
    }

    function onUpdate( _properties )
    {
        this.m.Active = this.checkActive();
        if (this.m.Active)
        {
            _properties.MeleeSkill += 5;
            _properties.DamageReceivedTotalMult *= 0.95;
        }
    }
});
