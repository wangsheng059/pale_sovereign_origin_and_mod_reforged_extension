this.pale_battle_boons <- ::inherit("scripts/skills/skill", {
    function create()
    {
        this.m.ID = "effects.pale_battle_boons";
        this.m.Name = "亡者的号令";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsHidden = true;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function onRoundStart()
    {
        this.getContainer().update();
    }

    function onUpdate( _properties )
    {
        local actor = this.getContainer().getActor();
        ::PaleSovereign.battleBoon(actor, _properties);
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        local S = ::PaleSovereign;
        if (!S.isActive() || !S.ambitionDone("avenge_sanctum") || _targetEntity == null || ::MSU.isNull(_targetEntity))
            return;
        if ("isCrusaderActor" in S && S.isCrusaderActor(_targetEntity))
            _properties.DamageTotalMult *= 1.10;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        local S = ::PaleSovereign;
        if (!S.isActive() || !S.ambitionDone("avenge_sanctum"))
            return;
        if ("isHolyDamageSkill" in S && S.isHolyDamageSkill(_skill))
            _properties.DamageReceivedTotalMult *= 0.85;
    }
});
