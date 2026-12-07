// 2-turn Blessing buff from Priest (+14 MSkill) / High Priest (+18 MSkill), +18 Bravery, -15% damage received.
this.pale_crusader_blessed_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 2,
        MeleeBonus = 14
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_blessed";
        this.m.Name = "圣佑";
        this.m.Description = "圣佑祷文凝成金辉甲胄，驱散污秽并强化攻守战力。";
        this.m.Icon = "skills/pale_crusader_blessing.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() + "（剩余 " + this.m.TurnsLeft + " 回合）" },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = "近战技能 +" + this.m.MeleeBonus + "，决心 +18，受到的总伤害 -15%" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.MeleeSkill += this.m.MeleeBonus;
        _properties.Bravery += 18;
        _properties.DamageReceivedTotalMult *= 0.85;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
