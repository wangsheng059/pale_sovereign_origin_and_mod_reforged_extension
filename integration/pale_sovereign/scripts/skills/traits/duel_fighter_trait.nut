this.duel_fighter_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {
		Bonus = 0,
		DefenseBonus = 0,
		ResolveBonus = 0
	},
	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.duel_fighter";
		this.m.Name = "决斗战士";
		this.m.Icon = "ui/traits/trait_duel_fighter.png";
		this.m.Description = "这名角色具备单打独斗的丰富经验，每在决斗坑赢下一场，都会让他的身体与意志更为强韧。";
	}

	function updateStatistics(_championLevel)
	{
		local flags = this.getContainer().getActor().getFlags();
		flags.increment("Nem_DuelFights");
		if(_championLevel ==1)
		{
			flags.increment("Nem_DuelThralls");
		}
		if(_championLevel ==2)
		{
			flags.increment("Nem_DuelReavers");
		}
		if(_championLevel ==3)
		{
			flags.increment("Nem_DuelChosen");
		}
		if(_championLevel ==4)
		{
			flags.increment("Nem_DuelChampion");
		}
		this.updateBonus();
	}

	function getTooltip()
	{
		local flags = this.getContainer().getActor().getFlags();
		local fights = flags.getAsInt("Nem_DuelFights");

		local tooltip = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			},
			{
				id = 3,
				type = "hint",
				icon = "ui/icons/damage_dealt.png",
				text = "已赢下 [color=" + this.Const.UI.Color.PositiveValue + "]" + fights + "[/color] 场决斗"
			}
		]

		if(flags.getAsInt("Nem_DuelThralls") > 0)
		{
			tooltip.push({
				id = 10,
				type = "text",
				icon = "ui/icons/damage_dealt.png",
				text = "击败过一名战奴"
			})
		}
		if(flags.getAsInt("Nem_DuelReavers") > 0)
		{
			tooltip.push({
				id = 10,
				type = "text",
				icon = "ui/icons/damage_dealt.png",
				text = "击败过一名掠夺者"
			})
		}
		if(flags.getAsInt("Nem_DuelChosen") > 0)
		{
			tooltip.push({
				id = 10,
				type = "text",
				icon = "ui/icons/damage_dealt.png",
				text = "击败过一名神选者"
			})
		}
		if(flags.getAsInt("Nem_DuelChampion") > 0)
		{
			tooltip.push({
				id = 10,
				type = "text",
				icon = "ui/icons/damage_dealt.png",
				text = "击败过一名冠军"
			})
		}
		if (this.m.Bonus > 0)
		{
			tooltip.push({
				id = 11,
				type = "text",
				icon = "ui/icons/health.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+" + this.m.Bonus + "[/color] 生命值（每赢 1 场 +1，上限 +10）"
			})
		}
		if (this.m.DefenseBonus > 0)
		{
			tooltip.push({
				id = 12,
				type = "text",
				icon = "ui/icons/melee_defense.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+" + this.m.DefenseBonus + "[/color] 近战防御（每赢 3 场 +1，上限 +3）"
			})
		}
		if (this.m.ResolveBonus > 0)
		{
			tooltip.push({
				id = 13,
				type = "text",
				icon = "ui/icons/bravery.png",
				text = "[color=" + this.Const.UI.Color.PositiveValue + "]+" + this.m.ResolveBonus + "[/color] 决心（每赢 5 场 +5，上限 +10）"
			})
		}
		return tooltip;
	}

	function onUpdate( _properties )
	{
		this.updateBonus();
		_properties.Hitpoints += this.m.Bonus;
		_properties.MeleeDefense += this.m.DefenseBonus;
		_properties.Bravery += this.m.ResolveBonus;
	}

	function updateBonus()
	{
		local flags = this.getContainer().getActor().getFlags();
		local fights = flags.getAsInt("Nem_DuelFights");

		this.m.Bonus = this.Math.min(10, fights);
		this.m.DefenseBonus = this.Math.min(3, fights / 3);
		this.m.ResolveBonus = this.Math.min(10, (fights / 5) * 5);
	}

});
