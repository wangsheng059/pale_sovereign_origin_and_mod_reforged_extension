this.trait_elem_fear_ice <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "trait.elem_fear_ice";
        this.m.Name = ::Elemental.L("Cryophobia", "恐冰症", "恐寒症");
        this.m.Description = ::Elemental.L(
            "This character has a panicked fear of cold. Takes 20% more damage from the Ice element.",
            "该角色极度恐惧寒冷，受到的冰霜元素伤害提高20%。");
        this.m.Icon = "ui/perks/perk_552.png";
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
        return ::Elemental.L("Cryophobia", "恐冰症", "恐寒症");
    }

    function getDescription()
    {
        return ::Elemental.L(
            "This character has a panicked fear of cold. Takes 20% more damage from the Ice element.",
            "该角色极度恐惧寒冷，受到的冰霜元素伤害提高20%。");
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = "[color=#B0D3D4]" + this.getName() + "[/color]" },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png",
              text = ::Elemental.L(
                  "Takes [color=" + this.Const.UI.Color.NegativeValue + "]+20%[/color] damage from the [color=#B0D3D4]Ice[/color] element",
                  "受到[color=#B0D3D4]冰霜[/color]元素伤害提高[color=" + this.Const.UI.Color.NegativeValue + "]20%[/color]") }
        ];
    }

    function isExcluded( _id )
    {
        return _id == "trait.elem_fear_fire" || _id == "trait.elem_fear_ice" || _id == "trait.elem_fear_thunder";
    }
});
