// "诉罪" debuff: caster-specific defense penalty for 2 turns (refreshes without stacking).
this.pale_crusader_indicted_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Penalty = 15,
        TurnsLeft = 2
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_indicted";
        this.m.Name = "罪责缠身";
        this.m.Description = "已被猎巫人冠军高声宣判异端死罪，一举一动皆暴露在圣银弩矢的准星之下。";
        this.m.Icon = "skills/pale_crusader_indicted.png";
        this.m.IconMini = "pale_crusader_indicted_mini";
        this.m.Overlay = "pale_crusader_indicted";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function refreshTurns( _turns = 2 )
    {
        this.m.TurnsLeft = ::Math.max(this.m.TurnsLeft, _turns);
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() + "（剩余 " + this.m.TurnsLeft + " 回合）" },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/melee_defense.png", text = "近战防御 [color=" + ::Const.UI.Color.NegativeValue + "]−" + this.m.Penalty + "[/color]" },
            { id = 11, type = "text", icon = "ui/icons/ranged_defense.png", text = "远程防御 [color=" + ::Const.UI.Color.NegativeValue + "]−" + this.m.Penalty + "[/color]" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.MeleeDefense -= this.m.Penalty;
        _properties.RangedDefense -= this.m.Penalty;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
