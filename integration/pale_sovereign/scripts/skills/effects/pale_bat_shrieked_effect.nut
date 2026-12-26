// Status effect applied by Vampiric Bat Blood Shriek : 2 turns -15 Resolve
this.pale_bat_shrieked_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 2
    },

    function create()
    {
        this.m.ID = "effects.pale_bat_shrieked";
        this.m.Name = "血啸惊魂";
        this.m.Description = "吸血巨蝠刺穿耳膜的声波尖啸令心神剧颤、胆寒欲裂。";
        this.m.Icon = "skills/pale_bat_shrieked.png";
        this.m.IconDisabled = "skills/pale_bat_shrieked.png";
        this.m.IconMini = "pale_bat_shrieked_mini";
        this.m.Overlay = "status_effect_81";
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
            { id = 10, type = "text", icon = "ui/icons/bravery.png", text = ::MSU.Text.colorNegative("−15") + " 决心" },
            { id = 11, type = "text", icon = "ui/icons/special.png", text = "剩余 " + this.m.TurnsLeft + " 回合" }
        ];
    }

    function onRefresh()
    {
        this.m.TurnsLeft = 2;
    }

    function onUpdate( _properties )
    {
        _properties.Bravery -= 15;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
        {
            this.removeSelf();
        }
    }
});
