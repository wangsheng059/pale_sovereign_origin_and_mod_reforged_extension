this.cultist_named_crowbeak <- this.inherit("scripts/items/weapons/named/cultist_named_twohander", {
	m = {},
	function create()
	{
		this.cultist_named_twohander.create();
		this.m.ID = "weapon.cultist_named_crowbeak";
		this.m.Description = "长杆上装着一根沉重尖刺，用来破甲并击碎里面的人。";
		this.m.Categories = "锤，双手持";
		this.m.NameList = ["残酷之喙", "鹰之哀伤", "破甲者"]
		this.m.Name = this.Math.randArray(this.m.NameList)
		this.m.Variants <- [3, 4]
		this.m.Value = 4000;
		this.m.ShieldDamage = 0;
		this.m.Condition = 72.0;
		this.m.ConditionMax = 72.0;
		this.m.StaminaModifier = -20;
		this.m.RegularDamage = 60;
		this.m.RegularDamageMax = 90;
		this.m.ArmorDamageMult = 1.85;
		this.m.DirectDamageMult = 0.5;

		this.m.FatigueOnSkillUse = 5;

		// Reforged compat: explicit weapon type + reach (matches base
		// cultist_crowbeak -- hammer reach 3).
		if ("WeaponType" in ::Const.Items)
		{
			this.setWeaponType(::Const.Items.WeaponType.Hammer);
		}
		if ("Reach" in this.m)
		{
			this.m.Reach = 3;
		}

		this.setArmament()
		this.randomizeValues()
	}
	function onEquip()
	{
		this.weapon.onEquip();
		local skill = this.new("scripts/skills/actives/batter_skill");
		this.addSkill(skill);
		local skill = this.new("scripts/skills/actives/demolish_armor_skill");
		this.addSkill(skill);
	}
});

