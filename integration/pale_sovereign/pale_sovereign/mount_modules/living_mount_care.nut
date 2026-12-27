// Living trades provide local inputs to the shared care routines. A waiver
// never changes other reserve transactions, and tack bonuses cannot leak into
// equipment repair or another mod's callbacks.
local S = ::PaleSovereign;
local M = S.Mounts;

M.careDiscounts <- function( _free )
{
    if (_free || !S.isActive())
        return { bro = 0, mount = 0 };
    return {
        bro = ("tailorFreeRepairChance" in S) ? S.tailorFreeRepairChance() : 0,
        mount = ("groomFreeMountRepairChance" in S) ? S.groomFreeMountRepairChance() : 0
    };
};

M.payForDailyCare <- function( _summary, _chance )
{
    if (_chance > 0 && ::Math.rand(1, 100) <= _chance)
    {
        if (!("CorpsesWaived" in _summary)) _summary.CorpsesWaived <- 0;
        ++_summary.CorpsesWaived;
        return true;
    }
    if (!S.changeReserve(-1)) return false;
    ++_summary.CorpsesSpent;
    return true;
};

M.tackRepairSpeed <- function( _assets )
{
    local speed = _assets.m.RepairSpeedMult;
    if (!S.isActive() || !("groomArmorRepairMult" in S)) return speed;
    return speed * ::Math.maxf(1.0, S.groomArmorRepairMult());
};
