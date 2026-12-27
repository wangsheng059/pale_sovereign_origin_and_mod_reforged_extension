this.cultist_small_spike <- this.inherit("scripts/entity/tactical/entity", {
	m = {},
	function getName()
	{
		return "尖桩";
	}

	function getDescription()
	{
		return "一根尖桩，上面插着一颗人头。";
	}

	function onInit()
	{
		local variants = [
			"09", "10"
		];
		local body = this.addSprite("body");
		body.setBrush("cultists_" + variants[this.Math.rand(0, variants.len() - 1)]);
	}

});

