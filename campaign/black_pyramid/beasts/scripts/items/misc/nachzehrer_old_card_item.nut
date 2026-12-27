this.nachzehrer_old_card_item <- this.inherit("scripts/items/misc/boss_card_item", {
	function create()
	{
		this.boss_card_item.create();
		this.m.ID = "misc.nachzehrer_old_card";
		this.m.Name = "年迈食尸鬼战利品卡牌";
		this.m.Description = "一张描绘着%name%的卡牌。沉甸甸的，不知怎的还鼓鼓囊囊，仿佛卡牌自己也饱餐了一顿。这头食尸鬼吃了太多腐肉，膨胀到了大车那么大——一座长着粗短腿的腐肉小山，一副恶心的咧嘴笑，还有一张能让成年男子消失在里面的巨口。%name%不停地吃啊吃，直到自己的皮再也装不下它。放倒这个庞然大物，你付出的汗水与鲜血一样多。画里的%name%依然拖着那庞大的肚腹朝你挣扎而来，你甚至觉得卡牌在你指间微微鼓胀。一件恶心的战利品。但也是凭本事挣来的战利品。";
		this.m.Icon = "misc/inventory_nachzehrer_2_card.png";
		this.m.EventIcon = "gfx/ui/events/event_303.png";
		this.m.CardImage = "gfx/ui/bp_cards/card_nachzehrer_old.png";
	}
});
