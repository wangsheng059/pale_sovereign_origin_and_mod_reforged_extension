this.bgp_undead_orc_bone_flayer <- ::inherit("scripts/entity/tactical/enemies/orc_bone_flayer",{
    m={BGP_MinionName="亡灵赤疤剥皮手"},
    function create()
    {
        this.orc_bone_flayer.create();
        ::BGP.Necro.onMinionCreate(this);
    }
    function onInit()
    {
        this.orc_bone_flayer.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.getFlags().set("FH_Species","orc_bone_flayer");
        this.getFlags().set("FH_NoSoul",true);
    }
    function assignRandomEquipment() {}
    function onBeforeCombatResult() {}
});
