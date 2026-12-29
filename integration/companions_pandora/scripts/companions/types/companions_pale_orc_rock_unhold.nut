local body=::AC_PH_Compat.makeFlightPetBody("orc_rock_unhold","铁链岩石巨魔","OrcRockUnhold",22,7);
local scale=body.applyCompanionScaling;
body.applyCompanionScaling=function()
{
    scale.call(this);
    ::PaleSovereign.FH.restoreFrontierHide(this,"orc_rock_unhold");
};
this.companions_pale_orc_rock_unhold <- ::inherit("scripts/entity/tactical/enemies/orc_rock_unhold",body);
