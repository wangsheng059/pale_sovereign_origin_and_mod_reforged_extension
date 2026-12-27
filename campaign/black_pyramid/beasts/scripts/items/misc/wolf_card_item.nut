this.wolf_card_item <- this.inherit("scripts/items/misc/boss_card_item", {
	function create()
	{
		this.boss_card_item.create();
		this.m.ID = "misc.wolf_card";
		this.m.Name = "恐狼战利品卡牌";
                this.m.Description = "一张描绘着%name%的卡牌。它对着你龇出牙齿，黄色的眼睛里闪烁的东西与饥饿毫无关系。狼群行动如同一体——没有嚎叫，没有虚张声势，只有配合默契、毫不留情的攻击。它们战斗得很出色。你只是走运罢了。你心里清楚。你想把这张卡牌撕成两半。但你却把它留了下来。%name%和它的狼群已经消失了。这本身就值得留念。";
		this.m.Icon = "misc/inventory_wolf_card.png";
		this.m.EventIcon = "gfx/ui/events/event_306.png";
		this.m.CardImage = "gfx/ui/bp_cards/card_wolf.png";
	}
});