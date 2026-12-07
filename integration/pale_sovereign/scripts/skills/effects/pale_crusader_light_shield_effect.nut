// 1-turn Holy Light Ward from Paladin's Mercy on ally: -15% damage received.
this.pale_crusader_light_shield_effect <- ::inherit("scripts/skills/skill", {
    m = { TurnsLeft = 1 },
    function create()
    {
        this.m.ID = "effects.pale_crusader_light_shield";
        this.m.Name = "圣光护体";
        this.m.Description = "怜悯圣光流转周身，在 1 回合内减免 15% 所受伤害。";
        this.m.Icon = "skills/pale_crusader_mercy.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function onUpdate( _properties )
    {
        _properties.DamageReceivedTotalMult *= 0.85;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
