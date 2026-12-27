this.bgp_undead_wild_giant_spider <- ::inherit("scripts/entity/tactical/enemies/wild_giant_spider", {
    m = { BGP_MinionName = "亡灵暗洞巨蛛" },
    function create()
    {
        this.wild_giant_spider.create();
        this.m.FH_Dead = true;
        ::BGP.Necro.onMinionCreate(this);
    }
    function onInit()
    {
        this.wild_giant_spider.onInit();
        ::BGP.Necro.onMinionInit(this);
        this.applyFlyerVariant(this.m.PaleFlyerVariant);
    }
    function onBeforeCombatResult() {}
});
