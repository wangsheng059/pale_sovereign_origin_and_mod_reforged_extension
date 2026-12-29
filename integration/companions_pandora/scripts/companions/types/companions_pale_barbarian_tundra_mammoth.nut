local body=::AC_PH_Compat.makeFlightPetBody("barbarian_tundra_mammoth","战装冻原猛犸","BarbarianTundraMammoth",22,7);
local scale=body.applyCompanionScaling;
body.applyCompanionScaling=function()
{
    scale.call(this);
    ::PaleSovereign.FH.restoreFrontierHide(this,"barbarian_tundra_mammoth");
};
this.companions_pale_barbarian_tundra_mammoth <- ::inherit("scripts/entity/tactical/enemies/barbarian_tundra_mammoth",body);
