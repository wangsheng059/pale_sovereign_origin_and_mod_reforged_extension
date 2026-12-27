// Necromancer raised greenskin minion: goblin_sky_hunter
this.bgp_undead_goblin_sky_hunter <- this.inherit("scripts/entity/tactical/enemies/goblin_sky_hunter", {
    m = {
        BGP_MinionName = "地精猎空蝠骑死灵"
    },

    function create()
    {
        this.goblin_sky_hunter.create();
        ::BGP.Necro.onMinionCreate(this);
    }

    function onInit()
    {
        this.goblin_sky_hunter.onInit();
        ::BGP.Necro.onMinionInit(this);
    }

    function attachFlightMountIfNeeded()
    {
        // Skip native enemy mount self-attach so mounts_raise / mounts_coffins controls undead mounting.
    }

    function getLootForTile( _killer, _loot )
    {
        return [];
    }

    function onBeforeCombatResult()
    {
        // Raised minion equipment does not enter post-battle loot.
    }
});
