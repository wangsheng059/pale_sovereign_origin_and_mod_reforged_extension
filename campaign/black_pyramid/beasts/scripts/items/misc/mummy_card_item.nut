this.mummy_card_item <- this.inherit("scripts/items/misc/boss_card_item", {
	function create()
	{
		this.boss_card_item.create();
		this.m.ID = "misc.mummy_card";
		this.m.Name = "木乃伊战利品卡牌";
                this.m.Description = "一张描绘着%name%的卡牌。它没有向我们冲锋。它是走过来的——缓慢，而且对自己胸有成竹。%name%逼近时，你感到一股寒意从它身上涌出，就像冬日清晨一座敞开的坟墓里的那种冷。你把能用的全用上了。斧头。长矛。锤子。裹尸布被一条条扯下，底下露出了白骨。它却依然在前进。等你终于砸碎它的头骨，%name%坍塌成一堆尘土，你站在原地，看着绷带缓缓飘落到地上。现在看着这张卡牌，你敢发誓，画中裹尸布下依然有黑色的尘土簌簌漏出。它空洞的眼窝什么也没透露。你不喜欢这张卡牌。但战利品终究是战利品。该死的战利品。";
		this.m.Icon = "misc/inventory_mummy_card.png";
		this.m.EventIcon = "gfx/ui/events/event_301.png";
		this.m.CardImage = "gfx/ui/bp_cards/card_mummy.png";
	}
});