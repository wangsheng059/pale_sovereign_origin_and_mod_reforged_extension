// ============================================================
// Black Pyramid: Smith — special perk group.
// Anyone can get it with ::BPSmith.Config.GroupChance; apprentices always do
// (Config.GuaranteedBackgrounds).
// Same pattern as BP's special groups: Chance = 100 and the real
// probability comes from getSelfMultiplier (0..1).
// ============================================================
this.pg_bp_smith <- ::inherit(::DynamicPerks.Class.SpecialPerkGroup, {
	m = {},
	function create()
	{
		this.special_perk_group.create();
		this.m.ID     = "pg.bp_smith";
		this.m.Name   = ::BPSmith.T("GroupName");
		this.m.Icon   = "ui/perks/bp_smith.png";
		this.m.Chance = 100;
		this.m.Tree = [
			["perk.bp_smith_apprentice"],   // tier 1
			[],
			[],
			[],
			[],
			[],
			["perk.bp_smith"]               // tier 7
		];
	}

	function getSelfMultiplier( _perkTree )
	{
		local actor = _perkTree.getActor();
		if (actor == null) return 0;
		if (::BPSmith.hasGuaranteedBackground(actor)) return 1.0;
		return ::BPSmith.Config.GroupChance;
	}
});
