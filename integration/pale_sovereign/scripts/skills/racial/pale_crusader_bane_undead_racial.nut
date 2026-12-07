// Crusader faction passive: +25% total damage (regular & armor, melee & holy spells) against undead entities.
this.pale_crusader_bane_undead_racial <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "racial.pale_crusader_bane_undead";
        this.m.Name = "净世圣裁";
        this.m.Description = "经净世圣廷祝圣洗礼的战士与圣职人员，对一切亡灵造物与受缚死尸造成额外 +25% 伤害。";
        this.m.Icon = "skills/pale_crusader_bane_undead.png";
        this.m.Type = ::Const.SkillType.Racial | ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.First + 5;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/regular_damage.png",
            text = "攻击亡灵与死灵造物时造成的总伤害 [color=" + ::Const.UI.Color.PositiveValue + "]+25%[/color]"
        });
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != null && _skill.isAttack() && _targetEntity != null && ::PaleSovereign.isUndeadTarget(_targetEntity))
        {
            _properties.DamageTotalMult *= 1.25;
        }
    }
});
