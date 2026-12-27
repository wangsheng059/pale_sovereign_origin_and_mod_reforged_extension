// Меч Гатса на базе Reforged-двуручника (rf_greatsword) — НОВЫЙ класс и новый ID
// (weapon.rf_guts_sword). Старый weapon.guts_sword (на ванильном greatsword) оставлен
// отдельно ради совместимости старых сейвов; новым мобам выдаётся этот, rf-версия.
// Мечи не продаются в кузницах, так что «старый» просто перестаёт спавниться.
this.rf_guts_sword <- this.inherit("scripts/items/weapons/rf_greatsword", {
	m = {},
	function create()
	{
		this.rf_greatsword.create();
		this.m.Variant = this.Math.rand(1, 2);
		this.m.ID = "weapon.rf_guts_sword";
		this.m.Name = "格斯之剑";
		this.m.Description = "普通人根本无法挥动它。除了名叫格斯的人，没人配得上这把巨剑。";
		this.m.Icon = "weapons/melee/gatssword_0" + this.m.Variant + "_70x70.png";
		this.m.IconLarge = "weapons/melee/gatssword_0" + this.m.Variant + ".png";
		this.m.Categories = "剑类，双手";
		this.m.SlotType = this.Const.ItemSlot.Mainhand;
		this.m.BlockedSlotType = this.Const.ItemSlot.Offhand;
		// Regular (non-named) weapon: Weapon|MeleeWeapon|TwoHanded only.
		this.m.ItemType = this.Const.Items.ItemType.Weapon | this.Const.Items.ItemType.MeleeWeapon | this.Const.Items.ItemType.TwoHanded;
		this.m.IsAgainstShields = true;
		this.m.IsAoE = true;
		this.m.AddGenericSkill = true;
		this.m.ShowQuiver = false;
		this.m.ShowArmamentIcon = true;
		this.m.ArmamentIcon = "icon_gatssword_0" + this.m.Variant;
		this.m.Value = 5400;
		this.m.ShieldDamage = 42;
		this.m.Condition = 140.0;
		this.m.ConditionMax = 140.0;
		this.m.StaminaModifier = -35;
		this.m.RegularDamage = 120;
		this.m.RegularDamageMax = 150;
		this.m.ArmorDamageMult = 1.1;
		this.m.DirectDamageMult = 0.25;
		this.m.ChanceToHitHead = 5;
		this.m.FatigueOnSkillUse = 5;
	}

	// Skills from rf_greatsword (overhead_strike -1 AP/-3 Fat + stun, split -5 Fat,
	// swing -5 Fat, split_shield +1 AP/+5 Fat).
	function onEquip()
	{
		this.rf_greatsword.onEquip();
	}

	// Пере-навешиваем скин Гатса на загрузке: базовый двуручник на десериализации
	// пересобирает свою иконку из m.Variant и затёр бы наш скин. Байты потока не
	// меняем (только пере-присваиваем иконки), сейвы совместимы.
	function onDeserialize( _in )
	{
		this.rf_greatsword.onDeserialize(_in);
		if (this.m.Variant < 1 || this.m.Variant > 2) this.m.Variant = this.Math.rand(1, 2);
		this.m.Icon         = "weapons/melee/gatssword_0" + this.m.Variant + "_70x70.png";
		this.m.IconLarge    = "weapons/melee/gatssword_0" + this.m.Variant + ".png";
		this.m.ArmamentIcon = "icon_gatssword_0" + this.m.Variant;
	}
});
