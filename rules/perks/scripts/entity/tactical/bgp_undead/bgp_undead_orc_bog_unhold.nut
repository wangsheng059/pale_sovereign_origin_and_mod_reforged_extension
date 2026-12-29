this.bgp_undead_orc_bog_unhold <- ::inherit("scripts/entity/tactical/enemies/orc_bog_unhold",{
    m={BGP_MinionName="亡灵锁链沼泽巨魔"},
    function create()
    {
        this.orc_bog_unhold.create();
        ::BGP.Necro.onMinionCreate(this);
        this.m.AIAgent=::new("scripts/ai/tactical/agents/bgp_undead_unhold_agent");
        this.m.AIAgent.setActor(this);
    }
    function onInit()
    {
        this.orc_bog_unhold.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.getFlags().set("FH_Species","orc_bog_unhold");
        this.getFlags().set("FH_NoSoul",true);
    }
    function assignRandomEquipment() {}
    function onBeforeCombatResult() {}
});
