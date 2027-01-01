local S = ::PaleSovereign;

// 账簿新版界面的后台：营地首页、亡灵名册、登记地点、升阶对比。
// 数据只读不改存档；要办的事仍走原来的选项和页面，这里只决定摆在哪里、能不能办、为什么不能办。
S.LedgerFrom <- "camp";      // 从哪一页进的办理页面，办完回哪里
S.LedgerView <- "";          // 名册打开时的筛选
S.RosterUnit <- 0;
S.HubStart <- "";            // 典籍打开时停在哪一栏，如 "tier:skeleton"
S.LedgerIconCache <- {};
S.LedgerTodo <- { At = -100.0, Count = 0 };

S.mountKeeper <- function()
{
    return "Mounts" in this && this.Mounts != null ? this.Mounts : null;
};

S.ledgerItemIcon <- function( _script )
{
    if (!(_script in this.LedgerIconCache))
    {
        local icon = "";
        try { icon = "ui/items/" + ::new("scripts/items/" + _script).getIcon(); } catch (e) {}
        this.LedgerIconCache[_script] <- icon;
    }
    return this.LedgerIconCache[_script];
};

S.ledgerResources <- function()
{
    if (!this.isActive())
        return this.plainResources();
    // tip：悬停说明，每行是 [小标题, 内容]
    local M = this.mountKeeper(), limit = this.reserveLimit(), over = this.get("Reserve") > limit, corpse = [
        ["用途", "征召和修补亡灵，喂养亡灵坐骑"],
        ["来源", "打赢战斗后自动封存，遗体越多收得越多"],
        ["不足", "受伤的常驻亡灵不再自动修补"],
        ["上限", limit + "，建古堡或占领城镇可提高"]
    ];
    if (M != null)
    {
        local quarters = M.getUndeadDailyQuarterUnits();
        if (quarters > 0) corpse.push(["每日", "亡灵坐骑消耗 " + (quarters / 4) + ["", ".25", ".5", ".75"][quarters % 4] + " 点"]);
    }
    if (over) corpse.push(["超额", "已超过上限，暂停收入"]);
    return [
        { icon = "skills/pale_corpse_shot.png", value = this.get("Reserve"), cap = " / " + limit, note = "防腐尸骸" + (over ? " · 超额" : ""), low = this.get("Reserve") < 5, tip = corpse },
        { icon = "ui/items/pale/jade.png", value = this.countItems("misc.pale_jade"), cap = "", note = "古代魂玉", low = false,
            tip = [["用途", "升阶、铭刻、精炼和尸妖王晋升"], ["来源", "清剿野外营地，攻下传奇地点，自建古堡定期产出"]] },
        { icon = "ui/items/pale/chain_item.png", value = this.countItems("misc.pale_chain"), cap = "", note = "缚魂锁链", low = false,
            tip = [["用途", "战后注魂或收编时花 1 根，也能召返阵亡的常驻亡灵"], ["来源", "开局 2 根，清剿野外营地，古堡缚魂锻台"]] },
        { icon = this.ledgerItemIcon("trade/salt_item"), value = this.countItems("misc.salt"), cap = "", note = "矿盐", low = false,
            tip = [["用途", "常驻亡灵的战前秘仪"], ["来源", "古堡盐窖，部分冥府军令"]] },
        { icon = this.ledgerItemIcon("loot/rf_geist_tear_item"), value = this.countItems("misc.rf_geist_tear"), cap = "", note = "幽灵之泪", low = false,
            tip = [["用途", "普通幽魂升阶"], ["来源", "击败幽灵和哀伤之母"]] },
        { icon = "ui/items/pale/gold_ingot.png", value = this.countItems("loot.pale_gold_ingot"), cap = " / " + this.countItems("misc.copper_ingots"), note = "金锭 / 铜锭", low = false,
            tip = [["用途", "金锭用于镀金和熔铸，铜锭用于打造锁链"], ["来源", "古堡金矿和冶炼厂，部分冥府军令"]] },
        { icon = "ui/icons/asset_money.png", value = ::World.Assets.getMoney(), cap = "", note = "克朗", low = false,
            tip = [["用途", "升阶、精炼和打造的费用"], ["来源", "合同、战利品和领地税收"]] }
    ];
};

// 其他起源只开放坐骑整备，顶栏换成普通物资
S.plainResources <- function()
{
    local a = ::World.Assets, stash = a.getStash();
    return [
        { icon = "ui/icons/asset_money.png", value = a.getMoney(), cap = "", note = "克朗", low = false },
        { icon = "ui/icons/asset_supplies.png", value = a.getArmorParts(), cap = "", note = "工具", low = false },
        { icon = "ui/icons/asset_medicine.png", value = a.getMedicine(), cap = "", note = "医药", low = false },
        { icon = "ui/icons/asset_food.png", value = a.getFood(), cap = "", note = "食物", low = false },
        { icon = "ui/icons/bag.png", value = stash.getNumberOfEmptySlots(), cap = " / " + stash.getCapacity(), note = "仓库空位", low = false }
    ];
};

// ---------------- 清单与详情页 ----------------

// 左边清单、右边详情卡。页面先 craftPage 开页，再 craftRow 逐条登记。
// 选项照常进 _screen.Options，行里的 opt 是它的序号，点下去走的还是原来的选项。
S.CraftPage <- null;

S.craftPage <- function( _screen, _note, _empty = "" )
{
    this.LastPageHint = "CRAFT";
    this.CraftPage = { note = _note, empty = _empty, news = "", rows = [] };
    _screen.Text = _note + (_empty == "" ? "" : "\n\n" + _empty);
};

// cost：[{ icon, name, need, have, tip }]；need：[{ text, ok, short }]，text 写成条件（“古堡 4 级”），short 显示在清单右侧。
// open = true 的条目缺材料也能点（只是进去看）
S.craftRow <- function( _screen, _row, _apply )
{
    local row = { opt = _screen.Options.len(), name = "", sub = "", icon = "", group = "", verb = "办理", state = "", off = "",
        kind = "", lore = "", stats = [], traits = [], cost = [], need = [], time = "", warn = "", open = false, lack = false };
    foreach (key, value in _row)
        row[key] <- value;
    row.name = this.stripBBCodeSimple(row.name);
    local short = "", missing = "";
    foreach (entry in row.need)
        if (!entry.ok)
        {
            row.off += (row.off == "" ? "" : "；") + "需要" + entry.text;
            if (short == "")
                short = entry.short;
        }
    foreach (pay in row.cost)
        if (pay.have < pay.need)
            missing += (missing == "" ? "还缺 " : " + ") + (pay.need - pay.have) + " " + pay.name;
    if (missing != "")
        row.off += (row.off == "" ? "" : "；") + missing;
    if (row.state == "")
        row.state = short != "" ? short : (missing != "" ? "材料不足" : (row.off != "" ? "暂不可用" : "可" + row.verb));
    if (row.open)
        row.off = "";
    this.CraftPage.rows.push(row);
    this.option(_screen, row.verb + "【" + row.name + "】", _apply, null, row.icon, row.off);
};

// 一名亡灵做成一条：兵种与等级、九项基础属性、已有特质。_more.traits 排在已有特质前面
S.unitRow <- function( _screen, _bro, _more, _apply )
{
    local unit = this.ledgerUnit(_bro), title = unit.kind + " · " + unit.level + " 级", row = { name = unit.name, icon = unit.icon, kind = title, sub = title, stats = [] }, traits = [];
    foreach (i, def in this.LedgerStats)
        row.stats.push({ icon = "ui/icons/" + def[2] + ".png", name = def[1], value = unit.stats[i] + "" });
    foreach (key, value in _more)
        row[key] <- value;
    if ("traits" in _more)
        traits.extend(_more.traits);
    if (unit.good.len() > 0)
        traits.push({ name = "正面特质", desc = unit.good.reduce(@(a, b) a + "、" + b), bad = false });
    if (unit.bad.len() > 0)
        traits.push({ name = "负面特质", desc = unit.bad.reduce(@(a, b) a + "、" + b), bad = true });
    row.traits <- traits;
    this.craftRow(_screen, row, _apply);
};

// 棺椁条目：等级、伤势与吞过的魂质
S.coffinCard <- function( _coffin, _more )
{
    local info = "棺椁 · " + _coffin.m.Level + " 级 · 伤势 " + ::Math.round(_coffin.m.Wounds) + "%";
    local card = { name = _coffin.m.Name, icon = "ui/items/" + _coffin.getIcon(), sub = info, kind = info, traits = this.petSouls(_coffin).map(@(i) { name = S.Souls[i].Name, desc = S.stripBBCodeSimple(S.Souls[i].Desc), bad = false }) };
    foreach (key, value in _more)
        card[key] <- value;
    return card;
};

S.craftChain <- @(_need) { icon = "ui/items/pale/chain_item.png", name = "缚魂锁链", need = _need, have = this.countItems("misc.pale_chain"), tip = "" };
S.craftSalt <- @(_need) { icon = this.ledgerItemIcon("trade/salt_item"), name = "矿盐", need = _need, have = this.countItems("misc.salt"), tip = "" };

// 常用材料条目
S.craftCost <- function( _reserve = 0, _money = 0, _jade = 0, _gold = 0 )
{
    local out = [];
    if (_reserve > 0) out.push({ icon = "skills/pale_corpse_shot.png", name = "防腐尸骸", need = _reserve, have = this.get("Reserve"), tip = "" });
    if (_jade > 0) out.push({ icon = "ui/items/pale/jade.png", name = "古代魂玉", need = _jade, have = this.countItems("misc.pale_jade"), tip = "" });
    if (_gold > 0) out.push({ icon = "ui/items/pale/gold_ingot.png", name = "金锭", need = _gold, have = this.countItems("loot.pale_gold_ingot"), tip = "" });
    if (_money > 0) out.push({ icon = "ui/icons/asset_money.png", name = "克朗", need = _money, have = ::World.Assets.getMoney(), tip = "" });
    return out;
};

// “名称：说明”拆成两段，详情卡里名称单独上色
S.craftTrait <- function( _line, _bad = false )
{
    local cut = _line.find("：");
    return cut == null ? { name = "", desc = _line, bad = _bad } : { name = _line.slice(0, cut), desc = _line.slice(cut + "：".len()), bad = _bad };
};

// ---------------- 登记地点 ----------------

S.ledgerDirections <- ["东", "东北", "北", "西北", "西", "西南", "南", "东南"];

S.ledgerSites <- function()
{
    local out = [], feet = ::World.State.getPlayer().getTile(), size = ::World.getMapSize();
    foreach (key, value in ::World.Flags.m)
    {
        if (typeof key != "string" || key.len() < 17 || key.find("Pale.Site.") != 0 || key.slice(key.len() - 4) != "Kind")
            continue;
        local part = ::split(key, ".");
        if (part.len() != 5)
            continue;
        local x = part[2].tointeger(), y = part[3].tointeger();
        if (x < 0 || y < 0 || x >= size.X || y >= size.Y)
            continue;
        local site = "Site." + x + "." + y + ".", tile = ::World.getTileSquare(x, y);
        local dx = tile.Pos.X - feet.Pos.X, dy = tile.Pos.Y - feet.Pos.Y, dist = feet.getDistanceTo(tile), dir = "";
        if (dist > 0)
        {
            local turn = ::atan2(dy, dx) / 0.7853982;
            dir = this.ledgerDirections[::Math.floor(turn + 8.5).tointeger() % 8] + "方";
        }
        local name = ::World.Flags.get("Pale." + site + "Name");
        local cleared = this.get(site + "Cleared") != 0, taken = this.get(site + "Recruited") != 0;
        out.push({
            x = x, y = y, kind = this.get(site + "Kind"), name = typeof name == "string" ? name : "无名地点",
            dist = dist, dir = dir, cleared = cleared, taken = taken, open = cleared && !taken, near = dist <= 2
        });
    }
    out.sort(@(a, b) a.open != b.open ? (a.open ? -1 : 1) : a.dist <=> b.dist);
    return out;
};

// 关上账簿，把大地图镜头移过去，再由前端在屏幕中央圈出那一格并写明地名（暂停时也看得到）
S.ledgerShowOnMap <- function( _x, _y )
{
    local tile = ::World.getTileSquare(_x, _y), name = "无名地点";
    foreach (site in this.ledgerSites())
        if (site.x == _x && site.y == _y)
            name = site.name;
    this.closeLedger();
    ::Time.scheduleEvent(::TimeUnit.Real, 350, @(_tile) ::World.getCamera().moveToPos(_tile.Pos), tile);
    ::Time.scheduleEvent(::TimeUnit.Real, 900, @(_name) ::World.State.getEventScreen().m.JSHandle.asyncCall("markPaleSite", _name), name);
};

// ---------------- 账簿翻页 ----------------

S.ledgerEvent <- function()
{
    local ev = ::World.Events.m.ActiveEvent;
    return ev != null && ev.getID() == this.CurrentEvent ? ev : null;
};

S.inLedger <- function()
{
    local ev = this.ledgerEvent();
    if (ev == null)
        return false;
    try { return ev.m.PaleCampMode; } catch (e) { return false; }
};

S.closeLedger <- function()
{
    local ev = this.ledgerEvent();
    if (ev == null || ev.m.ActiveScreen == null)
        return false;
    ev.m.ActiveScreen.Options.push({ Text = "", getResult = @(_event) 0 });
    ::World.Events.processInput(ev.m.ActiveScreen.Options.len() - 1);
    return true;
};

// 首页和名册的按钮直接翻到指定页面；页面自己仍会检查条件
S.LedgerGo <- {
    camp = null, x_roster = null, x_sites = null, x_reserve_pick = null, x_routes = null, refine = null,
    x_pale_hub = @(_ev, _unit, _arg) S.HubStart = _arg,
    x_mounts_prep = null, x_mount_repair = null,
    tier_branch = @(_ev, _unit, _arg) _ev.m.TierUnit = _unit,
    tier_confirm = function( _ev, _unit, _arg ) { _ev.m.TierUnit = _unit; _ev.m.TierBranch = _arg; },
    limb_pick = @(_ev, _unit, _arg) S.EmbalmUnit = _unit,
    x_graft = @(_ev, _unit, _arg) S.EmbalmUnit = _unit
};

S.ledgerGo <- function( _page, _unit, _arg )
{
    local ev = this.ledgerEvent();
    if (ev == null || !(_page in this.LedgerGo))
        return false;
    this.RosterUnit = _unit;
    this.LedgerView = _page == "x_roster" ? _arg : "";
    this.HubStart = "";
    local prepare = this.LedgerGo[_page];
    if (prepare != null)
        prepare(ev, _unit, _arg);
    ev.setScreen(ev.getScreen(_page));
    ::World.State.getEventScreen().show(ev);
    return true;
};

// ---------------- 今夜要务 ----------------

// Count 为 true 的才算进待办数字；其余只是提醒。Opt 是营地选项的开头文字，Go 是直接翻到的页面。
S.ledgerTasks <- function()
{
    local out = [], oath = this.oath(), M = this.mountKeeper();
    local add = function( _icon, _title, _sub, _count, _way, _button = "前往" )
    {
        local task = { icon = _icon, title = _title, sub = _sub, count = _count, button = _button, opt = "", go = "", unit = 0, arg = "" };
        foreach (k, v in _way)
            task[k] = v;
        out.push(task);
    };
    if (oath == this.Oath.None)
        add("skills/pale_soul_bind.png", "还没有立誓", "先看两条路线，再给导师加点", true, { go = "x_routes" }, "看路线");
    if (this.campStory() != "camp")
        add("skills/pale_lantern.png", "营中有异事", "守夜的人等着你拿主意", true, { opt = "处置营中异事" });
    local recall = ::World.Flags.getAsInt("Pale.Recall.Count"), convert = ::World.Flags.getAsInt("Pale.Convert.Count");
    if (recall > 0)
        add("skills/pale_mark_bound.png", recall + " 名亡灵的残魂还没散", "用缚魂锁链可以召返", true, { opt = "锁魂召返" });
    if (convert > 0)
        add("skills/pale_living_bond_status.png", convert + " 名阵亡弟兄可以回收", "转为常驻亡灵", true, { opt = "阵亡回收" });
    local bound = this.soulboundPending().len();
    if (bound > 0)
        add("skills/pale_shackle.png", bound + " 名锁魂者等待收编", "战后缚得", true, { opt = "锁魂者待收编" });
    local pet = this.mainPet();
    if (pet != null && pet.m.PaleID == this.get("StarterID"))
    {
        if (this.get("BannerReward") != 0)
            add("skills/pale_banner.png", "可以授予第三面残旗", "荒坟守卫已完成考验", true, { opt = "授予荒坟守卫第三面残旗" });
        if (this.get("GuardWins") >= this.GuardWinsNeeded && this.petGet(pet, "Promoted") == 0)
        {
            local enough = this.countItems("misc.pale_jade") >= 2;
            add("skills/pale_wight_order.png", "荒坟守卫可晋升尸妖王", enough ? "消耗 2 枚古代魂玉" : "还缺 " + (2 - this.countItems("misc.pale_jade")) + " 枚古代魂玉",
                enough, enough ? { opt = "用 2 枚古代魂玉将荒坟守卫晋升" } : {});
        }
        else if (oath == this.Oath.None && this.petGet(pet, "Promoted") == 0)
            add("skills/pale_soul_guard.png", "带荒坟守卫参战", "胜 " + this.GuardWinsNeeded + " 仗，再备 2 枚古代魂玉可晋升", false, {});
    }
    if (oath == this.Oath.None && this.ledgerSites().len() == 0)
        add("skills/pale_grave_pact_status.png", "打赢第一仗", "战场会自动登记，立誓后可征召", false, {});
    if (this.canUseTierSystem())
    {
        local units = this.tierLedgerTargets(), able = 0;
        foreach (bro in units)
            if (this.tierLacks(bro).len() == 0)
                ++able;
        if (able > 0)
            add("skills/pale_jade_undying_status.png", able + " 名亡灵可以升阶", "等级和材料都够了", true, { go = "x_roster", arg = "ready" });
        else if (units.len() > 0)
            add("skills/pale_jade_undying_status.png", units.len() + " 名亡灵等级已够升阶", "还缺" + this.tierLacks(units[0]).reduce(@(a, b) a + "、" + b), false, { go = "x_roster", arg = "ready" });
    }
    if ("castles" in this)
        foreach (town in this.castles())
        {
            if (!this.castleHas(town, "pale_soul_furnace"))
                continue;
            local ready = this.uiReadForgeSlotsReadOnly(town, this.worldHours()).filter(@(_, slot) slot.ready).len();
            if (ready > 0)
                add("skills/pale_inscription_status.png", "魂炉有 " + ready + " 件完工", town.getName(), true, { go = "x_pale_hub", arg = "dashboard:forge" });
        }
    if (M != null)
    {
        local pending = M.getPending().len(), carrion = M.getCarrion().len();
        if (pending > 0)
            add("skills/pale_mounted_status.png", pending + " 件坐骑或鞍甲待领取", "仓库腾出空位后可领", true, { opt = "坐骑整备" });
        if (carrion > 0)
            add("skills/pale_mount_devour.png", carrion + " 匹阵亡坐骑待收殓", "过几天就无法收殓了", true, { opt = "坐骑整备" });
        local idle = this.idleMounts();
        if (idle.len() > 0)
            add("skills/pale_mounted_dismounted.png", idle.len() + " 匹坐骑没有骑手", idle.slice(0, ::Math.min(3, idle.len())).reduce(@(a, b) a + "、" + b), false, { opt = "坐骑整备" });
    }
    local hurt = this.injuredCompanionPets().len();
    if (hurt > 0)
        add("skills/pale_marrow_paste.png", hurt + " 只宠物带着永久伤", this.PetInjuryCureCost + " 点防腐尸骸治一处", false, { opt = "宠物祛伤" });
    if (oath != this.Oath.None)
        foreach (site in this.ledgerSites())
            if (site.open)
            {
                local ready = site.near && this.get("Reserve") >= this.recruitCost();
                add("skills/pale_grave_pact_status.png", "可征召地点：" + site.name, site.near ? (ready ? "就在脚下" : "就在脚下，防腐尸骸不足") : site.dir + " " + site.dist + " 格", false,
                    ready ? { opt = "征召常驻亡灵" } : { go = "map", unit = site.x, arg = "" + site.y }, ready ? "征召" : "看地图");
                break;
            }
    return out;
};

S.idleMounts <- function()
{
    local M = this.mountKeeper(), out = [];
    if (M != null)
        foreach (entry in M.Content.stashMountItems())
            if (M.isKnown(entry.Record) && !entry.Record.Wreck)
                out.push(M.Mounts[entry.Record.Mount].Name);
    return out;
};

// 顶栏按钮上的数字。顶栏刷新很频繁，两秒内只算一次
S.ledgerTodoCount <- function()
{
    local now = ::Time.getRealTimeF();
    if (now - this.LedgerTodo.At < 2.0)
        return this.LedgerTodo.Count;
    this.LedgerTodo.At = now;
    try { this.LedgerTodo.Count = this.ledgerTasks().filter(@(_, t) t.count).len(); }
    catch (e) { this.LedgerTodo.Count = 0; ::logError("[PaleSovereign] 待办数字: " + e); }
    return this.LedgerTodo.Count;
};

// ---------------- 首页 ----------------

S.LockOath <- "先立誓";
S.LockRoute <- "先立誓（勇士路线）";
S.LockUndead <- "还没有常驻亡灵";

// 立誓前的首页：能办的逐条列出，锁着的按开放条件收成三行
S.ledgerStart <- function( _groups )
{
    local out = { routes = [], now = [], later = [], locked = 0 }, names = { oath = [], undead = [], place = [] }, route = 0;
    foreach (group in _groups)
        foreach (item in group.items)
        {
            if (item.off == "")
            {
                out.now.push(item);
                continue;
            }
            ++out.locked;
            if (item.off == this.LockRoute)
                ++route;
            else
                names[item.off == this.LockOath ? "oath" : item.off == this.LockUndead ? "undead" : "place"].push(item.name);
        }
    foreach (row in [["oath", "立誓后"], ["undead", "有常驻亡灵后"], ["place", "有对应地点后"]])
    {
        local text = names[row[0]].len() == 0 ? "" : names[row[0]].reduce(@(a, b) a + "、" + b);
        if (row[0] == "oath" && route > 0)
            text += (text == "" ? "" : "，") + "所选路线另有 " + route + " 项";
        if (text != "")
            out.later.push({ when = row[1], what = text });
    }
    local more = this.ScourgeCombatLimit - this.CombatLimit;
    foreach (i, side in this.ledgerRoutes())
        out.routes.push({ name = side.name, art = side.art, desc = "点开对比两条路线。只供阅读，不会立誓。", off = "", go = "x_routes", opt = -1, unit = 0, arg = "",
            lines = i == 0 ? ["养一名主力勇士", "常驻亡灵可逐级升阶"] : ["人多势众，每场多上 " + more + " 人", "收编敌方精锐"] });
    return out;
};

// 两条路线对比。[小标题, 内容, 语气]：hot 重点，no 不能做
S.ledgerRoutes <- function()
{
    return [
        { name = "亡灵勇士", art = "ui/events/pale/crown.jpg", sub = "喜欢精兵、想慢慢养一名主力，选这条", rows = [
            ["每场上阵", this.CombatLimit + " 人", "hot"],
            ["主要玩法", "勇士吞下强敌的魂，越战越强", ""],
            ["常驻亡灵", this.TierCost.Level + " 级起可升阶，共 " + this.TierBranches.len() + " 个分支", ""],
            ["战后尸骸", "遗体数 ÷ 3，有防腐师时 ÷ 2", ""],
            ["法杖蜕变", "骸骨权杖，魂火敲击伤害大增", ""],
            ["不能做", "用尸弹、收编敌方精锐", "no"],
            ["立誓特技", "支配亡灵（第一个路线特技）", "hot"]
        ] },
        { name = "亡灵天灾", art = "ui/events/pale/conquest_recruit.jpg", sub = "喜欢人海、想靠尸体和法术压垮敌人，选这条", rows = [
            ["每场上阵", this.ScourgeCombatLimit + " 人", "hot"],
            ["主要玩法", "尸弹砸出尸体，再把它们复活", ""],
            ["常驻亡灵", "用死灵精炼强化，最多 " + this.ScourgeRefineMax + " 阶", ""],
            ["战后尸骸", "遗体数 ÷ 2，有防腐师时收三分之二", ""],
            ["法杖蜕变", "千魂法杖，衰弱术更远更省", ""],
            ["不能做", "常驻亡灵升阶、勇士吞魂", "no"],
            ["立誓特技", "钢铁之躯（第一个路线特技）", "hot"]
        ] }
    ];
};

S.buildLedgerHome <- function()
{
    local ev = this.ledgerEvent(), texts = [], used = {}, oath = this.oath(), M = this.mountKeeper();
    foreach (option in ev.m.ActiveScreen.Options)
        texts.push(option.Text);
    local find = function( _prefix )
    {
        foreach (i, text in texts)
            if (text.find(_prefix) == 0)
            {
                used[i] <- true;
                return i;
            }
        return -1;
    };
    local groups = [];
    local group = function( _name, _note ) { groups.push({ name = _name, note = _note, items = [] }); };
    // _way：选项开头文字，或 { go, arg }；_off：选项不在时显示的原因，空字符串表示整条不出现
    local entry = function( _way, _name, _sub, _icon, _off, _desc, _more = null )
    {
        local item = { name = _name, sub = _sub, icon = _icon, desc = _desc, off = "", opt = -1, go = "", arg = "", cost = "", costIcon = "", badge = 0, short = false };
        if (typeof _way == "table")
        {
            item.go = _way.go;
            item.arg = _way.arg;
            if (_off != "")
                item.off = _off;
        }
        else
        {
            item.opt = find(_way);
            if (item.opt < 0)
            {
                if (_off == "")
                    return;
                item.off = _off;
            }
        }
        if (_more != null)
            foreach (k, v in _more)
                item[k] = v;
        groups[groups.len() - 1].items.push(item);
    };

    local corpse = "skills/pale_corpse_shot.png", reserve = this.get("Reserve");
    local undead = this.undead(), permanent = undead.filter(@(_, b) !S.isSoulbound(b)), bound = undead.len() - permanent.len();
    local pet = this.mainPet(), spare = this.reservePet();
    local price = @(_n) { cost = "" + _n, costIcon = corpse, short = reserve < _n };

    if (oath == this.Oath.Scourge)
    {
        group("锁魂者", "名册 " + bound + " 名");
        entry("检阅锁魂者", "检阅锁魂者", "属性、破限、职业特技树", "skills/pale_mark_bound.png", "", "查看全部锁魂者的属性、天赋星、破限状态与装备，以及 5 职业完整特技树。");
        entry("锁魂者破限", "锁魂者破限", "用古代魂玉补全残魂", "skills/pale_breakthrough_status.png", "还没有锁魂者", "消耗古代魂玉分两阶补全一名锁魂者的残魂，提高属性并获得特技点。");
        entry("册封魂玉统领", "魂玉统领", "册封统领，切换光环", "skills/pale_jade_leader_status.png", "还没有常驻亡灵", "用 " + this.LeaderCost + " 枚古代魂玉和 " + this.LeaderCrownCost + " 克朗，把一名 " + this.LeaderLevel + " 级以上的常驻亡灵册封为带光环的统领。锁魂者不能册封。");
        entry("打造缚魂镣铐", "缚魂镣铐", "常驻亡灵的防护饰品", "skills/pale_shackle.png", "缺缚魂锁链或珍宝材料", "用 1 根缚魂锁链加珍宝打造。常驻亡灵佩戴后魔法抗性 +20%，免疫强行击退、拖拽与换位。");
        entry("死灵精炼", "死灵精炼", "强化普通常驻亡灵", "skills/pale_dominion.png", "还没有普通常驻亡灵", "用古代魂玉、克朗和防腐尸骸逐阶强化常驻亡灵，每名最多 " + this.ScourgeRefineMax + " 阶。锁魂者不能精炼。");
    }
    else
    {
        // 立誓前这一组全部锁着，原因统一写立誓，不提后面才轮到的条件
        local lock = @(_why) oath == S.Oath.None ? S.LockRoute : _why;
        group("勇士", pet == null ? "空棺" : "吞魂 " + this.petGet(pet, "Devours") + " / " + this.devourCap(pet));
        entry("检阅亡灵勇士", "检阅勇士", "属性、魂质、装备", "skills/pale_soul_guard.png", lock("先立誓"), "查看全部亡灵宠物的属性、已吞魂质与装备，以及完整的可缚之魂图鉴。");
        entry("魂玉铭刻", "魂玉铭刻", "铭刻与灵阶突破", "skills/pale_inscription_status.png", lock("导师身旁没有勇士"), "把古代魂玉磨成铭文刻进勇士的骨头，或突破灵阶。");
        entry("剥离吞魂", "剥离吞魂", "取下一条已吞的魂", "skills/pale_chain.png", lock(pet == null ? "导师身旁没有勇士" : "勇士还没有吞过魂"), "取下勇士身上一条已吞的魂，返还 1 次吞魂次数。",
            { cost = "" + this.StripSoulCost, costIcon = "ui/icons/asset_money.png", short = ::World.Assets.getMoney() < this.StripSoulCost });
        entry("双生魂链", "双生魂链", "候补借魂或替战", "skills/pale_void_duality.png", lock(pet == null ? "导师身旁没有勇士" : "需要先登记候补棺椁"), "用缚魂锁链连起勇士与候补棺椁：候补把第 1 个魂质借给勇士，或在勇士倒下时接替上场。");
        local coffins = 0;
        foreach (i, text in texts)
            if (text.find("登记候补 ") == 0)
            {
                used[i] <- true;
                ++coffins;
            }
        if (spare != null)
            entry("让候补换到", "候补上阵", spare.m.Name, "skills/pale_soul_bind.png", lock("先立誓"), "让候补棺椁换到导师身边，原来的勇士退为候补。");
        else
            entry({ go = "x_reserve_pick", arg = "" }, "登记候补", "仓库里有 " + coffins + " 口棺椁", "skills/pale_soul_bind.png", coffins == 0 ? lock("仓库里没有另一口棺椁") : "", "从仓库里挑一口棺椁登记为候补，之后可以换位或结成双生魂链。");
    }

    group("编制", "常驻 " + permanent.len() + " · 编制 " + ::World.getPlayerRoster().getSize() + " / " + ::World.Assets.getBrothersMax());
    entry({ go = "x_roster", arg = "" }, "亡灵名册", "等级、秘仪、坐骑与升阶条件", "ui/perk_groups/pale_undead_zombie.png", undead.len() == 0 ? this.LockUndead : "", "一页看完全部亡灵的等级、伤势、秘仪、坐骑与升阶条件，选中后直接办理。");
    if (oath == this.Oath.Champion)
    {
        find("常驻亡灵升阶");
        local able = this.tierLedgerTargets().filter(@(_, b) S.tierLacks(b).len() == 0).len();
        entry({ go = "x_roster", arg = "ready" }, "升阶秘仪", this.TierCost.Level + " 级以上可重铸形骸", "skills/pale_jade_undying_status.png", undead.len() == 0 ? "还没有常驻亡灵" : "", "挑选等级已够的亡灵，对比各分支升阶前后的属性，再决定走哪条路。", { badge = able });
    }
    else if (oath == this.Oath.Scourge)
        entry("炼化常驻亡灵", "炼化换玉", "把老兵炼成古代魂玉", "skills/pale_soulfire_lock.png", "没有 " + this.RefineLevel + " 级以上的亡灵", "把 " + this.RefineLevel + " 级以上的常驻亡灵投入魂火，换取古代魂玉。炼化后躯壳化为骨渣，无法挽回。");
    entry("肢体替换", "肢体替换", "移除 1 个负面特质", "skills/pale_rite_tendon.png", this.LockUndead, "换掉一名亡灵身上朽坏的部位，移除 1 个负面特质。", price(this.limbCost()));
    entry("优质拼装", "优质拼装", "注入 1 个正面特质", "skills/pale_rite_armor.png", this.LockUndead, "拼进一副上好的防腐尸骸，随机获得 1 个正面特质。每名限 " + this.GraftLimit + " 次。", price(this.graftCost()));
    entry("生前契约", "生前契约", "把伤残老兵转为亡灵", "skills/pale_living_bond_status.png", oath == this.Oath.None ? this.LockOath : "没有够格的伤残老兵", "带永久伤、击杀数大于 " + this.RitualMinKills + " 的活人弟兄可以转为低阶常驻亡灵：永久伤全部清除，继承 1 个生前特质。");

    if ("CaptureCamp" in this)
    {
        local n=::HumanSlaveCapture.countCaptives();
        entry({go="x_acquisition",arg=""},"俘虏与驯兽","俘虏 " + n + " 名 · 伙伴去向","skills/tame_ac.png","",
            "核对战后收容，招募活人或转化行尸，检阅活兽、棺椁和已上鞍的伙伴。", {badge=n});
    }

    group("辎重", M == null ? "" : "坐骑 " + (M.countMountsBy(true) + M.countMountsBy(false)));
    local idle = this.idleMounts().len();
    entry("坐骑整备", "坐骑整备", idle > 0 ? idle + " 匹没有骑手" : "配骑、鞍甲与步战切换", "skills/pale_mounted_status.png", "坐骑系统没有载入", "给名册弟兄、亡灵棺椁分配坐骑与鞍甲，确认前都可以取消。", { badge = idle });
    entry("尸骸工坊", "尸骸工坊", "急修、拆解、骨髓膏、造骑", "skills/pale_marrow_paste.png", this.LockOath, "把防腐尸骸用在急修、拆解、强化和制作亡灵坐骑上。");
    local site = this.localSite(0, true);
    entry("征召常驻亡灵", "征召亡灵", site == null ? "" : site.Name, "skills/pale_summon_skeleton.png",
        oath == this.Oath.None ? this.LockOath : (site == null ? "附近没有登记地点" : (this.get(site.Key + "Recruited") != 0 ? "这处地点已经征召过" : (reserve < this.recruitCost() ? "防腐尸骸不足" : "名册已满"))),
        "站在登记地点 2 格以内，可以从那里征召一名常驻亡灵，每处限 1 次。", price(this.recruitCost()));
    local open = this.ledgerSites();
    entry({ go = "x_sites", arg = "" }, "登记地点", open.filter(@(_, s) s.open).len() + " 处还能征召", "skills/pale_grave_pact_status.png", open.len() == 0 ? "还没有登记过地点" : "", "列出全部登记过的战场与遗址，看距离和方位，点一下就在大地图上找到它。");
    local forts = "castles" in this ? this.castles() : [];
    entry("踏入古堡工事", "亡灵古堡", "踏入古堡工事", "skills/pale_amb_castle.png", forts.len() == 0 ? "还没有自己的古堡" : "不在古堡旁边", "打理古堡的魂炉、盐窖、军营与献祭坑。");
    entry("亡者之城", "亡者之城", "检阅死卒", "skills/pale_barrow_dread_status.png", "", "检阅被占领城镇里的死卒，征召骸骨。");
    if (oath == this.Oath.Champion)
        entry("打造缚魂镣铐", "缚魂镣铐", "常驻亡灵的防护饰品", "skills/pale_shackle.png", "", "用 1 根缚魂锁链加珍宝打造。常驻亡灵佩戴后魔法抗性 +20%，免疫强行击退、拖拽与换位。");

    group("典籍", "");
    entry("冥府总览", "冥府总览", "资源、倒计时、随从", "skills/pale_crusader_blessing.png", "", "查看战团全局状态：资源、倒计时、专属随从。");
    if (oath == this.Oath.Champion)
    {
        entry({ go = "x_pale_hub", arg = "tier:skeleton" }, "升阶图谱", "4 系 27 分支", "skills/pale_breakthrough_status.png", "", "查看骷髅、弓手、行尸、幽魂四系全部升阶分支的属性与技能。");
        local owned = 0, total = 0;
        try { local codex = this.buildSoulCodexData(this.collectAllUndeadPets(), pet, spare); owned = codex.ownedCount; total = codex.total; } catch (e) {}
        entry({ go = "x_pale_hub", arg = "pet:codex" }, "可缚之魂", "已得 " + owned + " / " + total, "skills/pale_mark_soul_elite.png", "", "查看全部可缚之魂、对应的敌人与效果。");
    }
    else if (oath == this.Oath.Scourge)
        entry({ go = "x_pale_hub", arg = "soulbound:compendium" }, "锁魂图谱", "5 职业与可锁敌种", "skills/pale_sb_eternal_legion.png", "", "查看锁魂者 5 职业的特技树，以及哪些敌人能锁成哪一职业。");
    entry({ go = "x_pale_hub", arg = "dashboard:rites" }, "秘仪与魂炉", "剩余场数、工期", "skills/pale_embalm_rite_status.png", "", "查看每名亡灵身上秘仪的剩余场数，以及各座魂炉的工期。");
    entry({ go = "x_pale_hub", arg = "intel:crusaders" }, "圣教军情", "圣廷动向与传奇圣器", "skills/pale_crusader_bane_undead.png", "", "查看净世圣教军的阶段、营地与巡逻规模，以及 9 件传奇圣器的收集情况。");

    // 今夜要务：对应的选项不在就只显示文字；其余没归类的选项都列在这里，不会丢入口
    local tasks = this.ledgerTasks(), todo = 0;
    foreach (task in tasks)
    {
        task.opt = task.opt == "" ? -1 : find(task.opt);
        if (task.count)
            ++todo;
    }
    find("离开营地");
    foreach (i, text in texts)
        if (!(i in used) && text != "")
        {
            local cut = text.find("[[DESC:");
            tasks.push({ icon = "skills/pale_dead_command.png", title = cut == null ? text : text.slice(0, cut), sub = "", count = false, button = "办理", opt = i, go = "", unit = 0, arg = "" });
        }

    local hero = { title = "勇士", note = spare == null ? "候补：无" : "候补：" + spare.m.Name, icon = "ui/perk_groups/pale_undead_skeleton.png", name = "空棺", sub = "导师身旁没有勇士", souls = [], slots = 0, pct = 0, bar = "" };
    if (pet != null)
    {
        local short = "";
        try { short = ::BGP.NecroPet.TypeDefs[pet.getType()].Short; hero.icon = "ui/items/" + pet.getIcon(); } catch (e) {}
        foreach (kind in [["skeleton", "skeleton"], ["zombie", "zombie"], ["draugr", "zombie"], ["ghost", "ghost"], ["banshee", "ghost"]])
            if (short.find(kind[0]) != null)
            {
                hero.icon = "ui/perk_groups/pale_undead_" + kind[1] + ".png";
                break;
            }
        hero.name = pet.m.Name;
        if (pet.m.PaleID == this.get("StarterID") && this.petGet(pet, "Promoted") == 0)
        {
            hero.sub = "并肩胜仗 " + this.get("GuardWins") + " / " + this.GuardWinsNeeded;
            hero.pct = ::Math.min(100, this.get("GuardWins") * 100 / this.GuardWinsNeeded);
        }
        else
        {
            hero.sub = pet.m.Level + " 级 · 伤势 " + ::Math.round(pet.m.Wounds) + "%";
            hero.pct = ::Math.max(0, 100 - ::Math.round(pet.m.Wounds));
        }
        for (local i = 1; i < this.Souls.len(); ++i)
            if (this.petGet(pet, "Species." + i) != 0)
                hero.souls.push({ icon = this.Souls[i].Icon + ".png", name = this.Souls[i].Name });
        hero.slots = oath == this.Oath.Champion ? ::Math.max(0, this.devourCap(pet) - this.petGet(pet, "Devours")) : 0;
    }
    return { groups = groups, tasks = tasks, todo = todo, hero = hero, story = this.ledgerStory(), oath = this.OathNames[oath], start = oath == this.Oath.None ? this.ledgerStart(groups) : null };
};

S.ledgerStory <- function()
{
    return [
        "旧棺静静停在火光之外，盐袋与锁链各安其位。两条道路尚未落定，账簿上还留着大片空白。",
        "铜箍紧锁的旧棺里传来低沉的共鸣。你翻开染血的账簿，清点着为铸就不朽勇士而筹备的一切。",
        "营地边缘弥漫着粗盐与防腐药草的气味。你翻开厚重的名册，清点着随时准备淹没战场的亡者储备。"
    ][this.oath()];
};

// ---------------- 名册与升阶对比 ----------------

// 指定分支还缺什么；空数组表示该分支现在就能升
S.tierBranchLacks <- function( _bro, _branchKey )
{
    local bg = this.getUndeadBackground(_bro), out = [];
    if (_bro.getLevel() < this.TierCost.Level)
        out.push(" " + (this.TierCost.Level - _bro.getLevel()) + " 级");
    local cost = this.tierCostFor(_branchKey, bg != null && bg.m.PaleGhost);
    if (cost.Jade > 0 && this.countItems("misc.pale_jade") < cost.Jade)
        out.push("古代魂玉");
    if (cost.GeistTear > 0 && this.countItems("misc.rf_geist_tear") < cost.GeistTear)
        out.push("幽灵之泪");
    if (cost.Reserve > 0 && this.get("Reserve") < cost.Reserve)
        out.push("防腐尸骸");
    if (cost.Money > 0 && ::World.Assets.getMoney() < cost.Money)
        out.push("克朗");
    return out;
};

// 升阶还缺什么；只要任一可选分支材料齐全就返回空数组
S.tierLacks <- function( _bro )
{
    local bg = this.getUndeadBackground(_bro);
    if (bg == null)
        return ["无法升阶"];
    local choices = this.tierChoicesFor(bg);
    if (choices.len() == 0)
        return [];
    local best = null;
    foreach (key in choices)
    {
        local lacks = this.tierBranchLacks(_bro, key);
        if (lacks.len() == 0)
            return [];
        if (best == null || lacks.len() < best.len())
            best = lacks;
    }
    return best != null ? best : [];
};

S.LedgerStats <- [["Hitpoints", "生命值", "health"], ["Stamina", "疲劳值上限", "fatigue"], ["Bravery", "决心", "bravery"], ["Initiative", "主动值", "initiative"], ["MeleeSkill", "近战技能", "melee_skill"], ["RangedSkill", "远程技能", "ranged_skill"],
    ["MeleeDefense", "近战防御", "melee_defense"], ["RangedDefense", "远程防御", "ranged_defense"], ["ActionPoints", "行动点", "action_points"]];

S.ledgerPromotionCostFor <- function( _branchKey, _ghost = false )
{
    local cost = this.tierCostFor(_branchKey, _ghost);
    local out = [];
    if (cost.Jade > 0)
        out.push({ icon = "ui/items/pale/jade.png", name = "古代魂玉", need = cost.Jade, have = this.countItems("misc.pale_jade") });
    if (cost.GeistTear > 0)
        out.push({ icon = this.ledgerItemIcon("loot/rf_geist_tear_item"), name = "幽灵之泪", need = cost.GeistTear, have = this.countItems("misc.rf_geist_tear") });
    if (cost.Reserve > 0)
        out.push({ icon = "skills/pale_corpse_shot.png", name = "防腐尸骸", need = cost.Reserve, have = this.get("Reserve") });
    if (cost.Money > 0)
        out.push({ icon = "ui/icons/asset_money.png", name = "克朗", need = cost.Money, have = ::World.Assets.getMoney() });
    return out;
};

S.ledgerBranch <- function( _key )
{
    local b = this.TierBranches[_key], sp = this.TierStatSpread, ghost = "Ghost" in b && b.Ghost;
    local ranges = {
        Hitpoints = this.branchStatRange(b, "Hitpoints", 0, sp.Hitpoints, 10),
        Stamina = this.tierStaminaRangeFor(b),
        Bravery = this.statRange("Bravery" in b ? b.Bravery : (b.Tier == 2 ? 90 : 100), sp.Bravery, 1),
        Initiative = this.branchStatRange(b, "Initiative", 4, sp.Initiative, 1),
        MeleeSkill = this.branchStatRange(b, "MeleeSkill", 1, sp.MeleeSkill, 1),
        RangedSkill = ghost ? [0, 0] : this.statRange("RangedSkill" in b ? b.RangedSkill : (b.Skeleton ? 31 : 29), sp.RangedSkill, 1),
        MeleeDefense = this.branchStatRange(b, "MeleeDefense", 2, sp.MeleeDefense, -10),
        RangedDefense = ghost ? [999, 999] : this.branchStatRange(b, "RangedDefense", 3, sp.RangedDefense, 0),
        ActionPoints = [b.Stats[5], b.Stats[5]]
    };
    local stats = [], skills = [];
    foreach (row in this.LedgerStats)
        stats.push(ranges[row[0]]);
    foreach (key in b.Skills)
        skills.push({ name = this.TierTalents[key].Name, desc = this.stripBBCodeSimple(this.TierTalents[key].Description) });
    local costList = this.ledgerPromotionCostFor(_key, ghost);
    local affordable = true;
    local costText = "";
    foreach (c in costList)
    {
        if (c.have < c.need)
            affordable = false;
        local shortName = c.name == "古代魂玉" ? "古代魂玉" : (c.name == "防腐尸骸" ? "防腐尸骸" : c.name);
        costText += (costText == "" ? "" : " + ") + c.need + " " + shortName;
    }
    local giftMount = null;
    local M = this.mountKeeper();
    if ("MountGift" in b && M != null && b.MountGift in M.Mounts)
    {
        local md = M.Mounts[b.MountGift];
        giftMount = { id = md.ID, name = md.Name, tier = md.Tier, icon = "ui/items/" + md.Icon };
    }
    return {
        key = _key, name = b.Name, tier = b.Tier, icon = "ui/backgrounds/pale_" + _key + ".png",
        desc = b.Description, stats = stats, skills = skills,
        cavalry = this.isCavalryBranch(_key),
        cost = costList, costText = costText, affordable = affordable, giftMount = giftMount
    };
};

// 特质的效果文字；没有写数值的特质用描述代替
S.traitText <- function( _trait )
{
    local out = "";
    try
    {
        foreach (line in _trait.getTooltip())
            if (line.id >= 10 && line.type == "text" && typeof line.text == "string")
                out += (out == "" ? "" : "；") + this.stripBBCodeSimple(line.text);
    }
    catch (e) { out = ""; }
    return out == "" ? this.stripBBCodeSimple(_trait.getDescription()) : out;
};

S.ledgerUnit <- function( _bro )
{
    local bg = this.getUndeadBackground(_bro), flags = _bro.getFlags(), M = this.mountKeeper(), level = _bro.getLevel(), base_ = _bro.getBaseProperties();
    local unit = {
        id = _bro.getID(), name = this.stripBBCodeSimple(_bro.getName()), kind = "", family = "zombie", tier = 0, level = level, xp = 0, portrait = "", icon = "ui/backgrounds/pale_zombie.png",
        hp = _bro.getHitpoints(), hpMax = _bro.getHitpointsMax(), fielded = false, rites = [], mount = null,
        status = "none", note = "", lacks = [], choices = [], stats = [], newLevel = 0,
        bad = [], good = [], traits = [], grafts = this.graftCount(_bro), graftCap = this.GraftLimit, canGraft = false
    };
    try { local place = _bro.getPlaceInFormation(); unit.fielded = place >= 0 && place < 18; } catch (e) {}
    try { unit.portrait = _bro.getImagePath(); } catch (e) {}
    local next = level < ::Const.LevelXP.len() ? ::Const.LevelXP[level] : 0, last = ::Const.LevelXP[::Math.min(level, ::Const.LevelXP.len()) - 1];
    unit.xp = next > last ? ::Math.max(0, ::Math.min(100, (_bro.getXP() - last) * 100 / (next - last))) : 100;
    foreach (row in this.LedgerStats)
        unit.stats.push(::Math.round(base_[row[0]]));
    foreach (rite in this.Rites)
        if (this.riteCharges(_bro, rite.Key) > 0)
            unit.rites.push({ name = rite.Name, icon = rite.Icon, left = this.riteCharges(_bro, rite.Key) });
    foreach (trait in this.pureTraits(_bro))
    {
        local bad = this.isNegativeUndeadTrait(trait.getID());
        (bad ? unit.bad : unit.good).push(trait.getName());
        unit.traits.push({ name = trait.getName(), icon = trait.getIcon(), desc = this.traitText(trait), bad = bad });
    }
    unit.canGraft = unit.grafts < this.GraftLimit && this.graftCandidates(_bro).len() > 0;
    if (M != null)
    {
        local record = M.getBoundRecord(_bro);
        if (record != null && M.isKnown(record))
            unit.mount = { name = M.Mounts[record.Mount].Name + (record.Wreck ? "（残骸）" : ""), icon = "ui/items/" + M.Mounts[record.Mount].Icon };
    }
    if (this.isSoulbound(_bro))
    {
        local cls = flags.get("PaleSoulbound");
        unit.family = "soulbound";
        unit.kind = "锁魂者" + (typeof cls == "string" && cls in this.SoulboundClasses ? " · " + this.SoulboundClasses[cls].Name : "");
        unit.icon = "ui/backgrounds/pale_sb_" + cls + ".png";
        unit.note = "锁魂者不升阶";
        return unit;
    }
    if (bg == null)
    {
        try { unit.kind = _bro.getBackground().getNameOnly(); } catch (e) {}
        return unit;
    }
    unit.tier = bg.m.PaleTier;
    unit.family = bg.m.PaleGhost ? "ghost" : (bg.m.PaleRanged ? "archer" : (bg.m.PaleSkeleton ? "skeleton" : "zombie"));
    unit.kind = bg.getNameOnly();
    unit.icon = "ui/backgrounds/pale_" + (unit.tier > 1 ? bg.m.PaleBranch : (unit.family == "archer" ? "skeleton_archer" : unit.family)) + ".png";
    if (!this.canUseTierSystem())
    {
        unit.note = level >= this.RefineLevel && this.oath() == this.Oath.Scourge ? "可炼化换玉" : "";
        return unit;
    }
    if (unit.tier >= 3 || unit.tier < 1)
    {
        unit.status = "max";
        unit.note = "已到高阶";
        return unit;
    }
    foreach (key in this.tierChoicesFor(bg))
        unit.choices.push(this.ledgerBranch(key));
    unit.newLevel = this.tierNewLevel(_bro, bg);
    unit.lacks = this.tierLacks(_bro);
    if (level < this.TierCost.Level)
    {
        unit.status = "level";
        unit.note = "差 " + (this.TierCost.Level - level) + " 级";
    }
    else
    {
        unit.status = unit.lacks.len() == 0 ? "ready" : "short";
        unit.note = unit.lacks.len() == 0 ? "可升阶" : "缺" + unit.lacks.reduce(@(a, b) a + "、" + b);
    }
    return unit;
};

S.ledgerPromotionCost <- function( _ghost )
{
    local cost = this.TierCost, out = [{ icon = "ui/items/pale/jade.png", name = "古代魂玉", need = cost.Jade, have = this.countItems("misc.pale_jade") }];
    if (_ghost)
        out.push({ icon = this.ledgerItemIcon("loot/rf_geist_tear_item"), name = "幽灵之泪", need = 1, have = this.countItems("misc.rf_geist_tear") });
    else
        out.push({ icon = "skills/pale_corpse_shot.png", name = "防腐尸骸", need = this.tierReserveCost(), have = this.get("Reserve") });
    out.push({ icon = "ui/icons/asset_money.png", name = "克朗", need = cost.Money, have = ::World.Assets.getMoney() });
    return out;
};

S.buildLedgerRoster <- function()
{
    local units = this.undead().map(@(b) S.ledgerUnit(b)), rank = { ready = 0, short = 1, level = 2, none = 3, max = 4 };
    units.sort(@(a, b) rank[a.status] != rank[b.status] ? rank[a.status] <=> rank[b.status] : b.level <=> a.level);
    return { units = units, need = this.TierCost.Level, view = this.LedgerView, pick = this.RosterUnit, labels = this.LedgerStats.map(@(r) r[1]), icons = this.LedgerStats.map(@(r) r[2]),
        limbCost = this.limbCost(), graftCost = this.graftCost(), champion = this.canUseTierSystem(), refine = this.canRefine(), reserve = this.get("Reserve") };
};

S.buildLedgerBranch <- function( _event )
{
    local bro = this.findUndeadByID(_event.m.TierUnit);
    if (bro == null)
        return null;
    local unit = this.ledgerUnit(bro), bg = this.getUndeadBackground(bro);
    local chosen = _event.m.ActiveScreen.ID == "tier_confirm" ? _event.m.TierBranch : "";
    local isGhost = bg != null && bg.m.PaleGhost;
    local cost = chosen != "" ? this.ledgerPromotionCostFor(chosen, isGhost) : this.ledgerPromotionCost(isGhost);
    return { unit = unit, labels = this.LedgerStats.map(@(r) r[1]), cost = cost, ranged = bg != null && bg.m.PaleRanged, chosen = chosen };
};

S.buildLedgerData <- function()
{
    local ev = this.ledgerEvent();
    if (ev == null || ev.m.ActiveScreen == null)
        return null;
    local page = ev.m.ActiveScreen.ID, data = { page = page, resources = this.ledgerResources() };
    if (!this.isActive())
        data.banner <- "ui/banners/" + ::World.Assets.getBanner() + ".png";
    if (page == "camp")
        data.home <- this.buildLedgerHome();
    else if (page == "x_roster")
        data.roster <- this.buildLedgerRoster();
    else if (page == "x_acquisition")
        data.board <- this.CaptureCamp.data();
    else if (page == "x_routes")
        data.routes <- this.ledgerRoutes();
    else if (page == "x_sites")
        data.sites <- this.ledgerSites();
    else if (page == "tier_branch" || page == "tier_confirm")
        data.branch <- this.buildLedgerBranch(ev);
    if (this.LastPageHint == "CRAFT")
        data.craft <- this.CraftPage;
    return data;
};

// ---------------- 新页面 ----------------

S.addPage("x_roster", "亡灵名册", "camp", function( _event, _screen )
{
    S.LastPageHint = "ROSTER";
    _screen.Text = "名册一页页翻过去，每个名字后面都压着一枚冷掉的蜡印。";
});

S.addPage("x_sites", "登记地点", "camp", function( _event, _screen )
{
    S.LastPageHint = "SITES";
    _screen.Text = S.SiteRule;
});

// 只供阅读，不会替玩家立誓
S.addPage("x_routes", "两条路线", "camp", function( _event, _screen )
{
    S.LastPageHint = "ROUTES";
    _screen.Text = "在人物界面给导师学会任一路线特技，就会立誓，之后不能更改。";
});

S.addPage("x_graft", "优质拼装", "reserve_workshop", function( _event, _screen )
{
    local bro = S.findUndeadByID(S.EmbalmUnit);
    if (bro == null)
    {
        _screen.Text = "名册上找不到这名亡灵。";
        return;
    }
    S.graftPage(_screen, [bro]);
});

S.addPage("x_reserve_pick", "登记候补", "camp", function( _event, _screen )
{
    local coffins = ::World.Assets.getStash().getItems().filter(@(_, item) S.isCoffin(item));
    S.craftPage(_screen, "候补棺椁可以随时换到导师身边，也能与勇士结成双生魂链。", coffins.len() == 0 ? "仓库里没有棺椁。" : "");
    foreach (item in coffins)
    {
        local coffin = item;
        S.craftRow(_screen, S.coffinCard(coffin, { verb = "登记候补" }), function()
        {
            S.set("ReservePetID", S.petID(coffin));
            return coffin.m.Name + " 登记为候补。";
        });
    }
});

local tierBranchPanel = S.tierBranchPanel;
S.tierBranchPanel = function( _event, _screen )
{
    tierBranchPanel.call(this, _event, _screen);
    if (this.findUndeadByID(_event.m.TierUnit) != null)
        this.LastPageHint = "BRANCH";
};

local paleHubPanel = S.paleHubPanel;
S.paleHubPanel = function( _event, _screen )
{
    local art = paleHubPanel.call(this, _event, _screen), start = ::split(this.HubStart, ":");
    if (start.len() == 2)
        this.LastPageHint = "INSPECT:" + start[0] + ":" + this.oath() + ":" + start[1];
    this.HubStart = "";
    return art;
};

// 从名册进去办的事，办完回名册
S.LedgerUnitPages <- ["tier_branch", "tier_confirm", "limb_pick", "x_graft", "x_mounts_prep", "refine", "refine_confirm", "result"];

local renderEvent = S.renderEvent;
S.renderEvent = function( _event, _screen )
{
    renderEvent.call(this, _event, _screen);
    if (_screen.ID == "camp")
    {
        this.LedgerFrom = "camp";
        _event.m.Title = this.campUiTitle("亡者营地", "总账大厅", "HOME");
        this.LedgerTodo.At = -100.0;
    }
    else if (_screen.ID == "x_roster")
        this.LedgerFrom = "x_roster";
    if (_screen.ID == "x_mounts_prep" && this.LastPageHint.find("MOUNTS:") == 0 && this.LedgerFrom == "x_roster" && this.RosterUnit != 0)
        _event.m.Title = this.campUiTitle("亡者营地", "坐骑整备", this.LastPageHint + ":" + this.RosterUnit);
    local opts = _screen.Options;
    if (this.LedgerFrom != "x_roster" || this.LedgerUnitPages.find(_screen.ID) == null || opts.len() == 0)
        return;
    local last = opts[opts.len() - 1].Text;
    if (["返回选择亡灵", "返回营地", "回到亡者营地"].find(last) == null)
        return;
    opts.pop();
    this.option(_screen, "返回亡灵名册", @() "@x_roster");
};

S.Mod.hook("scripts/ui/screens/world/world_event_screen", function(q)
{
    q.onPaleLedgerData <- function( _arg = null )
    {
        try { local d=S.buildLedgerData(); if (d!=null) d.fhVisible <- "FH" in S && "windowReady" in S.FH && S.FH.windowReady(); return d; }
        catch (e) { ::logError("[PaleSovereign] 账簿数据: " + e); }
        return null;
    };
    // [页面, 单位编号, 附加参数]
    q.onPaleLedgerGo <- function( _data )
    {
        try
        {
            if (_data[0] == "map")
                S.ledgerShowOnMap(_data[1].tointeger(), _data[2].tointeger());
            else
                S.ledgerGo(_data[0], _data[1].tointeger(), _data[2]);
        }
        catch (e) { ::logError("[PaleSovereign] 账簿翻页: " + e); }
    };
    q.onPaleLedgerClose <- function( _arg = null )
    {
        S.closeLedger();
    };
});

S.Mod.hook("scripts/ui/global/data_helper", function(q)
{
    q.convertAssetsInformationToUIData = @(__original) function()
    {
        local data = __original();
        if (data != null && S.isActive())
            data.PaleCampTodo <- S.ledgerTodoCount();
        return data;
    };
});

if ("MSU" in S && S.MSU != null)
    S.MSU.Keybinds.addSQKeybind("open_ledger", "b", ::MSU.Key.State.World, function()
    {
        if ("FH" in S && "Window" in S.FH && S.FH.Window!=null) return true;
        if (S.inLedger())
            return S.closeLedger();
        if (!S.isActive())
            return S.mountsButtonVisible() && S.openEvent("x_mounts_prep", true);
        return S.chief() != null && S.openEvent("camp", true);
    }, "打开 / 离开亡者营地", null, "在大地图上打开亡者营地；营地开着时再按一次就离开。其他起源有了坐骑或鞍甲以后，这个键打开坐骑整备。");
