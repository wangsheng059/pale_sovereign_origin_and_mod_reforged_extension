// Accessories Companions pet version: Bound Tomb Mummy Champion (08..13 dedicated undead skull variants).
this.bgp_pet_bp_mummy_champion <- this.inherit("scripts/entity/tactical/bgp_undead/bgp_undead_bp_mummy_champion", {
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
		if (_v >= 8 && _v <= 13)
			this.applyBPChampionLook(_v);
	}

	function onDeath( _killer, _skill, _tile, _fatalityType )
	{
		::BGP.NecroPet.releaseItem(this);
		this.bgp_undead_bp_mummy_champion.onDeath(_killer, _skill, _tile, _fatalityType);
	}

	function onActorKilled( _actor, _tile, _skill )
	{
		this.bgp_undead_bp_mummy_champion.onActorKilled(_actor, _tile, _skill);
		::BGP.NecroPet.onKill(this, _actor);
	}

	function applyCompanionScaling()
	{
		::BGP.NecroPet.applyScaling(this);
	}
});
