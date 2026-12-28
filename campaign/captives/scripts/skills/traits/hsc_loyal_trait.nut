// 永久特质：忠诚 / Loyal
// 由「旧主的复仇 / 迎战胜利」给予，决心 +10。
this.hsc_loyal_trait <- this.inherit("scripts/skills/traits/character_trait", {
	m = {
		BraveryBonus = 10
	},

	function create()
	{
		this.character_trait.create();
		this.m.ID = "trait.hsc_loyal";
		this.m.Name = "忠诚";
		this.m.Description = "有人替他挡下了一封信，也挡下了一支军队。从今往后，这个人不会走。";
		this.m.Icon = "ui/traits/trait_icon_31.png";
		this.m.Excluded = [];
	},

	function getName()
	{
		return ::HumanSlaveCapture.L("忠诚", "Loyal");
	},

	function getDescription()
	{
		return ::HumanSlaveCapture.L("有人替他挡下了一封信，也挡下了一支军队。从今往后，这个人不会走。", "Someone turned away a letter for him, and an army with it. He will not leave now.");
	},

	function getTooltip()
	{
		local ret = [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			},
			{
				id = 10,
				type = "text",
				icon = "ui/icons/bravery.png",
				text = ::HumanSlaveCapture.L("[color=" + this.Const.UI.Color.PositiveValue + "]+" + this.m.BraveryBonus + "[/color] 决心", "[color=" + this.Const.UI.Color.PositiveValue + "]+" + this.m.BraveryBonus + "[/color] Resolve")
			}
		];

		return ret;
	},

	function onUpdate( _properties )
	{
		_properties.Bravery += this.m.BraveryBonus;
	}
});
