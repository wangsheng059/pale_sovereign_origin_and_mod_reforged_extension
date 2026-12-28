this.southern_eagle_archer <- ::inherit("scripts/entity/tactical/human", {
    m = { FH_Kit = "southern_eagle_archer", FH_Equipped = false },
    function create()
    {
        this.m.Type = ::Const.EntityType.Conscript;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 330;
        this.human.create();
        this.m.Name = "城邦巨鹰射手";
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.Military;
        this.m.HairColors = ::Const.HairColors.Old;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/military_ranged_agent");
        this.m.AIAgent.setActor(this);
        this.getFlags().set("FH_Special", true);
    }
    function onInit()
    {
        this.human.onInit();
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
