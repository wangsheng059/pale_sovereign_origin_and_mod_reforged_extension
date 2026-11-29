this.ac_ph_champion_bp_serpent <- this.inherit("scripts/companions/quirks/ac_ph_champion", {
	m = {},
	function create()
	{
		this.ac_ph_champion.create();
		this.setChampion("bp_serpent");
	}
});
