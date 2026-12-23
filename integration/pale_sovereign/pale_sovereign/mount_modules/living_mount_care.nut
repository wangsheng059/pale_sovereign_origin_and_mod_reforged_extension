// Living craft logistics bridge for Cavalry System (auto-loaded from pale_sovereign/mount_modules/).
// Keeps zero edits in mounts*.nut while applying:
//   - Tailor (incl. PaleFormerCraft): 30% chance to waive the 1-corpse daily repair cost per permanent undead brother.
//   - Groom / Caravan Hand / Nomad / Messenger (incl. PaleFormerCraft):
//       1) 30% chance to waive the 1-corpse daily repair cost per undead mount / bone-repair saddle armor.
//       2) +25% tool repair speed on non-bone saddle armors during hourlyPetAndArmorTick.
local S = ::PaleSovereign;
if (!("Mounts" in S) || S.Mounts == null)
    return;
local M = S.Mounts;

if ("Coffins" in M && M.Coffins != null && "repairAllUndead" in M.Coffins && !("PaleLivingCareWrapped" in M.Coffins))
{
    local C = M.Coffins;
    C.PaleLivingCareWrapped <- true;
    local origRepairAll = C.repairAllUndead;

    C.repairAllUndead = function( _free = false, _today = null )
    {
        if (_free || !S.isActive())
            return origRepairAll.call(this, _free, _today);

        local tailorChance = ("tailorFreeRepairChance" in S) ? S.tailorFreeRepairChance() : 0;
        local groomChance = ("groomFreeMountRepairChance" in S) ? S.groomFreeMountRepairChance() : 0;
        if (tailorChance <= 0 && groomChance <= 0)
            return origRepairAll.call(this, _free, _today);

        // Priority 0 items in C.repairAllUndead are always injured permanent undead brothers; mounts/armors follow at Priority >= 1.
        local broCount = 0;
        if ("undead" in S)
        {
            foreach (bro in S.undead())
            {
                if (bro != null && !::MSU.isNull(bro) && bro.isAlive() && bro.getHitpointsMax() > 0 && bro.getHitpoints() < bro.getHitpointsMax())
                    ++broCount;
            }
        }

        local origChangeReserve = S.changeReserve;
        local callIdx = 0;
        local waived = 0;

        S.changeReserve = function( _delta )
        {
            if (_delta == -1)
            {
                local isBro = callIdx < broCount;
                ++callIdx;
                local chance = isBro ? tailorChance : groomChance;
                if (chance > 0 && ::Math.rand(1, 100) <= chance)
                {
                    ++waived;
                    return true;
                }
            }
            return origChangeReserve.call(this, _delta);
        };

        local summary = null;
        try
        {
            summary = origRepairAll.call(this, _free, _today);
        }
        catch (e)
        {
            S.changeReserve = origChangeReserve;
            throw e;
        }
        S.changeReserve = origChangeReserve;

        if (summary != null && ("CorpsesSpent" in summary) && waived > 0)
        {
            summary.CorpsesSpent = ::Math.max(0, summary.CorpsesSpent - waived);
            summary.CorpsesWaived <- waived;
        }
        return summary;
    };
}

if ("Pets" in M && M.Pets != null && "hourlyPetAndArmorTick" in M.Pets && !("PaleGroomRepairWrapped" in M.Pets))
{
    local P = M.Pets;
    P.PaleGroomRepairWrapped <- true;
    local origHourly = P.hourlyPetAndArmorTick;

    P.hourlyPetAndArmorTick = function( _hours = 1 )
    {
        if (!S.isActive() || !("groomArmorRepairMult" in S))
            return origHourly.call(this, _hours);
        local mult = S.groomArmorRepairMult();
        if (mult <= 1.0 || !("World" in ::getroottable()) || ::World == null || !("Assets" in ::World) || ::World.Assets == null)
            return origHourly.call(this, _hours);

        local assets = ::World.Assets;
        local prev = assets.m.RepairSpeedMult;
        assets.m.RepairSpeedMult = prev * mult;
        local out = null;
        try
        {
            out = origHourly.call(this, _hours);
        }
        catch (e)
        {
            assets.m.RepairSpeedMult = prev;
            throw e;
        }
        assets.m.RepairSpeedMult = prev;
        return out;
    };
}
