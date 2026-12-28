this.goblin_infantry_sapper <- ::inherit("scripts/entity/tactical/goblin", {
    m = { FH_Kit = "goblin_infantry_sapper", FH_Equipped = false },
    function setAppearance() { if (this.m.Items != null) this.m.Items.updateAppearance(); }
    function create()
    {
        this.m.Type = ::Const.EntityType.GoblinFighter;
        this.m.BloodType = ::Const.BloodType.Green;
        this.m.XP = 140;
        this.goblin.create();
        this.m.Name = "地精工兵";
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/goblin_melee_agent");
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
    function makeMiniboss()
    {
        if (this.m.IsMiniboss || !this.actor.makeMiniboss()) return false;
        this.getSprite("miniboss").setBrush(this.getFlags().has("goblin") ? "bust_miniboss_greenskins" : "bust_miniboss");
        return true;
    }
});
