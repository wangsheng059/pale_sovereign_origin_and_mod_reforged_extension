local body=::AC_PH_Compat.makeFlightPetBody("wild_rock_unhold","野生岩石巨魔","WildRockUnhold",22,7);
local scale=body.applyCompanionScaling;
body.applyCompanionScaling=function()
{
    scale.call(this);
    ::PaleSovereign.FH.restoreFrontierHide(this,"wild_rock_unhold");
};
this.companions_pale_wild_rock_unhold <- ::inherit("scripts/entity/tactical/enemies/wild_rock_unhold",body);
