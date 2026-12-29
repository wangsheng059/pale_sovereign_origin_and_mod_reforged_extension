this.bgp_undead_orc_ironscar_ravager <- ::inherit("scripts/entity/tactical/enemies/orc_ironscar_ravager",{
    m={BGP_MinionName="亡灵铁疤狂暴巨兵"},
    function create()
    {
        this.orc_ironscar_ravager.create();
        ::BGP.Necro.onMinionCreate(this);
    }
    function onInit()
    {
        this.orc_ironscar_ravager.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.getFlags().set("FH_Species","orc_ironscar_ravager");
        this.getFlags().set("FH_NoSoul",true);
    }
    function assignRandomEquipment() {}
    function onBeforeCombatResult() {}
});
