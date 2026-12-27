local S = ::PaleSovereign, F = S.FH;
local MC = S.Mounts.Content, rawCost = MC.getWreckRepairCost;
MC.getWreckRepairCost = function( _mountID )
{
    local raw = rawCost.call(this, _mountID);
    if (raw == null || !F.Enabled || !(_mountID in S.Mounts.Mounts) || !S.Mounts.Mounts[_mountID].Undead) return raw;
    local keep = _mountID == "undead_giant_spider" && S.hasCapitalUpgrade("spider") ? 2 : S.hasCapitalUpgrade("death_forge") ? 3 : 4;
    if (keep == 4) return raw;
    local cost = clone raw;
    foreach (key in ["Money", "Reserve"])
        if (key in cost && cost[key] > 0) cost[key] = (cost[key] * keep + 3) / 4;
    return cost;
};
