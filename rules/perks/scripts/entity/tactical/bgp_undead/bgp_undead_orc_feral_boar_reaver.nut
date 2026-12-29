this.bgp_undead_orc_feral_boar_reaver <- ::inherit("scripts/entity/tactical/enemies/orc_feral_boar_reaver",{
    m={BGP_MinionName="亡灵赤疤狂猪掠骑"},
    function create()
    {
        this.orc_feral_boar_reaver.create();
        ::BGP.Necro.onMinionCreate(this);
    }
    function onInit()
    {
        this.orc_feral_boar_reaver.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.getFlags().set("FH_Species","orc_feral_boar_reaver");
        this.getFlags().set("FH_NoSoul",true);
    }
    function assignRandomEquipment() {}
    function onBeforeCombatResult() {}
});
