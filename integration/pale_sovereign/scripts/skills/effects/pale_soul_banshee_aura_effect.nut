// Receiver effect for Soul #22 (报丧女妖之魂): -10 Bravery for enemies within 3 tiles of the Soul-infused Champion.
this.pale_soul_banshee_aura_effect <- ::inherit("scripts/skills/skill", {
    m = { Active = false },
    function create()
    {
        this.m.ID = "effects.pale_soul_banshee_aura";
        this.m.Name = "女妖哀啸";
        this.m.Description = "受附近不朽勇士体内【报丧女妖之魂】的凄厉怨啸动摇：决心 −10。";
        this.m.Icon = "skills/pale_soul_banshee.png";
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
        local myTile = actor.getTile();
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap() || a.isAlliedWith(actor))
                continue;
            if (a.getSkills().hasSkill("trait.pale_soul_22") && a.getTile().getDistanceTo(myTile) <= 3)
                return true;
        }
        return false;
    }

    function onUpdate( _properties )
    {
        this.m.Active = this.checkActive();
        if (this.m.Active)
            _properties.Bravery -= 10;
    }
});
