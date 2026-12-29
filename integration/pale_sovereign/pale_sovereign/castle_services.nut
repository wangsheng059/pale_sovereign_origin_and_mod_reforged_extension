local S = ::PaleSovereign;

S.takeItems <- function( _id, _count )
{
    local stash = ::World.Assets.getStash();
    local items = stash.getItems().filter(@(_, item) item != null && item.getID() == _id);
    if (items.len() < _count)
        return false;
    for (local i = 0; i < _count; ++i)
        stash.remove(items[i]);
    return true;
};

S.castleTombs <- function( _town )
{
    local key = this.siteKey(_town.getTile());
    return _town.m.Stash.getItems().filter(@(_, item) S.isCoffin(item)
        && ::World.Flags.get("Pale." + S.petKey(item.m.PaleID, "Tomb")) == key);
};

S.storeCastleCoffin <- function( _town, _item, _put )
{
    if (!this.castleHas(_town, "pale_mausoleum"))
        return "这座古堡还没有勇士陵寝。";
    local carry = ::World.Assets.getStash();
    local tomb = _town.m.Stash;
    local from = _put ? carry : tomb;
    local to = _put ? tomb : carry;
    if (_put && this.castleTombs(_town).len() >= 3)
        return "陵寝的三座墓室都满了。";
    if (!to.hasEmptySlot() || from.getItems().find(_item) == null)
        return "没有足够的空位，棺椁留在原处。";
    from.remove(_item);
    if (!to.add(_item))
    {
        from.add(_item);
        return "棺椁留在原处。";
    }
    this.petSet(_item, "Tomb", _put ? this.siteKey(_town.getTile()) : "");
    return _put ? "棺椁已停入陵寝。" : "棺椁已送回战团物品栏。";
};

S.castleTrain <- function( _bro, _levels = 1 )
{
    for (local i = 0; i < _levels; ++i)
    {
        local xp = _bro.getXPForNextLevel() - _bro.getXP();
        if (xp <= 0)
            break;
        _bro.addXP(xp, false);
        _bro.updateLevel();
    }
};

S.forgeTargetName <- function( _target, _pet )
{
    return _pet ? _target.m.Name : _target.getName();
};

S.SaltCellarPeriodDays <- 5;
S.SacrificePitDailyCorpse <- 2;
S.sacrificeCorpseGain <- @() 2 + (("butcherSlaughterBonus" in this) ? this.butcherSlaughterBonus() : 0);

S.castleDaily = function()
{
    if ("migrateCastleParties" in this)
        this.migrateCastleParties();
    local present = this.castleHere(0);
    if (this.castleHas(present, "pale_salt_cellar"))
        this.repairUndead(true);
    else
        this.repairUndead();

    local jadePeriod = ("castleJadePeriodDays" in this) ? this.castleJadePeriodDays() : 10;
    local saltPeriod = ("saltCellarPeriodDays" in this) ? this.saltCellarPeriodDays() : this.SaltCellarPeriodDays;
    foreach (town in this.castles())
    {
        // 每座亡灵古堡每 10 天（石匠 9 天）产出 1 枚古代魂玉（两条路线通用），仓库满时暂存，有空位再发
        local castleFlags = town.getFlags();
        local today = ::World.getTime().Days;
        if (castleFlags.getAsInt("PaleJadeDay") == 0)
            castleFlags.set("PaleJadeDay", today + jadePeriod);
        else if (today >= castleFlags.getAsInt("PaleJadeDay"))
        {
            castleFlags.set("PaleJadeDay", today + jadePeriod);
            this.pendingItem("misc/pale_jade_item");
        }
        // 盐窖每 5 天（矿工 4 天）产出 1 袋矿盐（trade/salt_item），仓库满时同样暂存自动补发
        if (this.castleHas(town, "pale_salt_cellar"))
        {
            if (castleFlags.getAsInt("PaleSaltDay") == 0)
                castleFlags.set("PaleSaltDay", today + saltPeriod);
            else if (today >= castleFlags.getAsInt("PaleSaltDay"))
            {
                castleFlags.set("PaleSaltDay", today + saltPeriod);
                this.pendingItem("trade/salt_item");
            }
        }
        // 献祭坑每日被动封存 2 点防腐尸骸（原手工献俘换 2–3 点保留）
        if (this.castleHas(town, "pale_sacrifice_pit"))
            this.changeReserve(this.SacrificePitDailyCorpse);
        if ("refreshCastleContracts" in this)
            this.refreshCastleContracts(town, false);
        if (!this.castleHas(town, "pale_mausoleum"))
            continue;
        foreach (pet in this.castleTombs(town))
        {
            pet.m.Wounds = ::Math.max(0, pet.m.Wounds - 10);
            pet.addXP(this.oath()==this.Oath.Champion && "FH" in this && "siphoning" in this.FH && this.FH.siphoning()?15:10);
        }
    }
    if (present == null || !::World.Assets.getStash().hasEmptySlot())
        return;
    local flags = present.getFlags();
    local day = ::World.getTime().Days;
    foreach (resource in [
        { Location = "attached_location.gold_mine", Key = "PaleGoldDay", Period = 7, Path = "loot/pale_gold_ingot_item" },
        { Location = "attached_location.ore_smelters", Key = "PaleMetalDay", Period = 3, Path = "trade/copper_ingots_item" }
    ])
    {
        local site = present.getLocation(resource.Location);
        if (site == null || !site.isActive() || day < flags.getAsInt(resource.Key) || !::World.Assets.getStash().hasEmptySlot())
            continue;
        ::World.Assets.getStash().add(::new(this.ItemDir + resource.Path));
        flags.set(resource.Key, day + resource.Period);
    }
};

S.castleWorldTick = function()
{
    local present = this.castleHere(0);
    local now = this.worldHours();
    foreach (town in this.castles())
        this.castleForgeTick(town, town == present, now);

};

S.castleAnvil <- function( _town )
{
    local flags = _town.getFlags();
    local assets = ::World.Assets;
    if (!this.castleHas(_town, "pale_soul_anvil") || this.worldHours() < flags.getAsInt("PaleAnvilAfter")
        || assets.getMoney() < 200 || assets.getArmorParts() < 10 || !this.takeItems("misc.copper_ingots", 1))
        return "材料不足或锻台尚在冷却。";
    if (!this.addMaterials("chain", 1))
    {
        assets.getStash().add(::new(this.ItemDir + "trade/copper_ingots_item"));
        return "仓库没有空位。";
    }
    assets.addMoney(-200);
    assets.addArmorParts(-10);
    flags.set("PaleAnvilAfter", this.worldHours() + this.smithCooldownHours());
    return "消耗 200 克朗、10 工具和 1 块铜锭，铸出 1 根缚魂锁链。";
};

// 古堡中庭：每处设施一条，右侧写当前状态
S.castleHallPanel <- function( _screen, _town )
{
    local flags = _town.getFlags(), today = ::World.getTime().Days, news = flags.get("PaleForgeNotice"), immune = flags.getAsInt("PaleRaidImmuneUntil");
    local due = function( _key, _period )
    {
        if (flags.getAsInt(_key) == 0)
            flags.set(_key, today + _period);
        return "第 " + flags.getAsInt(_key) + " 天";
    };
    local jade = ("castleJadePeriodDays" in this) ? this.castleJadePeriodDays() : 10, salt = ("saltCellarPeriodDays" in this) ? this.saltCellarPeriodDays() : this.SaltCellarPeriodDays;
    this.craftPage(_screen, "每座古堡使防腐尸骸上限 +30。地窖每 " + jade + " 天凝出 1 枚古代魂玉，下一枚在" + due("PaleJadeDay", jade) + "。"
        + (immune > today ? "前哨已拔除，第 " + immune + " 天前敌营不会袭扰古堡。" : ""));
    if (typeof news == "string")
        this.CraftPage.news = news;
    foreach (key in ["pale_soul_furnace", "pale_salt_cellar", "pale_mausoleum", "pale_dead_barracks", "pale_sacrifice_pit"])
    {
        if (!this.castleHas(_town, key))
            continue;
        local data = this.CastleBuildings[key], page = data.Page, sub = "", state = "";
        if (key == "pale_soul_furnace")
        {
            sub = "名器、骨甲、坐骑与骑枪";
            state = "炉槽 " + this.activeCastleForgeSlots(_town).len() + " / " + this.castleForgeCap(_town);
        }
        else if (key == "pale_salt_cellar")
        {
            sub = "六种防腐秘仪";
            state = "矿盐 " + due("PaleSaltDay", salt);
        }
        else if (key == "pale_mausoleum")
        {
            sub = "寄存候补棺椁";
            state = "墓室 " + this.castleTombs(_town).len() + " / 3";
        }
        else if (key == "pale_dead_barracks")
            sub = "征召常驻亡灵";
        else
        {
            sub = "俘虏换防腐尸骸或经验";
            state = "俘虏 " + this.slaughterableCaptives().len() + " 名";
        }
        this.craftRow(_screen, { verb = "进入", open = true, name = data.Name, icon = data.Badge, sub = sub, state = state, kind = sub, lore = data.Flavor, traits = [{ name = "用途", desc = data.Effect, bad = false }] }, @() "@" + page);
    }
    if (this.castleHas(_town, "pale_soul_anvil"))
    {
        local data = this.CastleBuildings.pale_soul_anvil, wait = flags.getAsInt("PaleAnvilAfter") - this.worldHours(), cost = this.craftCost(0, 200);
        cost.push({ icon = "ui/icons/asset_supplies.png", name = "工具", need = 10, have = ::World.Assets.getArmorParts().tointeger(), tip = "" });
        cost.push({ icon = this.ledgerItemIcon("trade/copper_ingots_item"), name = "铜锭", need = 1, have = this.countItems("misc.copper_ingots"), tip = "" });
        this.craftRow(_screen, { verb = "打造", name = data.Name, icon = data.Badge, sub = "铸 1 根缚魂锁链", kind = "缚魂锁链 +1", lore = data.Flavor, traits = [{ name = "用途", desc = data.Effect, bad = false }], cost = cost,
            need = [{ text = "锻台冷却完毕" + (wait > 0 ? "（还有 " + ::Math.ceil(wait / 24.0).tointeger() + " 天）" : ""), short = "锻台冷却中", ok = wait <= 0 }], time = "立即完成" }, @() S.castleAnvil(_town));
    }
    if (!this.castleHas(_town, "pale_dead_barracks") && ("countTombEliteCandidates" in this))
    {
        local found = this.countTombEliteCandidates(_town);
        if (found > 0)
            this.craftRow(_screen, { verb = "查看", open = true, name = "古冢亡灵候补", icon = "skills/pale_grave_pact_status.png", sub = "从古冢带回的精锐", state = found + " 名", kind = "常驻亡灵", lore = "石棺撬开后，它们一直站在地窖里等候发落。" }, @() "@x_castle_tomb_recruits");
    }
};

S.castlePanel <- function( _screen )
{
    local town = this.castleHere();
    local page = _screen.ID.find("castle_forge") == 0 ? "castle_forge" : _screen.ID;
    this.craftPage(_screen, "", "这座古堡还没有这处设施。");
    if (page != "castle")
        foreach (data in this.CastleBuildings)
            if (data.Page == page)
                _screen.Text = data.Flavor;
    if (town == null)
    {
        _screen.Text = "这里没有已完工的古堡。";
        return;
    }
    local flags = town.getFlags();
    switch (_screen.ID)
    {
        case "castle":
            this.castleHallPanel(_screen, town);
            break;
        case "castle_tombs":
            if (!this.castleHas(town, "pale_mausoleum"))
                break;
            local coffins = this.castleTombs(town), spare = ::World.Assets.getStash().getItems().filter(@(_, item) S.isCoffin(item));
            this.craftPage(_screen, "寄存的棺椁每天恢复 10% 最大生命值并获得 10 经验。墓室 " + coffins.len() + " / 3。", coffins.len() + spare.len() == 0 ? "陵寝空着，仓库里也没有棺椁。" : "");
            foreach (pet in coffins)
            {
                local coffin = pet;
                this.craftRow(_screen, this.coffinCard(coffin, { verb = "领回", state = "寄存中" }), @() S.storeCastleCoffin(town, coffin, false));
            }
            foreach (pet in spare)
            {
                local coffin = pet;
                this.craftRow(_screen, this.coffinCard(coffin, { verb = "寄存", need = [{ text = "空余墓室", short = "墓室已满", ok = coffins.len() < 3 }] }), @() S.storeCastleCoffin(town, coffin, true));
            }
            break;
        case "castle_barracks":
            if (!this.castleHas(town, "pale_dead_barracks"))
                break;
            local trained = flags.get("PaleBarracksUpgraded") == true;
            this.recruitPoolPanel(_screen, town, 3, trained ? 2 : 0);
            if (trained)
                break;
            local upgCost = ::Math.round(1000 * (("masonBuildCostMult" in this) ? this.masonBuildCostMult() : 1.0)).tointeger();
            this.craftRow(_screen, { verb = "升级", name = "升级亡者兵营", icon = "ui/icons/asset_supplies.png", sub = "新兵起始等级 +2", kind = "永久扩建", lore = "此后新征召的亡灵起始等级 +2。", cost = this.craftCost(0, upgCost) }, function()
            {
                ::World.Assets.addMoney(-upgCost);
                flags.set("PaleBarracksUpgraded", true);
                return "此后新征召的亡灵起始等级提高 2 级。";
            });
            break;
        case "castle_sacrifice":
            if (!this.castleHas(town, "pale_sacrifice_pit"))
                break;
            local captives = this.slaughterableCaptives(), pitGain = this.sacrificeCorpseGain();
            this.craftPage(_screen, "每日封存 " + this.SacrificePitDailyCorpse + " 点防腐尸骸。每名俘虏可换 " + pitGain + " 点防腐尸骸" + (pitGain > 2 ? "（含屠夫专长 +1）" : "") + "，或 200 点导师经验。", captives.len() == 0 ? "仓库里没有可以献祭的俘虏。" : "");
            foreach (captive in captives)
            {
                local item = captive;
                this.craftRow(_screen, this.captiveCard(item, { verb = "押到坑沿" }), function() { S.SacrificeItemID = item.getInstanceID(); return "@x_castle_sacrifice_pick"; });
            }
            break;
    }
    if (_screen.ID != "castle")
        this.option(_screen, "回到亡灵古堡", @() "@castle");
};

S.SacrificeItemID <- 0;

S.castleSacrificePickPanel <- function( _event, _screen )
{
    local town = this.castleHere();
    if (town == null || !this.castleHas(town, "pale_sacrifice_pit"))
    {
        this.craftPage(_screen, "献祭坑", "这里没有献祭坑。");
        return "fort_pit";
    }
    local target = null;
    foreach (item in this.slaughterableCaptives())
        if (item.getInstanceID() == this.SacrificeItemID)
        {
            target = item;
            break;
        }
    if (target == null)
    {
        this.craftPage(_screen, "献祭坑", "这名俘虏已经不在仓库里了。");
        return "fort_pit";
    }
    local label = this.captiveLabel(target), pitGain = this.sacrificeCorpseGain();
    this.craftPage(_screen, label + " 已被押到坑沿。");
    this.craftRow(_screen, { verb = "献祭", name = "封存防腐尸骸", icon = "skills/pale_corpse_shot.png", sub = "防腐尸骸 +" + pitGain, kind = "防腐尸骸 +" + pitGain, need = [this.reserveRoomNeed()] }, function()
        {
            local stash = ::World.Assets.getStash();
            if (stash.getItems().find(target) == null || S.get("Reserve") >= S.reserveLimit())
                return "防腐尸骸已满，或这名俘虏已不在仓库里。";
            local before = S.get("Reserve");
            local gain = S.sacrificeCorpseGain();
            stash.remove(target);
            S.changeReserve(gain);
            ::World.State.updateTopbarAssets();
            return "一声闷响落进坑底。盐袋很快合拢，" + label + " 化作了战团的储备。\n\n（防腐尸骸 +" + (S.get("Reserve") - before) + "，现有 " + S.get("Reserve") + " / " + S.reserveLimit() + " 点）";
        });
    this.craftRow(_screen, { verb = "献祭", name = "导师经验", icon = "ui/icons/xp_received.png", sub = "导师经验 +200", kind = "导师经验 +200", need = [{ text = "导师在队中", short = "导师不在", ok = this.chief() != null }] }, function()
        {
            local stash = ::World.Assets.getStash();
            local chief = S.chief();
            if (chief == null || stash.getItems().find(target) == null)
                return "现在不能举行献祭。";
            stash.remove(target);
            chief.addXP(200);
            chief.updateLevel();
            return "幽绿的魂火从坑底卷起，将 " + label + " 最后的生机尽数抽入法杖。\n\n（导师获得 200 经验）";
        });
    return "fort_pit";
};

S.addPage("x_castle_sacrifice_pick", "献祭坑", "fort_pit", @(_event, _screen) S.castleSacrificePickPanel(_event, _screen), "@castle_sacrifice");
