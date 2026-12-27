this.uc_skeleton_background <- this.inherit("scripts/skills/backgrounds/uc_undead_background", {
	m = {},
	function create()
	{
		this.uc_undead_background.create();
		this.m.ID = "background.uc_skeleton";
		this.m.Icon = "ui/perks/perk_609.png";
	}
	function getFormName() { return ::UndeadCurse.L("Skeleton", "Скелет", "骷髅"); }
	function getFormStory()
	{
		return ::UndeadCurse.L(" is a skeleton. He was once a man. Now only bones are left of him. But these bones are surprisingly hard to kill.", " — скелет. Он когда-то был человеком. Теперь от него остались лишь кости. Но эти кости на удивление живучие.", "是一具骷髅。他曾经是个人类，如今只剩下一副骨架。但这副骨头出奇地难以被杀死。");
	}
});
