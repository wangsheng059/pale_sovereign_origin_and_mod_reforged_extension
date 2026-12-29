this.fh_frontier_supply_location <- ::inherit("scripts/entity/world/location", {
    m = {},
    function create()
    {
        this.location.create();
        this.m.TypeID = "location.fh_frontier_supply";
        this.m.Name = "前沿补给点";
        this.m.Description = "在所属部族的保护下储备战备物资。";
        this.m.IsAttackable = false;
        this.m.IsShowingDefenders = false;
        this.m.IsShowingBanner = false;
        this.m.IsSpawningDefenders = false;
        this.m.IsDespawningDefenders = false;
        this.m.IsScalingDefenders = false;
        this.m.IsDroppingLoot = false;
        this.m.Resources = 0;
    }
    function onInit()
    {
        this.location.onInit();
        this.addSprite("body").setBrush("fh_barbarian_0");
    }
    function onSpawned() {}
    function isEnterable() { return false; }
});
