this.fh_siphon_obelisk_location <- ::inherit("scripts/entity/world/location", {
    m = {},
    function create()
    {
        this.location.create();
        this.m.TypeID = "location.fh_siphon_obelisk";
        this.m.Name = "古代黑石尖碑";
        this.m.Description = "古帝军团的魂核就在石座下。趁血月落下前摧毁它。";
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
        this.addSprite("body").setBrush("world_monolith_01");
    }
    function onSpawned() {}
    function isEnterable() { return false; }
});
