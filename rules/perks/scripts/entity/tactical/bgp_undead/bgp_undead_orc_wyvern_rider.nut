// Necromancer raised greenskin minion: orc_wyvern_rider
this.bgp_undead_orc_wyvern_rider <- this.inherit("scripts/entity/tactical/enemies/orc_wyvern_rider", {
    m = {
        BGP_MinionName = "兽人飞龙骑手死灵"
    },

    function create()
    {
        this.orc_wyvern_rider.create();
        ::BGP.Necro.onMinionCreate(this);
    }

    function onInit()
    {
        this.orc_wyvern_rider.onInit();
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
