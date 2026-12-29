this.orc_bog_unhold <- ::inherit("scripts/entity/tactical/enemies/unhold_bog", {
    m = {},
    function create()
    {
        this.unhold_bog.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("orc_bog_unhold")[1];
    }
    function onInit()
    {
        this.unhold_bog.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"orc_bog_unhold");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"orc_bog_unhold");
    }
});
