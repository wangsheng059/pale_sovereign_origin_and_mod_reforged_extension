this.named_vampire_kopesh <- this.inherit("scripts/items/weapons/named/named_weapon", {
	m = {},
	function create()
	{
		this.named_weapon.create();
		this.m.ID = "weapon.named_vampire_kopesh";		
		this.m.NameList = this.Const.Strings.CleaverNames;
		this.m.PrefixList = this.Const.Strings.OldWeaponPrefix;
		this.m.UseRandomName = false;
	
		local variantsCount = 2;
		this.m.Variant = this.Math.rand(0, variantsCount - 1);
		this.updateVariant();
		
		this.m.Description = "一把优雅的弯刃，装配着雕饰华丽的握柄。这样的武器已失传数百年，据说可追溯到帝国鼎盛时期。";
		this.m.Categories = "砍刀，单手武器";
		this.m.SlotType = this.Const.ItemSlot.Mainhand;
		this.m.ItemType = this.Const.Items.ItemType.Named | this.Const.Items.ItemType.Weapon | this.Const.Items.ItemType.MeleeWeapon | this.Const.Items.ItemType.OneHanded;
		this.m.IsDoubleGrippable = true;
		this.m.AddGenericSkill = true;
		this.m.ShowQuiver = false;
		this.m.ShowArmamentIcon = true;
		this.m.Value = 3400;
		this.m.ShieldDamage = 0;
		this.m.Condition = 42.0;
		this.m.ConditionMax = 42.0;
		this.m.StaminaModifier = -10;
		this.m.RegularDamage = 35;
		this.m.RegularDamageMax = 55;
		this.m.ArmorDamageMult = 1.2;
		this.m.DirectDamageMult = 0.25;
		this.randomizeValues();
	}

	function onEquip()
	{
		this.named_weapon.onEquip();
		this.addSkill(this.new("scripts/skills/actives/cleave"));
		this.addSkill(this.new("scripts/skills/actives/decapitate"));
	}

	function onUpdateProperties( _properties )
	{
		this.weapon.onUpdateProperties(_properties);
	}
	
		function updateVariant()
	{
	    this.m.IconLarge = "weapons/melee/named_vampire_kopesh_01_" + this.m.Variant + ".png";
		this.m.Icon = "weapons/melee/named_vampire_kopesh_01_" + this.m.Variant + "_70x70.png";
		this.m.ArmamentIcon = "icon_named_vampire_kopesh_01_" + this.m.Variant;
	}
	
	
	

});

