this.wildman_skald <- ::inherit("scripts/entity/tactical/humans/barbarian_marauder", {
    m = {},
    function create()
    {
        this.barbarian_marauder.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("wildman_skald")[1];
    }
    function onInit()
    {
        this.barbarian_marauder.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"wildman_skald");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"wildman_skald");
    }
});
