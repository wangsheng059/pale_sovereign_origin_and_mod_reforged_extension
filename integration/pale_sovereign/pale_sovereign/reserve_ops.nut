local S = ::PaleSovereign;

// 1.7.0 防腐尸骸的通用用途：耗骸续召、急救骨髓膏、战地急修、拆解重组、拆骨充备、加固尸车

// ---------------- 耗骸续召（战斗中） ----------------
S.ExtraSummonCost <- 2;
S.extraSummonCap <- @() this.isAscended() ? 2 : 1;

S.canExtraSummon <- function( _actor )
{
    return this.isActive() && this.Battle != null && _actor != null && this.isChief(_actor)
        && ("ExtraSummons" in this.Battle ? this.Battle.ExtraSummons : 0) < this.extraSummonCap()
        && this.get("Reserve") >= this.ExtraSummonCost;
};

S.payExtraSummon <- function( _actor )
{
    if (!this.canExtraSummon(_actor) || !this.changeReserve(-this.ExtraSummonCost))
        return false;
    this.Battle.ExtraSummons <- ("ExtraSummons" in this.Battle ? this.Battle.ExtraSummons : 0) + 1;
    ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_actor) + " 扯开一捆防腐尸骸，追加召唤（防腐尸骸剩余 " + this.get("Reserve") + " 点）");
    return true;
};

// 头、身护甲耐久同时加 _amount（召唤物战后消散，等于临时护甲）
S.addSummonPlating <- function( _e, _amount )
{
    foreach (slot in [::Const.ItemSlot.Head, ::Const.ItemSlot.Body])
    {
        local item = _e.getItems().getItemAtSlot(slot);
        if (item == null)
            continue;
        item.m.ConditionMax += _amount;
        item.setCondition(item.getCondition() + _amount);
    }
};

// 召唤 / 复活出新的临时亡灵时（术法淬玉等在别处覆盖）
S.onPaleSummoned <- function( _user, _e ) {};

// 盗墓贼 / 解剖师 / 死灵法师 / 亡灵法师导师（活人）：骨髓膏与尸弹 AP −1、治疗 +25%
S.NecroHandlerBackgrounds <- ["background.graverobber", "background.anatomist", "background.bgp_necromancer", "background.pale_necromancer"];
S.isNecroHandler <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor) || this.isUndead(_actor))
        return false;
    local bgID = null;
    try
    {
        local background = _actor.getBackground();
        if (background != null && !::MSU.isNull(background))
            bgID = background.getID();
    }
    catch (e) { bgID = null; }
    return bgID != null && this.NecroHandlerBackgrounds.find(bgID) != null;
};

S.Mod.hook("scripts/skills/actives/pale_corpse_shot", function(q)
{
    q.onAfterUpdate = @(__original) function( _properties )
    {
        __original(_properties);
        this.m.ActionPointCost = ::PaleSovereign.isNecroHandler(this.getContainer().getActor()) ? 3 : 4;
    };
});

// ---------------- 营地：尸骸工坊 ----------------
S.MendSingle <- { Cost = 2, Pct = 0.45 };
S.MendAll <- { Cost = 4, Pct = 0.35 };
S.CoffinMendCost <- 4;
S.StripCost <- 4;
S.StripLimit <- 2;
S.SalvageCost <- 3;
S.SalvageCooldownHours <- 72;
S.Salvage <- [
    { Name = "工具", Amount = 45, Apply = @(_n) ::World.Assets.addArmorParts(_n) },
    { Name = "弹药", Amount = 150, Apply = @(_n) ::World.Assets.addAmmo(_n) },
    { Name = "医药", Amount = 30, Apply = @(_n) ::World.Assets.addMedicine(_n) }
];
S.CartCost <- { Reserve = 6, Money = 500, Tools = 15, Slots = 15, Limit = 6 };
S.PasteCost <- 2;
S.mendSingleCost <- @() ::Math.max(1, this.MendSingle.Cost - (("tailorMendDiscount" in this) ? this.tailorMendDiscount() : 0));
S.mendAllCost <- @() ::Math.max(1, this.MendAll.Cost - (("tailorMendDiscount" in this) ? this.tailorMendDiscount() : 0));
S.pasteYield <- @() 1 + (("anatomistPasteBonus" in this) ? this.anatomistPasteBonus() : 0);
S.slaughterGain <- @() this.SlaughterGain + (("butcherSlaughterBonus" in this) ? this.butcherSlaughterBonus() : 0);

S.stripCount <- function( _bro )
{
    return _bro.getFlags().has("PaleStripCount") ? _bro.getFlags().getAsInt("PaleStripCount") : 0;
};

S.strippableTraits <- function( _bro )
{
    // Query pure visible Trait skills only so backgrounds/specials/dynamic badges are never strippable.
    return this.pureTraits(_bro, false).filter(@(_, trait) !trait.isHidden()
        && trait.getID() != "trait.pale_former_comrade" && trait.getID() != "trait.pale_soul_scar"
        && trait.getID() != "trait.pale_gem_eyes" && trait.getID() != "trait.legacy_top"
        && trait.getID() != "trait.hsc_tarnished_champion");
};

S.injuredUndead <- function()
{
    return this.undead().filter(@(_, bro) bro.getHitpoints() < bro.getHitpointsMax());
};

S.mendUndead <- function( _units, _pct )
{
    foreach (bro in _units)
        bro.setHitpoints(::Math.minf(bro.getHitpointsMax(), bro.getHitpoints() + bro.getHitpointsMax() * _pct));
};

S.reserveWorkshopPanel <- function( _event, _screen )
{
    local assets = ::World.Assets, injured = this.injuredUndead(), hurt = [{ text = "受伤的常驻亡灵", short = "无人受伤", ok = injured.len() > 0 }], pet = this.mainPet(), captives = this.slaughterableCaptives();
    local work = @(_row, _apply) S.craftRow(_screen, _row, _apply), sheet = @(_name, _icon, _kind, _lore) { name = _name, icon = _icon, kind = _kind, sub = _kind, lore = _lore };
    local go = function( _page ) { return function() { return "@" + _page; }; };
    local add = function( _card, _more, _apply )
    {
        foreach (key, value in _more)
            _card[key] <- value;
        work(_card, _apply);
    };
    this.craftPage(_screen, "防腐尸骸能修补亡灵、熬成膏药，也能拆作战团的给养。");
    add(sheet("战地急修 · 单名", "skills/pale_rot_regen.png", "恢复 45% 生命值", "挑一名受伤的常驻亡灵，恢复 45% 最大生命值。"), { verb = "挑选亡灵", need = hurt, cost = this.craftCost(this.mendSingleCost()) }, go("x_mend"));
    add(sheet("战地急修 · 全队", "skills/pale_rot_regen.png", "各恢复 35% 生命值", "受伤的 " + injured.len() + " 名常驻亡灵各恢复 35% 最大生命值。"), { verb = "全队急修", need = hurt, cost = this.craftCost(this.mendAllCost()) }, function()
        {
            local c = S.mendAllCost();
            if (!S.changeReserve(-c))
                return null;
            local units = S.injuredUndead();
            S.mendUndead(units, S.MendAll.Pct);
            S.followerAwardXP("embalmer", 2);
            return "防腐师连夜把盐浆与筋线分给每一具受损的躯壳。\n\n（" + units.len() + " 名常驻亡灵各恢复 35% 最大生命值）";
        });
    if (this.oath() == this.Oath.Champion && pet != null)
        add(sheet("棺椁抢修", "ui/perk_groups/pale_undead_skeleton.png", "勇士伤势 −50%", pet.m.Name + " 当前伤势 " + ::Math.round(pet.m.Wounds) + "%。"), { verb = "抢修", need = [{ text = "受伤的勇士", short = "勇士无伤", ok = pet.m.Wounds > 0 }], cost = this.craftCost(this.CoffinMendCost) }, function()
        {
            if (!S.changeReserve(-S.CoffinMendCost))
                return null;
            pet.m.Wounds = ::Math.max(0, pet.m.Wounds - 50);
            pet.updateCompanion();
            return "你撬开棺盖，把熬好的骨髓膏一层层抹进勇士的裂骨。\n\n（" + pet.m.Name + " 的伤势降到 " + pet.m.Wounds + "%）";
        });
    add(sheet("拆解重组", "skills/pale_bone_break.png", "移除 1 个特质", "拆掉常驻亡灵的 1 个任意特质，每名限 " + this.StripLimit + " 次。"), { verb = "挑选亡灵", cost = this.craftCost(this.StripCost), need = [{ text = "可拆解的常驻亡灵", short = "无可拆解", ok = this.stripTargets().len() > 0 }] }, go("x_strip"));
    add(sheet("急救骨髓膏", "skills/pale_marrow_paste.png", "战斗中使用的药膏", "每次熬 " + this.pasteYield() + " 罐，放进背包即可在战斗中使用。现有 " + this.countItems("misc.pale_marrow_paste") + " 罐。"), { verb = "熬制", cost = this.craftCost(this.PasteCost), need = [{ text = "仓库空位", short = "仓库已满", ok = assets.getStash().hasEmptySlot() }] }, function()
        {
            local qty = S.pasteYield();
            if (!::World.Assets.getStash().hasEmptySlot() || !S.changeReserve(-S.PasteCost))
                return null;
            local stash = ::World.Assets.getStash();
            for (local k = 0; k < qty; ++k)
            {
                if (stash.hasEmptySlot())
                    stash.add(::new(S.ItemDir + "misc/pale_marrow_paste_item"));
                else
                    S.pendingItem("misc/pale_marrow_paste_item", 1);
            }
            S.followerAwardXP("embalmer", 2);
            S.followerAwardXP("blood_steward", 2);
            local bonusNote = qty > 1 ? "（解剖师改良配方，额外多得 1 罐）" : "";
            return "铁锅里的骨髓熬成了黑亮的膏子，盛进小陶罐，封上蜡。\n\n（获得 " + qty + " 罐急救骨髓膏" + bonusNote + "）";
        });
    local cool = this.get("SalvageAfter"), rest = this.worldHours() < cool, icons = { ["工具"] = "ui/icons/asset_supplies.png", ["弹药"] = "ui/icons/asset_ammo.png", ["医药"] = "ui/icons/asset_medicine.png" };
    foreach (entry in this.Salvage)
    {
        local salvage = entry;
        add(sheet("拆骨充备 · " + salvage.Name, salvage.Name in icons ? icons[salvage.Name] : "skills/pale_bone_break.png", "换取 " + salvage.Amount + " " + salvage.Name, "三种给养共用 3 天冷却。"), { verb = "拆骨", cost = this.craftCost(this.SalvageCost), need = rest ? [{ text = "冷却到第 " + (cool / 24 + 1) + " 天", short = "冷却中", ok = false }] : [] }, function()
        {
            if (!S.changeReserve(-S.SalvageCost))
                return null;
            salvage.Apply(salvage.Amount);
            S.followerAwardXP("embalmer", 2);
            S.set("SalvageAfter", S.worldHours() + S.SalvageCooldownHours);
            ::World.State.updateTopbarAssets();
            return "骨片磨成补甲的碎铁和骨镞，骨髓熬成药膏，连最后一点渣都派上了用场。\n\n（获得 " + salvage.Amount + " " + salvage.Name + "，3 天后可再次拆骨充备）";
        });
    }
    local cart = this.get("CartUpgrades"), full = cart >= this.CartCost.Limit, pay = this.craftCost(this.CartCost.Reserve, this.CartCost.Money);
    pay.push({ icon = "ui/icons/asset_supplies.png", name = "工具", need = this.CartCost.Tools, have = assets.getArmorParts(), tip = "" });
    add(sheet("加固尸车", "ui/icons/bag.png", "物品栏 +" + this.CartCost.Slots + " 格", "用长骨给尸车加一层骨架，已加固 " + cart + " / " + this.CartCost.Limit + " 次。"), { verb = "加固", cost = pay, state = full ? "已满" : "", off = full ? "加固次数已满" : "" }, function()
        {
            if (!S.changeReserve(-S.CartCost.Reserve))
                return null;
            ::World.Assets.addMoney(-S.CartCost.Money);
            ::World.Assets.addArmorParts(-S.CartCost.Tools);
            S.growStash(S.CartCost.Slots);
            S.set("CartUpgrades", S.get("CartUpgrades") + 1);
            ::World.State.updateTopbarAssets();
            return "你用尸骸里拆出的长骨给尸车加了一层骨架，又钉上新的挡板。\n\n（物品栏 +15 格，已加固 " + S.get("CartUpgrades") + " / " + S.CartCost.Limit + " 次）";
        });
    add(sheet("宰杀俘虏", "skills/pale_flesh_frenzy.png", "每名防腐尸骸 +" + this.slaughterGain(), "仓库里有 " + captives.len() + " 名俘虏。"), { verb = "挑选俘虏", need = [{ text = "仓库里的俘虏", short = "没有俘虏", ok = captives.len() > 0 }, this.reserveRoomNeed()] }, go("x_slaughter"));
};

S.reserveRoomNeed <- @() { text = "防腐尸骸低于上限", short = "尸骸已满", ok = this.get("Reserve") < this.reserveLimit() };
S.stripTargets <- @() this.undead().filter(@(_, bro) S.stripCount(bro) < S.StripLimit && S.strippableTraits(bro).len() > 0);

// 1.7.5 宰杀俘虏（捕奴 mod 的 misc.hsc_captive）：任意地点，每名 +1 点防腐尸骸；古堡献祭坑仍是 2 点
S.SlaughterGain <- 1;

S.slaughterableCaptives <- function()
{
    return ::World.Assets.getStash().getItems().filter(function( _, item )
    {
        if (item == null || item.getID() != "misc.hsc_captive")
            return false;
        try { return !item.m.HSC_Used; } catch (e) { return true; }
    });
};

S.captiveLabel <- function( _item )
{
    // 捕奴 mod 的俘虏名字里已带等级，例如“被俘的奴隶（1级）”
    local name = _item.getName();
    local champion = false;
    try { champion = _item.m.HSC_Champion == true; } catch (e) {}
    return champion && name.find("冠军") == null ? name + "（冠军）" : name;
};

S.captiveCard <- function( _item, _more )
{
    local card = { name = this.captiveLabel(_item), icon = "ui/items/" + _item.getIcon(), sub = "俘虏", kind = "俘虏" };
    foreach (key, value in _more)
        card[key] <- value;
    return card;
};

S.slaughterPanel <- function( _event, _screen )
{
    local gain = this.slaughterGain(), captives = this.slaughterableCaptives();
    this.craftPage(_screen, "每名俘虏换得 " + gain + " 点防腐尸骸" + (gain > this.SlaughterGain ? "，含屠夫专长 +1" : "") + "。", captives.len() == 0 ? "仓库里没有俘虏。" : "");
    foreach (captive in captives)
    {
        local item = captive;
        this.craftRow(_screen, this.captiveCard(item, { verb = "宰杀", state = "+" + gain + " 尸骸", need = [this.reserveRoomNeed()] }), function()
        {
            local stash = ::World.Assets.getStash();
            if (stash.getItems().find(item) == null || S.get("Reserve") >= S.reserveLimit())
                return "这名俘虏已经不在仓库里，或者防腐尸骸已满。";
            local name = item.getName(), before = S.get("Reserve");
            stash.remove(item);
            S.changeReserve(S.slaughterGain());
            ::World.State.updateTopbarAssets();
            return "刀起刀落，没有多余的声响。盗墓贼把尸身抬进盐桶，压上石板。\n\n（" + name + " 被宰杀，防腐尸骸 +" + (S.get("Reserve") - before) + "）";
        });
    }
};

S.mendPanel <- function( _event, _screen )
{
    local units = this.injuredUndead();
    this.craftPage(_screen, "挑一名受伤的常驻亡灵，恢复 45% 最大生命值。", units.len() == 0 ? "没有受伤的常驻亡灵。" : "");
    foreach (unit in units)
    {
        local bro = unit;
        this.unitRow(_screen, bro, { verb = "急修", sub = "生命值 " + bro.getHitpoints() + " / " + bro.getHitpointsMax(), cost = this.craftCost(this.mendSingleCost()) }, function()
        {
            if (!S.changeReserve(-S.mendSingleCost()))
                return null;
            S.mendUndead([bro], S.MendSingle.Pct);
            return bro.getName() + " 的裂口被新的骨肉填满。\n\n（生命 " + bro.getHitpoints() + " / " + bro.getHitpointsMax() + "）";
        });
    }
};

S.stripPanel <- function( _event, _screen )
{
    local units = this.stripTargets();
    this.craftPage(_screen, "拆掉常驻亡灵的 1 个任意特质，每名限 " + this.StripLimit + " 次。", units.len() == 0 ? "没有可以拆解的常驻亡灵。" : "");
    foreach (unit in units)
    {
        local bro = unit;
        this.unitRow(_screen, bro, { verb = "挑选特质", state = "已拆 " + this.stripCount(bro) + " / " + this.StripLimit, cost = this.craftCost(this.StripCost) }, function() { S.PickUnitID = bro.getID(); return "@x_strip_pick"; });
    }
};

S.stripPickPanel <- function( _event, _screen )
{
    local bro = this.findUndeadByID(this.PickUnitID);
    if (bro == null)
    {
        this.craftPage(_screen, "挑一个要拆掉的特质。", "这名常驻亡灵已经不在了。");
        return;
    }
    this.craftPage(_screen, "从 " + bro.getName() + " 身上拆掉一个特质。");
    foreach (trait in this.strippableTraits(bro))
    {
        local id = trait.getID();
        local name = trait.getName();
        local bad = this.isNegativeUndeadTrait(id);
        this.craftRow(_screen, { verb = "拆解", name = name, icon = trait.getIcon(), sub = bad ? "负面特质" : "正面特质", kind = bad ? "负面特质" : "正面特质", lore = this.stripBBCodeSimple(trait.getDescription()), cost = this.craftCost(this.StripCost) }, function()
        {
            if (!bro.getSkills().hasSkill(id) || S.stripCount(bro) >= S.StripLimit || !S.changeReserve(-S.StripCost))
                return "防腐尸骸不足，或这个特质已经不在了。";
            bro.getSkills().removeByID(id);
            bro.getSkills().collectGarbage();
            bro.getFlags().set("PaleStripCount", S.stripCount(bro) + 1);
            local flags = bro.getFlags();
            if (flags.has("PaleTitleTrait") && flags.get("PaleTitleTrait") == id)
                S.assignUndeadTitle(bro);
            bro.getSkills().update();
            return "骨锯沿着旧缝线走了一圈，那部分躯壳被整块拆下，接口处重新封好。\n\n（" + bro.getName() + " 失去【" + name + "】，已拆解 " + S.stripCount(bro) + " / " + S.StripLimit + " 次）";
        });
    }
};

S.addPage("x_reserve", "尸骸工坊", "reserve_workshop", @(_event, _screen) S.reserveWorkshopPanel(_event, _screen));
S.addPage("x_mend", "战地急修", "reserve_workshop", @(_event, _screen) S.mendPanel(_event, _screen), "@x_reserve");
S.addPage("x_strip", "拆解重组", "reserve_workshop", @(_event, _screen) S.stripPanel(_event, _screen), "@x_reserve");
S.addPage("x_strip_pick", "拆解重组", "reserve_workshop", @(_event, _screen) S.stripPickPanel(_event, _screen), "@x_strip");
S.addPage("x_slaughter", "宰杀俘虏", "reserve_workshop", @(_event, _screen) S.slaughterPanel(_event, _screen), "@x_reserve");

// ---------------- 宠物祛伤：花费 8 点防腐尸骸移除野兽/亡灵宠物永久伤 ----------------
S.PetInjuryCureCost <- 8;

S.isPetPermanentInjuryScript <- function( _q )
{
    return typeof _q == "string" && _q.find("scripts/skills/injury_permanent/") == 0;
};

S.petPermanentInjuries <- function( _item )
{
    local out = [];
    if (_item == null || !("m" in _item) || !("Quirks" in _item.m) || _item.m.Quirks == null)
        return out;
    local t = null;
    try { if ("getType" in _item) t = _item.getType(); } catch (e) { t = null; }
    if (t == null)
        return out;
    try
    {
        if (("Companions" in ::Const) && ("TypeList" in ::Const.Companions) && ("TomeReanimation" in ::Const.Companions.TypeList)
            && t == ::Const.Companions.TypeList.TomeReanimation)
            return out;
    }
    catch (e) {}
    foreach (q in _item.m.Quirks)
    {
        if (!this.isPetPermanentInjuryScript(q))
            continue;
        local name = q;
        try
        {
            local inst = ::new(q);
            if ("getName" in inst)
                name = inst.getName();
            else if ("Name" in inst.m)
                name = inst.m.Name;
        }
        catch (e) {}
        out.push({ Script = q, Name = name });
    }
    return out;
};

S.injuredCompanionPets <- function()
{
    local out = [];
    local seen = [];
    foreach (bro in ::World.getPlayerRoster().getAll())
    {
        if (bro == null || ::MSU.isNull(bro) || !bro.isAlive())
            continue;
        local items = bro.getItems();
        if (items == null)
            continue;
        local acc = items.getItemAtSlot(::Const.ItemSlot.Accessory);
        if (acc != null && seen.find(acc) == null)
        {
            local injs = this.petPermanentInjuries(acc);
            if (injs.len() > 0)
            {
                seen.push(acc);
                out.push({ Item = acc, Location = bro.getName() + " 饰品栏", Injuries = injs });
            }
        }
        foreach (bi in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
        {
            if (bi == null || seen.find(bi) != null)
                continue;
            local injs = this.petPermanentInjuries(bi);
            if (injs.len() > 0)
            {
                seen.push(bi);
                out.push({ Item = bi, Location = bro.getName() + " 背包", Injuries = injs });
            }
        }
    }
    foreach (it in ::World.Assets.getStash().getItems())
    {
        if (it == null || seen.find(it) != null)
            continue;
        local injs = this.petPermanentInjuries(it);
        if (injs.len() > 0)
        {
            seen.push(it);
            out.push({ Item = it, Location = "仓库", Injuries = injs });
        }
    }
    return out;
};

S.applyPetInjuryCure <- function( _item, _script, _injName )
{
    if (_item == null || !("m" in _item) || !("Quirks" in _item.m) || _item.m.Quirks == null)
        return "这只宠物已经不在原处了。";
    local idx = _item.m.Quirks.find(_script);
    if (idx == null)
        return _item.m.Name + " 身上已经没有【" + _injName + "】了。";
    if (!this.changeReserve(-this.PetInjuryCureCost))
        return "防腐尸骸不足（需要 " + this.PetInjuryCureCost + " 点，库存 " + this.get("Reserve") + " 点）。";
    _item.m.Quirks.remove(idx);
    try { _item.updateCompanion(); } catch (e) {}
    ::World.State.updateTopbarAssets();
    return "防腐师掀开兽笼与棺盖，把熬稠的骨髓膏与粗盐筋线一点点缝进旧伤深处。黑气散尽后，残缺的部位重新生合，再不见往日的暗伤。\n\n（"
        + _item.m.Name + " 永久移除【" + _injName + "】）";
};

S.petCurePanel <- function( _event, _screen )
{
    local pets = this.injuredCompanionPets();
    this.craftPage(_screen, "用精炼的骨髓修补野兽与亡灵宠物的旧伤，每次移除 1 处永久伤。", pets.len() == 0 ? "没有带永久伤的宠物。" : "");
    foreach (entry in pets)
        foreach (injury in entry.Injuries)
        {
            local item = entry.Item, script = injury.Script, name = injury.Name;
            this.craftRow(_screen, { verb = "祛伤", name = item.m.Name, icon = "ui/items/" + item.getIcon(), sub = "移除「" + name + "」", kind = entry.Location, traits = [{ name = "永久伤", desc = name, bad = true }],
                cost = this.craftCost(this.PetInjuryCureCost) }, @() S.applyPetInjuryCure(item, script, name));
        }
};



S.addPage("x_pet_cure", "宠物祛伤", "reserve_workshop", @(_event, _screen) S.petCurePanel(_event, _screen));

local campPanelReserve = S.campPanel;
S.campPanel = function( _event, _screen )
{
    local injuredPets = this.injuredCompanionPets();
    if (injuredPets.len() > 0)
        this.option(_screen, "宠物祛伤（" + injuredPets.len() + "）", function() { return "@x_pet_cure"; });
    if (this.oath() != this.Oath.None)
        this.option(_screen, "尸骸工坊", @() "@x_reserve");
    return campPanelReserve.call(this, _event, _screen);
};
