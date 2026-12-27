this.nachzehrer_card_item <- this.inherit("scripts/items/misc/boss_card_item", {
	function create()
	{
		this.boss_card_item.create();
		this.m.ID = "misc.nachzehrer_card";
		this.m.Name = "食尸鬼战利品卡牌";
                this.m.Description = "一张描绘着%name%的卡牌。黏糊糊的，仿佛卡牌本身也浸透了什么污秽的东西。那张巨大而关节错位的下颚大张着。你不禁想，在撞上你之前，%name%究竟吃过多少人。画里的东西看上去几乎在对你微笑。你记得那股气味——坟墓里的腐烂、黑泥，还有更糟的东西藏在底下。卡牌上的%name%似乎在低语着什么。关于它会回来的什么话。你压下了把它烧掉的冲动。为了得到它，你付出的已经够多了。";
		this.m.Icon = "misc/inventory_nachzehrer_card.png";
		this.m.EventIcon = "gfx/ui/events/event_303.png";
		this.m.CardImage = "gfx/ui/bp_cards/card_nachzehrer.png";
	}
});








