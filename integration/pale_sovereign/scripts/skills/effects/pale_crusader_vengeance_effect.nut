// T4 Paladin Exemplar (max 6) & Boss Grandmaster (max 8) Vengeance (复仇): stacks on taking HP damage.
// Each stack grants +3% MeleeDefense & +3% RangedDefense (floored) and +3 melee base damage.
this.pale_crusader_vengeance_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Stacks = 0,
        MaxStacks = 6,
        LastMDefBonus = 0,
        LastRDefBonus = 0
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_vengeance";
        this.m.Name = "复仇";
        this.m.Description = "鲜血只会令圣光裁决骑士愈发冷酷无情：承受生命伤害后按百分比提升近战防御与远程防御（向下取整），并提高近战杀伤。";
        this.m.Icon = "skills/pale_crusader_vengeance.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.VeryLast;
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
        local pct = this.m.Stacks * 3;
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/melee_defense.png", text = "近战防御 [color=" + ::Const.UI.Color.PositiveValue + "]+" + pct + "% (+" + this.m.LastMDefBonus + ")[/color]（向下取整）" },
            { id = 11, type = "text", icon = "ui/icons/ranged_defense.png", text = "远程防御 [color=" + ::Const.UI.Color.PositiveValue + "]+" + pct + "% (+" + this.m.LastRDefBonus + ")[/color]（向下取整）" },
            { id = 12, type = "text", icon = "ui/icons/regular_damage.png", text = "近战基础伤害 [color=" + ::Const.UI.Color.PositiveValue + "]+" + (this.m.Stacks * 3) + "[/color]" }
        ];
    }

    function onCombatStarted()
    {
        this.m.Stacks = 0;
        this.m.LastMDefBonus = 0;
        this.m.LastRDefBonus = 0;
    }

    function onUpdate( _properties )
    {
        if (this.m.Stacks > 0)
        {
            _properties.DamageRegularMin += 3 * this.m.Stacks;
            _properties.DamageRegularMax += 3 * this.m.Stacks;
        }
    }

    function onAfterUpdate( _properties )
    {
        if (this.m.Stacks <= 0)
        {
            this.m.LastMDefBonus = 0;
            this.m.LastRDefBonus = 0;
            return;
        }
        local pct = 0.03 * this.m.Stacks;
        local beforeM = _properties.getMeleeDefense();
        local beforeR = _properties.getRangedDefense();
        local mAdd = _properties.MeleeDefense > 0 ? ::Math.floor(_properties.MeleeDefense * pct) : 0;
        local rAdd = _properties.RangedDefense > 0 ? ::Math.floor(_properties.RangedDefense * pct) : 0;
        _properties.MeleeDefense += mAdd;
        _properties.RangedDefense += rAdd;
        this.m.LastMDefBonus = _properties.getMeleeDefense() - beforeM;
        this.m.LastRDefBonus = _properties.getRangedDefense() - beforeR;
    }

    function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
    {
        if (_damageHitpoints > 0)
            this.m.Stacks = ::Math.min(this.m.MaxStacks, this.m.Stacks + 1);
    }
});
