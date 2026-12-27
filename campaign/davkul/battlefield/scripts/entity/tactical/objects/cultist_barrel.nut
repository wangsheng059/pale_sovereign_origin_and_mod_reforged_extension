this.cultist_barrel <- this.inherit("scripts/entity/tactical/entity", {
	m = {},
	function getName()
	{
		return "木桶";
	}

	function getDescription()
	{
		return "一只装满了难以形容之物的木桶。";
	}

	function onInit()
	{
		local variants = [
			"05", "05a"
		];
		local body = this.addSprite("body");
		body.setBrush("cultists_" + variants[this.Math.rand(0, variants.len() - 1)]);
	}

});

