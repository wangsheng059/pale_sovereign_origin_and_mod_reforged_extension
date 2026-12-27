this.frog_mouth_helmet <- this.inherit("scripts/items/helmets/named/named_helmet", {
	m = {},
	function create()
	{
		this.named_helmet.create();
		this.m.ID = "armor.head.frog_mouth";
		this.m.Description = "为最大限度提供防护而设计的蛙嘴盔。";
		this.m.NameList = [
			"纹章头盔",
			"骑士头盔",
			"守护者",
			"护头盔",
			"保护者"
		];
		this.m.ShowOnCharacter = true;
		this.m.HideHair = true;
		this.m.HideBeard = true;
		
		local variants = [
			1206,
            1207
		];

		this.m.Variant = variants[this.Math.rand(0, variants.len() - 1)];
		this.updateVariant();
		this.m.ImpactSound = this.Const.Sound.ArmorChainmailImpact;
		this.m.InventorySound = this.Const.Sound.ArmorChainmailImpact;
		this.m.Value = 8000;
		this.m.Condition = 285;
		this.m.ConditionMax = 285;
		this.m.StaminaModifier = -19;
		this.m.Vision = -3;
		this.randomizeValues();
	}
	
	function setPlainVariant()
	{
		this.setVariant(1206);
	}

});
