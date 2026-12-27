// Necromancer raised greenskin minion: orc_sky_raider
this.bgp_undead_orc_sky_raider <- this.inherit("scripts/entity/tactical/enemies/orc_sky_raider", {
    m = {
        BGP_MinionName = "兽人翼袭手死灵"
    },

    function create()
    {
        this.orc_sky_raider.create();
        ::BGP.Necro.onMinionCreate(this);
    }

    function onInit()
    {
        this.orc_sky_raider.onInit();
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
