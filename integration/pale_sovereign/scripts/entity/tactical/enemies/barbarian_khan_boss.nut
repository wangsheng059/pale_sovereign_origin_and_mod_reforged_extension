this.barbarian_khan_boss <- ::inherit("scripts/entity/tactical/humans/barbarian_champion", {
    m = {},
    function create()
    {
        this.barbarian_champion.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("barbarian_khan_boss")[1];
    }
    function onInit()
    {
        this.barbarian_champion.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"barbarian_khan_boss");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"barbarian_khan_boss");
    }
    function makeMiniboss() { return false; }
});
