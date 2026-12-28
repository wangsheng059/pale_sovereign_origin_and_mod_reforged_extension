// T3 Battle Monk Penitent Mark (苦修印记): up to 4 stacks (-3% dmg recv, +3% melee direct, +4% melee dmg per stack).
this.pale_crusader_penitent_stack_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Stacks = 1,
        MaxStacks = 4
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_penitent_stack";
        this.m.Name = "苦修印记";
        this.m.Description = "在刀锋与创痛中凝聚的苦修战意，越战越韧、越打越狠。";
        this.m.Icon = "skills/pale_crusader_penitent_stack.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function addStack()
    {
        this.m.Stacks = ::Math.min(this.m.MaxStacks, this.m.Stacks + 1);
    }

    function getName()
    {
        return this.m.Name + " (x" + this.m.Stacks + ")";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png", text = "受到的总伤害 [color=" + ::Const.UI.Color.PositiveValue + "]−" + (3 * this.m.Stacks) + "%[/color]" },
            { id = 11, type = "text", icon = "ui/icons/direct_damage.png", text = "近战穿甲伤害比例 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (3 * this.m.Stacks) + "%[/color]，近战伤害 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (4 * this.m.Stacks) + "%[/color]" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.DamageReceivedTotalMult *= (1.0 - 0.03 * this.m.Stacks);
        _properties.MeleeDamageMult *= (1.0 + 0.04 * this.m.Stacks);
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != null && _skill.isAttack() && !_skill.isRanged())
            _properties.DamageDirectAdd += 0.03 * this.m.Stacks;
    }
});
