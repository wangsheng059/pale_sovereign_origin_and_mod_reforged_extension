// Necromancer raised greenskin minion: orc_shaman
this.bgp_undead_orc_shaman <- this.inherit("scripts/entity/tactical/enemies/orc_shaman", {
    m = {
        BGP_MinionName = "兽人萨满死灵"
    },

    function create()
    {
        this.orc_shaman.create();
        ::BGP.Necro.onMinionCreate(this);
    }

    function onInit()
    {
        this.orc_shaman.onInit();
        ::BGP.Necro.onMinionInit(this);
        if (this.hasSprite("head"))
        {
            local h = this.getSprite("head");
            h.Saturation = 0.40;
            h.Color = ::createColor("#b8ccd6");
        }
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
