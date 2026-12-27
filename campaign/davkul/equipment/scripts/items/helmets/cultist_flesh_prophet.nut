this.cultist_flesh_prophet <- this.inherit("scripts/items/helmets/cultist_flesh", {
	m = {},
	function create()
	{
		this.cultist_flesh.create();
		this.m.ID = "armor.head.cultist_flesh_prophet";
		this.m.Name = "面罩邪教徒兜帽";
		this.m.Description = "一顶用人皮制成、并用金属面罩加固的骇人兜帽。";
		this.m.VariantString = "prophet_hood_"
		this.m.MaxVariant <- 4
		this.m.Value = 20;
		this.m.Condition = 120;
		this.m.ConditionMax = 120;
		this.m.StaminaModifier = -10;
		this.m.Vision = -3;
	}
	function setVariant(_var)
	{
		// BUGFIX: see cultist_flesh.nut — m.Variant must remain integer.
		// _var is passed in as an integer by the caller.
		this.m.Variant = _var;
		local padded = _var < 10 ? ("0" + _var) : ("" + _var);
		this.m.Sprite = this.m.VariantString + padded;
		this.m.SpriteDamaged = this.m.Sprite + "_damaged"
		this.m.SpriteCorpse = this.m.Sprite + "_dead"
		this.m.IconLarge = "";
		this.m.Icon = "helmets/" + this.m.VariantString + padded + "_icon.png";
	}
	function getTooltip()
	{
		local result = this.helmet.getTooltip();
		result.push({
			id = 15,
			type = "text",
			icon = "ui/icons/special.png",
			text = "使与其近战交锋的所有敌人决心降低[color=" + this.Const.UI.Color.NegativeValue + "]-5[/color]"
		});
		return result;
	}
	function onUpdateProperties( _properties )
	{
		this.helmet.onUpdateProperties(_properties);
		_properties.Threat += 5;
	}

});

