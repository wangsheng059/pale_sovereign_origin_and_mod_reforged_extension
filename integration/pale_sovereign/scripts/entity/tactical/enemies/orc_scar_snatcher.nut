this.orc_scar_snatcher <- ::inherit("scripts/entity/tactical/enemies/orc_young", {
    m = {},
    function create()
    {
        this.orc_young.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("orc_scar_snatcher")[1];
    }
    function onInit()
    {
        this.orc_young.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"orc_scar_snatcher");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"orc_scar_snatcher");
    }
});
