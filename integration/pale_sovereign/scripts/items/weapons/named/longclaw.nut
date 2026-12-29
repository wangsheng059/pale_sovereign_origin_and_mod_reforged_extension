this.longclaw <- this.inherit("scripts/items/weapons/named/named_weapon", {
	m = {},
	function create()
	{
		this.named_weapon.create();
		this.m.Variant = 1;
		this.updateVariant();
		this.m.ID = "weapon.longclaw";
		this.m.Name = "长爪";
		this.m.Description = "一把由深色金属制成的重剑或一手半剑，以狼头为剑柄。它比任何普通剑都更锋利耐用，可以轻松斩断盔甲。";
		this.m.Categories = "单手剑";
		this.m.SlotType = this.Const.ItemSlot.Mainhand;
		this.m.ItemType = this.Const.Items.ItemType.Named | this.Const.Items.ItemType.Weapon | this.Const.Items.ItemType.MeleeWeapon | this.Const.Items.ItemType.OneHanded;
		this.m.IsDoubleGrippable = true;
		this.m.AddGenericSkill = true;
		this.m.ShowQuiver = false;
		this.m.ShowArmamentIcon = true;
		this.m.Condition = 100;
		this.m.ConditionMax = 100;
		this.m.StaminaModifier = -8;
		this.m.Value = 6200;
		this.m.RegularDamage = 45;
		this.m.RegularDamageMax = 50;
		this.m.ArmorDamageMult = 1;
		this.m.DirectDamageMult = 0.36;
		this.m.FatigueOnSkillUse = -1;
	}

	function updateVariant()
	{
		this.m.IconLarge = "weapons/melee/longclaw.png";
		this.m.Icon = "weapons/melee/longclaw_70x70.png";
		this.m.ArmamentIcon = "icon_longclaw";
	}

	function onEquip()
	{
		this.named_weapon.onEquip();
		this.addSkill(this.new("scripts/skills/actives/slash"));
		this.addSkill(this.new("scripts/skills/actives/riposte"));
	}

});
