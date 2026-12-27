this.named_vampire_prince_crown <- this.inherit("scripts/items/helmets/named/named_helmet", {
	m = {},
	function create()
	{
		this.named_helmet.create();
		this.m.ID = "armor.head.named_vampire_prince_crown";
		this.m.Description = "这顶古老的王冠，光是看上一眼就足以让人发疯。它美得惊人。你想把它塞进背包里。或者……戴到自己头上。";
		this.m.NameList = [
			"吸血鬼王冠",
			"恶魔王冠",
			"掠食者王冠"
		];
		this.m.UseRandomName = false;
		this.m.ShowOnCharacter = true;
		this.m.HideHair = true;
		this.m.HideBeard = false;
		
		local variants = [
			1209,
			1210
		];
		this.m.Variant = variants[this.Math.rand(0, variants.len() - 1)];
		this.updateVariant();
	
		this.m.ImpactSound = this.Const.Sound.ArmorChainmailImpact;
		this.m.InventorySound = this.Const.Sound.ArmorChainmailImpact;
		this.m.Value = 5000;
		this.m.Condition = 140;
		this.m.ConditionMax = 140;
		this.m.StaminaModifier = -6;
		this.randomizeValues();
	}	
});

