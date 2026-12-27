this.serpent_card_item <- this.inherit("scripts/items/misc/boss_card_item", {
    function create()
    {
        this.boss_card_item.create();
        this.m.ID          = "misc.serpent_card";
        this.m.Name        = "大蛇战利品卡牌";
        this.m.Description = "一张描绘着%name%的卡牌。光滑，微微发暖——几乎像皮肤。你看着它，双手不由自主地想攥成拳头。%name%也盯了回来。你记得它竖起那副像盾牌一样宽的颈兜，然后就那么等着，像石头一样有耐心，等你的人动一下。这段记忆依然让你脖子上的汗毛竖起。当你不直接盯着它时，画里的鳞片似乎在移动。";
        this.m.Icon        = "misc/inventory_serpent_card.png";
        this.m.EventIcon   = "gfx/ui/events/event_304.png";
        this.m.CardImage = "gfx/ui/bp_cards/card_serpent.png";
    }
});
