this.fathers_hammer <- this.inherit("scripts/items/weapons/barbarians/skull_hammer", {
	m = {},
	function create()
	{
        this.m.BBF_SkipBaseBake <- true;
		this.skull_hammer.create();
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
		this.m.ID = "weapon.fathers_hammer";
		this.m.Name = "父亲的战锤";
		this.m.Description = "这是你父亲 " + father + " 的战锤，它没有特定的名字，因为名字是属于男人的，所以他们会因自己的丰功伟绩而被铭记。蛮族铁匠把整块陨铁沉在柄头，锤面刻着旧神的眼睛。挥起来慢，可一旦落下，甲片与骨头会一起碎开。";
		this.m.Categories = "锤，双手";
		this.m.SlotType = this.Const.ItemSlot.Mainhand;
		this.m.BlockedSlotType = this.Const.ItemSlot.Offhand;
		this.m.ItemType = this.Const.Items.ItemType.Named | this.Const.Items.ItemType.Weapon | this.Const.Items.ItemType.MeleeWeapon | this.Const.Items.ItemType.TwoHanded;
		this.m.ItemType = this.m.ItemType | this.Const.Items.ItemType.Legendary;
		this.m.IconLarge = "weapons/melee/nem_fathers_hammer.png";
		this.m.Icon = "weapons/melee/nem_fathers_hammer_70x70.png";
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
		this.m.IconLarge = "weapons/melee/nem_fathers_hammer.png";
		this.m.Icon = "weapons/melee/nem_fathers_hammer_70x70.png";
	}

});
