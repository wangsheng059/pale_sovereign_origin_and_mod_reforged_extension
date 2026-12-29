this.bgp_undead_orc_scar_snatcher <- ::inherit("scripts/entity/tactical/enemies/orc_scar_snatcher",{
    m={BGP_MinionName="亡灵赤疤掠袭崽"},
    function create()
    {
        this.orc_scar_snatcher.create();
        ::BGP.Necro.onMinionCreate(this);
    }
    function onInit()
    {
        this.orc_scar_snatcher.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.getFlags().set("FH_Species","orc_scar_snatcher");
        this.getFlags().set("FH_NoSoul",true);
    }
    function assignRandomEquipment() {}
    function onBeforeCombatResult() {}
});
