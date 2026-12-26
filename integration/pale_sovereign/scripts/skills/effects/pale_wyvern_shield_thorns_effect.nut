// Hidden item-bound passive skill for Wyvern Scale Shield melee poison reflection
this.pale_wyvern_shield_thorns_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "effects.pale_wyvern_shield_thorns";
        this.m.Name = "双足飞龙鳞盾毒刺";
        this.m.Description = "";
        this.m.Icon = "skills/pale_wyvern_poison.png";
        this.m.IconDisabled = "skills/pale_wyvern_poison.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsHidden = true;
        this.m.IsSerialized = false;
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (_damageHitpoints <= 0 && _damageArmor <= 0)
            return;
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null || ::MSU.isNull(actor) || !actor.isPlacedOnMap())
            return;
        if (_attacker == null || ::MSU.isNull(_attacker) || !_attacker.isAlive() || _attacker.isDying() || !_attacker.isPlacedOnMap())
            return;
        if (_attacker.getID() == actor.getID())
            return;
        if (actor.getTile().getDistanceTo(_attacker.getTile()) > 1)
            return;
        if (_attacker.getCurrentProperties().IsImmuneToPoison)
            return;

        _attacker.getSkills().add(::new("scripts/skills/effects/pale_wyvern_thorns_poison_effect"));
    }
});
