this.crusader_hub_consecration_forge_location <- ::inherit("scripts/entity/world/location", {
    m = {},
    function create()
    {
        this.location.create();
        this.m.TypeID = "location.crusader_hub_consecration_forge";
        this.m.Name = "净世祝圣锻炉";
        this.m.Description = "物资与守军由所属首都调度。";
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
        this.addSprite("body").setBrush("world_stone_watchtower_01");
    }
    function onSpawned() {}
    function isEnterable() { return false; }
});
