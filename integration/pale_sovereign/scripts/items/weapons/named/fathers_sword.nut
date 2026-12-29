this.fathers_sword <- this.inherit("scripts/items/weapons/named/named_weapon", {
	m = {
		StunChance = 0
	},
	function create()
	{
        this.m.BBF_SkipBaseBake <- true;
		this.named_weapon.create();
		this.m.Variant = 3;
		this.updateVariant();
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
		this.m.ID = "weapon.fathers_sword";
		this.m.Name = "父亲的长剑";
		this.m.Description = "这是你父亲 " + father + " 的长剑，它没有特定的名字，因为名字是属于男人的，所以他们会因自己的丰功伟绩而被铭记。剑身笔直，剑格上还留着父亲刻下的一道浅痕，握上去的时候，木柄已经被磨得温润。";
		this.m.Categories = "剑，双手";
		this.m.SlotType = this.Const.ItemSlot.Mainhand;
		this.m.BlockedSlotType = this.Const.ItemSlot.Offhand;
		this.m.ItemType = this.Const.Items.ItemType.Named | this.Const.Items.ItemType.Weapon | this.Const.Items.ItemType.MeleeWeapon | this.Const.Items.ItemType.TwoHanded;
		this.m.ItemType = this.m.ItemType | this.Const.Items.ItemType.Legendary;
		this.m.IsAgainstShields = true;
		this.m.IsAoE = true;
		this.m.AddGenericSkill = true;
		this.m.ShowQuiver = false;
		this.m.ShowArmamentIcon = true;
		this.m.IconLarge = "weapons/melee/nem_fathers_sword.png";
		this.m.Icon = "weapons/melee/nem_fathers_sword_70x70.png";
		this.m.ArmamentIcon = "icon_fathers_sword";
		this.m.Value = 500;
		this.m.ShieldDamage = 16;
		this.m.Condition = 72.0;
		this.m.ConditionMax = 72.0;
		this.m.StaminaModifier = -12;
		this.m.RegularDamage = 65;
		this.m.RegularDamageMax = 85;
		this.m.ArmorDamageMult = 1.0;
		this.m.DirectDamageMult = 0.25;
		this.m.DirectDamageAdd = 0.0;
		this.m.ChanceToHitHead = 5;
	}

	function updateVariant()
	{
		this.m.IconLarge = "weapons/melee/nem_fathers_sword.png";
		this.m.Icon = "weapons/melee/nem_fathers_sword_70x70.png";
		this.m.ArmamentIcon = "icon_fathers_sword";
	}

	function onEquip()
	{
		this.named_weapon.onEquip();
		local skillToAdd = this.new("scripts/skills/actives/overhead_strike");
		skillToAdd.setStunChance(this.m.StunChance);
		this.addSkill(skillToAdd);
		this.addSkill(this.new("scripts/skills/actives/split"));
		this.addSkill(this.new("scripts/skills/actives/swing"));
		local skillToAdd = this.new("scripts/skills/actives/split_shield");
		skillToAdd.setFatigueCost(skillToAdd.getFatigueCostRaw() + 5);
		this.addSkill(skillToAdd);
		this.m.Name = "父亲的长剑";
	}

});
