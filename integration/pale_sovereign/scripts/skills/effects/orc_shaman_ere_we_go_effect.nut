// Status effect for Orc Shaman " " (orc_shaman_ere_we_go): 2 turns +10 MeleeSkill & -1 AP/tile movement cost (clamped min 1 AP/tile)
this.orc_shaman_ere_we_go_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 2
    },

    function create()
    {
        this.m.ID = "effects.orc_shaman_ere_we_go";
        this.m.Name = "跟我上！";
        this.m.Description = "萨满狂热的图腾战吼点燃了体内嗜血的冲动，脚步如狂风般迅猛，挥砍更加凶狠。";
        this.m.Icon = "skills/pale_orc_ere_we_go_effect.png";
        this.m.IconDisabled = "skills/pale_orc_ere_we_go_effect.png";
        this.m.IconMini = "pale_orc_ere_we_go_effect_mini";
        this.m.Overlay = "status_effect_94";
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
            { id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = ::MSU.Text.colorPositive("+10") + " 近战技能" },
            { id = 11, type = "text", icon = "ui/icons/action_points.png", text = "每格移动消耗 " + ::MSU.Text.colorPositive("−1") + " 行动点数（最低 1 点/格）" },
            { id = 12, type = "text", icon = "ui/icons/special.png", text = "剩余 " + this.m.TurnsLeft + " 回合" }
        ];
    }

    function onRefresh()
    {
        this.m.TurnsLeft = 2;
    }

    function onUpdate( _properties )
    {
        _properties.MeleeSkill += 10;
        _properties.MovementAPCostAdditional -= 1;
    }

    function onAfterUpdate( _properties )
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null || ::MSU.isNull(actor))
            return;
        local costs = actor.m.ActionPointCosts;
        if (costs == null)
            return;
        // Ensure final movement AP cost never drops below 1 AP per tile on passable terrain.
        local minBase = 99;
        for (local i = 0; i < costs.len(); ++i)
        {
            if (costs[i] > 0 && costs[i] < minBase)
                minBase = costs[i];
        }
        if (minBase < 99 && minBase + _properties.MovementAPCostAdditional < 1)
        {
            _properties.MovementAPCostAdditional = 1 - minBase;
        }
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
        {
            this.removeSelf();
        }
    }
});
