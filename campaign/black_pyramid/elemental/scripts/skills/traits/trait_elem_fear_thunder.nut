this.trait_elem_fear_thunder <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "trait.elem_fear_thunder";
        this.m.Name = ::Elemental.L("Keraunophobia", "Кераунофобия", "恐雷症");
        this.m.Description = ::Elemental.L(
            "This character has a panicked fear of lightning. Takes 20% more damage from the Lightning element.",
            "该角色极度恐惧雷电，受到的雷电元素伤害提高20%。");
        this.m.Icon = "ui/perks/perk_550.png";
        this.m.IconMini = "";
        this.m.Type = ::Const.SkillType.Trait | ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Trait;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
    }

    function isHidden()
    {
        return false;
    }

    function getName()
    {
        return ::Elemental.L("Keraunophobia", "Кераунофобия", "恐雷症");
    }

    function getDescription()
    {
        return ::Elemental.L(
            "This character has a panicked fear of lightning. Takes 20% more damage from the Lightning element.",
            "该角色极度恐惧雷电，受到的雷电元素伤害提高20%。");
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = "[color=#C9C901]" + this.getName() + "[/color]" },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L(
                  "Takes [color=" + this.Const.UI.Color.NegativeValue + "]+20%[/color] damage from the [color=#C9C901]Lightning[/color] element",
                  "受到[color=#C9C901]雷电[/color]元素伤害提高[color=" + this.Const.UI.Color.NegativeValue + "]20%[/color]") }
        ];
    }

    function isExcluded( _id )
    {
        return _id == "trait.elem_fear_fire" || _id == "trait.elem_fear_ice" || _id == "trait.elem_fear_thunder";
    }
});
