this.cultist_billhook <- this.inherit("scripts/items/weapons/weapon", {
	m = {},
	function create()
	{
		this.weapon.create();
		this.m.ID = "weapon.cultist_billhook";
		this.m.Name = "邪教徒钩镰";
		this.m.Description = "一把沉重而残暴的武器，带有可在一定距离外攻击的刀刃。";
		this.m.Categories = "长柄武器，双手持";
		this.m.IconLarge = "weapons/melee/bill_01.png";
		this.m.Icon = "weapons/melee/bill_01_70x70.png";
		this.m.SlotType = this.Const.ItemSlot.Mainhand;
		this.m.BlockedSlotType = this.Const.ItemSlot.Offhand;
		this.m.ItemType = this.Const.Items.ItemType.Weapon | this.Const.Items.ItemType.MeleeWeapon | this.Const.Items.ItemType.TwoHanded | this.Const.Items.ItemType.Cultist;
		this.m.AddGenericSkill = true;
		this.m.ShowQuiver = false;
		this.m.ShowArmamentIcon = true;
		this.m.ArmamentIcon = "icon_bill_01";
		this.m.Value = 1400;
		this.m.ShieldDamage = 0;
		this.m.Condition = 72.0;
		this.m.ConditionMax = 72.0;
		this.m.StaminaModifier = -20;
		this.m.RangeMin = 1;
		this.m.RangeMax = 2;
		this.m.RangeIdeal = 2;
		this.m.RegularDamage = 65;
		this.m.RegularDamageMax = 95;
		this.m.ArmorDamageMult = 1.4;
		this.m.DirectDamageMult = 0.3;
		this.m.ChanceToHitHead = 10;
		this.m.FatigueOnSkillUse = 3;
		
		// Reforged compat: declare weapon type and reach explicitly so
		// Reforged's getDefaultReach() doesn't fall back to a generic 2H
		// value. Vanilla billhook gets Reach=6 in Reforged; we match that.
		if ("WeaponType" in ::Const.Items)
		{
			this.setWeaponType(::Const.Items.WeaponType.Polearm);
		}
		if ("Reach" in this.m)
		{
			this.m.Reach = 6;
		}

		this.setArmament()
	}
	function setArmament()
	{
		local prefix;
		local suffix = this.m.Variant
		local full;
		prefix = "cult_weapon_"
		if (suffix == 0 ){
			suffix = this.Math.rand(1, 3)
			this.m.Variant = suffix
		}
		if (suffix < 10) suffix = "0"+ suffix
		full = prefix+suffix

		this.m.ArmamentIcon = full
		this.m.Icon = "weapons/melee/" +full+"_icon.png"
		this.m.IconLarge ="weapons/melee/" + full+"_large_icon.png"
	}

	function onEquip()
	{
		this.weapon.onEquip();
		local strike = this.new("scripts/skills/actives/strike_skill");
		strike.m.Icon = "skills/active_93.png";
		strike.m.IconDisabled = "skills/active_93_sw.png";
		strike.m.Overlay = "active_93";
		this.addSkill(strike);
		this.addSkill(this.new("scripts/skills/actives/hook"));
	}

});

