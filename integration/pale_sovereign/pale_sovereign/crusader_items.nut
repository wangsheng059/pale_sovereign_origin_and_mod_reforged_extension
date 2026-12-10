// Consecrated Crusader equipment restrictions (5-layer wear/bag/fusion/soul-mark/load guard)
// and Castle Soul Furnace high-cost "Desecrate" (亵渎重铸, job index 7, 24h) recipe.
local S = ::PaleSovereign;
local mod = S.Mod;

S.ConsecratedTooltipText <- "[color=#d49b2a][圣教祝圣][/color] 散溢净世圣光：亡灵单位与亡灵法师（包括导师）无法穿戴或携带入背包。";
S.DesecratedTooltipText <- "[color=#8a5cc4][堕圣重铸][/color] 净世圣光已被古堡魂炉幽火侵蚀：亡灵单位与亡灵法师可正常穿戴，承受圣火与祝圣伤害 [color=" + ::Const.UI.Color.NegativeValue + "]+10%[/color]。";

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
        _ret.push({
            id = 78,
            type = "text",
            icon = "ui/icons/special.png",
            text = this.DesecratedTooltipText
        });
    }
    else if (this.isConsecratedItem(_item))
    {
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
                    stash.resize(stash.getCapacity() + 1);
                    stash.add(it);
                }
            }
        }
        try { bro.getSkills().update(); } catch (e2) {}
    }
};

// ---------------- Castle Soul Furnace Recipe #7: Desecrate (亵渎重铸, 24h) ----------------
S.DesecrateHours <- 24;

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
        ? { Jade = 2, Gold = 3, Reserve = 30, Money = 12000, Hours = 24, IsLegendary = true }
        : { Jade = 2, Gold = 2, Reserve = 25, Money = 8000, Hours = 24, IsLegendary = false };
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
            Cost = "具名：2 魂玉 + 2 金锭 + 25 尸骸 + 8000 克朗；传奇：2 魂玉 + 3 金锭 + 30 尸骸 + 12000 克朗（停留 24 小时）",
            Items = [["misc.pale_jade", 2], ["loot.pale_gold_ingot", 2]],
            Reserve = 25,
            Hours = 24,
            Pet = false,
            Unit = false,
            Route = 0,
            Desc = "以古堡魂炉幽火强行侵蚀仓库中的具名或传奇圣教祝圣装备（普通白板圣教装备不可重铸），转化为亡灵与亡灵法师皆可穿戴、亦可熔入勇士棺椁的「堕圣」形态（折损决心加成并承受 +10% 圣火伤害；亵渎传奇圣器完工时会令全队活人兄弟心情下降）。"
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

    local baseQueueCastleForge = S.queueCastleForge;
    S.queueCastleForge = function( _town, _job, _target, _isPet, _extra = "" )
    {
        if (_job >= 0 && _job < this.CastleJobs.len() && this.CastleJobs[_job].Key == "desecrate")
        {
            local flags = _town.getFlags();
            local item = this.findStashItemByInstance(_extra);
            if (flags.getAsInt("PaleForge") != 0 || item == null || !this.canAffordDesecrateItem(item))
                return "魂炉无法接下这项亵渎委托——材料、克朗或目标圣器不足。";
            local spec = this.desecrateCostSpec(item);
            flags.set("PaleForge", _job + 1);
            flags.set("PaleForgeEnd", this.worldHours() + spec.Hours);
            flags.set("PaleForgeHoursReq", spec.Hours);
            flags.set("PaleForgeIsCoffin", false);
            flags.set("PaleForgeTarget", 0);
            flags.set("PaleForgeTier", 0);
            flags.set("PaleForgeExtra", _extra);
            flags.set("PaleForgeNotice", "");
            return "幽暗苍白的炉火缠上了【" + item.getName() + "】，祝圣铭文在高温寒焰下发出刺耳的哀鸣。请在古堡地格停留或扎营 " + spec.Hours + " 小时完成【亵渎重铸】（中途离开地格需重新计时）。";
        }
        local msg = baseQueueCastleForge.call(this, _town, _job, _target, _isPet, _extra);
        if (_town != null && _town.getFlags().getAsInt("PaleForge") == _job + 1)
            _town.getFlags().set("PaleForgeHoursReq", this.ForgeHours);
        return msg;
    };

    local baseCastleForgeTick = S.castleForgeTick;
    S.castleForgeTick = function( _town, _present, _now )
    {
        local flags = _town.getFlags();
        local job = flags.getAsInt("PaleForge") - 1;
        if (job >= 0 && job < this.CastleJobs.len() && this.CastleJobs[job].Key == "desecrate")
        {
            local reqHours = flags.getAsInt("PaleForgeHoursReq");
            if (reqHours <= 0)
                reqHours = this.DesecrateHours;
            if (!_present)
            {
                flags.set("PaleForgeEnd", _now + reqHours);
                return;
            }
            if (_now < flags.getAsInt("PaleForgeEnd"))
                return;

            flags.set("PaleForge", 0);
            local extra = flags.get("PaleForgeExtra");
            if (typeof extra != "string")
                extra = "";
            local item = this.findStashItemByInstance(extra);
            if (!this.castleHas(_town, "pale_soul_furnace") || item == null || !this.canAffordDesecrateItem(item))
            {
                flags.set("PaleForgeNotice", "炉火熄灭，亵渎重铸被迫中止——材料、克朗或目标圣器已不再满足条件。");
                return;
            }
            local spec = this.desecrateCostSpec(item);
            local oldName = item.getName();
            if (!this.takeItems("misc.pale_jade", spec.Jade)
                || !this.takeItems("loot.pale_gold_ingot", spec.Gold)
                || !this.changeReserve(-spec.Reserve))
            {
                flags.set("PaleForgeNotice", "炉火熄灭，亵渎重铸扣料失败。");
                return;
            }
            ::World.Assets.addMoney(-spec.Money);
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

            flags.set("PaleForgeNotice", "炉膛中爆出一声低沉碎响，【" + oldName + "】上的净世圣光彻底熄灭，已转化为【" + item.getName() + "】！");
            ::World.State.updateTopbarAssets();
            return;
        }
        return baseCastleForgeTick.call(this, _town, _present, _now);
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
            local candidates = this.desecratableStashItems();
            if (candidates.len() == 0)
            {
                _screen.Text += "\n\n仓库里没有可亵渎重铸的具名或传奇圣教祝圣装备（已穿戴的装备请先卸回仓库；普通白板圣教装备不可重铸）。";
                return "fort_forge";
            }
            local shown = 0;
            foreach (it in candidates)
            {
                local targetItem = it;
                local spec = this.desecrateCostSpec(targetItem);
                local tag = spec.IsLegendary ? "传奇" : "具名";
                local costStr = spec.Jade + " 魂玉 + " + spec.Gold + " 金锭 + " + spec.Reserve + " 尸骸 + " + spec.Money + " 克朗（24h）";
                if (this.canAffordDesecrateItem(targetItem))
                {
                    this.option(_screen, "亵渎【" + targetItem.getName() + "】（" + tag + " · " + costStr + "）",
                        @() S.queueCastleForge(town, job, null, false, targetItem.getInstanceID() + ""));
                    ++shown;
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

    // Allow opening the desecrate sub-page even if player has consecrated items in stash to inspect exact missing costs.
    local baseForgeMenuPanel = S.forgeMenuPanel;
    S.forgeMenuPanel = function( _screen, _town )
    {
        baseForgeMenuPanel.call(this, _screen, _town);
        if (_town.getFlags().getAsInt("PaleForge") != 0)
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
