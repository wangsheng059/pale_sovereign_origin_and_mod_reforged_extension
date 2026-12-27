this.cultist_flesh_defiler <- this.inherit("scripts/items/helmets/cultist_flesh", {
	m = {},
	function create()
	{
		this.cultist_flesh.create();
		this.m.ID = "armor.head.cultist_flesh_defiler";
		this.m.Name = "重型邪教徒兜帽";
		this.m.Description = "一顶用许多受害者的皮肤制成的骇人兜帽。";
		this.m.VariantString = "defiler_hood_"
		this.m.MaxVariant <- 6
		this.updateVariant();
		this.m.Value = 700;
		this.m.Condition = 230;
		this.m.ConditionMax = 230;
		this.m.StaminaModifier = -17;
		this.m.Vision = -3;
	}
	function getTooltip()
	{
		local result = this.helmet.getTooltip();
		result.push({
			id = 15,
			type = "text",
			icon = "ui/icons/special.png",
			text = "使与其近战交锋的所有敌人决心降低[color=" + this.Const.UI.Color.NegativeValue + "]-10[/color]"
		});
		result.push({
			id = 10,
			type = "text",
			icon = "ui/icons/bravery.png",
			text = "[color=" + this.Const.UI.Color.NegativeValue + "]-10[/color]决心"
		});
		return result;
	}
	function onUpdateProperties( _properties )
	{
		this.helmet.onUpdateProperties(_properties);
		_properties.Threat += 10;
		_properties.Bravery -= 10;
	}

});

