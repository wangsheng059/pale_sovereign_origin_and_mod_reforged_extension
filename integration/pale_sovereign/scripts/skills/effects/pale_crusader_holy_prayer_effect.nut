// 2-turn Holy Prayer from T4 Paladin Inspiration: +14 MeleeSkill, -15% damage received.
this.pale_crusader_holy_prayer_effect <- ::inherit("scripts/skills/skill", {
    m = { TurnsLeft = 2 },
    function create()
    {
        this.m.ID = "effects.pale_crusader_holy_prayer";
        this.m.Name = "圣祈";
        this.m.Description = "受高阶圣骑士圣言激励，近战技能 +14、受到总伤害 -15%。";
        this.m.Icon = "skills/pale_crusader_inspiration.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function onUpdate( _properties )
    {
        _properties.MeleeSkill += 14;
        _properties.DamageReceivedTotalMult *= 0.85;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
