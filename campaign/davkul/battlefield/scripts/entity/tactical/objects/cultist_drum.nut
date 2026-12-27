this.cultist_drum <- this.inherit("scripts/entity/tactical/entity", {
	m = {},
	function getName()
	{
		return "人皮鼓";
	}

	function getDescription()
	{
		return "一面用人皮制成的鼓。";
	}

	function onInit()
	{
		local variants = [
			"04"
		];
		local body = this.addSprite("body");
		body.setBrush("cultists_" + variants[this.Math.rand(0, variants.len() - 1)]);
	}

});

