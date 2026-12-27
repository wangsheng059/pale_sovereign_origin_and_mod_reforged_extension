this.cultist_flesh_defiler_named <- this.inherit("scripts/items/helmets/named/cultist_flesh_named", {
	m = {},
	function create()
	{
		this.cultist_flesh_named.create();
		this.m.ID = "armor.head.cultist_flesh_defiler_named";
		this.m.Name = "重型邪教徒兜帽";
		this.m.Description = "一顶用许多受害者的皮肤制成的骇人兜帽。";
		this.m.VariantString = "named_defiler_hood_"
		this.m.NameList = [
			"亵渎者之面", "苦难之纱", "哀嚎之拥", "不洁之容", "破碎者之肉", "天罚之纱", "半影斗篷", "法师之冠", "叛徒兜帽"
		];
		this.m.MaxVariant <- 2
		this.updateVariant();
		this.m.Value = 6000;
		this.m.Condition = 270;
		this.m.ConditionMax = 270;
		this.m.StaminaModifier = -18;
		this.m.Vision = -3;
		this.randomizeValues();
	}

});

