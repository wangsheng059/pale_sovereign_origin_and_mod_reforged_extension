this.barbarian_firstborn <- ::inherit("scripts/entity/tactical/humans/barbarian_champion", {
    m = {},
    function create()
    {
        this.barbarian_champion.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("barbarian_firstborn")[1];
    }
    function onInit()
    {
        this.barbarian_champion.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"barbarian_firstborn");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"barbarian_firstborn");
    }
});
