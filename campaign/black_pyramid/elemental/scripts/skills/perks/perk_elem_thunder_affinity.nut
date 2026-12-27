// ============================================================
// Elemental Reforged — Lightning Affinity
//
// ──── ИЗМЕНЕНО v3.1 ────────────────────────────────────────
// Type/Order переведены на Trait, чтобы affinity отображался
// в трейт-панели брата. См. комментарий в perk_elem_fire_affinity.
// ────────────────────────────────────────────────────────────

this.perk_elem_thunder_affinity <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID          = "perk.elem_thunder_affinity";
        this.m.Name        = ::Elemental.L("Lightning Affinity", "Сродство к стихии молнии", "雷电亲和");
        this.m.Description = ::Elemental.L(
            "This warrior was born with a special bond to lightning. "
            + "Their body and spirit instinctively resist shock and storm.\n\n"
            + "A rare gift — found only in a chosen few.",
            "Этот боец рождён с особой связью с молнией. "
            + "Его тело и дух инстинктивно сопротивляются электричеству и буре.\n\n"
            + "Редкий дар — встречается лишь у немногих избранных.",
                "这名战士天生与雷电有着特殊的联系。他的身体和精神本能地抵御电击与风暴。\n\n这是一种罕见的天赋，只有少数被选中的人拥有。");
        this.m.Icon        = "ui/perks/perk_555.png";
        this.m.IconMini    = "";
        this.m.Type        = this.Const.SkillType.Trait | this.Const.SkillType.StatusEffect;
        this.m.Order       = this.Const.SkillOrder.Trait;
        this.m.IsActive    = false;
        this.m.IsStacking  = false;
        this.m.IsHidden    = false;
    }

    function isHidden() { return false; }

    function getName()
    {
        return ::Elemental.L("Lightning Affinity", "Сродство к стихии молнии", "雷电亲和");
    }

    function getDescription()
    {
        return ::Elemental.L(
            "This warrior was born with a special bond to lightning. "
            + "Their body and spirit instinctively resist shock and storm.\n\n"
            + "A rare gift — found only in a chosen few.",
            "Этот боец рождён с особой связью с молнией. "
            + "Его тело и дух инстинктивно сопротивляются электричеству и буре.\n\n"
            + "Редкий дар — встречается лишь у немногих избранных.",
            "这名战士天生与闪电有着特殊的联系。"
            + "他的身体与精神本能地抵御电击与风暴。\n\n"
            + "这是一份罕见的天赋——只有少数被选中的人才拥有。");
    }

    function onUpdate( _properties )
    {
        if (!("Elem_ThunderResist" in _properties))
            _properties.Elem_ThunderResist <- 0;
        _properties.Elem_ThunderResist += 20;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title",       text = "[color=#C9C901]" + this.getName() + "[/color]" },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L(
                  "Reduces [color=#C9C901]Lightning[/color] damage dealt to Hitpoints by [color=" + this.Const.UI.Color.PositiveValue + "]30-45%[/color] (random per hit)",
                "使雷电对生命值造成的伤害降低[color=" + this.Const.UI.Color.PositiveValue + "]30–45%[/color]（每次命中随机计算）") },
            { id = 12, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L(
                  "Increases the [color=#C9C901]Lightning[/color] elemental damage you deal by [color=" + this.Const.UI.Color.PositiveValue + "]+20%[/color] (reaching 100% if you also have the matching elemental Synergy perk)",
                "你造成的[color=#C9C901]雷电[/color]元素伤害提高[color=" + this.Const.UI.Color.PositiveValue + "]20%[/color]（若同时拥有对应元素协同特技，增幅可达到100%）") },
            { id = 11, type = "hint", icon = "ui/tooltips/warning.png",
              text = ::Elemental.L(
                  "Available only to characters born with elemental lightning affinity",
                  "Доступен только носителям элементального сродства к молнии",
                  "仅限天生拥有闪电元素亲和的角色") }
        ];
    }
});
