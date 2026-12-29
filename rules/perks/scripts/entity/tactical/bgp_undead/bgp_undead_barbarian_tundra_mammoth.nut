this.bgp_undead_barbarian_tundra_mammoth <- ::inherit("scripts/entity/tactical/enemies/barbarian_tundra_mammoth",{
    m={BGP_MinionName="亡灵战装冻原猛犸"},
    function create()
    {
        this.barbarian_tundra_mammoth.create();
        ::BGP.Necro.onMinionCreate(this);
        this.m.AIAgent=::new("scripts/ai/tactical/agents/bgp_undead_unhold_agent");
        this.m.AIAgent.setActor(this);
    }
    function onInit()
    {
        this.barbarian_tundra_mammoth.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.getFlags().set("FH_Species","barbarian_tundra_mammoth");
        this.getFlags().set("FH_NoSoul",true);
    }
    function assignRandomEquipment() {}
    function onBeforeCombatResult() {}
});
