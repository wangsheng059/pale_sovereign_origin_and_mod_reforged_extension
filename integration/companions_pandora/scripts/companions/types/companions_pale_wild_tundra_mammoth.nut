local body=::AC_PH_Compat.makeFlightPetBody("wild_tundra_mammoth","野生冻原猛犸","WildTundraMammoth",22,7);
local scale=body.applyCompanionScaling;
body.applyCompanionScaling=function()
{
    scale.call(this);
    ::PaleSovereign.FH.restoreFrontierHide(this,"wild_tundra_mammoth");
};
this.companions_pale_wild_tundra_mammoth <- ::inherit("scripts/entity/tactical/enemies/wild_tundra_mammoth",body);
