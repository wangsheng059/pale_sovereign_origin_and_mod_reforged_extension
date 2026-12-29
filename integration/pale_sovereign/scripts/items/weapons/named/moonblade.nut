this.moonblade <- this.inherit("scripts/items/weapons/named/named_weapon", {
	m = {},
	function create()
	{
		this.named_weapon.create();
		this.m.Variant = 1;
		this.updateVariant();
		this.m.ID = "weapon.moonblade";
		this.m.Name= "野人肢解者的 残酷月光";
		this.m.Description = "这件武器的品质非凡，能像切开熟透的甜瓜一样轻易地劈开血肉与骨头。苍白的锋刃仿佛在渴求新的血迹来染红自己般，永远不会满足。当它在夜色中挥舞时，犹如黑暗里划过的一抹月光。";
		this.m.Categories = "单手剑";
		this.m.SlotType = this.Const.ItemSlot.Mainhand;
		this.m.ItemType = this.Const.Items.ItemType.Named | this.Const.Items.ItemType.Weapon | this.Const.Items.ItemType.MeleeWeapon | this.Const.Items.ItemType.OneHanded;
		this.m.IsDoubleGrippable = true;
		this.m.AddGenericSkill = true;
		this.m.ShowQuiver = false;
		this.m.ShowArmamentIcon = true;
		this.m.Value = 8000;
		this.m.Condition = 72.0;
		this.m.ConditionMax = 72.0;
		this.m.StaminaModifier = -8;
		this.m.RegularDamage = 59;
		this.m.RegularDamageMax = 65;
		this.m.ArmorDamageMult = 0.75;
		this.m.DirectDamageMult = 0.36;
		this.m.FatigueOnSkillUse = -3;
	}

	function updateVariant()
	{
		this.m.IconLarge = "weapons/melee/moonblade.png";
		this.m.Icon = "weapons/melee/moonblade_70x70.png";
		this.m.ArmamentIcon = "icon_moonblade";
	}

	function onEquip()
	{
		this.named_weapon.onEquip();
		local skill = this.new("scripts/skills/actives/slash");
		skill.m.Icon = "skills/active_172.png";
		skill.m.IconDisabled = "skills/active_172_sw.png";
		skill.m.Overlay = "active_172";
		this.addSkill(skill);
		skill = this.new("scripts/skills/actives/gash_skill");
		this.addSkill(skill);
	}

});
