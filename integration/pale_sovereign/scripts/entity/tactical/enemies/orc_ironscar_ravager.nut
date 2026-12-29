this.orc_ironscar_ravager <- ::inherit("scripts/entity/tactical/enemies/orc_berserker", {
    m = {},
    function create()
    {
        this.orc_berserker.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("orc_ironscar_ravager")[1];
    }
    function onInit()
    {
        this.orc_berserker.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"orc_ironscar_ravager");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"orc_ironscar_ravager");
    }
});
