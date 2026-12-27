this.cultist_named_billhook <- this.inherit("scripts/items/weapons/named/cultist_named_twohander", {
	m = {},
	function create()
	{
		this.cultist_named_twohander.create();
		this.m.ID = "weapon.cultist_named_billhook";
		this.m.Description = "一把沉重而残暴的武器，带有可在一定距离外攻击的刀刃。";
		this.m.Categories = "长柄武器，双手持";
		this.m.NameList = ["达库尔之怒"]
		this.m.Name = this.Math.randArray(this.m.NameList)
		this.m.Variants <- [1, 2]
		this.m.Value = 4000;
		this.m.ShieldDamage = 0;
		this.m.Condition = 72.0;
		this.m.ConditionMax = 72.0;
		this.m.StaminaModifier = -20;
		this.m.RegularDamage = 65;
		this.m.RegularDamageMax = 95;
		this.m.ArmorDamageMult = 1.4;
		this.m.DirectDamageMult = 0.3;
		this.m.ChanceToHitHead = 10;
		this.m.FatigueOnSkillUse = 3;

		// Reforged compat: explicit weapon type + reach (matches base
		// cultist_billhook). Reforged's named_weapon hook adds Reach to the
		// randomization pool, so a value must be set here as the baseline.
		if ("WeaponType" in ::Const.Items)
		{
			this.setWeaponType(::Const.Items.WeaponType.Polearm);
		}
		if ("Reach" in this.m)
		{
			this.m.Reach = 6;
		}

		this.setArmament()
		this.randomizeValues()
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

