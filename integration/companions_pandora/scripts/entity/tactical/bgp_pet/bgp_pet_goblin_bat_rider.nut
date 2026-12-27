// Undead coffin pet wrapper (indices 110..114): goblin_bat_rider
this.bgp_pet_goblin_bat_rider <- this.inherit("scripts/entity/tactical/bgp_undead/bgp_undead_goblin_bat_rider", {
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
    }

    function onDeath( _killer, _skill, _tile, _fatalityType )
    {
        ::BGP.NecroPet.releaseItem(this);
        this.bgp_undead_goblin_bat_rider.onDeath(_killer, _skill, _tile, _fatalityType);
    }

    function onActorKilled( _actor, _tile, _skill )
    {
        this.bgp_undead_goblin_bat_rider.onActorKilled(_actor, _tile, _skill);
        ::BGP.NecroPet.onKill(this, _actor);
    }

    function applyCompanionScaling()
    {
        ::BGP.NecroPet.applyScaling(this);
    }
});
