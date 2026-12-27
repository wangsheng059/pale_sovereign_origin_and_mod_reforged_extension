this.lindwurm_card_item <- this.inherit("scripts/items/misc/boss_card_item", {
	function create()
	{
		this.boss_card_item.create();
		this.m.ID = "misc.lindwurm_card";
		this.m.Name = "林德蠕龙战利品卡牌";
                this.m.Description = "一张描绘着%name%的卡牌。摸上去冰凉，略带黏滑。这东西的眼睛很聪明——几乎像是通晓人事。你还记得大地在它扑来时的震颤。对那种体型的怪物来说，它太快了。实在太快了。你的骨头里还残留着那些尾击的分量，任何一下都足以要一个人的命。你的战团竟然从%name%手下活着走了出来，这件事你至今还没有完全想明白。";
		this.m.Icon = "misc/inventory_lindwurm_card.png";
		this.m.EventIcon = "gfx/ui/events/event_300.png";
		this.m.CardImage = "gfx/ui/bp_cards/card_lindwurm.png";
	}
});





