// Necromancer raised greenskin minion: goblin_bat_rider
this.bgp_undead_goblin_bat_rider <- this.inherit("scripts/entity/tactical/enemies/goblin_bat_rider", {
    m = {
        BGP_MinionName = "地精暗洞蝠骑手死灵"
    },

    function create()
    {
        this.goblin_bat_rider.create();
        ::BGP.Necro.onMinionCreate(this);
    }

    function onInit()
    {
        this.goblin_bat_rider.onInit();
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
