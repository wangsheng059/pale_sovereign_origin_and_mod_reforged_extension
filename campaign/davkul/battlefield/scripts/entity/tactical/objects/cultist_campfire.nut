this.cultist_campfire <- this.inherit("scripts/entity/tactical/entity", {
	m = {},
	function getName()
	{
		return "篝火";
	}

	function getDescription()
	{
		return "一处用来做饭的篝火。";
	}

	function onInit()
	{
		local variants = [
			"08"
		];
		local body = this.addSprite("body");
		body.setBrush("cultists_" + variants[this.Math.rand(0, variants.len() - 1)]);
	}

});

