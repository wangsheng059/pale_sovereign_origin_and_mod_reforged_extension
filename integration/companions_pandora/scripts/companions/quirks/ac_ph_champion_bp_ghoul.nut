this.ac_ph_champion_bp_ghoul <- this.inherit("scripts/companions/quirks/ac_ph_champion", {
	m = {},
	function create()
	{
		this.ac_ph_champion.create();
		this.setChampion("bp_ghoul");
	}
});
