// Consecrated Crusader equipment restrictions (5-layer wear/bag/fusion/soul-mark/load guard)
// and Castle Soul Furnace high-cost "Desecrate" (亵渎重铸, job index 7, 24 hours) recipe.
local S = ::PaleSovereign;
local mod = S.Mod;

S.ConsecratedTooltipText <- "[color=#d49b2a][圣教祝圣][/color] 散溢净世圣光：亡灵单位与亡灵法师（包括导师）无法穿戴或放入背包。";
S.DesecratedTooltipText <- "[color=#8a5cc4][堕圣重铸][/color] 净世圣光已被古堡魂炉幽火侵蚀：亡灵单位与亡灵法师可穿戴，承受圣火与祝圣伤害 [color=" + ::Const.UI.Color.NegativeValue + "]+10%[/color]。";

S.unwrapItem <- function( _item )
{
    if (_item == null || ::MSU.isNull(_item))
        return null;
    local raw = typeof _item == "instance" ? _item.get() : _item;
    return raw;
};

S.isDesecratedItem <- function( _item )
{
    local raw = this.unwrapItem(_item);
    if (raw == null)
        return false;
    local desec = false;
    try { desec = raw.m.IsPaleDesecrated == true; } catch (e) { desec = false; }
    return desec;
};

S.isConsecratedItem <- function( _item )
{
    local raw = this.unwrapItem(_item);
    if (raw == null)
        return false;
    if (this.isDesecratedItem(raw))
        return false;
    local cons = false;
    try { cons = raw.m.IsPaleCrusaderConsecrated == true; } catch (e) { cons = false; }
    return cons;
};

// Returns true iff _actor is an Undead unit OR a Necromancer (including the Pale Sovereign Mentor).
S.isForbiddenFromConsecrated <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return false;
    local raw = typeof _actor == "instance" ? _actor.get() : _actor;
    if (raw == null)
        return false;

    if (this.isUndeadTarget(raw))
        return true;

    if (this.isChief(raw))
        return true;

    try
    {
        if (raw.getType() == ::Const.EntityType.Necromancer)
            return true;
    }
    catch (e) {}

    try
    {
        local bg = raw.getBackground();
        if (bg != null)
        {
            local bgID = bg.getID();
            if (bgID == "background.pale_necromancer" || bgID == "background.bgp_necromancer")
                return true;
        }
    }
    catch (e2) {}

    try
    {
        local sk = raw.getSkills();
        if (sk != null && (sk.hasSkill("actives.bgp_necro_raise") || sk.hasSkill("actives.bgp_necro_raise_dead") || sk.hasSkill("actives.raise_undead")))
            return true;
    }
    catch (e3) {}

    return false;
};

// Shared tooltip & holy-vulnerability helper called by all pale_crusader_* items.
S.appendConsecratedTooltip <- function( _item, _ret, _braveryBonus = 0, _extraLines = null )
{
    if (_braveryBonus > 0)
    {
        _ret.push({
            id = 61,
            type = "text",
            icon = "ui/icons/bravery.png",
            text = "决心 [color=" + ::Const.UI.Color.PositiveValue + "]+" + _braveryBonus + "[/color]"
        });
    }
    if (_extraLines != null)
    {
        foreach (idx, ln in _extraLines)
        {
            _ret.push({
                id = 62 + idx,
                type = "text",
                icon = "icon" in ln ? ln.icon : "ui/icons/special.png",
                text = ln.text
            });
        }
    }
    if (this.isDesecratedItem(_item))
    {
        if (_item != null && _item.isItemType(::Const.Items.ItemType.Weapon))
        {
            _ret.push({
                id = 77,
                type = "text",
                icon = "ui/icons/regular_damage.png",
                text = "对圣教军单位造成的伤害 [color=" + ::Const.UI.Color.PositiveValue + "]+20%[/color]"
            });
        }
        _ret.push({
            id = 78,
            type = "text",
            icon = "ui/icons/special.png",
            text = this.DesecratedTooltipText
        });
    }
    else if (this.isConsecratedItem(_item))
    {
        if (_item.isItemType(::Const.Items.ItemType.Weapon))
        {
            _ret.push({
                id = 77,
                type = "text",
                icon = "ui/icons/regular_damage.png",
                text = "对亡灵坐骑造成的伤害 [color=" + ::Const.UI.Color.PositiveValue + "]+25%[/color]"
            });
        }
        _ret.push({
            id = 78,
            type = "text",
            icon = "ui/icons/warning.png",
            text = this.ConsecratedTooltipText
        });
    }
    return _ret;
};

S.isHolyDamageSkill <- function( _skill )
{
    if (_skill == null || ::MSU.isNull(_skill))
        return false;
    local sid = "";
    try { sid = _skill.getID(); } catch (e) { sid = ""; }
    return sid == "actives.pale_crusader_sanctify"
        || sid == "actives.pale_crusader_holy_smite"
        || sid == "actives.pale_crusader_mercy"
        || sid == "actives.throw_holy_water"
        || sid == "effects.pale_crusader_sanctified";
};

S.applyDesecratedHolyPenalty <- function( _item, _skill, _properties )
{
    if (this.isDesecratedItem(_item) && this.isHolyDamageSkill(_skill))
        _properties.DamageReceivedTotalMult *= 1.10;
};

S.applyDesecratedWeaponBonus <- function( _skill, _target, _properties )
{
    if (_skill == null || !_skill.isAttack() || _target == null || ::MSU.isNull(_target))
        return;
    if (!this.isCrusaderActor(_target))
        return;
    local w = null;
    try { w = this.unwrapItem(_skill.getItem()); } catch (e) { w = null; }
    if (w != null && this.isDesecratedItem(w) && w.isItemType(::Const.Items.ItemType.Weapon))
        _properties.DamageTotalMult *= 1.20;
};

// Desecrate an eligible Named or Legendary consecrated item in place.
S.desecrateCrusaderItem <- function( _item )
{
    local raw = this.unwrapItem(_item);
    if (raw == null || !this.isConsecratedItem(raw))
        return false;
    if (!raw.isItemType(::Const.Items.ItemType.Named) && !raw.isItemType(::Const.Items.ItemType.Legendary))
        return false;

    raw.m.IsPaleDesecrated <- true;
    raw.m.IsPaleCrusaderConsecrated <- false;
    if ("onPaleDesecrate" in raw)
        raw.onPaleDesecrate();
    local curName = raw.getName();
    if (curName != null && curName.find("堕圣 · ") != 0)
        raw.m.Name = "堕圣 · " + curName;
    return true;
};

// ---------------- Interception Layers 1 & 2: item_container.equip + addToBag ----------------
mod.hook("scripts/items/item_container", function(q)
{
    q.equip = @(__original) function( ... )
    {
        local item = vargv.len() > 0 ? vargv[0] : null;
        if (!::BGP.NecroPet.IsLoading && S.isConsecratedItem(item) && S.isForbiddenFromConsecrated(this.getActor()))
            return false;
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };

    q.addToBag = @(__original) function( ... )
    {
        local item = vargv.len() > 0 ? vargv[0] : null;
        if (!::BGP.NecroPet.IsLoading && S.isConsecratedItem(item) && S.isForbiddenFromConsecrated(this.getActor()))
            return false;
        local args = [this];
        args.extend(vargv);
        return __original.acall(args);
    };
});

// AfterHooks rawHookTree ensures mods using legacy ::mods_hookExactClass("items/item_container") (e.g. Two-Weapon Fighter) cannot bypass the ban.
S.installConsecratedHookTree <- function()
{
    mod.rawHookTree("scripts/items/item_container", function(p)
    {
        if ("equip" in p && !("PaleConsecratedEquipGuard" in p))
        {
            p.PaleConsecratedEquipGuard <- true;
            local origEquip = p.equip;
            p.equip <- function( ... )
            {
                local item = vargv.len() > 0 ? vargv[0] : null;
                if (!::BGP.NecroPet.IsLoading && S.isConsecratedItem(item) && S.isForbiddenFromConsecrated(this.getActor()))
                    return false;
                local args = [this];
                args.extend(vargv);
                return origEquip.acall(args);
            };
        }
        if ("addToBag" in p && !("PaleConsecratedBagGuard" in p))
        {
            p.PaleConsecratedBagGuard <- true;
            local origBag = p.addToBag;
            p.addToBag <- function( ... )
            {
                local item = vargv.len() > 0 ? vargv[0] : null;
                if (!::BGP.NecroPet.IsLoading && S.isConsecratedItem(item) && S.isForbiddenFromConsecrated(this.getActor()))
                    return false;
                local args = [this];
                args.extend(vargv);
                return origBag.acall(args);
            };
        }
    });
};

// ---------------- Interception Layer 3: Castle Forge namedStashItems filter ----------------
if ("namedStashItems" in S)
{
    local baseNamedStashItems = S.namedStashItems;
    S.namedStashItems = function()
    {
        return baseNamedStashItems.call(this).filter(@(_, item) !S.isConsecratedItem(item));
    };
}

// ---------------- Interception Layer 4: Soul Chain Oath-Inheritance weapon filter ----------------
if ("markSoul" in S)
{
    local baseMarkSoulForConsecrated = S.markSoul;
    S.markSoul = function( _target )
    {
        local ok = baseMarkSoulForConsecrated.call(this, _target);
        if (ok && this.Battle != null && this.Battle.Mark != null && this.Battle.Mark.Named != null)
        {
            local w = _target != null ? _target.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand) : null;
            if (w != null && this.isConsecratedItem(w))
                this.Battle.Mark.Named = null;
        }
        return ok;
    };
}

// ---------------- Interception Layer 5: Save-Load Roster Sanitizer ----------------
S.sanitizeConsecratedRosterOnLoad <- function()
{
    if (!("Assets" in ::World) || ::World.Assets == null)
        return;
    local roster = null;
    try { roster = ::World.getPlayerRoster(); } catch (e) { roster = null; }
    if (roster == null)
        return;

    foreach (bro in roster.getAll())
    {
        if (bro == null || ::MSU.isNull(bro) || !this.isForbiddenFromConsecrated(bro))
            continue;
        local items = bro.getItems();
        if (items == null)
            continue;
        foreach (it in clone items.getAllItems())
        {
            if (it == null || !this.isConsecratedItem(it))
                continue;
            local removed = false;
            if (it.getCurrentSlotType() == ::Const.ItemSlot.Bag)
                removed = items.removeFromBag(it);
            else
                removed = items.unequip(it);
            if (removed)
            {
                local stash = ::World.Assets.getStash();
                if (stash != null && stash.hasEmptySlot())
                    stash.add(it);
                else if (stash != null)
                {
                    this.growStash(1);
                    stash.add(it);
                }
            }
        }
        try { bro.getSkills().update(); } catch (e2) {}
    }
};

// ---------------- Castle Soul Furnace Recipe #7: Desecrate (亵渎重铸, 120 hours) ----------------
S.DesecrateHours <- 120;

S.desecratableStashItems <- function()
{
    if (!("Assets" in ::World) || ::World.Assets == null || ::World.Assets.getStash() == null)
        return [];
    return ::World.Assets.getStash().getItems().filter(@(_, item) item != null
        && S.isConsecratedItem(item)
        && (item.isItemType(::Const.Items.ItemType.Named) || item.isItemType(::Const.Items.ItemType.Legendary)));
};

S.desecrateCostSpec <- function( _item )
{
    local raw = this.unwrapItem(_item);
    local isLeg = raw != null && raw.isItemType(::Const.Items.ItemType.Legendary);
    local spec = isLeg
        ? { Jade = 2, Gold = 3, Reserve = 30, Money = 12000, Hours = 120, IsLegendary = true }
        : { Jade = 2, Gold = 2, Reserve = 25, Money = 8000, Hours = 120, IsLegendary = false };
    // Completing "Avenge Sanctum" (报仇雪恨) halves all Desecrate material and crown costs.
    if (this.ambitionDone("avenge_sanctum"))
    {
        spec.Jade = ::Math.max(1, ::Math.floor(spec.Jade * 0.5));
        spec.Gold = ::Math.max(1, ::Math.floor(spec.Gold * 0.5));
        spec.Reserve = ::Math.max(1, ::Math.floor(spec.Reserve * 0.5));
        spec.Money = ::Math.max(1, ::Math.floor(spec.Money * 0.5));
    }
    return spec;
};

S.canAffordDesecrateItem <- function( _item )
{
    if (_item == null || !this.isConsecratedItem(_item))
        return false;
    local spec = this.desecrateCostSpec(_item);
    return this.countItems("misc.pale_jade") >= spec.Jade
        && this.countItems("loot.pale_gold_ingot") >= spec.Gold
        && this.get("Reserve") >= spec.Reserve
        && ::World.Assets.getMoney() >= spec.Money;
};

if ("CastleJobs" in S)
{
    // Strictly tail-append at index 7 without shifting existing indices 0..6.
    if (S.CastleJobs.len() == 7)
    {
        S.CastleJobs.push({
            Key = "desecrate",
            Name = "亵渎重铸",
            Cost = "具名：2 魂玉 + 2 金锭 + 25 尸骸 + 8000 克朗；传奇：2 魂玉 + 3 金锭 + 30 尸骸 + 12000 克朗（耗时 5 天）",
            Items = [["misc.pale_jade", 2], ["loot.pale_gold_ingot", 2]],
            Reserve = 25,
            Hours = 120,
            Pet = false,
            Unit = false,
            Route = 0,
            Desc = "将仓库中的具名或传奇圣教祝圣装备转为「堕圣」形态：亡灵与亡灵法师可穿戴，也可熔入勇士棺椁；堕圣武器对圣教军单位伤害 +20%；决心加成折损，承受的圣火伤害 +10%。亵渎传奇圣器会令全队活人兄弟心情下降。"
        });
    }

    local baseCastleCanForge = S.castleCanForge;
    S.castleCanForge = function( _job, _target, _isPet )
    {
        if (_job >= 0 && _job < this.CastleJobs.len() && this.CastleJobs[_job].Key == "desecrate")
            return !_isPet && this.jobRouteOK(_job);
        return baseCastleCanForge.call(this, _job, _target, _isPet);
    };

    local baseJobAffordable = S.jobAffordable;
    S.jobAffordable = function( _job, _altGold = false )
    {
        if (_job >= 0 && _job < this.CastleJobs.len() && this.CastleJobs[_job].Key == "desecrate")
        {
            foreach (it in this.desecratableStashItems())
                if (this.canAffordDesecrateItem(it))
                    return true;
            return false;
        }
        return baseJobAffordable.call(this, _job, _altGold);
    };

    S.forgeCustomPayUpfront <- function( _town, _slot, _job, _extra = "" )
    {
        if (_job < 0 || _job >= this.CastleJobs.len() || this.CastleJobs[_job].Key != "desecrate")
            return null;
        local item = this.findStashItemByInstance(_extra);
        if (item == null || !this.canAffordDesecrateItem(item))
            return false;
        local spec = this.desecrateCostSpec(item);
        if (!this.takeItems("misc.pale_jade", spec.Jade))
            return false;
        if (!this.takeItems("loot.pale_gold_ingot", spec.Gold))
        {
            this.pendingItem("misc/pale_jade_item", spec.Jade);
            return false;
        }
        if (!this.changeReserve(-spec.Reserve))
        {
            this.pendingItem("misc/pale_jade_item", spec.Jade);
            this.pendingItem("loot/pale_gold_ingot_item", spec.Gold);
            return false;
        }
        ::World.Assets.addMoney(-spec.Money);
        local flags = _town.getFlags();
        flags.set(this.forgeSlotFlag(_slot, "Paid.misc.pale_jade"), spec.Jade);
        flags.set(this.forgeSlotFlag(_slot, "Paid.loot.pale_gold_ingot"), spec.Gold);
        flags.set(this.forgeSlotFlag(_slot, "PaidReserve"), spec.Reserve);
        flags.set(this.forgeSlotFlag(_slot, "PaidMoney"), spec.Money);
        flags.set(this.forgeSlotFlag(_slot, "Paid"), 1);
        return true;
    };

    S.completeDesecrateForgeSlot <- function( _town, _slot )
    {
        local flags = _town.getFlags();
        local extra = flags.get(this.forgeSlotFlag(_slot, "Extra"));
        if (typeof extra != "string")
            extra = "";
        local paid = flags.getAsInt(this.forgeSlotFlag(_slot, "Paid")) == 1;
        local item = this.findStashItemByInstance(extra);
        if (!this.castleHas(_town, "pale_soul_furnace") || item == null || (!paid && !this.canAffordDesecrateItem(item)))
        {
            if (paid)
                this.forgeRefundSlot(_town, _slot);
            return "炉火熄灭，亵渎重铸被迫中止——目标圣器或魂炉已不再满足条件" + (paid ? "（预扣材料与克朗已退回）。" : "。");
        }
        local spec = this.desecrateCostSpec(item);
        local oldName = item.getName();
        if (!paid)
        {
            if (!this.takeItems("misc.pale_jade", spec.Jade)
                || !this.takeItems("loot.pale_gold_ingot", spec.Gold)
                || !this.changeReserve(-spec.Reserve))
                return "炉火熄灭，材料不足，亵渎重铸失败。";
            ::World.Assets.addMoney(-spec.Money);
        }
        this.desecrateCrusaderItem(item);
        this.followerAwardXP("embalmer", 2);
        if (spec.IsLegendary)
        {
            foreach (bro in this.humans())
            {
                if (bro != null && !::MSU.isNull(bro) && !this.isChief(bro))
                    try { bro.worsenMood(1.0, "目睹传奇圣器在魂炉中被亵渎堕化"); } catch (e) {}
            }
        }
        return "炉膛中爆出一声低沉碎响，【" + oldName + "】上的净世圣光彻底熄灭，已转化为【" + item.getName() + "】！";
    };

    local baseForgeJobPanel = S.forgeJobPanel;
    S.forgeJobPanel = function( _event, _screen )
    {
        local town = this.castleHere();
        if (town != null && this.castleHas(town, "pale_soul_furnace")
            && this.ForgeJob >= 0 && this.ForgeJob < this.CastleJobs.len()
            && this.CastleJobs[this.ForgeJob].Key == "desecrate")
        {
            local job = this.ForgeJob;
            local recipe = this.CastleJobs[job];
            local discountNote = this.ambitionDone("avenge_sanctum") ? "\n（野心【报仇雪恨】生效：全部亵渎重铸材料与克朗消耗已减半）" : "";
            _screen.Text = "【" + recipe.Name + "】" + recipe.Desc + discountNote + "\n\n" + this.resourceLine()
                + "　金锭 " + this.countItems("loot.pale_gold_ingot") + "　克朗 " + ::World.Assets.getMoney();
            local candidates = this.desecratableStashItems().filter(@(_, it) !S.isForgeTargetBusy(town, job, null, false, it.getInstanceID() + ""));
            if (candidates.len() == 0)
            {
                _screen.Text += "\n\n仓库里没有可亵渎重铸的具名或传奇圣教祝圣装备（已穿戴的装备请先卸回仓库，正在炉槽淬炼的圣器不重复列出）。";
                return "fort_forge";
            }
            foreach (it in candidates)
            {
                local targetItem = it;
                local spec = this.desecrateCostSpec(targetItem);
                local tag = spec.IsLegendary ? "传奇" : "具名";
                local daysTxt = ::Math.round((("forgeHours" in this) ? this.forgeHours(120) : 120) / 24.0) + " 天";
                local costStr = spec.Jade + " 魂玉 + " + spec.Gold + " 金锭 + " + spec.Reserve + " 尸骸 + " + spec.Money + " 克朗（" + daysTxt + "）";
                if (this.canAffordDesecrateItem(targetItem))
                {
                    this.option(_screen, "亵渎【" + targetItem.getName() + "】（" + tag + " · " + costStr + "）",
                        @() S.queueCastleForge(town, job, null, false, targetItem.getInstanceID() + ""));
                }
                else
                {
                    _screen.Text += "\n· 【" + targetItem.getName() + "】（" + tag + "）材料不足，需：" + costStr;
                }
            }
            return "fort_forge";
        }
        return baseForgeJobPanel.call(this, _event, _screen);
    };

    // Allow opening the desecrate sub-page when free forge slots exist and player has consecrated items in stash.
    local baseForgeMenuPanel = S.forgeMenuPanel;
    S.forgeMenuPanel = function( _screen, _town )
    {
        baseForgeMenuPanel.call(this, _screen, _town);
        if (this.firstFreeCastleForgeSlot(_town) < 0)
            return;
        local dIdx = -1;
        foreach (i, r in this.CastleJobs)
            if (r.Key == "desecrate")
                dIdx = i;
        if (dIdx >= 0 && !this.jobAffordable(dIdx) && this.desecratableStashItems().len() > 0)
        {
            local job = dIdx;
            this.option(_screen, "查看【亵渎重铸】候选圣器与所需材料", function() { S.ForgeJob = job; S.EmbalmPage = 0; return "@x_forge_job"; });
        }
    };
}
