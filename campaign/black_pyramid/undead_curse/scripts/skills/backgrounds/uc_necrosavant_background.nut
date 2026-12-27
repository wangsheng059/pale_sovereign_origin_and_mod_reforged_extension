this.uc_necrosavant_background <- this.inherit("scripts/skills/backgrounds/uc_undead_background", {
	m = {},
	function create()
	{
		this.uc_undead_background.create();
		this.m.ID = "background.uc_necrosavant";
		this.m.Icon = "ui/perks/perk_595.png";
	}
	function getFormName() { return ::UndeadCurse.L("Necrosavant", "Некросавант", "死灵吸血鬼"); }
	function getFormStory()
	{
		return ::UndeadCurse.L(" is a necrosavant. He drinks the blood of others and casts no reflection.", " — некросавант. Пьёт чужую кровь и не отражается в зеркалах.", "是一名死灵吸血鬼。他吸食他人的血液，而且没有倒影。");
	}
});
