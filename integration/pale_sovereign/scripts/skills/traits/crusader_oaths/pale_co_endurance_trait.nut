// Enemy-safe Oath of Endurance: +4 fatigue recovery, -35% hit fatigue.
this.pale_co_endurance_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_co_endurance";
        this.m.Name = "忍耐誓言";
        this.m.Description = "以苦修般的耐力顶住无休止的尸潮冲击。";
        this.m.Icon = "ui/traits/trait_icon_83.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/fatigue.png", text = "每回合疲劳恢复 +4，受击触发的疲劳累积 -35%" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.FatigueRecoveryRate += 4;
        _properties.FatigueReceivedPerHitMult *= 0.65;
    }
});
