this.light_armet_helmet <- this.inherit("scripts/items/helmets/named/named_helmet", {
	m = {},
	function create()
	{
		this.named_helmet.create();
		this.m.ID = "armor.head.light_armet";
		this.m.Description = "一顶轻便的中世纪士兵头盔，视野良好。";
		this.m.NameList = [
			"步兵头盔",
			"士兵头盔"
		];
		this.m.ShowOnCharacter = true;
		this.m.HideHair = true;
		this.m.HideBeard = true;

		local variants = [
			1200,
            1201
		];

		this.m.Variant = variants[this.Math.rand(0, variants.len() - 1)];
		this.updateVariant();
		
		this.m.ImpactSound = this.Const.Sound.ArmorChainmailImpact;
		this.m.InventorySound = this.Const.Sound.ArmorChainmailImpact;
		this.m.Value = 2000;
		this.m.Condition = 150;
		this.m.ConditionMax = 150;
		this.m.StaminaModifier = -8;
	    this.m.Vision = -1;
		this.randomizeValues();
	}
	
		function setPlainVariant()
	{
		this.setVariant(1200);
	}

});

