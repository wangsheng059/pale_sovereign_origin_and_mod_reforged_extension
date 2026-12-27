local body = ::AC_PH_Compat.makeBoundFlightPetBody("companions_pale_wild_giant_spider", "亡灵暗洞巨蛛", 7);
body.applyUndeadFlyerTint = function()
{
    this.m.FH_Dead = true;
    this.companions_pale_wild_giant_spider.applyFlyerVariant(this.m.PaleFlyerVariant);
};
this.bgp_pet_wild_giant_spider <- ::inherit("scripts/companions/types/companions_pale_wild_giant_spider", body);
