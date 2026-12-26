// Status effect applied by Barrow Crows Blind : 1 turn -2 Vision & -5 RangedDefense
this.pale_crow_blinded_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 1
    },

    function create()
    {
        this.m.ID = "effects.pale_crow_blinded";
        this.m.Name = "群鸦遮目";
        this.m.Description = "成群乱舞的黑羽尸鸦扑打在面门周围，严重阻碍视线与对远程射击的闪避。";
        this.m.Icon = "skills/pale_crow_blinded.png";
        this.m.IconDisabled = "skills/pale_crow_blinded.png";
        this.m.IconMini = "pale_crow_blinded_mini";
        this.m.Overlay = "status_effect_52";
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
            { id = 10, type = "text", icon = "ui/icons/vision.png", text = ::MSU.Text.colorNegative("−2") + " 视野" },
            { id = 11, type = "text", icon = "ui/icons/ranged_defense.png", text = ::MSU.Text.colorNegative("−5") + " 远程防御" },
            { id = 12, type = "text", icon = "ui/icons/special.png", text = "剩余 " + this.m.TurnsLeft + " 回合" }
        ];
    }

    function onRefresh()
    {
        this.m.TurnsLeft = 1;
    }

    function onUpdate( _properties )
    {
        _properties.Vision -= 2;
        _properties.RangedDefense -= 5;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
        {
            this.removeSelf();
        }
    }
});
