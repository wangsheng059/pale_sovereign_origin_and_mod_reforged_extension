// 2-turn Cleansed Zeal from T3 Battle Monk's Cleanse Ally: +15 Bravery, -10% damage received.
this.pale_crusader_cleansed_zeal_effect <- ::inherit("scripts/skills/skill", {
    m = { TurnsLeft = 2 },
    function create()
    {
        this.m.ID = "effects.pale_crusader_cleansed_zeal";
        this.m.Name = "净血虔敬";
        this.m.Description = "污血与毒瘴尽数散去，2 回合内决心 +15、受到总伤害 -10%。";
        this.m.Icon = "skills/pale_crusader_cleanse.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function onUpdate( _properties )
    {
        _properties.Bravery += 15;
        _properties.DamageReceivedTotalMult *= 0.90;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
