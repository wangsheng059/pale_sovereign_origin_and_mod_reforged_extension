this.cultist_entrails <- this.inherit("scripts/entity/tactical/entity", {
	m = {},
	function getName()
	{
		return "内脏";
	}

	function getDescription()
	{
		return "某个可怜人仅剩的残骸。";
	}

	function onInit()
	{
		local variants = [
			"02", "03"
		];
		local body = this.addSprite("body");
		body.setBrush("cultists_" + variants[this.Math.rand(0, variants.len() - 1)]);
	}

});

