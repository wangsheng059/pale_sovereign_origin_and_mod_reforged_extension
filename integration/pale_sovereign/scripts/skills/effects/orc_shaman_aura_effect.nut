// Hidden aura receiver effect for Orc Shaman (+5 Resolve when within 6 tiles of a living allied Orc Shaman)
this.orc_shaman_aura_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "effects.orc_shaman_aura";
        this.m.Name = "萨满图腾庇护";
        this.m.Description = "处于部族萨满的图腾威压范围内，决心获得提升。";
        this.m.Icon = "skills/orc_shaman_ere_we_go.png";
        this.m.IconDisabled = "skills/orc_shaman_ere_we_go.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = true;
        this.m.IsRemovedAfterBattle = true;
    }

    function hasNearbyShaman()
    {
        if (!::Tactical.isActive())
            return false;
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return false;
        local myTile = actor.getTile();
        local allActors = ::Tactical.Entities.getAllInstancesAsArray();
        foreach (a in allActors)
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (!a.isAlliedWith(actor))
                continue;
            if (!a.getSkills().hasSkill("racial.orc_shaman"))
                continue;
            if (myTile.getDistanceTo(a.getTile()) <= 6)
                return true;
        }
        return false;
    }

    function onUpdate( _properties )
    {
        if (this.hasNearbyShaman())
        {
            _properties.Bravery += 5;
        }
    }
});
