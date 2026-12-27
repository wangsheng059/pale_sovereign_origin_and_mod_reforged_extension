// Receiver effect for Soul #28 (兽人萨满之魂): +8% DamageTotalMult for allied undead within 3 tiles of the Soul-infused Champion.
this.pale_soul_shaman_aura_effect <- ::inherit("scripts/skills/skill", {
    m = { Active = false },
    function create()
    {
        this.m.ID = "effects.pale_soul_shaman_aura";
        this.m.Name = "荒骨战嗥";
        this.m.Description = "受不朽勇士体内【兽人萨满之魂】笼罩：造成的伤害 +8%。";
        this.m.Icon = "skills/pale_soul_orc_shaman.png";
        this.m.IconDisabled = "skills/pale_soul_orc_shaman_sw.png";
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

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/regular_damage.png", text = ::MSU.Text.colorPositive("+8%") + " 造成的伤害" });
        return ret;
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
            if (a.getSkills().hasSkill("trait.pale_soul_28") && a.getTile().getDistanceTo(myTile) <= 3)
                return true;
        }
        return false;
    }

    function onUpdate( _properties )
    {
        this.m.Active = this.checkActive();
        if (this.m.Active)
        {
            _properties.DamageTotalMult *= 1.08;
        }
    }
});
