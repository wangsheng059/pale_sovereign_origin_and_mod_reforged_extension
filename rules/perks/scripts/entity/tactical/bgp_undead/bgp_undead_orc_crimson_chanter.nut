this.bgp_undead_orc_crimson_chanter <- ::inherit("scripts/entity/tactical/enemies/orc_crimson_chanter",{
    m={BGP_MinionName="亡灵赤疤血骨巫祝"},
    function create()
    {
        this.orc_crimson_chanter.create();
        ::BGP.Necro.onMinionCreate(this);
    }
    function onInit()
    {
        this.orc_crimson_chanter.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.getFlags().set("FH_Species","orc_crimson_chanter");
        this.getFlags().set("FH_NoSoul",true);
    }
    function assignRandomEquipment() {}
    function onBeforeCombatResult() {}
});
