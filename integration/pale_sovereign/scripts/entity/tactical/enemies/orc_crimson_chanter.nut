this.orc_crimson_chanter <- ::inherit("scripts/entity/tactical/enemies/orc_young", {
    m = {},
    function create()
    {
        this.orc_young.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("orc_crimson_chanter")[1];
    }
    function onInit()
    {
        this.orc_young.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"orc_crimson_chanter");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"orc_crimson_chanter");
    }
});
