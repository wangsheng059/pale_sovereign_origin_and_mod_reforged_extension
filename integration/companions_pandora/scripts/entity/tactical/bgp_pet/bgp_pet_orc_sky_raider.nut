// Undead coffin pet wrapper (indices 110..114): orc_sky_raider
this.bgp_pet_orc_sky_raider <- this.inherit("scripts/entity/tactical/bgp_undead/bgp_undead_orc_sky_raider", {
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
        this.bgp_undead_orc_sky_raider.onDeath(_killer, _skill, _tile, _fatalityType);
    }

    function onActorKilled( _actor, _tile, _skill )
    {
        this.bgp_undead_orc_sky_raider.onActorKilled(_actor, _tile, _skill);
        ::BGP.NecroPet.onKill(this, _actor);
    }

    function applyCompanionScaling()
    {
        ::BGP.NecroPet.applyScaling(this);
    }
});
