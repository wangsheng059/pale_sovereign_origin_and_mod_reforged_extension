this.uc_mummy_background <- this.inherit("scripts/skills/backgrounds/uc_undead_background", {
	m = {},
	function create()
	{
		this.uc_undead_background.create();
		this.m.ID = "background.uc_mummy";
		this.m.Icon = "ui/perks/perk_594.png";
	}
	function getFormName() { return ::UndeadCurse.L("Mummy", "Мумия", "木乃伊"); }
	function getFormStory()
	{
		return ::UndeadCurse.L(" is a mummy. He smells of incense and the grave.", " — мумия. Он пахнет ладаном и могилой.", "是一具木乃伊，身上散发着熏香与坟墓的气味。");
	}
});
