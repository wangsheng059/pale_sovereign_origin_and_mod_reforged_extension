// 亡灵坐骑的分阶养护（仅亡灵主宰起源，残骸不扣）：
//   T1–T2：每天 0.5 点防腐尸骸（1 半点，每 2 天 1 点）
//   T3：每天 1.0 点防腐尸骸（2 半点）
//   T4：每天 1.5 点防腐尸骸（3 半点，每 2 天 3 点）
// 绑定、闲置、待领取与棺椁里的亡灵坐骑统一折算为半点累积池（MountCorpseOwed），杜绝舍入损耗。
local S = ::PaleSovereign, M = S.Mounts;

M.UndeadCorpseDays <- 2;
M.UndeadCorpseHalfUnitsByTier <- [0, 1, 1, 2, 3, 3];

M.undeadMountHalfUnits <- function( _mountDef )
{
    if (_mountDef == null)
        return 1;
    local t = "Tier" in _mountDef ? _mountDef.Tier : 1;
    if (t >= 4)
        return this.UndeadCorpseHalfUnitsByTier[4];
    if (t == 3)
        return this.UndeadCorpseHalfUnitsByTier[3];
    return this.UndeadCorpseHalfUnitsByTier[1];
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
        foreach (entry in this.Coffins.collectAllCoffins(true))
        {
            local data = this.Coffins.readData(entry.Item);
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

// 半点累积池：每 2 半点结算 1 点防腐尸骸，余 1 半点留次日累加
M.payUndeadMounts <- function()
{
    local owed = S.get("MountCorpseOwed") + this.getUndeadDailyHalfUnits(), pay = owed / this.UndeadCorpseDays;
    S.set("MountCorpseOwed", owed % this.UndeadCorpseDays);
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
