this.bgp_undead_wild_rock_unhold <- ::inherit("scripts/entity/tactical/enemies/wild_rock_unhold",{
    m={BGP_MinionName="亡灵野生岩石巨魔"},
    function create()
    {
        this.wild_rock_unhold.create();
        ::BGP.Necro.onMinionCreate(this);
        this.m.AIAgent=::new("scripts/ai/tactical/agents/bgp_undead_unhold_agent");
        this.m.AIAgent.setActor(this);
    }
    function onInit()
    {
        this.wild_rock_unhold.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.getFlags().set("FH_Species","wild_rock_unhold");
        this.getFlags().set("FH_NoSoul",true);
    }
    function assignRandomEquipment() {}
    function onBeforeCombatResult() {}
});
