this.spider_card_item <- this.inherit("scripts/items/misc/boss_card_item", {
	function create()
	{
		this.boss_card_item.create();
		this.m.ID = "misc.spider_card";
		this.m.Name = "蛛魔战利品卡牌";
                this.m.Description = "一张描绘着%name%的卡牌。你看着它，皮肤一阵发麻。蛛网无处不在——你在头发和装备里摘了好几天。画这幅画的人手艺高超。那对钩状的颚肢弯得恰到好处，每一根尖端都缀着一粒干涸的毒液，刻画得细致入微。张开的嘴里露出的那些细小牙齿，不知为何比毒牙更让人不适。你可不想再和这东西打一场。";
		this.m.Icon = "misc/inventory_spider_card.png";
		this.m.EventIcon = "gfx/ui/events/event_305.png";
		this.m.CardImage = "gfx/ui/bp_cards/card_spider.png";
	}
});