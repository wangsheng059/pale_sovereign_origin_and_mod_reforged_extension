this.barbarian_frost_eagle_rider <- ::inherit("scripts/entity/tactical/humans/barbarian_marauder", {
    m = {},
    function create()
    {
        this.barbarian_marauder.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("barbarian_frost_eagle_rider")[1];
    }
    function onInit()
    {
        this.barbarian_marauder.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"barbarian_frost_eagle_rider");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"barbarian_frost_eagle_rider");
    }
});
