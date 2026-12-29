this.orc_bloodfang_boss <- ::inherit("scripts/entity/tactical/enemies/orc_warlord", {
    m = {},
    function create()
    {
        this.orc_warlord.create();
        this.m.Name=::PaleSovereign.FH.frontierDef("orc_bloodfang_boss")[1];
    }
    function onInit()
    {
        this.orc_warlord.onInit();
        ::PaleSovereign.FH.frontAttributes(this,"orc_bloodfang_boss");
    }
    function assignRandomEquipment()
    {
        ::PaleSovereign.FH.frontEquipment(this,"orc_bloodfang_boss");
    }
    function makeMiniboss() { return false; }
});
