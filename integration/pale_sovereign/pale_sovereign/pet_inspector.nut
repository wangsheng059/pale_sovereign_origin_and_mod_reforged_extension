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
        pushUnique(main, "出战主勇士", "main");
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

S.inspectGearItem <- function( _item, _slotName, _slotKey, _source, _isNamed = false, _gildedBonus = 0 )
{
    if (_item == null)
        return null;

    local name = "";
    try { name = _item.getName(); } catch (e) { try { name = _item.m.Name; } catch (e2) { name = "未知装备"; } }

    local icon = "";
    try
    {
        local rawIcon = _item.getIcon();
        if (typeof rawIcon == "string" && rawIcon.len() > 0)
            icon = "ui/items/" + rawIcon;
    }
    catch (e)
    {
        try
        {
            if (typeof _item.m.Icon == "string" && _item.m.Icon.len() > 0)
                icon = "ui/items/" + _item.m.Icon;
        }
        catch (e2) {}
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
            tags.push("穿甲 " + ::Math.round(direct * 100.0) + "%");

        local armorMult = 0.0;
        try { armorMult = _item.m.ArmorDamageMult; } catch (e) {}
        if (armorMult > 0.0)
            tags.push("破甲 " + ::Math.round(armorMult * 100.0) + "%");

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
            tags.push("近防 +" + md);
        if (rd != 0)
            tags.push("远防 +" + rd);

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
                local wInfo = this.inspectGearItem(weapon, "主手", "mainhand", "承誓 / 魂炉具名", true, 0);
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
                        occupiedNote = "主手为双手具名武器，出战时自动卸下副手。",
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

// Readable Chinese labels for bindable enemy scripts shared by Soul Codex & Soulbound Archive.
S.EnemyScriptLabels <- {
    // #1 Honor Guard & Soulbound Legion
    skeleton_heavy = "古帝铁卫",
    skeleton_heavy_polearm = "古帝重戟兵",
    skeleton_heavy_bodyguard = "古帝铁卫亲兵",
    rf_skeleton_heavy_elite = "古帝重甲禁卫",
    rf_skeleton_heavy_elite_bodyguard = "古帝重甲亲卫",
    rf_skeleton_medium_elite = "古帝精锐步兵",
    rf_skeleton_medium_elite_polearm = "古帝精锐戟兵",
    rf_skeleton_centurion = "古帝百夫长",
    rf_skeleton_decanus = "古帝十夫长",
    // #2 Fallen Hero & Soulbound Knight / Barrow
    zombie_knight = "堕落骑士",
    zombie_knight_bodyguard = "堕落骑士亲卫",
    rf_zombie_hero = "堕落英雄",
    rf_zombie_hero_bodyguard = "堕落英雄亲卫",
    zombie_betrayer = "背叛者行尸",
    zombie_boss = "行尸首领",
    rf_draugr_hero = "霜冢古王",
    rf_draugr_huskarl = "霜冢亲卫",
    rf_draugr_huskarl_bodyguard = "霜冢护卫",
    rr_skeleton_berserker = "狂骨屠夫",
    uc_grave_revenant = "复仇死灵",
    // #3 Vampire & Soulbound Blood
    vampire = "古吸血鬼",
    vampire_low = "低阶吸血鬼",
    rf_vampire_lord = "血族领主",
    black_pyramid_mummy = "黑金字塔木乃伊",
    // #5 Legate
    rf_skeleton_legatus = "古帝军团长",
    skeleton_boss = "古墓统帅",
    // #6 Priest & Soulbound Hex
    skeleton_priest = "古帝祭司",
    skeleton_lich = "古帝巫妖",
    rf_draugr_shaman = "霜冢骨巫",
    // #7 Warlord
    orc_warlord = "兽人督军",
    orc_berserker = "兽人狂战士",
    rf_zombie_orc_warlord = "腐化兽人督军",
    rf_zombie_orc_berserker = "腐化兽人狂战",
    // #8 Chosen
    barbarian_chosen = "野蛮人天选者",
    barbarian_champion = "野蛮人勇士",
    // #9 Lindwurm
    lindwurm = "林德蠕龙",
    // #10 Unhold
    unhold = "山地巨魔",
    unhold_frost = "冰霜巨魔",
    unhold_bog = "沼泽巨魔",
    unhold_armored = "重甲巨魔",
    unhold_frost_armored = "重甲冰霜巨魔",
    // #11 Schrat
    schrat = "古树人",
    // #12 Alp & Hexe
    alp = "梦魇",
    hexe = "女巫",
    // #13 Ghoul
    ghoul_high = "高阶噬尸鬼",
    // #14 Swordmaster
    swordmaster = "剑圣",
    rf_fencer = "决斗剑客",
    gladiator = "角斗士",
    executioner = "行刑官",
    desert_devil = "荒漠恶魔",
    assassin = "南方刺客",
    desert_stalker = "荒漠潜行者",
    rr_bandit_blademaster = "强盗剑术大师",
    rr_bandit_blade_dancer = "强盗剑舞者",
    rr_bandit_duelist = "强盗决斗者",
    rr_nomad_dervish = "游牧苦行剑客",
    rr_nomad_desert_hawk = "游牧沙鹰",
    rr_nomad_sand_stalker = "游牧沙影",
    // #15 Knight
    knight = "贵族骑士",
    hedge_knight = "雇佣重骑",
    rf_knight_anointed = "受膏圣骑士",
    rf_marshal = "贵族元帅",
    rf_bandit_baron = "强盗男爵",
    // #16 Wolf
    direwolf_high = "狂暴恐狼",
    black_pyramid_direwolf_champion = "黑金字塔狼王",
    rf_hollenhund = "地狱猎犬",
    hyena_high = "狂暴鬣狗",
    // #17 Ancient Beast
    trickster_god = "伊吉罗克（诡诈古神）",
    kraken = "海妖克拉肯",
    // #18-#20 Crusaders
    pale_crusader_paladin = "圣教圣殿骑士",
    pale_crusader_paladin_exemplar = "圣光裁决骑士",
    pale_crusader_oathbringer = "圣教执誓者",
    pale_crusader_boss_grandmaster = "圣廷大团长·瓦勒里安",
    pale_crusader_priest = "圣教牧师",
    pale_crusader_high_priest = "大审判官",
    pale_crusader_boss_cardinal = "红衣主教·塞巴斯蒂安",
    pale_crusader_witch_hunter_champion = "猎巫人冠军",
    pale_crusader_boss_chief_witch_hunter = "首席猎巫人·马尔科姆",
    // #21 Davkul
    mod_cultist_high_priest = "达库尔大祭司",
    mod_cultist_prophet = "达库尔先知",
    // #22-#25 Newly added soul traits
    rf_banshee = "报丧女妖",
    rr_dark_prior = "虚手暗僧",
    rr_hand_of_mercy = "慈悲之手",
    rr_barbarian_ironbreaker = "北境破铁者",
    barbarian_firstborn = "北境长子",
    rr_skeleton_chief = "焦骨督军",
    rr_skeleton_executioner = "古墓行刑官",
    rr_skeleton_ancient = "焦骨古卫"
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
        else if (sp == 3) wildcardNote = "（含其他模组血族单位）";
        else if (sp == 4) wildcardNote = "事件「第三面残旗」专属授予荒坟守卫，不可锁链标记";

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
    local list = this.collectAllUndeadPets();
    local main = this.mainPet();
    local reserve = this.reservePet();
    local twinMode = this.get("TwinMode");
    local petsOut = [];

    foreach (idx, rec in list)
    {
        local pet = rec.Item;
        local pid = pet.m.PaleID;
        local speciesName = "亡灵棺椁";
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
                    if (typeof qScript != "string" || qScript.len() == 0)
                        continue;
                    local qName = qScript;
                    local qDesc = "";
                    try
                    {
                        local inst = ::new(qScript);
                        if ("getName" in inst) qName = inst.getName();
                        else if ("Name" in inst.m) qName = inst.m.Name;
                        if ("getDescription" in inst) qDesc = inst.getDescription();
                        else if ("Description" in inst.m) qDesc = inst.m.Description;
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

        local gear = this.buildPetGearList(pet);
        local isChampRacial = (pid != 0 && this.petGet(pet, "ChampionRacial") != 0);
        local isHighDef = (attrs.MeleeDefense >= 20 || attrs.RangedDefense >= 20 || (attrs.MeleeDefense >= 15 && attrs.RangedDefense >= 15));
        local champRacialDesc = isChampRacial
            ? (isHighDef
                ? "承誓冠军（高防档）：生命上限 ×1.15、近战/远程防御 ×1.3225，且保留冠军词条。"
                : "承誓冠军（常规档）：生命上限 ×1.3225、近战/远程防御 ×1.15，且保留冠军词条。")
            : "";

        local breakthrough = pid != 0 ? this.petGet(pet, "Breakthrough") : 0;
        local breakthroughCap = ("BreakCost" in this) ? this.BreakCost.MarrowLimit : 3;
        local baseAP = 9;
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

        petsOut.push({
            index = idx,
            name = pet.m.Name,
            speciesName = speciesName,
            role = rec.Role,
            roleKey = rec.RoleKey,
            icon = petIcon,
            level = pet.m.Level,
            xp = ::Math.round(pet.m.XP),
            wounds = ::Math.round(pet.m.Wounds),
            isLich = this.isLich(pet),
            actionPoints = baseAP + ::Math.min(breakthroughCap, breakthrough),
            attrs = attrs,
            devours = pid != 0 ? this.petGet(pet, "Devours") : 0,
            devourCap = this.devourCap(pet),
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
        soulCodex = this.buildSoulCodexData(list, main, reserve)
    };
};

S.petInspectorPanel <- function( _event, _screen )
{
    this.LastPageHint = "INSPECT:pet";
    local main = this.mainPet();
    _screen.Text = main == null
        ? "当前导师身旁未装备出战亡灵棺椁。"
        : ("正在只读检阅 " + main.m.Name + " 及战团全部亡灵宠物的吞魂效果与装备情况。");
    return "camp";
};

S.addPage("x_pet_inspect", "勇士检阅", "camp", @(_event, _screen) S.petInspectorPanel(_event, _screen), "@camp");

// Add Champion-route camp entry button cleanly on top of campPanel.
local campPanelInspector = S.campPanel;
S.campPanel = function( _event, _screen )
{
    campPanelInspector.call(this, _event, _screen);
    if (this.oath() == this.Oath.Champion)
    {
        this.option(_screen, "检阅亡灵勇士 · 吞魂与装备", @() "@x_pet_inspect",
            "只读查看战团所有亡灵宠物的基础属性、已吞噬魂质、装备详情以及 25 项可缚之魂图鉴（不可替换装备）。");
    }
};
