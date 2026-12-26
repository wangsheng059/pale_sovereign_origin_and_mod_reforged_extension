// 1-battle status effect granted by Night-Bat Hawk-Eye Elixir : ignore night penalty, +1 Vision, +5 RangedSkill
this.pale_night_bat_hawk_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "effects.pale_night_bat_hawk";
        this.m.Name = "夜蝠鹰眼";
        this.m.Description = "吸血巨蝠的暗脉活性与巨鹰羽髓药引令瞳孔在夜色中微泛琥珀幽光，黑夜迷雾如同白昼般纤毫毕现。";
        this.m.Icon = "skills/status_effect_98.png";
        this.m.IconDisabled = "skills/status_effect_98.png";
        this.m.IconMini = "status_effect_98_mini";
        this.m.Type = ::Const.SkillType.StatusEffect | ::Const.SkillType.DrugEffect;
        this.m.Order = ::Const.SkillOrder.Perk;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/vision.png", text = "无视夜战减益，且 " + ::MSU.Text.colorPositive("+1") + " 视野" },
            { id = 11, type = "text", icon = "ui/icons/ranged_skill.png", text = ::MSU.Text.colorPositive("+5") + " 远程技能" },
            { id = 12, type = "text", icon = "ui/icons/special.png", text = "与夜视药水不叠加，持续至下一场战斗结束" }
        ];
    }

    function onAdded()
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor != null && !::MSU.isNull(actor))
        {
            actor.getSkills().removeByID("effects.night_vision");
        }
    }

    function onUpdate( _properties )
    {
        _properties.IsAffectedByNight = false;
        _properties.Vision += 1;
        _properties.RangedSkill += 5;
    }

    function onCombatStarted()
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor != null && !::MSU.isNull(actor))
        {
            actor.getSkills().removeByID("effects.night_vision");
        }
    }

    function onCombatFinished()
    {
        this.removeSelf();
    }
});
