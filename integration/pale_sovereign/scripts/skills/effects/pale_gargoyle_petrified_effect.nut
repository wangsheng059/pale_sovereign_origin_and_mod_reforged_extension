// Gargoyle Petrify status effect: 1 turn -25% all damage received, immune to stun & knockback
this.pale_gargoyle_petrified_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 1
    },

    function create()
    {
        this.m.ID = "effects.pale_gargoyle_petrified";
        this.m.Name = "黑曜石化";
        this.m.Description = "石像鬼收翼蹲伏凝固为坚硬的黑曜雕像，承受伤害大幅降低且无法被击晕或击退。";
        this.m.Icon = "skills/pale_gargoyle_petrified.png";
        this.m.IconDisabled = "skills/pale_gargoyle_petrified.png";
        this.m.IconMini = "pale_gargoyle_petrified_mini";
        this.m.Overlay = "status_effect_53";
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
            { id = 10, type = "text", icon = "ui/icons/special.png", text = "受到的所有伤害降低 " + ::MSU.Text.colorPositive("25%") + "，免疫击晕与击退（剩余 " + this.m.TurnsLeft + " 回合）" }
        ];
    }

    function onRefresh()
    {
        this.m.TurnsLeft = 1;
    }

    function onUpdate( _properties )
    {
        if (!::Elemental.enabled()) _properties.DamageReceivedTotalMult *= 0.75;
        _properties.IsImmuneToStun = true;
        _properties.IsImmuneToKnockBackAndGrab = true;
    }

    function onTurnStart()
    {
        if (--this.m.TurnsLeft <= 0)
        {
            this.removeSelf();
        }
    }
});
