this.wild_rock_unhold <- ::inherit("scripts/entity/tactical/enemies/unhold", {
    m = {},
    function create()
    {
        this.unhold.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("wild_rock_unhold")[1];
    }
    function onInit()
    {
        this.unhold.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"wild_rock_unhold");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"wild_rock_unhold");
    }
});
