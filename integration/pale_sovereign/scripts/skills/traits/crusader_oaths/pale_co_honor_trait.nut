// Enemy-safe Oath of Honor (enters battle Confident without calling player-only getMoodState()).
this.pale_co_honor_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_co_honor";
        this.m.Name = "荣誉誓言";
        this.m.Description = "恪守骑士堂堂正正的正面决战之道，开战即怀必胜信念。";
        this.m.Icon = "ui/traits/trait_icon_77.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/morale.png", text = "战斗开始时直接处于【自信】士气状态" }
        ];
    }

    function onCombatStarted()
    {
        local actor = this.getContainer().getActor();
        if (actor != null && !::MSU.isNull(actor) && actor.getMoraleState() != ::Const.MoraleState.Ignore)
        {
            actor.setMoraleState(::Const.MoraleState.Confident);
        }
    }
});
