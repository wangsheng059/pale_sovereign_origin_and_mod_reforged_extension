local body=::AC_PH_Compat.makeFlightPetBody("orc_bog_unhold","锁链沼泽巨魔","OrcBogUnhold",22,7);
local scale=body.applyCompanionScaling;
body.applyCompanionScaling=function()
{
    scale.call(this);
    ::PaleSovereign.FH.restoreFrontierHide(this,"orc_bog_unhold");
};
this.companions_pale_orc_bog_unhold <- ::inherit("scripts/entity/tactical/enemies/orc_bog_unhold",body);
