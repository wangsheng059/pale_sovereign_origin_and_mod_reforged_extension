// T2 Penitent Monk passive: ignores light-wound morale checks (< 25% max HP).
this.pale_crusader_monk_stoic_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_crusader_monk_stoic";
        this.m.Name = "苦修不屈";
        this.m.Description = "常年鞭笞肉身的苦修士早已习惯痛楚，寻常皮肉轻伤根本无法动摇其狂热战意。";
        this.m.Icon = "ui/traits/pale_crusader_penitent.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/bravery.png", text = "承受低于最大生命值 25% 的轻伤时不触发受伤士气检定" }
        ];
    }
});
