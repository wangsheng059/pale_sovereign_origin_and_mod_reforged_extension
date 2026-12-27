// Меч Гатса наследует ВАНИЛЬНЫЙ greatsword (а не rf_greatsword).
// ВАЖНО про совместимость сейвов: менять родительский класс уже существующего в сейве
// предмета НЕЛЬЗЯ — это меняет набор/порядок навыков и структуру сериализации, и при
// загрузке старого сейва счётчик десериализации сбивается ("ID mismatch while
// deserializing script data"). Поэтому базу оставляем ванильной, как в сейве.
this.guts_sword <- this.inherit("scripts/items/weapons/greatsword", {
	m = {},
	function create()
	{
		this.greatsword.create();
		this.m.Variant = this.Math.rand(1, 2);
		this.m.ID = "weapon.guts_sword";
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

	// Skills as on greatsword (overhead_strike, split, swing, split_shield) — inherited from greatsword
	function onEquip()
	{
		this.greatsword.onEquip();
	}

	// Пере-навешиваем скин Гатса на загрузке.
	// Иконка задаётся в create(), но базовый двуручник на десериализации пересобирает
	// свою иконку из m.Variant и затирал наш скин (статы оставались Гатса, менялась
	// только картинка — в инвентаре и в руках). После базовой десериализации заново
	// ставим иконки Гатса из m.Variant (гарантированно 1..2, обе gatssword_0X есть).
	// Байты потока это НЕ меняет (только пере-присваиваем иконки), сейвы совместимы.
	function onDeserialize( _in )
	{
		this.greatsword.onDeserialize(_in);
		if (this.m.Variant < 1 || this.m.Variant > 2) this.m.Variant = this.Math.rand(1, 2);
		this.m.Icon         = "weapons/melee/gatssword_0" + this.m.Variant + "_70x70.png";
		this.m.IconLarge    = "weapons/melee/gatssword_0" + this.m.Variant + ".png";
		this.m.ArmamentIcon = "icon_gatssword_0" + this.m.Variant;
	}
});
