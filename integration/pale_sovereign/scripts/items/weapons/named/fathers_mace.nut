this.fathers_mace <- this.inherit("scripts/items/weapons/barbarians/two_handed_spiked_mace", {
	m = {},
	function create()
	{
        this.m.BBF_SkipBaseBake <- true;
		this.two_handed_spiked_mace.create();
		local father = "无名";
		try
		{
			local f = ::World.Statistics.getFlags().get("BarbarianRaiderFathersName");
			if (f != null && typeof(f) == "string" && f != "")
			{
				father = f;
			}
		}
		catch (e)
		{
		}
		this.m.ID = "weapon.fathers_mace";
		this.m.Name = "父亲的钉头锤";
		this.m.Description = "这是你父亲 " + father + " 的钉头锤，它没有特定的名字，因为名字是属于男人的，所以他们会因自己的丰功伟绩而被铭记。棒身缀满铁刺，握把上缠着被血浸黑的旧皮条。这东西不讲究巧劲，只讲究谁先倒下。";
		this.m.Categories = "棍棒，双手";
		this.m.SlotType = this.Const.ItemSlot.Mainhand;
		this.m.BlockedSlotType = this.Const.ItemSlot.Offhand;
		this.m.ItemType = this.Const.Items.ItemType.Named | this.Const.Items.ItemType.Weapon | this.Const.Items.ItemType.MeleeWeapon | this.Const.Items.ItemType.TwoHanded;
		this.m.ItemType = this.m.ItemType | this.Const.Items.ItemType.Legendary;
		this.m.IconLarge = "weapons/melee/nem_fathers_mace.png";
		this.m.Icon = "weapons/melee/nem_fathers_mace_70x70.png";
		this.m.IsAgainstShields = true;
		this.m.AddGenericSkill = true;
		this.m.ShowQuiver = false;
		this.m.ShowArmamentIcon = true;
	}

	// Some weapon-skin mods wrap the parent class and call this method.
	// Keep the father's custom icons when they do, and after reloads.
	function updateVariant()
	{
		this.m.IconLarge = "weapons/melee/nem_fathers_mace.png";
		this.m.Icon = "weapons/melee/nem_fathers_mace_70x70.png";
	}

});
