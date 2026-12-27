// ============================================================
// Elemental Reforged — Fire Affinity
//
// Rare innate perk (~0.33% chance: 10% fire branch × 10% affinity roll).
// Grants 20% reduction marker → 30-45% fire damage reduction in combat.
//
// ──── ИЗМЕНЕНО v3.1 ─────────────────────────────────────────
// Type=Perk → Type=Trait|StatusEffect и Order=Perk → Order=Trait.
// Affinity добавляется напрямую через getSkills().add() и НЕ лежит
// ни в одной pg_* ветке, поэтому в Perk Tree окне как «купленный
// перк в слоте» он не отображался. С Type=Trait он теперь виден
// в трейт-панели брата (рядом с фобиями и «Стойким») и в combat
// hover-tooltip как StatusEffect. ID/имя класса/onUpdate-логика
// сохранены — save-compat не задет, hasSkill("perk.elem_fire_affinity")
// в actor_on_damage и weapon_tooltip продолжают работать.
// ────────────────────────────────────────────────────────────

this.perk_elem_fire_affinity <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID          = "perk.elem_fire_affinity";
        this.m.Name        = ::Elemental.L("Fire Affinity", "Сродство к стихии огня", "火焰亲和");
        this.m.Description = ::Elemental.L(
            "This warrior was born with a special bond to fire. "
            + "Their body and spirit instinctively resist heat and flame.\n\n"
            + "A rare gift — found only in a chosen few.",
            "Этот боец рождён с особой связью с огнём. "
            + "Его тело и дух инстинктивно сопротивляются жару и пламени.\n\n"
            + "Редкий дар — встречается лишь у немногих избранных.",
                "这名战士天生与火焰有着特殊的联系。他的身体和精神本能地抵御高温与烈焰。\n\n这是一种罕见的天赋，只有少数被选中的人拥有。");
        this.m.Icon        = "ui/perks/perk_554.png";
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
        return ::Elemental.L("Fire Affinity", "Сродство к стихии огня", "火焰亲和");
    }

    function getDescription()
    {
        return ::Elemental.L(
            "This warrior was born with a special bond to fire. "
            + "Their body and spirit instinctively resist heat and flame.\n\n"
            + "A rare gift — found only in a chosen few.",
            "Этот боец рождён с особой связью с огнём. "
            + "Его тело и дух инстинктивно сопротивляются жару и пламени.\n\n"
            + "Редкий дар — встречается лишь у немногих избранных.",
            "这名战士天生与火焰有着特殊的联系。"
            + "他的身体与精神本能地抵御热量和火焰。\n\n"
            + "这是一份罕见的天赋——只有少数被选中的人才拥有。");
    }

    function onUpdate( _properties )
    {
        if (!("Elem_FireResist" in _properties))
            _properties.Elem_FireResist <- 0;
        _properties.Elem_FireResist += 20;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title",       text = "[color=#D14116]" + this.getName() + "[/color]" },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L(
                  "Reduces [color=#D14116]Fire[/color] damage dealt to Hitpoints by [color=" + this.Const.UI.Color.PositiveValue + "]30-45%[/color] (random per hit)",
                "使火焰对生命值造成的伤害降低[color=" + this.Const.UI.Color.PositiveValue + "]30–45%[/color]（每次命中随机计算）") },
            { id = 12, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L(
                  "Increases the [color=#D14116]Fire[/color] elemental damage you deal by [color=" + this.Const.UI.Color.PositiveValue + "]+20%[/color] (reaching 100% if you also have the matching elemental Synergy perk)",
                "你造成的[color=#D14116]火焰[/color]元素伤害提高[color=" + this.Const.UI.Color.PositiveValue + "]20%[/color]（若同时拥有对应元素协同特技，增幅可达到100%）") },
            { id = 11, type = "hint", icon = "ui/tooltips/warning.png",
              text = ::Elemental.L(
                  "Available only to characters born with elemental fire affinity",
                  "Доступен только носителям элементального сродства к огню",
                  "仅限天生拥有火焰元素亲和的角色") }
        ];
    }
});
