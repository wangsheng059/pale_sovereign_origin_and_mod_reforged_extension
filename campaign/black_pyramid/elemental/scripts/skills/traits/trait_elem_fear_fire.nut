this.trait_elem_fear_fire <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "trait.elem_fear_fire";
        this.m.Name = ::Elemental.L("Pyrophobia", "Пирофобия", "恐火症");
        this.m.Description = ::Elemental.L(
            "This character has a panicked fear of fire. Takes 20% more damage from the Fire element.",
            "该角色极度恐惧火焰，受到的火焰元素伤害提高20%。");
        this.m.Icon = "ui/perks/perk_551.png";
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
        return ::Elemental.L("Pyrophobia", "Пирофобия", "恐火症");
    }

    function getDescription()
    {
        return ::Elemental.L(
            "This character has a panicked fear of fire. Takes 20% more damage from the Fire element.",
            "该角色极度恐惧火焰，受到的火焰元素伤害提高20%。");
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = "[color=#D14116]" + this.getName() + "[/color]" },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L(
                  "Takes [color=" + this.Const.UI.Color.NegativeValue + "]+20%[/color] damage from the [color=#D14116]Fire[/color] element",
                  "受到[color=#D14116]火焰[/color]元素伤害提高[color=" + this.Const.UI.Color.NegativeValue + "]20%[/color]") }
        ];
    }

    function isExcluded( _id )
    {
        return _id == "trait.elem_fear_fire" || _id == "trait.elem_fear_ice" || _id == "trait.elem_fear_thunder";
    }
});
