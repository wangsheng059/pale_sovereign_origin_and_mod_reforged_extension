// 亡灵坐骑的养护：每匹每 2 天消耗 1 点防腐尸骸，绑定、闲置、待领取和棺椁里的都算，残骸不算。
// 防腐尸骸是亡灵主宰的资源，其他起源不消耗。尸骸不够时有多少扣多少，坐骑没有额外惩罚。
local S = ::PaleSovereign, M = S.Mounts;

M.UndeadCorpseDays <- 2;

M.countMountsBy <- function( _undead )
{
    local seen = {};
    local note = function( _record )
    {
        if (_record != null && M.isKnown(_record) && !_record.Wreck && M.Mounts[_record.Mount].Undead == _undead)
            seen[_record.UID] <- true;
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
    return seen.len();
};

// 不足 1 点的部分记到第二天，几匹坐骑一起算不会多扣
M.payUndeadMounts <- function()
{
    local owed = S.get("MountCorpseOwed") + this.countMountsBy(true), pay = owed / this.UndeadCorpseDays;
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
        def.TraitText.push("养护：每 " + M.UndeadCorpseDays + " 天消耗 1 点防腐尸骸（仅亡灵主宰起源）");
