this.orc_feral_boar_reaver <- ::inherit("scripts/entity/tactical/enemies/orc_young", {
    m = {},
    function create()
    {
        this.orc_young.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("orc_feral_boar_reaver")[1];
    }
    function onInit()
    {
        this.orc_young.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"orc_feral_boar_reaver");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"orc_feral_boar_reaver");
    }
});
