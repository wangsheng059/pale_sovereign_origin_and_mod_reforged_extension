this.cultist_cooking_pot <- this.inherit("scripts/entity/tactical/entity", {
	m = {},
	function getName()
	{
		return "炖锅";
	}

	function getDescription()
	{
		return "一口炖锅，正熬着一锅“健康”的饭菜。";
	}

	function onInit()
	{
		local variants = [
			"06"
		];
		local body = this.addSprite("body");
		body.setBrush("cultists_" + variants[this.Math.rand(0, variants.len() - 1)]);
	}

});

