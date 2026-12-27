this.cultist_flesh_acolyte <- this.inherit("scripts/items/helmets/cultist_flesh", {
	m = {},
	function create()
	{
		this.cultist_flesh.create();
		this.m.ID = "armor.head.cultist_flesh_acolyte";
		this.m.Name = "邪教徒血肉便帽";
		this.m.Description = "一顶用人皮制成的轻便帽子。";
		this.m.VariantString = "acolyte_hood_"
		this.m.MaxVariant <- 7
		this.updateVariant();
		this.m.Value = 50;
		this.m.Condition = 55;
		this.m.ConditionMax = 55;
		this.m.StaminaModifier = -4;
		this.m.Vision = -2;
	}
	function getTooltip()
	{
		local result = this.helmet.getTooltip();
		result.push({
			id = 15,
			type = "text",
			icon = "ui/icons/special.png",
			text = "使与其近战交锋的所有敌人决心降低[color=" + this.Const.UI.Color.NegativeValue + "]-3[/color]"
		});
		result.push({
			id = 10,
			type = "text",
			icon = "ui/icons/bravery.png",
			text = "[color=" + this.Const.UI.Color.NegativeValue + "]-3[/color]决心"
		});
		return result;
	}
	function onUpdateProperties( _properties )
	{
		this.helmet.onUpdateProperties(_properties);
		_properties.Threat += 3;
		_properties.Bravery -= 3;
	}

});

