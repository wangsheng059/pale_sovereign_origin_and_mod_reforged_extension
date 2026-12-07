// Enemy-safe Oath of Distinction: +10 Bravery, +3 Fatigue Recovery, +10% Total Damage.
this.pale_co_distinction_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_co_distinction";
        this.m.Name = "超群誓言";
        this.m.Description = "誓在净世圣战中立下头筹战功，每一击皆倾尽全力。";
        this.m.Icon = "ui/traits/trait_icon_82.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/regular_damage.png", text = "决心 +10、每回合疲劳恢复 +3、造成的所有伤害 +10%" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.Bravery += 10;
        _properties.FatigueRecoveryRate += 3;
        _properties.DamageTotalMult *= 1.10;
    }
});
