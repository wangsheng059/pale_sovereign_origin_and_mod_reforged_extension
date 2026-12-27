// Maintenance is accumulated in quarter points. The half-unit API remains available for old displays.
local S = ::PaleSovereign, M = S.Mounts;

M.UndeadCorpseDays <- 4;
M.UndeadCorpseHalfUnitsByTier <- [0, 1, 1, 2, 3, 4];

M.undeadMountHalfUnits <- function( _mountDef )
{
    if (_mountDef == null)
        return 1;
    local t = "Tier" in _mountDef ? _mountDef.Tier : 1;
    return this.UndeadCorpseHalfUnitsByTier[::Math.max(1, ::Math.min(5, t))];
};

M.collectMountsBy <- function( _undead )
{
    local seen = {};
    local note = function( _record )
    {
        if (_record != null && M.isKnown(_record) && !_record.Wreck && M.Mounts[_record.Mount].Undead == _undead)
            seen[_record.UID] <- _record;
    };
    foreach (bro in ::World.getPlayerRoster().getAll())
        note(this.getBoundRecord(bro));
    foreach (entry in this.Content.stashMountItems())
        note(entry.Record);
    foreach (entry in this.getPending())
        if (!entry.IsArmor)
            note(entry.Record);
    if (_undead && "Coffins" in this && this.Coffins != null)
        foreach (it in this.Coffins.collectCoffinItems(true))
        {
            local data = this.Coffins.readData(it);
            foreach (slot in ["SelfRec", "NativeRec", "LichRec"])
                if (data[slot] != "")
                    note(this.unpack(data[slot]));
        }
    return seen;
};

M.countMountsBy <- function( _undead )
{
    return this.collectMountsBy(_undead).len();
};

M.getUndeadDailyHalfUnits <- function()
{
    local halves = 0;
    foreach (uid, rec in this.collectMountsBy(true))
        halves += this.undeadMountHalfUnits(this.Mounts[rec.Mount]);
    return halves;
};

M.undeadMountQuarterUnits <- function( _def, _discount )
{
    local fly = _def != null && _def.Undead && "IsFlying" in _def && _def.IsFlying;
    return this.undeadMountHalfUnits(_def) * (_discount && fly ? 1 : 2);
};

M.getUndeadDailyQuarterUnits <- function()
{
    local quarters = 0, discount = "hasCapitalUpgrade" in S && S.hasCapitalUpgrade("sky_altar");
    foreach (uid, rec in this.collectMountsBy(true))
        quarters += this.undeadMountQuarterUnits(this.Mounts[rec.Mount], discount);
    return quarters;
};

M.payUndeadMounts <- function()
{
    local tail = ::World.Flags.has("Pale.MountCorpseQuarterOwed") ? S.get("MountCorpseQuarterOwed") : 2 * S.get("MountCorpseOwed");
    local owed = tail + this.getUndeadDailyQuarterUnits(), pay = owed / this.UndeadCorpseDays;
    S.set("MountCorpseQuarterOwed", owed % this.UndeadCorpseDays);
    S.set("MountCorpseOwed", (owed % this.UndeadCorpseDays) / 2);
    pay = ::Math.min(pay, S.get("Reserve"));
    if (pay > 0)
        S.changeReserve(-pay);
    return pay;
};

if ("DailyHooks" in S)
    S.DailyHooks.push(function() { M.payUndeadMounts(); });

foreach (id, def in M.Mounts)
    if (def.Undead)
    {
        local halves = M.undeadMountHalfUnits(def);
        if (halves == 1)
            def.TraitText.push("养护：每天消耗 0.5 点防腐尸骸（每 2 天 1 点，仅亡灵主宰起源）");
        else if (halves % 2 == 0)
            def.TraitText.push("养护：每天消耗 " + (halves / 2) + " 点防腐尸骸（仅亡灵主宰起源）");
        else
            def.TraitText.push("养护：每天消耗 " + (halves / 2) + ".5 点防腐尸骸（每 2 天 " + halves + " 点，仅亡灵主宰起源）");
    }
