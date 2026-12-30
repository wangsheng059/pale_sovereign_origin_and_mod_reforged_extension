local S = ::PaleSovereign;

// 古堡魂炉：魂玉配方与圣器亵渎全部为古堡独占，耗时 5 天（120 小时），支持 1–4 槽并行（随古堡完工等级 1–4 提升）
// 兼容旧单槽旗标 PaleForge（自动迁移至 0 号槽），多槽存储于 PaleForgeSlot.<0..3>.*
S.ForgeHours <- 120;
S.forgeHours <- function( _baseHours = 0 )
{
    local rawHours = _baseHours > 0 ? _baseHours : this.ForgeHours;
    local disc = ("historianForgeHoursDiscount" in this) ? this.historianForgeHoursDiscount() : 0;
    rawHours-=disc;
    if ("FH" in this && "siphoning" in this.FH && this.FH.siphoning()) rawHours=::Math.ceil(rawHours*0.70).tointeger();
    return ::Math.max(24,rawHours);
};
S.MaxForgeSlots <- 4;
S.ForgeRefundPaths <- {
    ["misc.pale_jade"] = "misc/pale_jade_item",
    ["loot.pale_gold_ingot"] = "loot/pale_gold_ingot_item",
    ["misc.ancient_gold_coins"] = "loot/ancient_gold_coins_item",
    ["misc.gemstones"] = "loot/gemstones_item"
};
S.CastleJobs <- [
    { Key = "wash", Name = "魂玉洗骨", Cost = "1 古代魂玉 + 2 防腐尸骸", Items = [["misc.pale_jade", 1]], Reserve = 2, Pet = false, Unit = true, Route = 0,
      Desc = "为一名常驻亡灵随机注入 1 个本族正面特质，每名限 2 次。" },
    { Key = "named", Name = "名器熔铸", Cost = "1 古代魂玉 + 1 件名器（重铸承誓武器用 1 金锭）", Items = [["misc.pale_jade", 1]], Reserve = 0, Pet = true, Unit = false, Route = 1,
      Desc = "把仓库里的名器熔进勇士对应的栏位，或重铸勇士的承誓武器。" },
    { Key = "inherit", Name = "棺魂传承", Cost = "1 古代魂玉 + 1 口候补棺椁", Items = [["misc.pale_jade", 1]], Reserve = 0, Pet = true, Unit = false, Route = 1,
      Desc = "把陵寝里一口候补棺椁吞过的魂质转给勇士，计入吞魂次数，「护驾遗志」除外。" },
    { Key = "enchant", Name = "术法淬玉", Cost = "2 古代魂玉（改换 1 古代魂玉）", Items = [["misc.pale_jade", 2]], Reserve = 0, Pet = false, Unit = false, Route = 2,
      Desc = "为整个战团附上一种死灵术法，同时生效 1 种，导师飞升后 2 种。" },
    { Key = "coin", Name = "古币灌注", Cost = "1 古代金币", Items = [["misc.ancient_gold_coins", 1]], Reserve = 0, Pet = false, Unit = true, Route = 0,
      Desc = "使一名常驻亡灵升 1 级。" },
    { Key = "gild", Name = "镀金骨甲", Cost = "1 金锭", Items = [["loot.pale_gold_ingot", 1]], Reserve = 0, Pet = true, Unit = true, Route = 0,
      Desc = "头盔与护甲最大耐久永久 +20，勇士棺椁也可以。每名限 1 次。" },
    { Key = "gem", Name = "宝石眼窝", Cost = "1 宝石", Items = [["misc.gemstones", 1]], Reserve = 0, Pet = true, Unit = true, Route = 0,
      Desc = "永久获得【宝石眼窝】：主动值 +6，远程防御 +3，视野 +2。每名限 1 次。" }
];
S.Enchants <- [
    { Key = "imperial", Name = "古帝镇魂诏", Desc = "常驻亡灵与锁魂者物理抗性 +5%，武器命中追加本次常规伤害 10% 的死灵伤害。" },
    { Key = "miasma", Name = "玉毒尸弹", Desc = "尸弹落地时在目标格及周围 1 格生成 2 回合苍白尸瘴：非亡灵敌人进入或在其中结束回合时受到 10–15 点无视护甲伤害，近战防御 −5。" },
    { Key = "echo", Name = "千魂回响", Desc = "导师每场前 2 次复活或召唤的疲劳消耗 −50%；复活或召唤的临时亡灵带 3 回合玉骨盾：头、身各 +30 临时护甲，伤害 +15%。" },
    { Key = "tide", Name = "亡潮蓄能", Desc = "每场我方每累计击杀 4 名敌人，导师恢复 15 点疲劳，下一次衰弱术与岁月诅咒免费（每场最多 3 次）。" }
];
S.WashLimit <- 2;
S.enchantCap <- @() this.isAscended() ? 2 : 1;
S.hasEnchant <- @(_key) this.oath() == this.Oath.Scourge && this.get("Enchant." + _key) != 0;
S.activeEnchants <- function()
{
    return this.Enchants.filter(@(_, e) S.get("Enchant." + e.Key) != 0);
};

S.jobRouteOK <- function( _job )
{
    local route = this.CastleJobs[_job].Route;
    return route == 0 || (route == 1 && this.oath() == this.Oath.Champion) || (route == 2 && this.oath() == this.Oath.Scourge);
};

// Embalmer Lv 6 reduces Soul Furnace oil-brewing and armor/barding Reserve cost by 25%.
S.forgeReserveDiscounted <- function( _baseReserve )
{
    if (_baseReserve <= 0)
        return 0;
    if (this.isActive() && this.followerLevel("embalmer") >= 6)
        return ::Math.max(1, ::Math.floor(_baseReserve * 0.75).tointeger());
    return _baseReserve;
};

S.isForgeEmbalmerDiscountJob <- function( _recipe )
{
    if (_recipe == null)
        return false;
    if ("FHProduct" in _recipe)
        return _recipe.FHProduct == "brew" || _recipe.FHProduct == "saddle"
            || _recipe.FHProduct == "armor_upgrade" || _recipe.FHProduct == "upgrade";
    return false;
};

S.forgeJobReserve <- function( _job )
{
    local job = this.CastleJobs[_job];
    local baseRes = job.Reserve;
    return this.isForgeEmbalmerDiscountJob(job) ? this.forgeReserveDiscounted(baseRes) : baseRes;
};

S.forgeCostLabel <- function( _job )
{
    local job = this.CastleJobs[_job];
    local res = this.forgeJobReserve(_job);
    if (res == job.Reserve)
        return job.Cost;
    local parts = [];
    if (res > 0)
        parts.push(res + " 防腐尸骸");
    foreach (pair in job.Items)
        if (pair[0] in this.ForgeMaterials)
            parts.push(this.ForgeMaterials[pair[0]][0] + " ×" + pair[1]);
    local out = "";
    foreach (i, p in parts)
        out += (i == 0 ? "" : " + ") + p;
    return out != "" ? out : job.Cost;
};

S.jobAffordable <- function( _job, _altGold = false )
{
    local job = this.CastleJobs[_job];
    foreach (pair in job.Items)
        if (this.countItems(pair[0]) < pair[1])
            return false;
    if (_altGold && this.countItems("loot.pale_gold_ingot") < 1)
        return false;
    return this.get("Reserve") >= this.forgeJobReserve(_job);
};

S.namedStashItems <- function()
{
    return ::World.Assets.getStash().getItems().filter(@(_, item) item != null && item.isItemType(::Const.Items.ItemType.Named)
        && (item.isItemType(::Const.Items.ItemType.Weapon) || item.isItemType(::Const.Items.ItemType.Helmet) || item.isItemType(::Const.Items.ItemType.Armor)));
};

S.castleCanForge <- function( _job, _target, _isPet )
{
    if (!this.jobRouteOK(_job))
        return false;
    local key = this.CastleJobs[_job].Key;
    if ("FHProduct" in this.CastleJobs[_job]) return !_isPet && _target==null;
    if (_isPet)
    {
        if (!this.isCoffin(_target) || !this.CastleJobs[_job].Pet)
            return false;
        if (key == "gild")
            return this.petGet(_target, "Gilded") == 0;
        if (key == "gem")
            return this.petGet(_target, "GemEyes") == 0;
        return ::MSU.isEqual(_target, this.mainPet());
    }
    if (key == "enchant")
        return true;
    if (_target == null || !this.isUndead(_target) || !this.CastleJobs[_job].Unit)
        return false;
    local flags = _target.getFlags();
    switch (key)
    {
        case "wash": return (flags.has("PaleWash") ? flags.getAsInt("PaleWash") : 0) < this.WashLimit && this.graftCandidates(_target).len() > 0;
        case "coin": return _target.getXPForNextLevel() > _target.getXP();
        case "gild": return !flags.has("PaleGilded");
        case "gem": return !flags.has("PaleGemEyes") && !_target.getSkills().hasSkill("trait.pale_gem_eyes");
    }
    return false;
};

S.forgeSlotFlag <- function( _slot, _field )
{
    return "PaleForgeSlot." + _slot + "." + _field;
};

S.castleForgeCap <- function( _town )
{
    if (!this.isCastle(_town))
        return 1;
    local tier = ("effectiveCastleTier" in this) ? this.effectiveCastleTier(_town)
        : ::Math.max(1, ::Math.min(4, _town.getSize() - (_town.isUpgrading() ? 1 : 0)));
    return ::Math.max(1, ::Math.min(this.MaxForgeSlots, tier));
};

S.migrateLegacyCastleForge <- function( _town )
{
    if (_town == null || ::MSU.isNull(_town))
        return;
    local flags = _town.getFlags();
    local legacy = flags.getAsInt("PaleForge");
    if (legacy <= 0)
        return;
    if (flags.getAsInt(this.forgeSlotFlag(0, "Job")) <= 0)
    {
        local extra = flags.get("PaleForgeExtra");
        if (typeof extra != "string")
            extra = "";
        flags.set(this.forgeSlotFlag(0, "Job"), legacy);
        flags.set(this.forgeSlotFlag(0, "End"), flags.getAsInt("PaleForgeEnd"));
        flags.set(this.forgeSlotFlag(0, "IsCoffin"), flags.get("PaleForgeIsCoffin") == true);
        flags.set(this.forgeSlotFlag(0, "Target"), flags.getAsInt("PaleForgeTarget"));
        flags.set(this.forgeSlotFlag(0, "TargetName"), "");
        flags.set(this.forgeSlotFlag(0, "Tier"), flags.getAsInt("PaleForgeTier"));
        flags.set(this.forgeSlotFlag(0, "Extra"), extra);
        flags.set(this.forgeSlotFlag(0, "Paid"), 0);
    }
    flags.set("PaleForge", 0);
};

S.activeCastleForgeSlots <- function( _town )
{
    local list = [];
    if (!this.isCastle(_town))
        return list;
    this.migrateLegacyCastleForge(_town);
    local flags = _town.getFlags();
    for (local s = 0; s < this.MaxForgeSlots; ++s)
    {
        local job = flags.getAsInt(this.forgeSlotFlag(s, "Job")) - 1;
        if (job < 0 || job >= this.CastleJobs.len())
            continue;
        local extra = flags.get(this.forgeSlotFlag(s, "Extra"));
        if (typeof extra != "string")
            extra = "";
        local tName = flags.get(this.forgeSlotFlag(s, "TargetName"));
        if (typeof tName != "string")
            tName = "";
        list.push({
            Slot = s,
            Job = job,
            Recipe = this.CastleJobs[job],
            End = flags.getAsInt(this.forgeSlotFlag(s, "End")),
            IsCoffin = flags.get(this.forgeSlotFlag(s, "IsCoffin")) == true,
            Target = flags.getAsInt(this.forgeSlotFlag(s, "Target")),
            TargetName = tName,
            Tier = flags.getAsInt(this.forgeSlotFlag(s, "Tier")),
            Extra = extra,
            Paid = flags.getAsInt(this.forgeSlotFlag(s, "Paid"))
        });
    }
    return list;
};

S.firstFreeCastleForgeSlot <- function( _town )
{
    if (!this.isCastle(_town))
        return -1;
    local active = this.activeCastleForgeSlots(_town);
    if (active.len() >= this.castleForgeCap(_town))
        return -1;
    local flags = _town.getFlags();
    for (local s = 0; s < this.MaxForgeSlots; ++s)
        if (flags.getAsInt(this.forgeSlotFlag(s, "Job")) <= 0)
            return s;
    return -1;
};

S.isForgeTargetBusy <- function( _town, _job, _target, _isPet, _extra = "" )
{
    if (_job < 0 || _job >= this.CastleJobs.len())
        return true;
    local key = this.CastleJobs[_job].Key;
    local active = this.activeCastleForgeSlots(_town);
    if ("FHProduct" in this.CastleJobs[_job])
    {
        if (!this.FH.forgeAvailable(_town,this.CastleJobs[_job])) return true;
        if (_extra=="") return false;
        foreach (slot in active) if (slot.Extra==_extra) return true;
        return !this.FH.forgeTarget(this.CastleJobs[_job],this.FH.forgeItem(_extra));
    }
    local targetID = 0;
    if (_target != null)
    {
        if (_isPet)
            targetID = this.petID(_target);
        else
            targetID = _target.getFlags().has("PaleUnitID") ? _target.getFlags().getAsInt("PaleUnitID") : -1;
    }

    local queuedWash = 0;
    local queuedInheritSouls = 0;
    foreach (slot in active)
    {
        local sk = slot.Recipe.Key;
        if ((key == "named" || key == "desecrate") && _extra != "" && _extra != "gold")
        {
            if ((sk == "named" || sk == "desecrate") && slot.Extra == _extra)
                return true;
        }
        if (key == "inherit")
        {
            if (sk == "inherit" && slot.Extra == _extra)
                return true;
            if (sk == "inherit" && _target != null)
            {
                foreach (t in this.castles())
                    foreach (c in this.castleTombs(t))
                        if (c.m.PaleID + "" == slot.Extra)
                            queuedInheritSouls += this.inheritableSouls(c, _target).len();
            }
        }
        if ((key == "gild" || key == "gem") && targetID > 0)
        {
            if (sk == key && slot.IsCoffin == _isPet && slot.Target == targetID)
                return true;
        }
        if (key == "wash" && !_isPet && targetID > 0)
        {
            if (sk == "wash" && !slot.IsCoffin && slot.Target == targetID)
                ++queuedWash;
        }
        if (key == "enchant" && sk == "enchant" && slot.Extra == _extra)
            return true;
    }
    if (key == "wash" && !_isPet && _target != null)
    {
        local curWash = _target.getFlags().has("PaleWash") ? _target.getFlags().getAsInt("PaleWash") : 0;
        if (curWash + queuedWash >= this.WashLimit || queuedWash >= this.graftCandidates(_target).len())
            return true;
    }
    if (key == "inherit" && _target != null)
    {
        local room = ::Math.max(0, this.devourCap(_target) - this.petGet(_target, "Devours") - queuedInheritSouls);
        if (room <= 0)
            return true;
    }
    return false;
};

S.clearCastleForgeSlot <- function( _town, _slot )
{
    local flags = _town.getFlags();
    flags.set(this.forgeSlotFlag(_slot, "Job"), 0);
    flags.set(this.forgeSlotFlag(_slot, "End"), 0);
    flags.set(this.forgeSlotFlag(_slot, "IsCoffin"), false);
    flags.set(this.forgeSlotFlag(_slot, "Target"), 0);
    flags.set(this.forgeSlotFlag(_slot, "TargetName"), "");
    flags.set(this.forgeSlotFlag(_slot, "Tier"), 0);
    flags.set(this.forgeSlotFlag(_slot, "Extra"), "");
    flags.set(this.forgeSlotFlag(_slot, "Paid"), 0);
    flags.set(this.forgeSlotFlag(_slot, "PaidReserve"), 0);
    flags.set(this.forgeSlotFlag(_slot, "PaidMoney"), 0);
    foreach (itemID, _ in this.ForgeRefundPaths)
        flags.set(this.forgeSlotFlag(_slot, "Paid." + itemID), 0);
};

S.forgeRefundSlot <- function( _town, _slot )
{
    local flags = _town.getFlags();
    if (flags.getAsInt(this.forgeSlotFlag(_slot, "Paid")) != 1)
        return;
    foreach (itemID, rPath in this.ForgeRefundPaths)
    {
        local cnt = flags.getAsInt(this.forgeSlotFlag(_slot, "Paid." + itemID));
        if (cnt > 0)
            this.pendingItem(rPath, cnt);
        flags.set(this.forgeSlotFlag(_slot, "Paid." + itemID), 0);
    }
    local res = flags.getAsInt(this.forgeSlotFlag(_slot, "PaidReserve"));
    if (res > 0)
        this.changeReserve(res);
    flags.set(this.forgeSlotFlag(_slot, "PaidReserve"), 0);
    local money = flags.getAsInt(this.forgeSlotFlag(_slot, "PaidMoney"));
    if (money > 0)
        ::World.Assets.addMoney(money);
    flags.set(this.forgeSlotFlag(_slot, "PaidMoney"), 0);
    flags.set(this.forgeSlotFlag(_slot, "Paid"), 0);
};

S.forgePayUpfront <- function( _town, _slot, _job, _extra = "" )
{
    if ("forgeCustomPayUpfront" in this)
    {
        local custom = this.forgeCustomPayUpfront(_town, _slot, _job, _extra);
        if (custom != null)
            return custom;
    }
    if (!this.jobAffordable(_job, _extra == "gold"))
        return false;
    local flags = _town.getFlags();
    local job = this.CastleJobs[_job];
    local paidItems = {};
    foreach (pair in job.Items)
        paidItems[pair[0]] <- ((pair[0] in paidItems) ? paidItems[pair[0]] : 0) + pair[1];
    if (_extra == "gold")
        paidItems["loot.pale_gold_ingot"] <- (("loot.pale_gold_ingot" in paidItems) ? paidItems["loot.pale_gold_ingot"] : 0) + 1;
    foreach (itemID, cnt in paidItems)
        if (this.countItems(itemID) < cnt)
            return false;
    local resCost = this.forgeJobReserve(_job);
    if (this.get("Reserve") < resCost)
        return false;
    foreach (itemID, cnt in paidItems)
    {
        this.takeItems(itemID, cnt);
        flags.set(this.forgeSlotFlag(_slot, "Paid." + itemID), cnt);
    }
    if (resCost > 0)
    {
        this.changeReserve(-resCost);
        flags.set(this.forgeSlotFlag(_slot, "PaidReserve"), resCost);
    }
    flags.set(this.forgeSlotFlag(_slot, "PaidMoney"), 0);
    flags.set(this.forgeSlotFlag(_slot, "Paid"), 1);
    return true;
};

S.cancelCastleForgeSlot <- function( _town, _slot )
{
    if (!this.isCastle(_town))
        return "这里没有魂炉。";
    local flags = _town.getFlags();
    local job = flags.getAsInt(this.forgeSlotFlag(_slot, "Job")) - 1;
    if (job < 0 || job >= this.CastleJobs.len())
        return "该炉槽已经熄火。";
    local rName = this.CastleJobs[job].Name;
    local tName = flags.get(this.forgeSlotFlag(_slot, "TargetName"));
    local label = rName + (typeof tName == "string" && tName != "" ? " · " + tName : "");
    this.forgeRefundSlot(_town, _slot);
    this.clearCastleForgeSlot(_town, _slot);
    ::World.State.updateTopbarAssets();
    return "你挥杖压熄了 " + (_slot + 1) + " 号炉膛的寒焰，已撤回【" + label + "】，预扣的材料已全额退还。";
};

S.resolveForgeTargetLabel <- function( _job, _target, _isPet, _extra = "" )
{
    local key = this.CastleJobs[_job].Key;
    if (key == "desecrate")
    {
        local it = this.findStashItemByInstance(_extra);
        return it != null ? it.getName() : "圣器";
    }
    if (key == "named")
    {
        if (_extra == "gold")
            return (_target != null ? this.forgeTargetName(_target, _isPet) : "勇士") + "（承誓重铸）";
        local it = this.findStashItemByInstance(_extra);
        return it != null ? it.getName() : (_target != null ? this.forgeTargetName(_target, _isPet) : "勇士");
    }
    if (key == "enchant")
    {
        foreach (e in this.Enchants)
            if (e.Key == _extra)
                return e.Name;
        return "战团术法";
    }
    return _target != null ? this.forgeTargetName(_target, _isPet) : "";
};

S.queueCastleForge <- function( _town, _job, _target, _isPet, _extra = "" )
{
    local slot = this.firstFreeCastleForgeSlot(_town);
    if (slot < 0)
        return "魂炉当前炉膛已满（已占满 " + this.castleForgeCap(_town) + " 槽，升级古堡可扩展并行槽位至最多 4 槽）。";
    if (_target != null && !_isPet && !_target.getFlags().has("PaleUnitID"))
    {
        local id = this.get("NextCastleUnit") + 1;
        _target.getFlags().set("PaleUnitID", id);
        this.set("NextCastleUnit", id);
    }
    if (!this.castleCanForge(_job, _target, _isPet) || this.isForgeTargetBusy(_town, _job, _target, _isPet, _extra))
        return "魂炉无法接下这项工作（目标条件不符，或同一物品/目标已在另一炉槽淬炼中）。";
    if (!this.forgePayUpfront(_town, slot, _job, _extra))
        return "魂炉无法接下这项工作——所需材料、防腐尸骸或克朗不足。";

    local flags = _town.getFlags();
    local recipe = this.CastleJobs[_job];
    local rawHours = ("Hours" in recipe && recipe.Hours > 0) ? recipe.Hours : this.ForgeHours;
    local hours = this.forgeHours(rawHours);
    local tName = "FHProduct" in recipe ? recipe.Name : this.resolveForgeTargetLabel(_job, _target, _isPet, _extra);
    flags.set(this.forgeSlotFlag(slot, "Job"), _job + 1);
    flags.set(this.forgeSlotFlag(slot, "End"), this.worldHours() + hours);
    flags.set(this.forgeSlotFlag(slot, "IsCoffin"), _isPet);
    flags.set(this.forgeSlotFlag(slot, "Target"), _target == null ? 0 : _isPet ? this.petID(_target) : _target.getFlags().getAsInt("PaleUnitID"));
    flags.set(this.forgeSlotFlag(slot, "TargetName"), tName);
    flags.set(this.forgeSlotFlag(slot, "Tier"), _target == null || _isPet ? 0 : this.getUndeadTier(_target));
    flags.set(this.forgeSlotFlag(slot, "Extra"), _extra);
    flags.set("PaleForgeNotice", "");
    ::World.State.updateTopbarAssets();
    local used = this.activeCastleForgeSlots(_town).len();
    local cap = this.castleForgeCap(_town);
    return "冷火在 " + (slot + 1) + " 号炉膛升起（当前并行 " + used + " / " + cap + " 槽），已预扣材料开始"
        + (tName == "" ? "" : "为【" + tName + "】") + "淬炼【" + recipe.Name + "】。耗时 " + (hours / 24) + " 天（" + hours + " 小时），离城出征期间炉火照常运转。";
};

S.forgeConsume <- function( _job, _extra )
{
    local job = this.CastleJobs[_job];
    foreach (pair in job.Items)
        if (!this.takeItems(pair[0], pair[1]))
            return false;
    if (_extra == "gold" && !this.takeItems("loot.pale_gold_ingot", 1))
        return false;
    local resCost = this.forgeJobReserve(_job);
    if (resCost > 0 && !this.changeReserve(-resCost))
        return false;
    this.followerAwardXP("embalmer", 2);
    return true;
};

S.findStashItemByInstance <- function( _id )
{
    if (_id == null)
        return null;
    local needle = _id + "";
    if (needle.len() == 0)
        return null;
    foreach (item in ::World.Assets.getStash().getItems())
        if (item != null && (item.getInstanceID() + "") == needle)
            return item;
    return null;
};

// 名器熔铸：武器写进承誓武器记录；头盔 / 护甲写进冠军的装备记录（放出时按记录生成）
S.forgeNamed <- function( _pet, _item )
{
    if (_item.isItemType(::Const.Items.ItemType.Weapon))
    {
        local script = ::IO.scriptFilenameByHash(_item.ClassNameHash);
        this.petSet(_pet, "Weapon", script);
        this.petSet(_pet, "WeaponName", _item.getName());
        this.petSet(_pet, "WeaponDesecrated", ("isDesecratedItem" in this && this.isDesecratedItem(_item)) ? 1 : 0);
        foreach (key in this.WeaponFields)
        {
            local value = null;
            try { value = _item.m[key]; } catch (e) { value = null; }
            this.petSet(_pet, "WeaponSet." + key, value == null ? 0 : 1);
            if (value != null)
                this.petSet(_pet, "Weapon." + key, value);
        }
        return;
    }
    local slot = _item.isItemType(::Const.Items.ItemType.Helmet) ? "Helmet" : "Armor";
    this.petSet(_pet, "Named" + slot, ::IO.scriptFilenameByHash(_item.ClassNameHash));
    this.petSet(_pet, "Named" + slot + "Name", _item.getName());
    foreach (key in ["ConditionMax", "StaminaModifier", "Variant"])
    {
        local value = null;
        try { value = _item.m[key]; } catch (e) { value = null; }
        if (value != null)
            this.petSet(_pet, "Named" + slot + "." + key, value);
    }
};

// 可从候补棺椁转给主冠军的吞魂特质列表（排除 4 号护驾遗志与已拥有的，且不超过剩余吞魂空位）
S.inheritableSouls <- function( _source, _target )
{
    local ret = [];
    if (_source == null || _target == null)
        return ret;
    local room = ::Math.max(0, this.devourCap(_target) - this.petGet(_target, "Devours"));
    if (room == 0)
        return ret;
    foreach (species in this.petSouls(_source))
    {
        if (species == 4 || this.petGet(_target, "Species." + species) != 0)
            continue;
        ret.push(species);
        if (ret.len() >= room)
            break;
    }
    return ret;
};

S.forgeReroll <- function( _pet )
{
    local keys = ["RegularDamage", "RegularDamageMax", "DirectDamageMult", "ArmorDamageMult", "ChanceToHitHead", "AdditionalAccuracy"]
        .filter(@(_, key) S.petGet(_pet, "WeaponSet." + key) != 0);
    local picked = [];
    while (picked.len() < 2 && keys.len() > 0)
        picked.push(keys.remove(::Math.rand(0, keys.len() - 1)));
    local names = [];
    foreach (key in picked)
    {
        local flag = "Pale." + this.petKey(_pet.m.PaleID, "Weapon." + key);
        local mult = 1.0 + ::Math.rand(1, 5) / 100.0;
        if (key == "DirectDamageMult" || key == "ArmorDamageMult")
            ::World.Flags.set(flag, ::World.Flags.getAsFloat(flag) * mult);
        else
        {
            local old = ::World.Flags.getAsInt(flag);
            ::World.Flags.set(flag, ::Math.max(old + 1, ::Math.floor(old * mult)));
        }
        names.push(key);
    }
    local minFlag = "Pale." + this.petKey(_pet.m.PaleID, "Weapon.RegularDamage");
    local maxFlag = "Pale." + this.petKey(_pet.m.PaleID, "Weapon.RegularDamageMax");
    if (this.petGet(_pet, "WeaponSet.RegularDamage") != 0 && this.petGet(_pet, "WeaponSet.RegularDamageMax") != 0)
    {
        local lo = ::World.Flags.getAsInt(minFlag);
        local hi = ::World.Flags.getAsInt(maxFlag);
        if (lo > hi)
            ::World.Flags.set(maxFlag, lo);
    }
    return names.len();
};

S.forgeApply <- function( _job, _target, _isPet, _extra = "" )
{
    if ("FHProduct" in this.CastleJobs[_job]) return this.FH.forgeCraft(this.CastleJobs[_job],_extra);
    local key = this.CastleJobs[_job].Key;
    if (_isPet)
    {
        switch (key)
        {
            case "named":
                if (_extra == "gold")
                    this.forgeReroll(_target);
                else
                {
                    local item = this.findStashItemByInstance(_extra);
                    if (item == null)
                        return false;
                    this.forgeNamed(_target, item);
                    ::World.Assets.getStash().remove(item);
                }
                break;
            case "inherit":
                local source = null;
                foreach (pet in this.companyCoffins())
                    if (pet.m.PaleID + "" == _extra)
                        source = pet;
                if (source == null)
                    foreach (town in this.castles())
                        foreach (pet in this.castleTombs(town))
                            if (pet.m.PaleID + "" == _extra)
                                source = pet;
                if (source == null)
                    return false;
                local transferable = this.inheritableSouls(source, _target);
                if (transferable.len() == 0)
                    return false;
                foreach (species in transferable)
                {
                    this.petSet(_target, "Species." + species, 1);
                    this.petSet(_target, "Devours", this.petGet(_target, "Devours") + 1);
                }
                if (this.get("ReservePetID") == source.m.PaleID)
                    this.set("ReservePetID", 0);
                if (this.get("TwinID") == source.m.PaleID)
                {
                    this.set("TwinID", 0);
                    this.set("TwinMode", 0);
                }
                foreach (town in this.castles())
                    if (town.m.Stash.getItems().find(source) != null)
                        town.m.Stash.remove(source);
                if (::World.Assets.getStash().getItems().find(source) != null)
                    ::World.Assets.getStash().remove(source);
                break;
            case "gild":
                this.petSet(_target, "Gilded", 1);
                break;
            case "gem":
                if (this.petGet(_target,"GemEyes")!=0) return false;
                _target.m.Attributes.Initiative += 6;
                _target.m.Attributes.RangedDefense += 3;
                this.petSet(_target, "GemEyes", 1);
                break;
        }
        _target.updateCompanion();
        return true;
    }
    if (key == "enchant")
    {
        local active = this.activeEnchants();
        if (active.len() >= this.enchantCap())
            this.set("Enchant." + active[0].Key, 0);
        this.set("Enchant." + _extra, 1);
        return true;
    }
    local stats = _target.getBaseProperties();
    local flags = _target.getFlags();
    switch (key)
    {
        case "wash":
            local picks = this.graftCandidates(_target);
            if (picks.len() == 0)
                return false;
            _target.getSkills().add(picks[::Math.rand(0, picks.len() - 1)]);
            flags.set("PaleWash", (flags.has("PaleWash") ? flags.getAsInt("PaleWash") : 0) + 1);
            break;
        case "coin":
            this.castleTrain(_target);
            break;
        case "gild":
            flags.set("PaleGilded", true);
            this.gildArmor(_target);
            break;
        case "gem":
            if (_target.getSkills().hasSkill("trait.pale_gem_eyes"))
                return false;
            _target.getSkills().add(::new("scripts/skills/traits/pale_undead_gem_eyes_trait"));
            flags.set("PaleGemEyes", true);
            break;
    }
    _target.getSkills().update();
    return true;
};

S.castleForgeTick <- function( _town, _present, _now )
{
    if (!this.isCastle(_town))
        return;
    this.migrateLegacyCastleForge(_town);
    local flags = _town.getFlags();
    local notices = [];
    local prevNotice = flags.get("PaleForgeNotice");
    if (typeof prevNotice == "string" && prevNotice != "")
        notices.push(prevNotice);

    local changed = false;
    for (local s = 0; s < this.MaxForgeSlots; ++s)
    {
        local job = flags.getAsInt(this.forgeSlotFlag(s, "Job")) - 1;
        if (job < 0 || job >= this.CastleJobs.len())
            continue;
        local endHour = flags.getAsInt(this.forgeSlotFlag(s, "End"));
        if (_now < endHour)
            continue;

        changed = true;
        local recipe = this.CastleJobs[job];
        if (recipe.Key == "desecrate" && ("completeDesecrateForgeSlot" in this))
        {
            local msg = this.completeDesecrateForgeSlot(_town, s);
            this.clearCastleForgeSlot(_town, s);
            if (msg != null && msg != "")
                notices.push(msg);
            continue;
        }

        local extra = flags.get(this.forgeSlotFlag(s, "Extra"));
        if (typeof extra != "string")
            extra = "";
        local id = flags.getAsInt(this.forgeSlotFlag(s, "Target"));
        local pet = flags.get(this.forgeSlotFlag(s, "IsCoffin")) == true;
        local paid = flags.getAsInt(this.forgeSlotFlag(s, "Paid")) == 1;
        local target = null;
        if (recipe.Key != "enchant" && !("FHProduct" in recipe))
        {
            foreach (candidate in pet ? this.companyCoffins() : this.undead())
                if ((pet ? candidate.m.PaleID : candidate.getFlags().getAsInt("PaleUnitID")) == id)
                    target = candidate;
        }
        local ok = this.castleHas(_town, "pale_soul_furnace")
            && (recipe.Key == "enchant" || target != null || "FHProduct" in recipe && this.FH.forgeAvailable(_town,recipe))
            && (recipe.Key == "enchant" || this.castleCanForge(job, target, pet));
        if (ok && recipe.Key == "named" && extra != "gold" && this.findStashItemByInstance(extra) == null)
            ok = false;
        if (!paid && ok && !this.jobAffordable(job, extra == "gold"))
            ok = false;

        if (!ok || (!paid && !this.forgeConsume(job, extra)) || !this.forgeApply(job, target, pet, extra))
        {
            if (paid)
                this.forgeRefundSlot(_town, s);
            this.clearCastleForgeSlot(_town, s);
            notices.push("炉火熄灭，【" + recipe.Name + "】被迫取消——目标或魂炉已不再满足条件（预扣材料已退回）。");
            continue;
        }
        if (paid)
            this.followerAwardXP("embalmer", 2);
        this.clearCastleForgeSlot(_town, s);
        notices.push("炉膛冷火散尽，" + (target == null ? "战团" : this.forgeTargetName(target, pet)) + " 已完成【" + recipe.Name + "】。");
    }

    if (changed)
    {
        while (notices.len() > 4)
            notices.remove(0);
        flags.set("PaleForgeNotice", notices.len() == 0 ? "" : notices.reduce(@(a, b) a + "\n" + b));
        ::World.State.updateTopbarAssets();
    }
};

S.completeAllCastleForgeJobs <- function( _town )
{
    if (!this.isCastle(_town))
        return 0;
    local active = this.activeCastleForgeSlots(_town);
    if (active.len() == 0)
        return 0;
    local now = this.worldHours();
    local flags = _town.getFlags();
    foreach (slot in active)
        flags.set(this.forgeSlotFlag(slot.Slot, "End"), now);
    this.castleForgeTick(_town, true, now);
    return active.len();
};

// ---------------- 魂炉页面 ----------------
S.ForgeJob <- 0;

S.ForgeMaterials <- {
    ["misc.pale_jade"] = ["古代魂玉", "misc/pale_jade_item"],
    ["loot.pale_gold_ingot"] = ["金锭", "loot/pale_gold_ingot_item"],
    ["misc.ancient_gold_coins"] = ["古代金币", "loot/ancient_gold_coins_item"],
    ["misc.gemstones"] = ["宝石", "loot/gemstones_item"]
};
S.ForgeJobIcons <- {
    wash = "skills/pale_jade_undying_status.png", named = "skills/pale_inscription_status.png", inherit = "skills/pale_soul_bind.png", enchant = "skills/pale_jade_miasma_status.png",
    coin = "ui/icons/xp_received.png", gild = "skills/pale_rite_armor.png", gem = "skills/pale_mark_soul_elite.png", desecrate = "skills/pale_crusader_bane_undead.png",
    mount_craft = "skills/pale_mounted_status.png", mount_desecrate = "ui/items/mounts/armor/pale_marmor_nether_iron_barding.png", mount_bind = "skills/pale_soulfire_lock.png", pale_barrow_crows = "skills/pale_barrow_crows.png"
};

// 各配方耗时不同（涂膏 24 小时、铸铁 48 小时、其余 120 小时），一律显示折扣后的真实耗时
S.forgeDays <- function( _base = 0 )
{
    local hours = this.forgeHours(_base).tointeger();
    return hours % 24 == 0 ? hours / 24 + " 天" : hours + " 小时";
};

S.forgeJobCost <- function( _job, _gold = 0 )
{
    local job = this.CastleJobs[_job], out = [];
    foreach (pair in job.Items)
        out.push({ icon = this.ledgerItemIcon(this.ForgeMaterials[pair[0]][1]), name = this.ForgeMaterials[pair[0]][0], need = pair[1], have = this.countItems(pair[0]), tip = "" });
    out.extend(this.craftCost(this.forgeJobReserve(_job), 0, 0, _gold));
    return out;
};

// 炉槽满了照样能看配方，条件里写明
S.forgeSlotNeed <- @(_town) { text = "空余炉槽", short = "炉槽已满", ok = this.firstFreeCastleForgeSlot(_town) >= 0 };

S.forgeMenuPanel <- function( _screen, _town )
{
    local active = this.activeCastleForgeSlots(_town), cap = this.castleForgeCap(_town), flags = _town.getFlags(), news = flags.get("PaleForgeNotice");
    this.craftPage(_screen, "炉槽 " + active.len() + " / " + cap + (cap < this.MaxForgeSlots ? "，古堡每升 1 级多开 1 槽" : "") + "。各配方耗时不同，见配方详情，离城期间照常进行。");
    if (typeof news == "string")
        this.CraftPage.news = news;
    foreach (entry in active)
    {
        local slot = entry.Slot, done = "第 " + (entry.End / 24 + 1) + " 天 " + (entry.End % 24) + " 时成器";
        this.craftRow(_screen, { group = "slot", verb = "熄火撤回", name = entry.TargetName != "" ? entry.TargetName : entry.Recipe.Name, sub = (slot + 1) + " 号槽 · " + entry.Recipe.Name, state = done,
            icon = this.ForgeJobIcons[entry.Recipe.Key], kind = entry.Recipe.Name + " · " + (slot + 1) + " 号槽", lore = entry.Recipe.Desc, time = done, warn = "撤回后退还全部材料，已烧的天数作废。" },
            @() S.cancelCastleForgeSlot(_town, slot));
    }
    foreach (i, recipe in this.CastleJobs)
    {
        if (!this.jobRouteOK(i) || "FHProduct" in recipe && !this.FH.forgeAvailable(_town,recipe))
            continue;
        local job = i, lack = "";
        if (recipe.Key == "named" && this.namedStashItems().len() == 0)
            lack = "缺少名器";
        else if (recipe.Key == "inherit" && this.castleTombs(_town).len() == 0)
            lack = "缺少候补棺椁";
        else if (!this.jobAffordable(i))
            lack = "材料不足";
        local costText = this.forgeCostLabel(i);
        this.craftRow(_screen, { group = "job", verb = "查看配方", name = recipe.Name, sub = costText, state = lack != "" ? lack : "材料齐全", lack = lack != "", open = true,
            icon = this.ForgeJobIcons[recipe.Key], kind = costText, lore = recipe.Desc, time = this.forgeDays("Hours" in recipe ? recipe.Hours : 0) },
            function() { S.ForgeJob = job; return "@x_forge_job"; });
    }
};

S.forgeJobPanel <- function( _event, _screen )
{
    local town = this.castleHere();
    if (town == null || !this.castleHas(town, "pale_soul_furnace"))
    {
        _screen.Text = "这里没有魂炉。";
        return "fort_forge";
    }
    local job = this.ForgeJob, recipe = this.CastleJobs[job], pet = this.mainPet(), slot = [this.forgeSlotNeed(town)], days = this.forgeDays();
    if ("FHProduct" in recipe) return this.FH.showForgeLine(town,_screen,job);
    local page = @(_empty = "") S.craftPage(_screen, recipe.Desc, _empty);
    local noPet = "先把勇士的棺椁装进导师的饰品栏。";
    switch (recipe.Key)
    {
        case "named":
            page(pet == null ? noPet : "");
            if (pet == null)
                break;
            foreach (item in this.namedStashItems())
            {
                if (this.isForgeTargetBusy(town, job, pet, true, item.getInstanceID() + ""))
                    continue;
                local named = item, types = ::Const.Items.ItemType;
                local place = named.isItemType(types.Weapon) ? "武器" : (named.isItemType(types.Helmet) ? "头盔" : "护甲");
                this.craftRow(_screen, { verb = "熔入", name = named.getName(), sub = "名器 · " + place, icon = "ui/items/" + named.getIcon(), kind = "名器 · " + place, need = slot, cost = this.forgeJobCost(job), time = days,
                    traits = [this.craftTrait("熔入勇士：替换勇士的" + place + "，保留名器的基础属性")], warn = "这件名器会在炉中熔去。" }, @() S.queueCastleForge(town, job, pet, true, named.getInstanceID() + ""));
            }
            local weaponFlag = ::World.Flags.get("Pale." + this.petKey(pet.m.PaleID, "Weapon"));
            if (typeof weaponFlag == "string" && weaponFlag.len() > 0)
                this.craftRow(_screen, { verb = "重铸", name = "承誓武器", sub = "重随两项属性", icon = this.ForgeJobIcons.named, kind = "勇士的武器", need = slot, cost = this.forgeJobCost(job, 1), time = days,
                    traits = [this.craftTrait("重铸：重随两项属性，只升不降，每项至多 +5%")] }, @() S.queueCastleForge(town, job, pet, true, "gold"));
            if (this.CraftPage.rows.len() == 0)
                page("仓库里没有名器。");
            break;
        case "inherit":
            page(pet == null ? noPet : "");
            if (pet == null)
                break;
            if (this.petGet(pet, "Devours") >= this.devourCap(pet))
            {
                page("勇士的吞魂次数已满（" + this.petGet(pet, "Devours") + " / " + this.devourCap(pet) + "）。");
                break;
            }
            foreach (source in this.castleTombs(town))
            {
                if (this.isForgeTargetBusy(town, job, pet, true, source.m.PaleID + ""))
                    continue;
                local picks = this.inheritableSouls(source, pet);
                if (picks.len() == 0)
                    continue;
                local coffin = source;
                this.craftRow(_screen, { verb = "传承", name = coffin.m.Name, sub = "可转入 " + picks.len() + " 条魂质", icon = "ui/items/" + coffin.getIcon(), kind = "候补棺椁", need = slot, cost = this.forgeJobCost(job), time = days,
                    traits = picks.map(@(sp) { name = S.Souls[sp].Name, desc = S.stripBBCodeSimple(S.Souls[sp].Desc), bad = false }), warn = "这口棺椁随之销毁。" },
                    @() S.queueCastleForge(town, job, pet, true, coffin.m.PaleID + ""));
            }
            if (this.CraftPage.rows.len() == 0)
                page("陵寝里没有能转入新魂质的候补棺椁。");
            break;
        case "enchant":
            page();
            local active = this.activeEnchants(), switching = active.len() >= this.enchantCap();
            foreach (e in this.Enchants)
            {
                local enchant = e, row = @(_more, _apply) S.craftRow(_screen, (function()
                {
                    local out = { name = enchant.Name, icon = S.ForgeJobIcons.enchant, kind = "死灵术法 · 作用于全团", traits = [{ name = "", desc = enchant.Desc, bad = false }] };
                    foreach (key, value in _more)
                        out[key] <- value;
                    return out;
                })(), _apply);
                if (this.get("Enchant." + e.Key) != 0)
                    row({ verb = "淬炼", sub = "正在生效", state = "生效中", off = "这种术法已经生效" }, @() null);
                else if (switching)
                    foreach (cur in active)
                    {
                        local prev = cur;
                        row({ verb = "改换", sub = "替换" + prev.Name, cost = this.craftCost(0, 0, 1), time = "立即生效" }, function()
                        {
                            if (S.get("Enchant." + prev.Key) == 0 || !S.removeMaterial("jade"))
                                return null;
                            S.set("Enchant." + prev.Key, 0);
                            S.set("Enchant." + enchant.Key, 1);
                            return "魂炉里的碧火换了颜色，旧铭文隐去，新铭文沿着炉壁亮起。\n\n（【" + prev.Name + "】已改为【" + enchant.Name + "】）";
                        });
                    }
                else
                {
                    local busy = this.isForgeTargetBusy(town, job, null, false, e.Key);
                    row({ verb = "淬炼", sub = "同时生效 " + this.enchantCap() + " 种", need = slot, cost = this.forgeJobCost(job), time = days, state = busy ? "淬炼中" : "", off = busy ? "正在炉中淬炼" : "" },
                        @() S.queueCastleForge(town, job, null, false, enchant.Key));
                }
            }
            break;
        default:
            page();
            if (recipe.Pet)
                foreach (coffin in this.companyCoffins())
                {
                    if (!this.castleCanForge(job, coffin, true) || this.isForgeTargetBusy(town, job, coffin, true))
                        continue;
                    local target = coffin;
                    this.craftRow(_screen, { verb = recipe.Name, name = target.m.Name, sub = "勇士棺椁", icon = "ui/items/" + target.getIcon(), kind = "勇士棺椁", need = slot, cost = this.forgeJobCost(job), time = days },
                        @() S.queueCastleForge(town, job, target, true));
                }
            if (recipe.Unit)
                foreach (bro in this.undead())
                {
                    if (!this.castleCanForge(job, bro, false) || this.isForgeTargetBusy(town, job, bro, false))
                        continue;
                    local target = bro;
                    this.unitRow(_screen, target, { verb = recipe.Name, need = slot, cost = this.forgeJobCost(job), time = days }, @() S.queueCastleForge(town, job, target, false));
                }
            if (this.CraftPage.rows.len() == 0)
                page("没有符合条件的亡灵。");
            break;
    }
    return "fort_forge";
};

S.addPage("x_forge_job", "古堡魂炉", "fort_forge", @(_event, _screen) S.forgeJobPanel(_event, _screen), "@castle_forge");

local castlePanelForge = S.castlePanel;
S.castlePanel = function( _screen )
{
    if (_screen.ID != "castle_forge")
        return castlePanelForge.call(this, _screen);
    local town = this.castleHere();
    if (town == null || !this.castleHas(town, "pale_soul_furnace"))
    {
        _screen.Text = "这里没有魂炉。";
        this.option(_screen, "回到亡灵古堡", @() "@castle");
        return;
    }
    this.forgeMenuPanel(_screen, town);
    this.option(_screen, "回到亡灵古堡", @() "@castle");
};

// Pet records already contain initiative and ranged defense. The trait grants vision once.
local applyJadePetForge = S.applyJadePet;
S.applyJadePet = function( _pet, _entity )
{
    applyJadePetForge.call(this, _pet, _entity);
    if (this.petGet(_pet, "GemEyes") != 0 && !_entity.getSkills().hasSkill("trait.pale_gem_eyes"))
    {
        local gemTrait = ::new("scripts/skills/traits/pale_undead_gem_eyes_trait");
        gemTrait.m.PalePetMode = true;
        _entity.getSkills().add(gemTrait);
    }
    foreach (slot in ["Helmet", "Armor"])
    {
        local script = ::World.Flags.get("Pale." + this.petKey(_pet.m.PaleID, "Named" + slot));
        if (typeof script != "string" || script == "")
            continue;
        try
        {
            local item = ::new(script);
            // Restore saved visual variant before overriding stats, or lock first-seen variant for legacy saves.
            local varFlag = "Pale." + this.petKey(_pet.m.PaleID, "Named" + slot + ".Variant");
            if (::World.Flags.has(varFlag))
            {
                item.m.Variant = ::World.Flags.getAsInt(varFlag);
                try { item.updateVariant(); } catch (e) {}
            }
            else
            {
                try { ::World.Flags.set(varFlag, item.m.Variant); } catch (e) {}
            }
            item.m.Name = ::World.Flags.get("Pale." + this.petKey(_pet.m.PaleID, "Named" + slot + "Name"));
            foreach (key in ["ConditionMax", "StaminaModifier"])
            {
                local flag = "Pale." + this.petKey(_pet.m.PaleID, "Named" + slot + "." + key);
                if (::World.Flags.has(flag))
                    item.m[key] = key == "ConditionMax" ? ::World.Flags.getAsFloat(flag) : ::World.Flags.getAsInt(flag);
            }
            item.setCondition(item.getConditionMax());
            item.m.IsDroppedAsLoot = false;
            item.m.PaleReplica <- true;
            local items = _entity.getItems();
            local itemSlot = slot == "Helmet" ? ::Const.ItemSlot.Head : ::Const.ItemSlot.Body;
            local old = items.getItemAtSlot(itemSlot);
            if (old != null)
                items.unequip(old);
            items.equip(item);
        }
        catch (e)
        {
            ::logError("[PaleSovereign] named " + slot + ": " + e);
        }
    }
    _entity.getSkills().update();
};

// ---------------- 术法淬玉 ----------------
// 玉毒尸弹：尸弹落地生成苍白尸瘴
S.MiasmaTimeout <- 2;
S.onApplyJadeMiasma <- function( _tile, _entity )
{
    if (!::PaleSovereign.coldfireCanBurn(_entity))
        return;
    local hit = clone ::Const.Tactical.HitInfo;
    hit.DamageRegular = ::Math.rand(10, 15);
    hit.DamageArmor = 0;
    hit.DamageDirect = 1.0;
    hit.BodyPart = ::Const.BodyPart.Body;
    hit.BodyDamageMult = 1.0;
    hit.FatalityChanceMult = 0.0;
    hit.Injuries = null;
    hit.IsPlayingArmorSound = false;
    if (::Elemental.enabled()) hit.FHSurface <- "jade";
    _entity.onDamageReceived(_entity, null, hit);
    if (_entity.isAlive() && !_entity.getSkills().hasSkill("effects.pale_jade_miasma"))
        _entity.getSkills().add(::new("scripts/skills/effects/pale_jade_miasma_effect"));
    if (!_entity.isHiddenToPlayer())
        ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_entity) + " 吸进了苍白尸瘴");
};

S.spawnJadeMiasma <- function( _tile )
{
    local effect = _tile.Properties.Effect;
    if (effect != null && effect.Type == "pale_jade_miasma")
    {
        effect.Timeout = ::Time.getRound() + this.MiasmaTimeout;
        return;
    }
    if (effect != null || _tile.Type == ::Const.Tactical.TerrainType.ShallowWater || _tile.Type == ::Const.Tactical.TerrainType.DeepWater)
        return;
    local miasma = {
        Type = "pale_jade_miasma",
        Tooltip = "苍白尸瘴贴着地面翻涌，只侵蚀非亡灵敌人的血肉",
        IsPositive = false,
        IsAppliedAtRoundStart = false,
        IsAppliedAtTurnEnd = true,
        IsAppliedOnMovement = false,
        IsAppliedOnEnter = true,
        IsByPlayer = true,
        Timeout = ::Time.getRound() + this.MiasmaTimeout,
        Callback = this.onApplyJadeMiasma,
        function Applicable( _a )
        {
            return ::PaleSovereign.coldfireCanBurn(_a);
        }
    };
    local source = "MiasmaParticles" in ::Const.Tactical ? ::Const.Tactical.MiasmaParticles : ::Const.Tactical.FireParticles;
    local particles = this.makeFieldParticles(_tile, "miasma_ground", source);
    ::Tactical.State.spawnEffectOnTile(_tile, "pale_jade_miasma", miasma, particles);
};

local placeShotForge = S.placeShot;
S.placeShot = function( _tile )
{
    placeShotForge.call(this, _tile);
    if (this.Battle == null || !this.hasEnchant("miasma"))
        return;
    foreach (tile in this.area(_tile))
    {
        try { this.spawnJadeMiasma(tile); } catch (e) { ::logError("[PaleSovereign] 苍白尸瘴: " + e); }
    }
};

// 千魂回响：前 2 次复活 / 召唤疲劳 −50%，复活或召唤的临时亡灵带玉骨盾
S.isRaiseSkill <- function( _skill )
{
    local id = _skill.getID();
    return id == "actives.pale_summon_zombie" || id == "actives.pale_summon_skeleton" || id == "actives.bgp_necro_raise";
};

S.Mod.hook("scripts/skills/skill", function(q)
{
    q.getFatigueCost = @(__original) function()
    {
        local cost = __original();
        local s = ::PaleSovereign;
        if (s.Battle == null || !s.hasEnchant("echo") || !s.isRaiseSkill(this))
            return cost;
        local actor = this.getContainer() == null ? null : this.getContainer().getActor();
        if (actor == null || !s.isChief(actor) || ("EchoUsed" in s.Battle && s.Battle.EchoUsed >= 2))
            return cost;
        return ::Math.floor(cost * 0.5);
    };
});

local onPaleSummonedForge = S.onPaleSummoned;
S.onPaleSummoned = function( _user, _e )
{
    onPaleSummonedForge.call(this, _user, _e);
    if (this.Battle == null || !this.hasEnchant("echo") || _user == null || !this.isChief(_user))
        return;
    this.Battle.EchoUsed <- ("EchoUsed" in this.Battle ? this.Battle.EchoUsed : 0) + 1;
    if (!_e.getSkills().hasSkill("effects.pale_bone_ward"))
    {
        this.addSummonPlating(_e, 30);
        local ward = ::new(this.SkillDir + "effects/pale_bone_ward_effect");
        ward.m.Turns = 3 + ::BGP.Necro.spellDurationBonus(_user);
        _e.getSkills().add(ward);
    }
};

local raiseForge = ::BGP.Necro.raise;
::BGP.Necro.raise = function( _actor, _tile )
{
    local entity = raiseForge(_actor, _tile);
    if (entity != null && S.Battle != null)
        S.onPaleSummoned(_actor, entity);
    return entity;
};

// 亡潮蓄能：我方每累计击杀 4 名敌人，导师恢复 15 疲劳，下一次衰弱术与岁月诅咒免费（每场最多 3 次）
S.KillHooks.push(function( _killer, _victim )
{
    local chief = this.chief();
    if (!this.hasEnchant("tide") || _killer == null || ::MSU.isNull(_killer) || chief == null || _victim.isAlliedWith(chief))
        return;
    local faction = _killer.getFaction();
    if (faction != ::Const.Faction.Player && faction != ::Const.Faction.PlayerAnimals)
        return;
    this.Battle.TideKills <- ("TideKills" in this.Battle ? this.Battle.TideKills : 0) + 1;
    local charges = "TideCharges" in this.Battle ? this.Battle.TideCharges : 0;
    if (this.Battle.TideKills % 4 != 0 || charges >= 3)
        return;
    this.Battle.TideCharges <- charges + 1;
    this.Battle.TideFree <- true;
    local chief = this.chief();
    if (chief != null && chief.isAlive() && chief.isPlacedOnMap())
    {
        chief.setFatigue(::Math.max(0, chief.getFatigue() - 15));
        chief.setDirty(true);
        ::Tactical.EventLog.log("亡者的潮水涌回导师体内：恢复 15 点疲劳，下一次衰弱术与岁月诅咒免费。");
    }
});

foreach (script in ["scripts/skills/actives/pale_weaken", "scripts/skills/actives/bgp_necro_curse_of_ages_skill"])
{
    S.Mod.hook(script, function(q)
    {
        q.getActionPointCost = @(__original) function()
        {
            local s = ::PaleSovereign;
            if (s.Battle != null && "TideFree" in s.Battle && s.Battle.TideFree && s.isChief(this.getContainer().getActor()))
                return 0;
            return __original();
        };
        q.getFatigueCost = @(__original) function()
        {
            local s = ::PaleSovereign;
            if (s.Battle != null && "TideFree" in s.Battle && s.Battle.TideFree && s.isChief(this.getContainer().getActor()))
                return 0;
            local cost=__original();
            if ("FH" in s && "hasImperium" in s.FH && s.FH.hasImperium(30) && s.isChief(this.getContainer().getActor()))
                return ::Math.floor(cost*0.75).tointeger();
            return cost;
        };
        q.onUse = @(__original) function( _user, _targetTile )
        {
            local s = ::PaleSovereign;
            local free = s.Battle != null && "TideFree" in s.Battle && s.Battle.TideFree && s.isChief(_user);
            local result = __original(_user, _targetTile);
            if (free && result)
                s.Battle.TideFree = false;
            return result;
        };
    });
}
