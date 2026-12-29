this.barbarian_tundra_mammoth <- ::inherit("scripts/entity/tactical/enemies/unhold", {
    m = {},
    function create()
    {
        this.unhold.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("barbarian_tundra_mammoth")[1];
    }
    function onInit()
    {
        this.unhold.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"barbarian_tundra_mammoth");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"barbarian_tundra_mammoth");
    }
});
