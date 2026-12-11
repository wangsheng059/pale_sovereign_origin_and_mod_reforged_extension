// Accessories Companions pet version: Undead Direwolf Champion (04 / 05 dedicated undead sprites).
this.bgp_pet_bp_direwolf_champion <- this.inherit("scripts/entity/tactical/bgp_undead/bgp_undead_bp_direwolf_champion", {
	m = {
		Item = null
	},
	function setItem( _i )
	{
		::BGP.NecroPet.setItem(this, _i);
	}

	function setName( _n )
	{
		this.m.Name = _n;
	}

	function setVariant( _v )
	{
		if (_v == 4 || _v == 5)
			this.applyBPChampionLook(_v);
	}

	function onDeath( _killer, _skill, _tile, _fatalityType )
	{
		::BGP.NecroPet.releaseItem(this);
		this.bgp_undead_bp_direwolf_champion.onDeath(_killer, _skill, _tile, _fatalityType);
	}

	function onActorKilled( _actor, _tile, _skill )
	{
		this.bgp_undead_bp_direwolf_champion.onActorKilled(_actor, _tile, _skill);
		::BGP.NecroPet.onKill(this, _actor);
	}

	function applyCompanionScaling()
	{
		::BGP.NecroPet.applyScaling(this);
	}
});
