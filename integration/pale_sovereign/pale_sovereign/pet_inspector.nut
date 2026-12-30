// Champion-path read-only inspector UI for undead pet devoured souls, progression, and equipped gear.
// Strictly read-only: exposes zero equipment-swap or mutation callbacks.
local S = ::PaleSovereign;

S.collectAllUndeadPets <- function()
{
    local out = [];
    local seen = [];
    local function pushUnique( _item, _role, _roleKey )
    {
        if (_item == null || !S.isCoffin(_item))
            return;
        foreach (prev in seen)
            if (::MSU.isEqual(prev, _item))
                return;
        seen.push(_item);
        out.push({ Item = _item, Role = _role, RoleKey = _roleKey });
    }

    local main = this.mainPet();
    if (main != null)
    {
        this.upgradeLich(main);
        pushUnique(main, "勇士", "main");
    }

    local reserve = this.reservePet();
    if (reserve != null)
    {
        this.upgradeLich(reserve);
        pushUnique(reserve, "已登记候补", "reserve");
    }

    try
    {
        local roster = ::World.getPlayerRoster();
        if (roster != null)
        {
            foreach (bro in roster.getAll())
            {
                if (bro == null || ::MSU.isNull(bro))
                    continue;
                local items = bro.getItems();
                if (items == null)
                    continue;
                local acc = null;
                try { acc = items.getItemAtSlot(::Const.ItemSlot.Accessory); } catch (e) { acc = null; }
                if (acc != null && this.isCoffin(acc))
                    pushUnique(acc, bro.getName() + " 佩戴", "bro");
                try
                {
                    foreach (bagItem in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                        if (bagItem != null && this.isCoffin(bagItem))
                            pushUnique(bagItem, bro.getName() + " 背包", "bro");
                }
                catch (e) {}
            }
        }
    }
    catch (e) {}

    try
    {
        foreach (item in ::World.Assets.getStash().getItems())
            if (item != null && this.isCoffin(item))
                pushUnique(item, "战团仓库", "stash");
    }
    catch (e) {}

    return out;
};

// Flyer pet metadata cache & inspector resolver (§7.7.4 #15):
// Computes size label, hover fatigue, net fatigue recovery per turn, and saddle restriction from Flight specs.
S.FlyerPetTemplateCache <- {};
S.SoloFlyerSpeciesLabels <- {
    wild_wyvern_young = "荒野双足飞龙幼龙",
    wild_wyvern = "荒野双足飞龙",
    wild_gryphon = "荒野狮鹫",
    wild_eagle = "荒野巨鹰",
    frost_eagle = "荒野寒岭巨鹰",
    bp_gargoyle = "石像鬼",
    bp_ash_vulture = "荒野腐鹫",
    vampiric_bat = "吸血巨蝠",
    rf_draugr_frost_raven = "霜翼渡鸦",
    pale_barrow_crows = "荒坟鸦群",
    bp_flamewing_wyvern_boss = "炎翼双足飞龙"
};
S.SoloFlyerDefaultFatRec <- {
    wild_wyvern_young = 24,
    wild_wyvern = 28,
    wild_gryphon = 26,
    wild_eagle = 22,
    frost_eagle = 24,
    bp_gargoyle = 20,
    bp_ash_vulture = 20,
    vampiric_bat = 22,
    rf_draugr_frost_raven = 20,
    pale_barrow_crows = 20,
    bp_flamewing_wyvern_boss = 35
};
S.SoloFlyerDefaultAP <- {
    wild_wyvern_young = 9,
    wild_wyvern = 9,
    wild_gryphon = 9,
    wild_eagle = 10,
    frost_eagle = 10,
    bp_gargoyle = 9,
    bp_ash_vulture = 10,
    vampiric_bat = 10,
    rf_draugr_frost_raven = 10,
    pale_barrow_crows = 10,
    bp_flamewing_wyvern_boss = 9
};

S.inspectSoloFlyerPetItem <- function( _item )
{
    if (_item == null)
        return null;
    local F = ("Flight" in this) ? this.Flight : null;
    if (F == null || !("SoloFlyerSpecs" in F))
        return null;

    local pt = null;
    try { pt = _item.getType(); } catch (e0) { pt = null; }
    if (typeof pt != "integer")
        pt = null;

    local candScripts = [];
    local speciesName = "";
    local libNameFallback = "";
    if (pt != null)
    {
        try
        {
            if ("BGP" in ::getroottable() && "NecroPet" in ::BGP && (pt in ::BGP.NecroPet.TypeDefs))
            {
                local td = ::BGP.NecroPet.TypeDefs[pt];
                if ("Short" in td && typeof td.Short == "string" && td.Short != "")
                    candScripts.push(td.Short);
                if ("Pet" in td && typeof td.Pet == "string" && td.Pet != "")
                    candScripts.push(td.Pet);
                if ("Name" in td && typeof td.Name == "string")
                    speciesName = td.Name;
            }
        }
        catch (e1) {}

        try
        {
            if ("Companions" in ::Const && "Library" in ::Const.Companions && pt >= 0 && pt < ::Const.Companions.Library.len())
            {
                local libEntry = ::Const.Companions.Library[pt];
                if (libEntry != null)
                {
                    if (("Script" in libEntry) && typeof libEntry.Script == "string" && libEntry.Script != "")
                        candScripts.push(libEntry.Script);
                    if (("ID" in libEntry) && typeof libEntry.ID == "string" && libEntry.ID != "")
                        candScripts.push(libEntry.ID);
                    if ("Name" in libEntry)
                    {
                        if (typeof libEntry.Name == "string" && libEntry.Name != "")
                            libNameFallback = libEntry.Name;
                        else if (typeof libEntry.Name == "function")
                        {
                            local nm = libEntry.Name();
                            if (typeof nm == "string" && nm != "")
                                libNameFallback = nm;
                        }
                    }
                }
            }
        }
        catch (e2) {}
    }

    try
    {
        local itemId = _item.getID();
        if (typeof itemId == "string" && (itemId.find("accessory.pale_pet_") == 0 || itemId.find("accessory.bgp_pet_") == 0))
            candScripts.push(itemId);
    }
    catch (eId) {}

    if (candScripts.len() == 0)
        return null;

    local matchedKey = "";
    local fullEntityScript = "";
    foreach (cs in candScripts)
    {
        if (cs in F.SoloFlyerSpecs)
        {
            matchedKey = cs;
            fullEntityScript = "scripts/entity/tactical/enemies/" + cs;
            break;
        }
        foreach (k, _spec in F.SoloFlyerSpecs)
        {
            if (k.find("pale_test_") == 0)
                continue;
            // Match exact leaf name or companions_pale_<key> / companions_<key> wrapper (avoid wild_wyvern matching wild_wyvern_young)
            if (cs == "scripts/entity/tactical/enemies/" + k
                || cs == "scripts/entity/tactical/bgp_undead/bgp_undead_" + k
                || cs == "scripts/companions/types/companions_pale_" + k
                || cs == "companions_pale_" + k
                || cs == "scripts/companions/types/companions_bgp_pale_" + k
                || cs == "companions_bgp_pale_" + k
                || cs == "scripts/companions/types/companions_" + k
                || cs == "companions_" + k
                || cs == "accessory.pale_pet_" + k
                || cs == "accessory.bgp_pet_" + k)
            {
                matchedKey = k;
                fullEntityScript = "scripts/entity/tactical/enemies/" + k;
                break;
            }
        }
        if (matchedKey != "")
            break;
    }
    if (matchedKey == "")
        return null;

    local spec = F.SoloFlyerSpecs[matchedKey];
    local sizeVal = ("Size" in spec) ? spec.Size : ((matchedKey == "wild_eagle" || matchedKey == "frost_eagle") ? 7 : 5);
    local fallbackLbl = sizeVal <= 3 ? "小型" : (sizeVal <= 5 ? "中型" : (sizeVal <= 7 ? "大型" : (sizeVal <= 9 ? "巨型" : "超巨型")));
    local sizeLbl = ("SizeLabels" in F && sizeVal in F.SizeLabels) ? F.SizeLabels[sizeVal] : fallbackLbl;
    local hoverFat = sizeVal + (("SelfWeight" in spec) ? spec.SelfWeight : 0);

    if (!(matchedKey in this.FlyerPetTemplateCache))
    {
        local hasDefaultFat = (matchedKey in this.SoloFlyerDefaultFatRec);
        local hasDefaultAP = (matchedKey in this.SoloFlyerDefaultAP);
        local fatRec = hasDefaultFat ? this.SoloFlyerDefaultFatRec[matchedKey] : 20;
        local apVal = hasDefaultAP ? this.SoloFlyerDefaultAP[matchedKey] : 9;
        if (!hasDefaultFat || !hasDefaultAP)
        {
            local probePath = fullEntityScript != "" ? fullEntityScript : ("scripts/entity/tactical/enemies/" + matchedKey);
            try
            {
                local inst = ::new(probePath);
                if (inst != null && ("getBaseProperties" in inst))
                {
                    local bp = inst.getBaseProperties();
                    if (bp != null)
                    {
                        if (!hasDefaultFat && "FatigueRecoveryRate" in bp && bp.FatigueRecoveryRate > 0)
                            fatRec = bp.FatigueRecoveryRate;
                        else if (!hasDefaultFat && "FatigueRecoveryPerTurn" in bp && bp.FatigueRecoveryPerTurn > 0)
                            fatRec = bp.FatigueRecoveryPerTurn;
                        if (!hasDefaultAP && "ActionPoints" in bp && bp.ActionPoints > 0)
                            apVal = bp.ActionPoints;
                    }
                }
            }
            catch (eProbe) {}
        }
        this.FlyerPetTemplateCache[matchedKey] <- { FatRec = fatRec, AP = apVal };
    }

    local cached = this.FlyerPetTemplateCache[matchedKey];
    local netRec = ::Math.max(0, cached.FatRec - hoverFat);
    local noSaddle = (("NoMount" in spec) && spec.NoMount == true)
        || matchedKey == "pale_barrow_crows"
        || matchedKey == "rf_draugr_frost_raven";
    if (speciesName == "" && (matchedKey in this.SoloFlyerSpeciesLabels))
        speciesName = this.SoloFlyerSpeciesLabels[matchedKey];
    if (speciesName == "" && libNameFallback != "")
        speciesName = libNameFallback;

    return {
        key = matchedKey,
        speciesName = speciesName != "" ? speciesName : "飞行宠物",
        baseAP = cached.AP,
        sizeVal = sizeVal,
        sizeLabel = sizeLbl,
        hoverFatigue = hoverFat,
        fatigueRecovery = cached.FatRec,
        netFatigueRecovery = netRec,
        summaryLine = "体型 " + sizeLbl + " · 滞空费 " + hoverFat + " · 每回合净回复疲劳 " + netRec,
        ruleLine = "不会力竭，也不会等待",
        cannotSaddle = noSaddle,
        saddleNote = noSaddle ? "不能上鞍" : ""
    };
};

S.collectAllInspectablePets <- function()
{
    local out = clone this.collectAllUndeadPets();
    local seen = [];
    foreach (r in out)
        seen.push(r.Item);

    local function pushFlyerIfNew( _item, _role, _roleKey )
    {
        if (_item == null || S.inspectSoloFlyerPetItem(_item) == null)
            return;
        foreach (prev in seen)
            if (::MSU.isEqual(prev, _item))
                return;
        seen.push(_item);
        out.push({ Item = _item, Role = _role, RoleKey = _roleKey });
    }

    try
    {
        local roster = ::World.getPlayerRoster();
        if (roster != null)
        {
            foreach (bro in roster.getAll())
            {
                if (bro == null || ::MSU.isNull(bro))
                    continue;
                local items = bro.getItems();
                if (items == null)
                    continue;
                local acc = null;
                try { acc = items.getItemAtSlot(::Const.ItemSlot.Accessory); } catch (e0) { acc = null; }
                if (acc != null)
                    pushFlyerIfNew(acc, bro.getName() + " 佩戴", "bro");
                try
                {
                    foreach (bagItem in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                        if (bagItem != null)
                            pushFlyerIfNew(bagItem, bro.getName() + " 背包", "bro");
                }
                catch (e1) {}
            }
        }
    }
    catch (e2) {}

    try
    {
        foreach (item in ::World.Assets.getStash().getItems())
            if (item != null)
                pushFlyerIfNew(item, "战团仓库", "stash");
    }
    catch (e3) {}

    return out;
};

// Vanilla enemy-only armor/helmet icon IDs absent from data_001.dat gfx/ui/items/ (e.g. ancient_ripped_cloth #77).
// Remap directly to verified existing vanilla 70x70 icons so enemy pets never display blank icon boxes.
S.MissingVanillaIconRemap <- {
    ["armor/icon_body_armor_47.png"] = "ui/items/armor/icon_body_armor_01.png",
    ["armor/inventory_body_armor_47.png"] = "ui/items/armor/icon_body_armor_01.png",
    ["armor/icon_body_armor_70.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/inventory_body_armor_70.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/icon_body_armor_71.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/inventory_body_armor_71.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/icon_body_armor_72.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/inventory_body_armor_72.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/icon_body_armor_73.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/inventory_body_armor_73.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/icon_body_armor_74.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/inventory_body_armor_74.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/icon_body_armor_75.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/inventory_body_armor_75.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/icon_body_armor_76.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/inventory_body_armor_76.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/icon_body_armor_77.png"] = "ui/items/armor/icon_body_armor_01.png",
    ["armor/inventory_body_armor_77.png"] = "ui/items/armor/icon_body_armor_01.png",
    ["armor/icon_body_armor_78.png"] = "ui/items/armor/icon_body_armor_03.png",
    ["armor/inventory_body_armor_78.png"] = "ui/items/armor/icon_body_armor_03.png",
    ["armor/icon_body_armor_79.png"] = "ui/items/armor/icon_body_armor_03.png",
    ["armor/inventory_body_armor_79.png"] = "ui/items/armor/icon_body_armor_03.png",
    ["armor/icon_body_armor_105.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["armor/inventory_body_armor_105.png"] = "ui/items/armor/icon_body_armor_02.png",
    ["helmets/inventory_helmet_79.png"] = "ui/items/helmets/inventory_helmet_78.png",
    ["helmets/inventory_helmet_80.png"] = "ui/items/helmets/inventory_helmet_78.png",
    ["helmets/inventory_helmet_81.png"] = "ui/items/helmets/inventory_helmet_78.png"
};

S.inspectGearItem <- function( _item, _slotName, _slotKey, _source, _isNamed = false, _gildedBonus = 0 )
{
    if (_item == null)
        return null;

    local name = "";
    try { name = _item.getName(); } catch (e) { try { name = _item.m.Name; } catch (e2) { name = "未知装备"; } }

    local isWeapon = false;
    local isShield = false;
    local isArmor = false;
    local isHelmet = false;
    local isTwoHanded = false;
    try { isWeapon = _item.isItemType(::Const.Items.ItemType.Weapon); } catch (e) {}
    try { isShield = _item.isItemType(::Const.Items.ItemType.Shield); } catch (e) {}
    try { isHelmet = _item.isItemType(::Const.Items.ItemType.Helmet); } catch (e) {}
    try { isArmor = _item.isItemType(::Const.Items.ItemType.Armor); } catch (e) {}
    try { isTwoHanded = _item.isItemType(::Const.Items.ItemType.TwoHanded); } catch (e) {}

    // Prefer 70x70 getIcon() for square gear slots, remap known missing vanilla enemy-only armor/helmet icons,
    // and guarantee a valid slot fallback icon if an external mod icon fails to load.
    local icon = "";
    local iconFallback = "";
    local rawCandidates = [];
    try { rawCandidates.push(_item.getIcon()); } catch (e) {}
    try { rawCandidates.push(_item.m.Icon); } catch (e) {}
    try { rawCandidates.push(_item.getIconLarge()); } catch (e) {}
    try { rawCandidates.push(_item.m.IconLarge); } catch (e) {}
    foreach (cand in rawCandidates)
    {
        if (typeof cand == "string" && cand.len() > 0)
        {
            local full = (cand in this.MissingVanillaIconRemap) ? this.MissingVanillaIconRemap[cand] : ("ui/items/" + cand);
            if (icon == "")
                icon = full;
            else if (iconFallback == "" && full != icon)
            {
                iconFallback = full;
                break;
            }
        }
    }
    if (iconFallback == "")
    {
        if (isArmor && icon != "ui/items/armor/icon_body_armor_01.png")
            iconFallback = "ui/items/armor/icon_body_armor_01.png";
        else if (isHelmet && icon != "ui/items/helmets/inventory_helmet_01.png")
            iconFallback = "ui/items/helmets/inventory_helmet_01.png";
    }
    if (icon == "" && iconFallback != "")
    {
        icon = iconFallback;
        iconFallback = "";
    }

    local isNamed = _isNamed;
    if (!isNamed)
    {
        try
        {
            if (_item.isItemType(::Const.Items.ItemType.Named))
                isNamed = true;
        }
        catch (e) {}
    }

    local tags = [];

    if (isWeapon)
    {
        local dmgMin = 0;
        local dmgMax = 0;
        try { dmgMin = ::Math.round(_item.m.RegularDamage); dmgMax = ::Math.round(_item.m.RegularDamageMax); } catch (e) {}
        if (dmgMax > 0)
            tags.push("伤害 " + dmgMin + "–" + dmgMax);

        local direct = 0.0;
        try { direct = _item.m.DirectDamageMult; } catch (e) {}
        try { direct += _item.m.DirectDamageAdd; } catch (e) {}
        if (direct > 0.0)
            tags.push("穿甲伤害比例 " + ::Math.round(direct * 100.0) + "%");

        local armorMult = 0.0;
        try { armorMult = _item.m.ArmorDamageMult; } catch (e) {}
        if (armorMult > 0.0)
            tags.push("护甲伤害 " + ::Math.round(armorMult * 100.0) + "%");

        local headChance = 0;
        try { headChance = ::Math.round(_item.m.ChanceToHitHead); } catch (e) {}
        if (headChance != 0)
            tags.push("爆头 " + (headChance > 0 ? "+" : "") + headChance + "%");

        local acc = 0;
        try { acc = ::Math.round(_item.m.AdditionalAccuracy); } catch (e) {}
        if (acc != 0)
            tags.push("命中 " + (acc > 0 ? "+" : "") + acc);

        local shd = 0;
        try { shd = ::Math.round(_item.m.ShieldDamage); } catch (e) {}
        if (shd > 0)
            tags.push("破盾 " + shd);

        if (isTwoHanded)
            tags.push("双手武器");
    }
    else if (isShield)
    {
        local md = 0;
        local rd = 0;
        try { md = _item.getMeleeDefense(); } catch (e) { try { md = ::Math.round(_item.m.MeleeDefense); } catch (e2) {} }
        try { rd = _item.getRangedDefense(); } catch (e) { try { rd = ::Math.round(_item.m.RangedDefense); } catch (e2) {} }
        if (md != 0)
            tags.push("近战防御 +" + md);
        if (rd != 0)
            tags.push("远程防御 +" + rd);

        local cond = 0;
        try { cond = ::Math.round(_item.getConditionMax()); } catch (e) { try { cond = ::Math.round(_item.m.ConditionMax); } catch (e2) {} }
        if (cond > 0)
            tags.push("耐久 " + cond);
    }
    else if (isHelmet || isArmor)
    {
        local cond = 0;
        try { cond = ::Math.round(_item.getConditionMax()); } catch (e) { try { cond = ::Math.round(_item.m.ConditionMax); } catch (e2) {} }
        if (cond > 0)
        {
            if (_gildedBonus > 0)
                tags.push("护甲 " + (cond + _gildedBonus) + "（含镀铸 +" + _gildedBonus + "）");
            else
                tags.push("护甲 " + cond);
        }
        local vis = 0;
        try { vis = ::Math.round(_item.m.Vision); } catch (e) {}
        if (vis != 0)
            tags.push("视野 " + (vis > 0 ? "+" : "") + vis);
    }
    else
    {
        local ammo = 0;
        try { ammo = ::Math.round(_item.m.AmmoMax); } catch (e) {}
        if (ammo > 0)
            tags.push("弹药 " + ammo);
    }

    local stam = 0;
    try { stam = ::Math.round(_item.m.StaminaModifier); } catch (e) {}
    if (stam != 0)
        tags.push("疲劳 " + (stam > 0 ? "+" : "") + stam);

    return {
        slot = _slotName,
        slotKey = _slotKey,
        name = name,
        icon = icon,
        iconFallback = iconFallback,
        source = _source,
        isNamed = isNamed,
        isTwoHanded = isTwoHanded,
        empty = false,
        occupiedNote = "",
        tags = tags
    };
};

S.buildPetGearList <- function( _pet )
{
    local slotMap = {
        head = null,
        body = null,
        mainhand = null,
        offhand = null
    };
    local extraGear = [];
    local gearRecorded = false;
    local gilded = (_pet.m.PaleID != 0 && this.petGet(_pet, "Gilded") != 0);
    local gildedBonus = gilded ? 20 : 0;

    // 1. Parse base BGP_Gear recorded inside the coffin item
    local rawGear = null;
    try { rawGear = _pet.m.BGP_Gear; } catch (e) { rawGear = null; }
    if (typeof rawGear == "string")
    {
        gearRecorded = true;
        foreach (entry in split(rawGear, ";"))
        {
            if (entry.len() < 3)
                continue;
            local kind = entry.slice(0, 2);
            local script = entry.slice(2);
            local it = null;
            try { it = ::new(script); } catch (e) { it = null; }
            if (it == null)
                continue;
            if (kind == "B:")
            {
                local bagInfo = this.inspectGearItem(it, "背包", "bag", "本体随携", false, 0);
                if (bagInfo != null)
                    extraGear.push(bagInfo);
                continue;
            }
            local st = -1;
            try { st = it.getSlotType(); } catch (e) { st = -1; }
            if (st == ::Const.ItemSlot.Head)
                slotMap.head = this.inspectGearItem(it, "头盔", "head", "本体自带", false, gildedBonus);
            else if (st == ::Const.ItemSlot.Body)
                slotMap.body = this.inspectGearItem(it, "身甲", "body", "本体自带", false, gildedBonus);
            else if (st == ::Const.ItemSlot.Mainhand)
                slotMap.mainhand = this.inspectGearItem(it, "主手", "mainhand", "本体自带", false, 0);
            else if (st == ::Const.ItemSlot.Offhand)
                slotMap.offhand = this.inspectGearItem(it, "副手", "offhand", "本体自带", false, 0);
            else if (st == ::Const.ItemSlot.Ammo)
            {
                local ammoInfo = this.inspectGearItem(it, "弹药", "ammo", "本体自带", false, 0);
                if (ammoInfo != null)
                    extraGear.push(ammoInfo);
            }
        }
    }

    // 2. Overlay Oath / Soul-Furnace named mainhand weapon
    local flags = ::World.Flags;
    if (_pet.m.PaleID != 0)
    {
        local prefix = "Pale." + this.petKey(_pet.m.PaleID, "");
        local weaponPath = flags.get(prefix + "Weapon");
        if (typeof weaponPath == "string" && weaponPath.len() > 0)
        {
            gearRecorded = true;
            local weapon = null;
            try
            {
                weapon = ::new(weaponPath);
                if (flags.getAsInt(prefix + "WeaponSet.Variant") != 0)
                {
                    weapon.m.Variant = flags.getAsInt(prefix + "Weapon.Variant");
                    try { weapon.updateVariant(); } catch (e) {}
                }
                local savedName = flags.get(prefix + "WeaponName");
                if (typeof savedName == "string" && savedName.len() > 0)
                    weapon.m.Name = savedName;
                foreach (key in this.WeaponFields)
                {
                    if (key == "Variant")
                        continue;
                    if (flags.getAsInt(prefix + "WeaponSet." + key) == 0)
                    {
                        if (key == "DirectDamageAdd")
                        {
                            local baseAdd = null;
                            try { if (weapon.m.NISDirectDamageAddOrig != null) baseAdd = weapon.m.NISDirectDamageAddOrig; } catch (e) {}
                            if (baseAdd == null)
                            {
                                try
                                {
                                    local bs = weapon.m.BaseItemScript;
                                    if (bs != null && bs != "")
                                        baseAdd = ::new(bs).m.DirectDamageAdd;
                                }
                                catch (e) {}
                            }
                            try { weapon.m.DirectDamageAdd = baseAdd != null ? baseAdd : 0.0; } catch (e) {}
                        }
                        continue;
                    }
                    if (key == "DirectDamageMult" || key == "DirectDamageAdd" || key == "ArmorDamageMult" || key == "ConditionMax")
                        weapon.m[key] = flags.getAsFloat(prefix + "Weapon." + key);
                    else
                        weapon.m[key] = flags.getAsInt(prefix + "Weapon." + key);
                }
            }
            catch (e) { weapon = null; }

            if (weapon != null)
            {
                local wInfo = this.inspectGearItem(weapon, "主手", "mainhand", "承誓 / 魂炉名器", true, 0);
                slotMap.mainhand = wInfo;
                if (wInfo != null && wInfo.isTwoHanded)
                {
                    slotMap.offhand = {
                        slot = "副手",
                        slotKey = "offhand",
                        name = "双手武器占用",
                        icon = "",
                        source = "",
                        isNamed = false,
                        isTwoHanded = false,
                        empty = true,
                        occupiedNote = "主手为双手名器，出战时自动卸下副手。",
                        tags = []
                    };
                }
            }
        }

        // 3. Overlay Soul-Furnace named Helmet / Armor
        foreach (pair in [["Helmet", "head", "头盔"], ["Armor", "body", "身甲"]])
        {
            local flagKey = pair[0];
            local mapKey = pair[1];
            local label = pair[2];
            local script = flags.get(prefix + "Named" + flagKey);
            if (typeof script != "string" || script.len() == 0)
                continue;
            gearRecorded = true;
            local item = null;
            try
            {
                item = ::new(script);
                local varFlag = prefix + "Named" + flagKey + ".Variant";
                if (flags.has(varFlag))
                {
                    item.m.Variant = flags.getAsInt(varFlag);
                    try { item.updateVariant(); } catch (e) {}
                }
                local savedName = flags.get(prefix + "Named" + flagKey + "Name");
                if (typeof savedName == "string" && savedName.len() > 0)
                    item.m.Name = savedName;
                foreach (key in ["ConditionMax", "StaminaModifier"])
                {
                    local kf = prefix + "Named" + flagKey + "." + key;
                    if (flags.has(kf))
                        item.m[key] = (key == "ConditionMax") ? flags.getAsFloat(kf) : flags.getAsInt(kf);
                }
            }
            catch (e) { item = null; }
            if (item != null)
                slotMap[mapKey] = this.inspectGearItem(item, label, mapKey, "魂炉名器", true, gildedBonus);
        }
    }

    // 4. Fill empty head/body slots with gilded bone shell preview when Gilded is active
    if (gilded)
    {
        if (slotMap.head == null)
        {
            try
            {
                local shell = ::new(this.ItemDir + "helmets/pale_gilded_skull");
                slotMap.head = this.inspectGearItem(shell, "头盔", "head", "骨甲镀铸补壳", false, 19);
            }
            catch (e) {}
        }
        if (slotMap.body == null)
        {
            try
            {
                local shell = ::new(this.ItemDir + "armor/pale_gilded_bones");
                slotMap.body = this.inspectGearItem(shell, "身甲", "body", "骨甲镀铸补壳", false, 19);
            }
            catch (e) {}
        }
    }

    // 5. Normalize the 4 primary slots in display order
    local ordered = [];
    foreach (pair in [["head", "头盔"], ["body", "身甲"], ["mainhand", "主手"], ["offhand", "副手"]])
    {
        local key = pair[0];
        local label = pair[1];
        if (slotMap[key] != null)
        {
            ordered.push(slotMap[key]);
        }
        else
        {
            ordered.push({
                slot = label,
                slotKey = key,
                name = gearRecorded ? "无装备" : "模板默认",
                icon = "",
                source = "",
                isNamed = false,
                isTwoHanded = false,
                empty = true,
                occupiedNote = gearRecorded ? "该槽位当前为空。" : "老版本棺椁未单独锁定装备，出战按物种默认配置。",
                tags = []
            });
        }
    }

    return {
        gearRecorded = gearRecorded,
        slots = ordered,
        extraGear = extraGear
    };
};

// Concrete mechanical descriptions for companion & undead-pet quirks whose create() Description is flavor-only.
S.PetQuirkMechanicDesc <- {
    ["quirk.berserker_rage"] = "每次命中叠加 +2 层狂怒（击杀/受击继续叠加，每回合初 −1 层）；每层伤害 +1、决心 +1、主动值 +1、受到的伤害 −2%（减伤上限 −70%）。",
    ["quirk.good_boy"] = "11 级起随等级提高基础伤害：每超过 10 级 1 级，最小伤害 +0.5（向下取整）、最大伤害 +1。",
    ["quirk.healthy"] = "最大生命值永久 +25。",
    ["quirk.poison_coat"] = "攻击对非亡灵敌人造成足够生命伤害时，使目标陷入中毒状态（持续受到毒素伤害；免疫中毒者无效）。",
    ["quirk.regenerative"] = "每回合开始时恢复最大生命值的 10%（部分高血量野兽/首领恢复比例减半）。",
    ["quirk.soften_blows"] = "每回合首次受到攻击时，受到的伤害 −25%（处于眩晕或溃逃状态时失效）。",
    ["quirk.bgp_necro_pact"] = "按宠物自身等级提高武器基础伤害：最小伤害 +⌊(等级 + 1) ÷ 2⌋、最大伤害 +等级。",
    ["quirk.bgp_plague"] = "攻击命中敌人后，使其陷入【尸毒】：行动点 −1、造成的伤害 −10%，持续 2 回合（不叠加不刷新；免疫中毒的敌人不受影响）。",
    ["quirk.bgp_rot_stench"] = "自己回合开始时，相邻的每个敌人疲劳 +5。",
    ["quirk.bgp_soul_siphon"] = "击杀敌人时回复 20 点生命值与 20 点疲劳。",
    ["quirk.bgp_undying_flesh"] = "受到的所有伤害 −10%。",
    ["quirk.bgp_unlife"] = "每场战斗一次：受到致命伤害时不死，生命值回到最大生命值的 30%（普通亡灵宠物旧档保留者为 15%，已移出普通升级池），并清除所有持续伤害效果（流血、中毒等；与「不灭勇士」下回合复活不叠加）。"
};

S.stripBBCodeSimple <- function( _text )
{
    if (typeof _text != "string" || _text.len() == 0)
        return "";
    local s = _text;
    // Normalize HTML / BBCode line breaks first
    local brTags = ["<br/>", "<br />", "<br>", "<BR/>", "<BR />", "<BR>", "[br]", "[BR]"];
    foreach (bt in brTags)
    {
        local pos = s.find(bt);
        while (pos != null)
        {
            s = s.slice(0, pos) + "\n" + s.slice(pos + bt.len());
            pos = s.find(bt);
        }
    }
    // Strip [img]...[/img] and MSU encoded imgtooltip [105109103116111111108116105112=...]...[/105109103116111111108116105112] including inner path
    local stripBlocks = [
        ["[img]", "[/img]"],
        ["[IMG]", "[/IMG]"],
        ["[105109103116111111108116105112", "[/105109103116111111108116105112]"]
    ];
    foreach (pair in stripBlocks)
    {
        local openPos = s.find(pair[0]);
        while (openPos != null)
        {
            local closePos = s.find(pair[1], openPos);
            if (closePos != null)
                s = s.slice(0, openPos) + s.slice(closePos + pair[1].len());
            else
                break;
            openPos = s.find(pair[0]);
        }
    }
    // Single pass: resolve unparsed [displayText|tooltipID] and strip all other [...] tags
    local out = "";
    local n = s.len();
    local i = 0;
    while (i < n)
    {
        local ch = s.slice(i, i + 1);
        if (ch == "[")
        {
            local closeIdx = s.find("]", i + 1);
            if (closeIdx != null)
            {
                local inner = s.slice(i + 1, closeIdx);
                local pipeIdx = inner.find("|");
                if (pipeIdx != null && pipeIdx > 0 && inner.find("=") == null && inner.slice(0, 1) != "/")
                {
                    local disp = inner.slice(0, pipeIdx);
                    if (disp.find("Img/") != 0)
                        out += disp;
                }
                i = closeIdx + 1;
                continue;
            }
        }
        out += ch;
        ++i;
    }
    // Collapse excessive blank lines and trim outer whitespace
    while (out.find("\r") != null)
    {
        local rPos = out.find("\r");
        out = out.slice(0, rPos) + out.slice(rPos + 1);
    }
    while (out.find("\n\n\n") != null)
    {
        local nPos = out.find("\n\n\n");
        out = out.slice(0, nPos) + "\n\n" + out.slice(nPos + 3);
    }
    return strip(out);
};

S.extractSkillHoverDesc <- function( _inst, _fallbackID = "" )
{
    local sid = _fallbackID;
    if (_inst != null)
    {
        try { sid = _inst.getID(); } catch (e) {}
    }
    if (typeof sid == "string" && sid in this.PetQuirkMechanicDesc)
        return this.PetQuirkMechanicDesc[sid];

    // Check DynamicPerks / Const.Perks Tooltip first for vanilla & Reforged perks
    if (typeof sid == "string" && sid.len() > 0)
    {
        local pDef = null;
        try
        {
            if (("DynamicPerks" in ::getroottable()) && ::DynamicPerks != null && ("Perks" in ::DynamicPerks))
                pDef = ::DynamicPerks.Perks.findById(sid);
        }
        catch (e) { pDef = null; }
        if (pDef == null)
        {
            try
            {
                if (("Const" in ::getroottable()) && ("Perks" in ::Const) && ("findById" in ::Const.Perks))
                    pDef = ::Const.Perks.findById(sid);
            }
            catch (e2) { pDef = null; }
        }
        if (pDef == null)
        {
            try
            {
                if (("Const" in ::getroottable()) && ("Perks" in ::Const) && ("LookupMap" in ::Const.Perks) && (sid in ::Const.Perks.LookupMap))
                    pDef = ::Const.Perks.LookupMap[sid];
            }
            catch (e3) { pDef = null; }
        }
        if (pDef != null)
        {
            try
            {
                if ("Tooltip" in pDef && typeof pDef.Tooltip == "string" && pDef.Tooltip.len() > 0)
                    return this.stripBBCodeSimple(pDef.Tooltip);
            }
            catch (e4) {}
        }
    }

    // Extract mechanical lines from getTooltip() (especially useful for permanent injuries & traits)
    local mechLines = [];
    local descLine = "";
    if (_inst != null)
    {
        try
        {
            if ("getTooltip" in _inst)
            {
                local tt = _inst.getTooltip();
                if (typeof tt == "array")
                {
                    foreach (entry in tt)
                    {
                        if (entry == null || !("type" in entry) || !("text" in entry) || typeof entry.text != "string")
                            continue;
                        local clean = this.stripBBCodeSimple(entry.text);
                        if (clean.len() == 0)
                            continue;
                        if (entry.type == "text")
                            mechLines.push(clean);
                        else if (entry.type == "description" && descLine == "")
                            descLine = clean;
                    }
                }
            }
        }
        catch (e) {}

        if (descLine == "")
        {
            try { descLine = this.stripBBCodeSimple(_inst.getDescription()); }
            catch (e2)
            {
                try { descLine = this.stripBBCodeSimple(_inst.m.Description); } catch (e3) { descLine = ""; }
            }
        }
    }

    if (mechLines.len() > 0)
    {
        local joined = "";
        foreach (i, ln in mechLines)
            joined += (i == 0 ? "" : "\n") + "• " + ln;
        if (descLine != "" && descLine != mechLines[0])
            return joined + "\n" + descLine;
        return joined;
    }
    return descLine != "" ? descLine : "（该特质暂无额外说明文本）";
};

// Readable Chinese labels for bindable enemy scripts shared by Soul Codex & Soulbound Archive.
S.EnemyScriptLabels <- {
    // #1 Honor Guard & Soulbound Legion
    skeleton_heavy = "古代禁卫军",
    skeleton_heavy_polearm = "古代禁卫军",
    skeleton_heavy_bodyguard = "古代禁卫军",
    rf_skeleton_heavy_elite = "古代仪仗兵",
    rf_skeleton_heavy_elite_bodyguard = "古代仪仗兵",
    rf_skeleton_medium_elite = "古代资深老兵",
    rf_skeleton_medium_elite_polearm = "古代资深老兵",
    rf_skeleton_centurion = "古代百夫长",
    rf_skeleton_decanus = "古代十夫长",
    // #2 Fallen Hero & Soulbound Knight / Barrow
    zombie_knight = "堕落骑士",
    zombie_knight_bodyguard = "堕落骑士",
    rf_zombie_hero = "堕落英雄",
    rf_zombie_hero_bodyguard = "堕落英雄",
    zombie_betrayer = "堕落背叛者",
    zombie_boss = "复仇之魂",
    rf_draugr_hero = "墓穴勇士",
    rf_draugr_huskarl = "墓穴亲卫",
    rf_draugr_huskarl_bodyguard = "墓穴亲卫",
    rr_skeleton_berserker = "骷髅狂战士",
    uc_grave_revenant = "复仇死灵",
    // #3 Vampire & Soulbound Blood
    vampire = "死灵学者",
    vampire_low = "死灵学者",
    rf_vampire_lord = "死灵领主",
    black_pyramid_mummy = "黑色金字塔木乃伊",
    // #5 Legate
    rf_skeleton_legatus = "古代军团长",
    skeleton_boss = "征服者",
    // #6 Priest & Soulbound Hex
    skeleton_priest = "古代祭司",
    skeleton_lich = "博学者",
    rf_draugr_shaman = "墓穴先知",
    // #7 Warlord
    orc_warlord = "兽人军阀",
    orc_berserker = "兽人狂战士",
    rf_zombie_orc_warlord = "僵尸兽人军阀",
    rf_zombie_orc_berserker = "僵尸兽人狂战士",
    // #8 Chosen
    barbarian_chosen = "蛮王",
    barbarian_champion = "野蛮人神选者",
    // #9 Lindwurm
    lindwurm = "林德蠕龙",
    // #10 Unhold
    unhold = "巨魔",
    unhold_frost = "冰霜巨魔",
    unhold_bog = "沼泽巨魔",
    unhold_armored = "披甲巨魔",
    unhold_frost_armored = "披甲冰霜巨魔",
    // #11 Schrat
    schrat = "树人",
    // #12 Alp & Hexe
    alp = "梦魇",
    hexe = "女巫",
    // #13 Ghoul
    ghoul_high = "食尸鬼（三阶）",
    // #14 Swordmaster
    swordmaster = "剑术大师",
    rf_fencer = "击剑手",
    gladiator = "角斗士",
    executioner = "游牧刽子手",
    desert_devil = "刀锋舞者",
    assassin = "刺客",
    desert_stalker = "沙漠追猎者",
    rr_bandit_blademaster = "强盗剑术大师",
    rr_bandit_blade_dancer = "强盗刀锋舞者",
    rr_bandit_duelist = "强盗决斗者",
    rr_nomad_dervish = "游牧苦修旋舞者",
    rr_nomad_desert_hawk = "沙漠苍鹰",
    rr_nomad_sand_stalker = "沙地潜行者",
    // #15 Knight
    knight = "骑士",
    hedge_knight = "流浪骑士",
    rf_knight_anointed = "受膏骑士",
    rf_marshal = "元帅",
    rf_bandit_baron = "强盗男爵",
    // #16 Wolf
    direwolf_high = "狂暴恐狼",
    black_pyramid_direwolf_champion = "黑色金字塔狼王",
    rf_hollenhund = "地狱犬",
    hyena_high = "狂暴鬣狗",
    // #17 Ancient Beast
    trickster_god = "伊吉罗克",
    kraken = "克拉肯",
    // #18-#20 Crusaders
    pale_crusader_paladin = "圣殿骑士",
    pale_crusader_paladin_exemplar = "圣光裁决骑士",
    pale_crusader_oathbringer = "圣教执誓者",
    pale_crusader_boss_grandmaster = "圣廷大团长 · 瓦勒里安",
    pale_crusader_priest = "圣教牧师",
    pale_crusader_high_priest = "大审判官",
    pale_crusader_boss_cardinal = "红衣主教 · 塞巴斯蒂安",
    pale_crusader_witch_hunter_champion = "猎巫人冠军",
    pale_crusader_boss_chief_witch_hunter = "首席猎巫人 · 马尔科姆",
    // #21 Davkul
    mod_cultist_high_priest = "达库尔大祭司",
    mod_cultist_prophet = "达库尔先知",
    // #22-#25 Newly added soul traits
    rf_banshee = "哀伤之母",
    rr_dark_prior = "黑暗修士长",
    rr_hand_of_mercy = "慈悲之手",
    rr_barbarian_ironbreaker = "北地破铁者",
    barbarian_firstborn = "北境长子",
    rr_skeleton_chief = "骷髅首领",
    rr_skeleton_executioner = "骷髅刽子手",
    rr_skeleton_ancient = "衰朽骷髅",
    // #9, #15 & #26-#30 V4.0 flight enemies (plus defensive flight & raised counterparts)
    wild_wyvern = "荒野双足飞龙",
    bp_flamewing_wyvern_boss = "炎翼双足飞龙",
    noble_pegasus_knight = "贵族飞马骑士",
    noble_gryphon_knight = "贵族皇家狮鹫骑士",
    orc_wyvern_rider = "兽人飞龙骑手",
    orc_sky_raider = "兽人翼袭手",
    wild_gryphon = "荒野狮鹫",
    orc_shaman = "兽人萨满",
    goblin_sky_hunter = "地精猎空蝠骑",
    wild_eagle = "荒野巨鹰",
    frost_eagle = "荒野寒岭巨鹰",
    goblin_bat_rider = "地精暗洞蝠骑手",
    noble_pegasus_scout = "贵族飞马斥候",
    southern_eagle_archer = "城邦巨鹰射手",
    goblin_king_boss = "地精国王",
    goblin_arch_shaman_boss = "地精大萨满",
    goblin_marshal_boss = "地精元帅",
    noble_citadel_marshal_boss = "家族大元帅（皇家狮鹫）",
    noble_aerie_commander_boss = "皇家飞马骑士团团长（皇家飞马）",
    southern_vizier_general_boss = "镀金大维齐尔",
    southern_golden_eagle_captain_boss = "黄金巨鹰御林统领",
    wild_giant_spider = "暗洞巨蛛（仅冠军）",
    wild_wyvern_young = "荒野双足飞龙幼龙",
    bp_ash_vulture = "荒野腐鹫",
    bp_gargoyle = "石像鬼",
    vampiric_bat = "吸血巨蝠",
    rf_draugr_frost_raven = "霜翼渡鸦",
    pale_barrow_crows = "荒坟鸦群",
    bp_mummy_champion = "黑色金字塔木乃伊冠军",
    bp_direwolf_champion = "黑色金字塔狼王",
    bgp_undead_orc_shaman = "兽人萨满死灵",
    bgp_undead_orc_sky_raider = "兽人翼袭手死灵",
    bgp_undead_orc_wyvern_rider = "兽人飞龙骑手死灵",
    bgp_undead_goblin_bat_rider = "地精暗洞蝠骑手死灵",
    bgp_undead_goblin_sky_hunter = "地精猎空蝠骑死灵",
    bgp_undead_wild_wyvern_young = "亡灵双足飞龙幼龙",
    bgp_undead_wild_wyvern = "亡灵双足飞龙",
    bgp_undead_wild_gryphon = "亡灵狮鹫",
    bgp_undead_wild_eagle = "亡灵巨鹰",
    bgp_undead_frost_eagle = "亡灵寒岭巨鹰",
    bgp_undead_bp_ash_vulture = "亡灵腐鹫",
    bgp_undead_bp_flamewing_wyvern_boss = "亡灵炎翼双足飞龙"
};

S.enemyLabelsForScripts <- function( _scripts )
{
    local out = [];
    if (_scripts == null)
        return out;
    foreach (sc in _scripts)
    {
        local label = (sc in this.EnemyScriptLabels) ? this.EnemyScriptLabels[sc] : sc;
        if (out.find(label) == null)
            out.push(label);
    }
    if (_scripts.find("noble_pegasus_knight") != null)
        out.push("贵族飞马斥候（仅冠军且入场骑皇家飞马）");
    return out;
};

S.collectMausoleumCoffinsReadOnly <- function()
{
    local out = [];
    if (!("Stronghold" in ::getroottable()) || !("castles" in this) || !("castleTombs" in this))
        return out;
    try
    {
        foreach (town in this.castles())
        {
            if (town == null || ::MSU.isNull(town) || !this.castleHas(town, "pale_mausoleum"))
                continue;
            foreach (c in this.castleTombs(town))
                if (c != null)
                    out.push({ Item = c, Role = town.getName() + " 陵寝", RoleKey = "tomb" });
        }
    }
    catch (e) {}
    return out;
};

S.buildSoulCodexData <- function( _companyPets, _mainPet, _reservePet )
{
    local allRecords = [];
    foreach (r in _companyPets)
        allRecords.push(r);
    foreach (t in this.collectMausoleumCoffinsReadOnly())
    {
        local dup = false;
        foreach (prev in allRecords)
            if (::MSU.isEqual(prev.Item, t.Item))
                dup = true;
        if (!dup)
            allRecords.push(t);
    }

    local codex = [];
    local mainCount = 0;
    local reserveOnlyCount = 0;
    local otherOnlyCount = 0;
    local totalOwnedCount = 0;

    for (local sp = 1; sp < this.Souls.len(); ++sp)
    {
        local def = this.Souls[sp];
        if (def == null)
            continue;
        local hasMain = false;
        local hasReserve = false;
        local hasOther = false;
        local holders = [];

        foreach (rec in allRecords)
        {
            local pet = rec.Item;
            if (pet == null || pet.m.PaleID == 0)
                continue;
            if (this.petGet(pet, "Species." + sp) == 0)
                continue;
            local isMain = (_mainPet != null && ::MSU.isEqual(_mainPet, pet));
            local isReserve = (_reservePet != null && ::MSU.isEqual(_reservePet, pet));
            if (isMain) hasMain = true;
            else if (isReserve) hasReserve = true;
            else hasOther = true;
            holders.push({
                name = pet.m.Name,
                role = rec.Role,
                roleKey = isMain ? "main" : (isReserve ? "reserve" : rec.RoleKey)
            });
        }

        local status = hasMain ? "main" : (hasReserve ? "reserve" : (hasOther ? "other" : "missing"));
        if (status == "main") ++mainCount;
        else if (status == "reserve") ++reserveOnlyCount;
        else if (status == "other") ++otherOnlyCount;
        if (status != "missing") ++totalOwnedCount;

        local wildcardNote = "";
        if (sp == 1) wildcardNote = "（含其他模组重/中甲古帝禁卫）";
        else if (sp == 2) wildcardNote = "（含其他模组堕落英雄/骑士）";
        else if (sp == 3) wildcardNote = "（含其他模组死灵学者同类单位）";
        else if (sp == 4) wildcardNote = "事件「第三面残旗」专属授予荒坟守卫，不可用缚魂锁链标记";

        codex.push({
            id = sp,
            name = def.Name,
            icon = def.Icon + ".png",
            desc = def.Desc,
            isBanner = (sp == 4),
            enemies = this.enemyLabelsForScripts(def.Scripts),
            wildcardNote = wildcardNote,
            status = status,
            holders = holders
        });
    }

    return {
        total = codex.len(),
        bindableTotal = ::Math.max(0, codex.len() - 1),
        mainCount = mainCount,
        reserveOnlyCount = reserveOnlyCount,
        otherOnlyCount = otherOnlyCount,
        ownedCount = totalOwnedCount,
        markThreshold = this.markThreshold(),
        chainCount = this.countItems("misc.pale_chain"),
        souls = codex
    };
};

S.buildPetInspectorData <- function()
{
    local undeadList = this.collectAllUndeadPets();
    local list = this.collectAllInspectablePets();
    local main = this.mainPet();
    local reserve = this.reservePet();
    local twinMode = this.get("TwinMode");
    local petsOut = [];

    foreach (idx, rec in list)
    {
        local pet = rec.Item;
        local pid = 0;
        try { pid = pet.m.PaleID; } catch (ePid) { pid = 0; }
        local flyerInfo = this.inspectSoloFlyerPetItem(pet);
        local speciesName = flyerInfo != null ? flyerInfo.speciesName : "亡灵棺椁";
        try
        {
            local pt = pet.getType();
            if (pt != null && (pt in ::BGP.NecroPet.TypeDefs))
                speciesName = ::BGP.NecroPet.TypeDefs[pt].Name;
        }
        catch (e) {}

        local petIcon = "";
        try
        {
            local ic = pet.getIcon();
            if (typeof ic == "string" && ic.len() > 0)
                petIcon = "ui/items/" + ic;
        }
        catch (e) {}

        local attrs = {
            Hitpoints = 0, Stamina = 0, Bravery = 0, Initiative = 0,
            MeleeSkill = 0, RangedSkill = 0, MeleeDefense = 0, RangedDefense = 0
        };
        try
        {
            foreach (k in this.Attributes)
                if (k in pet.m.Attributes)
                    attrs[k] = ::Math.round(pet.m.Attributes[k]);
        }
        catch (e) {}

        // Devoured souls
        local souls = [];
        local ownSpecies = {};
        if (pid != 0)
        {
            for (local sp = 1; sp < this.Souls.len(); ++sp)
            {
                if (this.Souls[sp] == null || this.petGet(pet, "Species." + sp) == 0)
                    continue;
                ownSpecies[sp] <- true;
                local def = this.Souls[sp];
                souls.push({
                    id = sp,
                    name = def.Name,
                    icon = def.Icon + ".png",
                    desc = def.Desc,
                    isBanner = (sp == 4),
                    isTwinShared = false
                });
            }
            // Twin link borrow-soul preview when inspecting the main pet
            if (twinMode == 1 && main != null && ::MSU.isEqual(main, pet) && reserve != null && reserve.m.PaleID != 0)
            {
                for (local sp = 1; sp < this.Souls.len(); ++sp)
                {
                    if ((sp in ownSpecies) || this.Souls[sp] == null || this.petGet(reserve, "Species." + sp) == 0)
                        continue;
                    local def = this.Souls[sp];
                    souls.push({
                        id = sp,
                        name = def.Name,
                        icon = def.Icon + ".png",
                        desc = def.Desc,
                        isBanner = (sp == 4),
                        isTwinShared = true
                    });
                }
            }
        }

        // Jade inscriptions
        local inscriptions = [];
        if (pid != 0 && "InscriptionOrder" in this)
        {
            foreach (key in this.InscriptionOrder)
            {
                if (this.petGet(pet, "Inscribe." + key) != 0 && (key in this.Inscriptions))
                {
                    inscriptions.push({
                        key = key,
                        name = this.Inscriptions[key].Name,
                        desc = this.Inscriptions[key].Desc
                    });
                }
            }
        }

        // Pet level-up quirks and permanent injuries
        local quirks = [];
        local injuries = [];
        try
        {
            if ("Quirks" in pet.m && pet.m.Quirks != null)
            {
                foreach (qScript in pet.m.Quirks)
                {
                    if (typeof qScript != "string" || qScript.len() == 0 || qScript.find("scripts/companions/quirks/ac_ph_champion_")==0)
                        continue;
                    local qName = qScript;
                    local qDesc = "";
                    try
                    {
                        local inst = ::new(qScript);
                        if ("getName" in inst) qName = inst.getName();
                        else if ("Name" in inst.m) qName = inst.m.Name;
                        qDesc = this.extractSkillHoverDesc(inst);
                    }
                    catch (e) {}
                    if (qScript.find("scripts/skills/injury_permanent/") == 0)
                        injuries.push({ name = qName, desc = qDesc });
                    else
                        quirks.push({ name = qName, desc = qDesc });
                }
            }
        }
        catch (e) {}

        if ("AC_PH_Compat" in ::getroottable() && "hasTarnishedChampion" in ::AC_PH_Compat && ::AC_PH_Compat.hasTarnishedChampion(pet))
            quirks.push({name="蒙尘冠军",desc=::AC_PH_Compat.tarnishedSummary(pet)});
        local gear = this.buildPetGearList(pet);
        local isChampRacial = (pid != 0 && this.petGet(pet, "ChampionRacial") != 0);
        local isHighDef = (attrs.MeleeDefense >= 20 || attrs.RangedDefense >= 20 || (attrs.MeleeDefense >= 15 && attrs.RangedDefense >= 15));
        local champRacialDesc = isChampRacial
            ? (isHighDef
                ? "承誓冠军（高防档）：最大生命值 ×1.15、近战/远程防御 ×1.3225，且保留冠军词条。"
                : "承誓冠军（常规档）：最大生命值 ×1.3225、近战/远程防御 ×1.15，且保留冠军词条。")
            : "";

        local breakthrough = pid != 0 ? this.petGet(pet, "Breakthrough") : 0;
        local breakthroughCap = ("BreakCost" in this) ? this.BreakCost.MarrowLimit : 3;
        local baseAP = flyerInfo != null ? flyerInfo.baseAP : 9;
        try
        {
            local pt = pet.getType();
            if (pt != null && (pt in ::BGP.NecroPet.TypeDefs))
            {
                local sn = ::BGP.NecroPet.TypeDefs[pt].Short;
                if (sn.find("zombie") != null && sn.find("orc") == null)
                    baseAP = 7;
            }
        }
        catch (e) {}

        local petName = speciesName;
        try { if (typeof pet.m.Name == "string" && pet.m.Name != "") petName = pet.m.Name; } catch (eN0) {}
        if (petName == speciesName)
        {
            try { local gn = pet.getName(); if (typeof gn == "string" && gn != "") petName = gn; } catch (eN1) {}
        }
        local petLevel = 1;
        try { petLevel = pet.m.Level; } catch (eLv) { try { petLevel = pet.getLevel(); } catch (eLv2) { petLevel = 1; } }
        local petXP = 0;
        try { petXP = ::Math.round(pet.m.XP); } catch (eXp) { petXP = 0; }
        local petWounds = 0;
        try { petWounds = ::Math.round(pet.m.Wounds); } catch (eWd) { petWounds = 0; }

        petsOut.push({
            index = idx,
            name = petName,
            speciesName = speciesName,
            role = rec.Role,
            roleKey = rec.RoleKey,
            icon = petIcon,
            level = petLevel,
            xp = petXP,
            wounds = petWounds,
            isLich = this.isCoffin(pet) && this.isLich(pet),
            isCoffin = this.isCoffin(pet),
            isFlyer = flyerInfo != null,
            flyerSizeLabel = flyerInfo != null ? flyerInfo.sizeLabel : "",
            flyerHoverFatigue = flyerInfo != null ? flyerInfo.hoverFatigue : 0,
            flyerNetFatigueRecovery = flyerInfo != null ? flyerInfo.netFatigueRecovery : 0,
            flyerSummary = flyerInfo != null ? flyerInfo.summaryLine : "",
            flyerRule = flyerInfo != null ? flyerInfo.ruleLine : "",
            cannotSaddle = flyerInfo != null ? flyerInfo.cannotSaddle : false,
            saddleNote = flyerInfo != null ? flyerInfo.saddleNote : "",
            actionPoints = baseAP + ::Math.min(breakthroughCap, breakthrough),
            attrs = attrs,
            devours = pid != 0 ? this.petGet(pet, "Devours") : 0,
            devourCap = this.isCoffin(pet) ? this.devourCap(pet) : 0,
            souls = souls,
            championRacial = isChampRacial,
            championRacialDesc = champRacialDesc,
            inscriptions = inscriptions,
            inscriptionCap = ("inscriptionCap" in this) ? this.inscriptionCap() : 3,
            breakthrough = breakthrough,
            breakthroughCap = breakthroughCap,
            jadeShell = (pid != 0 && this.petGet(pet, "JadeShell") != 0),
            mastery = (pid != 0 && this.petGet(pet, "Mastery") != 0),
            gemEyes = (pid != 0 && this.petGet(pet, "GemEyes") != 0),
            gilded = (pid != 0 && this.petGet(pet, "Gilded") != 0),
            twinMode = (main != null && ::MSU.isEqual(main, pet)) ? twinMode : 0,
            quirks = quirks,
            injuries = injuries,
            gearRecorded = gear.gearRecorded,
            slots = gear.slots,
            extraGear = gear.extraGear
        });
    }

    return {
        oath = this.oath(),
        ascended = this.isAscended(),
        twinMode = twinMode,
        reserveName = reserve != null ? reserve.m.Name : "",
        pets = petsOut,
        soulCodex = this.buildSoulCodexData(undeadList, main, reserve)
    };
};

S.petInspectorPanel <- function( _event, _screen )
{
    this.LastPageHint = "INSPECT:pet:" + this.oath();
    local main = this.mainPet();
    _screen.Text = main == null
        ? "导师身旁没有勇士。"
        : (main.m.Name + "与其余亡灵宠物的吞魂与装备。");
    return "camp";
};

S.addPage("x_pet_inspect", "勇士检阅", "camp", @(_event, _screen) S.petInspectorPanel(_event, _screen), "@camp");
// Camp entry button is registered at the top of S.campPanel by ui_inspectors.nut (loaded last).
