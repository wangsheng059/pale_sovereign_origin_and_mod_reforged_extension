// Frost Unbalance status effect: 1-turn frost chill stagger (-15 Initiative, -10 MeleeDefense, -10 RangedDefense) applied by Frost Eagle dive/pounce
this.pale_frost_unbalance_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 1
    },

    function create()
    {
        this.m.ID = "effects.pale_frost_unbalance";
        this.m.Name = "寒霜失衡";
        this.m.Description = "寒岭巨鹰裹挟冰风俯冲掠过，刺骨霜气令关节僵硬、立足不稳。";
        this.m.Icon = "skills/pale_frost_unbalance.png";
        this.m.IconDisabled = "skills/pale_frost_unbalance.png";
        this.m.IconMini = "pale_frost_unbalance_mini";
        this.m.Overlay = "rf_grave_chill_effect";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/initiative.png", text = ::MSU.Text.colorNegative("−20") + " 主动值" },
            { id = 11, type = "text", icon = "ui/icons/melee_defense.png", text = ::MSU.Text.colorNegative("−10") + " 近战防御" },
            { id = 12, type = "text", icon = "ui/icons/ranged_defense.png", text = ::MSU.Text.colorNegative("−10") + " 远程防御" },
            { id = 13, type = "text", icon = "ui/icons/special.png", text = "剩余 " + this.m.TurnsLeft + " 回合" }
        ];
    }

    function onRefresh()
    {
        this.m.TurnsLeft = 1;
    }

    function onUpdate( _properties )
    {
        _properties.Initiative -= 20;
        _properties.MeleeDefense -= 10;
        _properties.RangedDefense -= 10;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
        {
            this.removeSelf();
        }
    }
});
