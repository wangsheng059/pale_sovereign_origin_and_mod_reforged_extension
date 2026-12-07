// Paladin Holy Wrath (圣怒): stacks on real melee hit (decays by 1 at turn start).
this.pale_crusader_wrath_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Stacks = 0,
        MaxStacks = 3,
        ArmorDmgPerStack = 0.08,
        InitPerStack = 4
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_wrath";
        this.m.Name = "圣怒";
        this.m.Description = "每一次挥击都在积蓄涤罪怒火，显著提升破甲威力与出手速度。";
        this.m.Icon = "skills/pale_crusader_wrath.png";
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

    function consumeStacks( _n )
    {
        this.m.Stacks = ::Math.max(0, this.m.Stacks - _n);
    }

    function getTooltip()
    {
        local pct = ::Math.round(this.m.Stacks * this.m.ArmorDmgPerStack * 100.0);
        local ini = this.m.Stacks * this.m.InitPerStack;
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/armor_damage.png", text = "对护甲伤害 [color=" + ::Const.UI.Color.PositiveValue + "]+" + pct + "%[/color]" },
            { id = 11, type = "text", icon = "ui/icons/initiative.png", text = "主动值 [color=" + ::Const.UI.Color.PositiveValue + "]+" + ini + "[/color]" }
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
            _properties.DamageArmorMult *= (1.0 + this.m.Stacks * this.m.ArmorDmgPerStack);
            _properties.Initiative += this.m.Stacks * this.m.InitPerStack;
        }
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != null && _skill.isAttack() && _targetEntity != null && !::MSU.isNull(_targetEntity))
        {
            this.m.Stacks = ::Math.min(this.m.MaxStacks, this.m.Stacks + 1);
        }
    }

    function onTurnStart()
    {
        if (this.m.Stacks > 0)
            this.m.Stacks = ::Math.max(0, this.m.Stacks - 1);
    }
});
