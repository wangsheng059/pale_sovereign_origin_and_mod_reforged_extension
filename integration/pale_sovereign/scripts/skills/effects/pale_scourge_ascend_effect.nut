// Visible Scourge Ascension bonus applied to permanent undead (replaces background duplicate).
this.pale_scourge_ascend_effect <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "effects.pale_scourge_ascend";
        this.m.Name = "天灾飞升";
        this.m.Description = "导师拒登神座、以苍白主宰之躯重铸亡灵军势，所有常驻亡灵获得飞升强化。";
        this.m.Icon = "skills/pale_grave_pact_status.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Background + 4;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsStacking = false;
    }

    function isActiveFor( _actor )
    {
        if (_actor == null || ::MSU.isNull(_actor))
            return false;
        local S = ::PaleSovereign;
        return S.isActive() && S.isAscended() && S.oath() == S.Oath.Scourge && S.isUndead(_actor);
    }

    function isHidden()
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        return !this.isActiveFor(actor);
    }

    function onUpdate( _properties )
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (!this.isActiveFor(actor))
            return;
        _properties.Hitpoints += 25;
        _properties.MeleeSkill += 5;
        _properties.RangedSkill += 5;
        _properties.MeleeDefense += 4;
        _properties.DamageTotalMult *= 1.1;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = "最大生命值 [color=" + ::Const.UI.Color.PositiveValue + "]+25[/color]" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/melee_skill.png", text = "近战技能 [color=" + ::Const.UI.Color.PositiveValue + "]+5[/color]" });
        ret.push({ id = 12, type = "text", icon = "ui/icons/ranged_skill.png", text = "远程技能 [color=" + ::Const.UI.Color.PositiveValue + "]+5[/color]" });
        ret.push({ id = 13, type = "text", icon = "ui/icons/melee_defense.png", text = "近战防御 [color=" + ::Const.UI.Color.PositiveValue + "]+4[/color]" });
        ret.push({ id = 14, type = "text", icon = "ui/icons/regular_damage.png", text = "造成的伤害 [color=" + ::Const.UI.Color.PositiveValue + "]+10%[/color]" });
        return ret;
    }
});
