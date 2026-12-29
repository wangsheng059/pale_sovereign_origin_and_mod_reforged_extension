this.orc_bone_flayer <- ::inherit("scripts/entity/tactical/enemies/orc_young", {
    m = {},
    function create()
    {
        this.orc_young.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("orc_bone_flayer")[1];
    }
    function onInit()
    {
        this.orc_young.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"orc_bone_flayer");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"orc_bone_flayer");
    }
});
