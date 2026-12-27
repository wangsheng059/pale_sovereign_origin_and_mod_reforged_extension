this.cultist_incursion_situation <- this.inherit("scripts/entity/world/settlements/situations/situation", {
	m = {},
	function create()
	{
		this.situation.create();
		this.m.ID = "situation.cultist_incursion";
		this.m.Name = "邪教徒入侵";
		this.m.Description = "附近一处邪教徒巢穴正以绑架和袭掠骚扰这座村庄。";
		this.m.Icon = "ui/settlement_status/settlement_effect_37.png";
		this.m.Rumors = [
			"%settlement%的穷苦百姓正受到一处邪教徒巢穴的骚扰。那些贵族老爷们为什么不管管？",
			"我听说%settlement%遭到了一支邪教徒战团的蹂躏。",
			"传闻%settlement%附近冒出了一处充斥着死亡与魔法的黑暗巢穴。我可绝对不会靠近那个鬼地方！"
		];
		this.m.IsStacking = false;
		this.m.ValidDays = 9999;
	}

	function getAddedString( _s )
	{
		return _s + "现在出现了" + this.m.Name;
	}

	function getRemovedString( _s )
	{
		return _s + "不再有" + this.m.Name;
	}

	function onUpdate(_modifiers)
	{
		
	}
});

