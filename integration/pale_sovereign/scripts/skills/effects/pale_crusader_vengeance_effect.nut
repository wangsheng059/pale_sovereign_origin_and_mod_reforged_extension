// T4 Paladin Exemplar (max 6) & Boss Grandmaster (max 8) Vengeance (复仇): stacks on taking HP damage.
this.pale_crusader_vengeance_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Stacks = 0,
        MaxStacks = 6
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_vengeance";
        this.m.Name = "复仇";
        this.m.Description = "鲜血只会令圣光裁决骑士愈发冷酷无情：承受生命伤害后减免后续损伤并提高近战杀伤。";
        this.m.Icon = "skills/pale_crusader_vengeance.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function isHidden()
    {
        return this.m.Stacks <= 0;
    }

    function getName()
    {
        return this.m.Stacks > 1 ? (this.m.Name + " (x" + this.m.Stacks + ")") : this.m.Name;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png", text = "受到的总伤害 [color=" + ::Const.UI.Color.PositiveValue + "]-" + (this.m.Stacks * 3) + "%[/color]" },
            { id = 11, type = "text", icon = "ui/icons/regular_damage.png", text = "近战基础伤害 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (this.m.Stacks * 3) + "[/color]" }
        ];
    }

    function onCombatStarted()
    {
        this.m.Stacks = 0;
    }

    function onUpdate( _properties )
    {
        if (this.m.Stacks > 0)
        {
            _properties.DamageReceivedTotalMult *= ::Math.maxf(0.5, 1.0 - 0.03 * this.m.Stacks);
            _properties.DamageRegularMin += 3 * this.m.Stacks;
            _properties.DamageRegularMax += 3 * this.m.Stacks;
        }
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (_damageHitpoints > 0)
            this.m.Stacks = ::Math.min(this.m.MaxStacks, this.m.Stacks + 1);
    }
});
