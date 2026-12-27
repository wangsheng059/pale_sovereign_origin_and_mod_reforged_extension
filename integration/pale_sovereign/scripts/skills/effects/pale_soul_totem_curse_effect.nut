// Debuff effect for Soul #28 (兽人萨满之魂): -8 MeleeDefense, -8 RangedDefense, -10% DamageTotalMult until end of target's next turn.
this.pale_soul_totem_curse_effect <- ::inherit("scripts/skills/skill", {
    m = { Turns = 1 },
    function create()
    {
        this.m.ID = "effects.pale_soul_totem_curse";
        this.m.Name = "图腾咒蚀";
        this.m.Description = "兽人萨满残魂的邪异图腾咒印缠上肢节，令动作迟滞、气力散乱，攻守皆失章法。";
        this.m.Icon = "skills/pale_soul_totem_curse.png";
        this.m.IconDisabled = "skills/pale_soul_totem_curse_sw.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/melee_defense.png", text = ::MSU.Text.colorNegative("−8") + " 近战防御" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/ranged_defense.png", text = ::MSU.Text.colorNegative("−8") + " 远程防御" });
        ret.push({ id = 12, type = "text", icon = "ui/icons/regular_damage.png", text = ::MSU.Text.colorNegative("−10%") + " 造成的伤害" });
        ret.push({ id = 13, type = "text", icon = "ui/icons/special.png", text = "还剩 " + this.m.Turns + " 回合" });
        return ret;
    }

    function onRefresh()
    {
        this.m.Turns = 1;
    }

    function onUpdate( _properties )
    {
        _properties.MeleeDefense -= 8;
        _properties.RangedDefense -= 8;
        _properties.DamageTotalMult *= 0.90;
    }

    function onTurnEnd()
    {
        if (--this.m.Turns <= 0)
            this.removeSelf();
    }
});
