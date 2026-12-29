this.fathers_blade <- this.inherit("scripts/items/weapons/barbarians/rusty_warblade", {
	m = {},
	function create()
	{
        this.m.BBF_SkipBaseBake <- true;
		this.rusty_warblade.create();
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
		this.m.ID = "weapon.fathers_blade";
		this.m.Name = "父亲的长刀";
		this.m.Description = "这是你父亲 " + father + " 的长刀，它没有特定的名字，因为名字是属于男人的，所以他们会因自己的丰功伟绩而被铭记。刀身狭长，刃口被磨得极薄，刀背却厚实。它不适合格挡，只适合在对手举刀之前先切进去。";
		this.m.Categories = "砍刀，双手";
		this.m.SlotType = this.Const.ItemSlot.Mainhand;
		this.m.BlockedSlotType = this.Const.ItemSlot.Offhand;
		this.m.ItemType = this.Const.Items.ItemType.Named | this.Const.Items.ItemType.Weapon | this.Const.Items.ItemType.MeleeWeapon | this.Const.Items.ItemType.TwoHanded;
		this.m.ItemType = this.m.ItemType | this.Const.Items.ItemType.Legendary;
		this.m.IconLarge = "weapons/melee/nem_fathers_blade.png";
		this.m.Icon = "weapons/melee/nem_fathers_blade_70x70.png";
		this.m.IsAgainstShields = true;
		this.m.IsAoE = true;
		this.m.AddGenericSkill = true;
		this.m.ShowQuiver = false;
		this.m.ShowArmamentIcon = true;
	}

	// Some weapon-skin mods wrap the parent class and call this method.
	// Keep the father's custom icons when they do, and after reloads.
	function updateVariant()
	{
		this.m.IconLarge = "weapons/melee/nem_fathers_blade.png";
		this.m.Icon = "weapons/melee/nem_fathers_blade_70x70.png";
	}

	function onDeserialize( _in )
	{
		this.rusty_warblade.onDeserialize(_in);

		if (this.m.Condition > this.m.ConditionMax)
		{
			this.m.Condition = this.m.ConditionMax;
		}
	}

});
