// 亡灵主宰骑兵系统 P1：战后唯一结算（§5.4–5.5）。
// 参战时按坐骑唯一标识记账，战斗结束时每个标识只产生一个结果。
// 起尸、宠物、棺椁、大团长奖励等专属流程监听 settle.before 改写 Outcome，不要另建掉落。
local S = ::PaleSovereign, M = S.Mounts, mod = S.Mod;

M.Settlement <- {
    LivingCapture = 50, UndeadWreckChance = 50, ChampionCapture = 75, // 敌方常规俘获/残骸率 50%，冠军 75%
    CaptureMin = 30, CaptureMax = 70,                                 // 敌方活物俘获耐久区间
    ArmorMinimum = 30, ArmorChance = 50,                              // 坐骑被打垮时鞍甲的掉落门槛与概率
    LivingReturnWon = 80, LivingReturnLost = 30, UndeadReturnLost = 50,
    WreckDurability = 20,                                             // 残骸显示耐久（%）
    BurialDays = 3
};
M.CarrionFlag <- "PaleMount.Carrion";   // World.Flags：待收殓的活坐骑，每行 "截止天数#记录串"

// ───────────────────────── 记账 ─────────────────────────
// Side："ours" 我方兄弟的绑定坐骑；"enemy"；"other" 友军、宠物、临时坐骑，不产生去向
M.trackMount <- function( _actor, _state )
{
    local uid = _state.Record.UID;
    if (uid in this.Battle.Ledger)
    {
        local entry = this.Battle.Ledger[uid];
        // A reserve may subsequently deploy. Only its own rider can promote it,
        // and the ledger must then follow the live record, including damage.
        if (!entry.InBattle && !_state.Temporary && entry.OwnerID == _actor.getID())
        {
            entry.InBattle = true;
            entry.Record = _state.Record;
            entry.State = _state;
            entry.Champion = _actor.m.IsMiniboss;
        }
        return entry;
    }
    local side = "other";
    if (!_state.Temporary)
    {
        local bound = this.getBoundRecord(_actor);
        if (bound != null && bound.UID == uid)
            side = "ours";
        else if (!_actor.isAlliedWithPlayer())
            side = "enemy";
    }
    local entry = {
        UID = uid, Side = side, Record = _state.Record, State = _state, OwnerID = _actor.getID(),
        Champion = _actor.m.IsMiniboss, RiderDead = false, MountedAtDeath = false, InBattle = true
    };
    this.Battle.Ledger[uid] <- entry;
    return entry;
};

// 步战兄弟的绑定坐骑留在营地，阵亡时也要退回，不能随兄弟消失
M.trackReserves <- function()
{
    foreach (bro in ::World.getPlayerRoster().getAll())
    {
        local record = this.getBoundRecord(bro);
        if (record == null || record.UID in this.Battle.Ledger)
            continue;
        this.Battle.Ledger[record.UID] <- {
            UID = record.UID, Side = "ours", Record = record, State = null, OwnerID = bro.getID(),
            Champion = false, RiderDead = false, MountedAtDeath = false, InBattle = false
        };
    }
};

M.on("rider.killed", function( _context )
{
    local uid = _context.State.Record.UID;
    if (!(uid in M.Battle.Ledger))
        return;
    local entry = M.Battle.Ledger[uid];
    entry.RiderDead = true;
    entry.MountedAtDeath = _context.Mounted;
});

// ───────────────────────── 去向判定 ─────────────────────────
// 返回 Result：kept 仍绑定；returned 完整收回；wreck 残骸；carrion 待收殓；fled 逃散；lost 遗失；none 无
M.decideOutcome <- function( _entry, _victory, _riderAlive )
{
    local rules = this.Settlement, record = _entry.Record, undead = this.Mounts[record.Mount].Undead;
    local destroyed = _entry.InBattle && record.Dur <= 0;
    local out = { Result = "none", DropArmor = false };
    if (_entry.Side == "ours")
    {
        if (!_entry.InBattle)
            out.Result = _riderAlive ? "kept" : "returned";
        else if (destroyed && undead)
            out.Result = _victory || _riderAlive || ::Math.rand(1, 100) <= rules.UndeadReturnLost ? "wreck" : "lost";
        else if (destroyed)
        {
            out.Result = _victory ? "carrion" : "lost";
            out.DropArmor = _victory;
        }
        else if (_riderAlive)
            out.Result = "kept";
        else if (_victory)
            out.Result = undead || ::Math.rand(1, 100) <= rules.LivingReturnWon ? "returned" : "fled";
        else if (undead)
            out.Result = ::Math.rand(1, 100) <= rules.UndeadReturnLost ? "wreck" : "lost";
        else
            out.Result = ::Math.rand(1, 100) <= rules.LivingReturnLost ? "returned" : "fled";
    }
    else if (_entry.Side == "enemy" && _victory && (_entry.RiderDead || ("RiderCaptured" in _entry && _entry.RiderCaptured)))
    {
        if (destroyed)
            out.DropArmor = record.Armor in this.Armors && record.ArmorVal * 100 >= rules.ArmorMinimum * this.Armors[record.Armor].Armor
                && ::Math.rand(1, 100) <= rules.ArmorChance;
        else if (_entry.MountedAtDeath || ("MountedAtCapture" in _entry && _entry.MountedAtCapture))
        {
            local chance = _entry.Champion ? rules.ChampionCapture : (undead ? rules.UndeadWreckChance : rules.LivingCapture);
            if (::Math.rand(1, 100) <= chance)
                out.Result = undead ? "wreck" : "returned";
            else if (!undead)
                out.Result = "fled";
        }
    }
    return out;
};

M.makeWreck <- function( _record )
{
    _record.Breaks <- ("Breaks" in _record?_record.Breaks:0)+1;
    _record.Wreck = true;
    _record.OwnershipState <- "wreck_dropped";
    _record.Dur = ::Math.max(1, _record.DurMax * this.Settlement.WreckDurability / 100);
    return _record;
};

// _loot：战利品收集函数，只接收敌方来源；我方坐骑直接回仓库（满仓进待领取）
M.creditMountVictory <- function(entry,owner,outcome)
{
    if (entry.Side!="ours" || !entry.InBattle || entry.State==null || entry.RiderDead || owner==null || outcome.Result!="kept") return false;
    local st=entry.State, rec=entry.Record;
    if (!st.Riding || st.Temporary || st.Destroyed || st.Dismounted || st.PendingDismount!=null || !rec.Rides || rec.Dur<=0 || rec.Wreck) return false;
    if (this.Traits.win(rec)) this.Traits.logVeteran(owner.getName(),rec);
    return true;
};

M.settleBattle <- function( _victory, _loot )
{
    if (this.Battle.IsSettled || "FH" in S && "inContest" in S.FH && S.FH.inContest())
        return;
    this.Battle.IsSettled = true;
    this.trackReserves();
    local owners = {};
    foreach (bro in ::World.getPlayerRoster().getAll())
        if (bro.isAlive())
            owners[bro.getID()] <- bro;
    foreach (uid, entry in this.Battle.Ledger)
    {
        if (uid in this.Battle.Settled || entry.Side == "other" || !this.isKnown(entry.Record))
            continue;
        local owner = entry.OwnerID in owners ? owners[entry.OwnerID] : null;
        local outcome = this.decideOutcome(entry, _victory, entry.Side == "ours" && owner != null);
        this.emit("settle.before", { Entry = entry, Victory = _victory, Owner = owner, Outcome = outcome });
        if (_victory) this.creditMountVictory(entry,owner,outcome);
        this.Battle.Settled[uid] <- outcome.Result;
        this.applyOutcome(entry, outcome, owner, _loot);
        this.emit("settle.outcome", { Entry = entry, Victory = _victory, Owner = owner, Outcome = outcome });
    }
};

M.applyOutcome <- function( _entry, _outcome, _owner, _loot )
{
    local record = _entry.Record, ours = _entry.Side == "ours";
    if (_outcome.DropArmor && record.Armor != "")
    {
        local armor = this.takeArmor(record);
        if (ours)
            this.storeRecord(armor, true);
        else
            _loot(this.makeArmorItem(armor));
    }
    if (ours && _owner != null)
        this.saveRecord(_owner, _outcome.Result == "kept" ? record : null);
    switch (_outcome.Result)
    {
        case "wreck":
            this.makeWreck(record);
        case "returned":
            if (ours)
                this.storeRecord(record);
            else
            {
                if (!record.Wreck)
                    record.Dur = ::Math.max(1, record.DurMax * ::Math.rand(this.Settlement.CaptureMin, this.Settlement.CaptureMax) / 100);
                record.Source = "loot";
                this.rememberRider(record);
                _loot(this.makeMountItem(record));
            }
            break;
        case "carrion":
            this.addCarrion(record);
            break;
    }
};

// ───────────────────────── 待收殓 ─────────────────────────
M.getCarrion <- function()
{
    local stored = ::World.Flags.get(this.CarrionFlag), out = [];
    if (typeof stored != "string" || stored == "")
        return out;
    foreach (line in ::split(stored, "\n"))
    {
        local mark = line.find("#");
        if (mark == null)
            continue;
        local record = this.unpack(line.slice(mark + 1));
        if (record != null)
            out.push({ Expires = line.slice(0, mark).tointeger(), Record = record });
    }
    return out;
};

M.writeCarrion <- function( _entries )
{
    local text = "";
    foreach (entry in _entries)
        text += (text == "" ? "" : "\n") + entry.Expires + "#" + this.pack(entry.Record);
    ::World.Flags.set(this.CarrionFlag, text);
};

M.addCarrion <- function( _record )
{
    local entries = this.getCarrion();
    foreach (entry in entries)
        if (entry.Record.UID == _record.UID)
            return;
    entries.push({ Expires = ::World.getTime().Days + this.Settlement.BurialDays, Record = _record });
    this.writeCarrion(entries);
};

// _choice："bury" 收殓成同阶亡灵残骸、"abandon" 放弃折算尸骸、"expired" 过期。
// 这里只负责唯一地取出记录；转化、扣材料、折算由监听 carrion.resolved 的 P2 模块完成。
M.resolveCarrion <- function( _uid, _choice )
{
    local entries = this.getCarrion();
    foreach (i, entry in entries)
    {
        if (entry.Record.UID != _uid)
            continue;
        entries.remove(i);
        this.writeCarrion(entries);
        this.emit("carrion.resolved", { Record = entry.Record, Choice = _choice });
        return entry.Record;
    }
    return null;
};

M.expireCarrion <- function()
{
    local today = ::World.getTime().Days;
    foreach (entry in this.getCarrion())
        if (entry.Expires < today)
            this.resolveCarrion(entry.Record.UID, "expired");
};

// ───────────────────────── 挂接 ─────────────────────────
mod.hook("scripts/states/tactical_state", function(q)
{
    q.onInit = @(__original) function()
    {
        M.Battle = M.newBattle();
        __original();
        // A dead foot soldier has left the roster by gatherLoot. Preserve the
        // mount and armor left in camp before any casualties can be removed.
        if (!this.isScenarioMode() && ("Assets" in ::World) && ::World.Assets != null)
            M.trackReserves();
    };

    q.gatherLoot = @(__original) function()
    {
        __original();
        if (this.isScenarioMode() || !("Assets" in ::World) || ::World.Assets == null)
            return;
        local result = ::Tactical.Entities.getCombatResult();
        local victory = result == ::Const.Tactical.CombatResult.EnemyDestroyed || result == ::Const.Tactical.CombatResult.EnemyRetreated;
        local properties = this.m.StrategicProperties;
        local allowed = properties == null || !properties.IsArenaMode && !properties.IsLootingProhibited;
        local loot = this.m.CombatResultLoot;
        if (victory && allowed && !("FH" in S && "inContest" in S.FH && S.FH.inContest()))
            ::World.Flags.set("Pale.RiderVictoryHour",S.worldHours());
        M.settleBattle(victory, function( _item )
        {
            if (allowed)
                loot.add(_item);
        });
    };
});

mod.hook("scripts/states/world_state", function(q)
{
    // 战斗存档在原函数里写，所以先把名册状态同步好
    q.onCombatFinished = @(__original) function()
    {
        M.Battle = M.newBattle();
        M.syncRoster();
        __original();
    };
});

// 解雇、离队和事件带走兄弟都会先调用它清空装备，坐骑一并退回
mod.hook("scripts/items/item_container", function(q)
{
    q.transferToStash = @(__original) function( _stash )
    {
        __original(_stash);
        local actor = this.getActor();
        if (actor == null || ::MSU.isNull(actor) || (::Tactical != null && ::Tactical.isActive()) || M.getBoundRecord(actor) == null)
            return;
        M.storeRecord(M.unbind(actor));
    };
});
