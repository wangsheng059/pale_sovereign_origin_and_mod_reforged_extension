this.goblin_marshal_boss <- ::inherit("scripts/entity/tactical/goblin", {
    m = { FH_Kit = "goblin_marshal_boss", FH_Equipped = false },
    function setAppearance() { if (this.m.Items != null) this.m.Items.updateAppearance(); }
    function create()
    {
        this.m.Type = ::Const.EntityType.GoblinLeader;
        this.m.BloodType = ::Const.BloodType.Green;
        this.m.XP = 850;
        this.goblin.create();
        this.m.Name = ::PaleSovereign.FH.BossData["goblin_marshal_boss"].Name;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/goblin_leader_agent");
        this.m.AIAgent.setActor(this);
        this.getFlags().set("FH_Special", true);
    }
    function onInit()
    {
        this.goblin.onInit();
        this.addDefaultStatusSprites();
        this.setAppearance();
        ::PaleSovereign.FH.initUnit(this,this.m.FH_Kit);
    }
    function assignRandomEquipment()
    {
        if (this.m.FH_Equipped) return;
        this.m.FH_Equipped = true;
        ::PaleSovereign.FH.equipUnit(this,this.m.FH_Kit);
    }
    function makeMiniboss() { return false; }
});
