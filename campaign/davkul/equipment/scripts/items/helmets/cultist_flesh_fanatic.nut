this.cultist_flesh_fanatic <- this.inherit("scripts/items/helmets/cultist_flesh", {
	m = {},
	function create()
	{
		this.cultist_flesh.create();
		this.m.ID = "armor.head.cultist_flesh_fanatic";
		this.m.Name = "邪教徒血肉兜帽";
		this.m.Description = "一顶用人皮制成的兜帽。";
		this.m.VariantString = "fanatic_hood_"
		this.m.MaxVariant <- 22
		this.updateVariant();
		this.m.Value = 50;
		this.m.Condition = 70;
		this.m.ConditionMax = 70;
		this.m.StaminaModifier = -6;
		this.m.Vision = -3;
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
		result.push({
			id = 10,
			type = "text",
			icon = "ui/icons/bravery.png",
			text = "[color=" + this.Const.UI.Color.NegativeValue + "]-5[/color]决心"
		});
		return result;
	}
	function onUpdateProperties( _properties )
	{
		this.helmet.onUpdateProperties(_properties);
		_properties.Threat += 5;
		_properties.Bravery -= 5;
	}
	function updateVariant()
	{
		// BUGFIX: see cultist_flesh.nut — m.Variant must remain integer.
		// Also fixed the secondary cosmetic bug where the icon path was
		// computed via a *second* getVariant() call that re-rolled a new
		// random number, meaning the icon could mismatch the sprite.
		local variant = this.Math.rand(1, this.m.MaxVariant);
		this.m.Variant = variant;
		local padded = variant < 10 ? ("0" + variant) : ("" + variant);
		this.m.Sprite = this.m.VariantString + padded;
		this.m.SpriteDamaged = this.m.Sprite + "_damaged"
		this.m.SpriteCorpse = this.m.Sprite + "_dead"
		this.m.IconLarge = "";
		this.m.Icon = "helmets/fanatic_hood_" + padded + "_icon.png";
	}
});

