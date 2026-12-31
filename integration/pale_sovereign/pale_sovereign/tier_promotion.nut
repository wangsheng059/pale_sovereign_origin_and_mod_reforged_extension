local S = ::PaleSovereign;

S.getUndeadBackground <- function( _bro )
{
    // A tactical summon can carry the permanent undead flags without being a roster brother.
    if (_bro == null || ::MSU.isNull(_bro)) return null;
    if (_bro instanceof ::WeakTableRef) _bro = _bro.get();
    local background = null;
    try { background = _bro.getBackground(); } catch (e) { background = null; }
    return background != null && !::MSU.isNull(background) && ::MSU.isKindOf(background, "pale_undead_background") ? background : null;
};

S.getUndeadTier <- function( _bro )
{
    local background = this.getUndeadBackground(_bro);
    return background == null ? 0 : background.m.PaleTier;
};

S.tierChoicesFor <- function( _background )
{
    local tier = _background.m.PaleTier;
    if (tier >= 3)
        return [];
    if (_background.m.PaleGhost)
        return this.GhostTierChoices[tier - 1];
    if (_background.m.PaleRanged)
        return this.RangedTierChoices[tier == 1 ? "archer" : _background.m.PaleBranch];
    return this.TierChoices[_background.m.PaleSkeleton ? 1 : 0][tier - 1];
};

S.tierNewLevel <- function( _bro, _background )
{
    return ::Math.max(1, _bro.getLevel() - this.tierLevelsSpent());
};

S.restoreTierSkills <- function( _bro )
{
    local background = this.getUndeadBackground(_bro);
    if (background == null)
        return;
    if ("restoreRetainedUndeadPerks" in this)
        this.restoreRetainedUndeadPerks(_bro);
    if (background.m.PaleTier < 2)
        return;
    local branch = this.TierBranches[background.m.PaleBranch];
    local keys = clone branch.Skills;
    local middle = _bro.getFlags().get("PaleMiddleBranch");
    if (branch.Tier == 3 && typeof middle == "string" && middle in this.TierBranches)
    {
        local previous = this.TierBranches[middle];
        if (previous.Tier == 2 && previous.Skeleton == branch.Skeleton
            && (("Ghost" in previous) && previous.Ghost) == (("Ghost" in branch) && branch.Ghost)
            && ("RangedSkill" in previous) == ("RangedSkill" in branch)
            && (!background.m.PaleRanged || this.RangedTierChoices[middle].find(background.m.PaleBranch) != null))
            keys.extend(previous.Skills);
    }
    local skills = _bro.getSkills();
    foreach (key in keys)
    {
        if (skills.hasSkill(this.tierTalentID(key)))
            continue;
        local talent = ::new(this.SkillDir + this.TierTalents[key].Script);
        talent.configure(key);
        skills.add(talent);
    }
    if (branch.Tier == 3)
        this.grantVisage(_bro, true);
};

// 1.6.32 高阶亡灵默认带“恐惧之容”：不占特技点、不能退还；_tree 为 true 时在特技树第 1 行显示为已学会
S.VisageID <- "perk.rf_terrifying_visage";
S.VisageScript <- "scripts/skills/perks/perk_rf_terrifying_visage";
S.grantVisage <- function( _actor, _tree )
{
    local skills = _actor.getSkills();
    if (_tree)
    {
        try
        {
            local tree = _actor.getPerkTree();
            if (tree != null && !tree.hasPerk(this.VisageID))
                tree.addPerk(this.VisageID, 1);
        }
        catch (e)
        {
            ::logError("Pale Sovereign: could not add Terrifying Visage to the perk tree: " + e);
        }
    }
    local perk = skills.getSkillByID(this.VisageID);
    if (perk == null)
    {
        perk = ::new(this.VisageScript);
        skills.add(perk);
    }
    perk.m.PaleTierSkill <- true;
    try { perk.m.IsRefundable = false; } catch (e) {}
};

// 1.7.0 活人转化为中阶亡灵时免费升阶（不检查等级与材料、不扣材料）
S.FreeTier <- false;
S.SuppressPromoAnim <- false;
S.PromoAnimSeq <- 0;
S.PendingPromoLook <- null;

S.commitPendingPromoLook <- function( _expectedToken = null )
{
    local p = this.PendingPromoLook;
    if (p == null)
        return "";
    if (_expectedToken != null && _expectedToken > 0 && p.Token != _expectedToken)
        return "";
    this.PendingPromoLook = null;
    local actor = (p.Bro != null && "isNull" in p.Bro) ? (p.Bro.isNull() ? null : p.Bro.get()) : p.Bro;
    if (actor == null || !actor.isAlive())
        return "";
    this.applyUndeadLook(actor);
    try { actor.setDirty(true); } catch (e) {}
    try { actor.getSkills().update(); } catch (e) {}
    if (p.OldHealth != null)
    {
        try { actor.setHitpointsPct(::Math.maxf(p.OldHealth, 1.0 / actor.getHitpointsMax())); } catch (e) {}
    }
    local newPath = "";
    try { newPath = actor.getImagePath(); } catch (e) { newPath = ""; }
    return newPath;
};

S.promoEscape <- function( _text )
{
    local s = _text == null ? "" : ("" + _text);
    local out = "";
    for (local i = 0; i < s.len(); ++i)
    {
        local ch = s.slice(i, i + 1);
        out += (ch == "|" || ch == "\n" || ch == "\r") ? " " : ch;
    }
    return out;
};

S.prepPromotionPortrait <- function( _bro )
{
    if (this.SuppressPromoAnim || _bro == null)
        return;
    try
    {
        local st = ("State" in ::World) ? ::World.State : null;
        if (st == null || st.m.EventScreen == null || st.m.EventScreen.m.JSHandle == null)
            return;
        local path = _bro.getImagePath();
        if (typeof path == "string" && path.len() > 0)
            st.m.EventScreen.m.JSHandle.asyncCall("palePromoPreload", path);
    }
    catch (e) {}
};

// 升阶动画各阶段的音乐，与 ui/mods/pale_promotion.js 的时间轴对拍
S.PromotionCues <- {
    start = "sounds/promo/pale_evo_1_awaken.wav",
    morph = "sounds/promo/pale_evo_2_morph.wav",
    rise = "sounds/promo/pale_evo_3_rise.wav",
    reveal_t2 = "sounds/promo/pale_evo_4_reveal_t2.wav",
    reveal_t3 = "sounds/promo/pale_evo_4_reveal_t3.wav"
};

S.playPromotionSound <- function( _cue )
{
    if (typeof _cue == "string" && _cue in this.PromotionCues)
        ::Sound.play(this.PromotionCues[_cue], 0.95);
};

S.triggerPromotionAnimation <- function( _oldPath, _newPath, _unitName, _oldBgName, _newBgName, _family, _branchKey, _tier, _oldLevel, _newLevel, _token = 0 )
{
    if (this.SuppressPromoAnim)
        return false;
    try
    {
        local st = ("State" in ::World) ? ::World.State : null;
        if (st == null || st.m.EventScreen == null || st.m.EventScreen.m.JSHandle == null)
            return false;
        if (!st.m.EventScreen.isVisible() && !st.m.EventScreen.isAnimating())
            return false;
        local payload = this.promoEscape(_oldPath)
            + "|" + this.promoEscape(_newPath)
            + "|" + this.promoEscape(_unitName)
            + "|" + this.promoEscape(_oldBgName)
            + "|" + this.promoEscape(_newBgName)
            + "|" + this.promoEscape(_family)
            + "|" + this.promoEscape(_branchKey)
            + "|" + _tier
            + "|" + _oldLevel
            + "|" + _newLevel
            + "|" + _token;
        st.m.EventScreen.m.JSHandle.asyncCall("palePlayPromotionAnim", payload);
        this.playPromotionSound("start");
        return true;
    }
    catch (e)
    {
        ::logWarning("[PaleSovereign] triggerPromotionAnimation failed: " + e);
        return false;
    }
};

// Mount Upgrade & Bone-Binding Ceremony Animation (§5.1–§5.3 & #228)
S.PendingMountUpgradeAnims <- [];
S.MountPromoFlushScheduled <- false;

S.isMountFlyingForPromo <- function( _mountID )
{
    if (!("Mounts" in this) || this.Mounts == null || !(_mountID in this.Mounts.Mounts))
        return false;
    local def = this.Mounts.Mounts[_mountID];
    if (("IsFlying" in def) && def.IsFlying == true)
        return true;
    if ("Flight" in this && this.Flight != null && "isFlyingMount" in this.Flight)
    {
        try { return this.Flight.isFlyingMount(_mountID) == true; } catch (e) {}
    }
    return false;
};

S.buildMountPreviewVisual <- function( _rec, _preferAir = false )
{
    if (_rec == null || !("Mounts" in this) || this.Mounts == null)
        return null;
    local M = this.Mounts;
    if (!("Mount" in _rec) || !(_rec.Mount in M.Mounts))
        return null;
    local mid = _rec.Mount;
    local def = M.Mounts[mid];
    local varIdx = M.clampVariant(mid, ("Variant" in _rec && typeof _rec.Variant == "integer") ? _rec.Variant : 0);
    local armorID = ("Armor" in _rec && typeof _rec.Armor == "string" && (_rec.Armor in M.Armors)) ? _rec.Armor : "";
    local armorVar = ("ArmorVariant" in _rec && typeof _rec.ArmorVariant == "integer" && _rec.ArmorVariant >= 0) ? _rec.ArmorVariant : 0;
    local fallbackIcon = "ui/items/" + M.mountIconOf(_rec);
    local isFly = this.isMountFlyingForPromo(mid);

    if (!isFly)
    {
        local groundIds = [];
        foreach (k, _d in M.Mounts)
        {
            if (k.find("test_") == 0)
                continue;
            if (_d.Family != "mammoth" && k != "giant_spider" && k != "undead_giant_spider" && !this.isMountFlyingForPromo(k))
                groundIds.push(k);
        }
        groundIds.sort();
        local sIdx = groundIds.find(mid);
        return {
            kind = "ground",
            mountID = mid,
            family = def.Family,
            variant = varIdx,
            injured = ("Dur" in _rec && "DurMax" in _rec && _rec.Dur*2<=_rec.DurMax),
            armorDamaged = armorID!="" && "ArmorVal" in _rec && _rec.ArmorVal>0 && _rec.ArmorVal*2<=M.Armors[armorID].Armor,
            armorGone = "ArmorVal" in _rec && _rec.ArmorVal<=0,
            sheetIndex = (sIdx != null && groundIds.len() == 37) ? sIdx : -1,
            giantSpider = mid == "giant_spider" ? 0 : (mid == "undead_giant_spider" ? 4 : -1),
            armorID = armorID,
            armorVariant = armorVar,
            fallbackIcon = fallbackIcon
        };
    }

    local famIds = [];
    foreach (k, d in M.Mounts)
    {
        if (k.find("test_") == 0)
            continue;
        if (d.Family == def.Family && this.isMountFlyingForPromo(k))
            famIds.push(k);
    }
    famIds.sort();
    local fIdx = famIds.find(mid);
    return {
        kind = "flight",
        mountID = mid,
        family = def.Family,
        variant = varIdx,
        familyPreviewIndex = fIdx != null ? fIdx : -1,
        familyPreviewCount = famIds.len(),
        stance = _preferAir ? "spread" : "folded",
        armorCondition = armorID != "" && "ArmorVal" in _rec ? (_rec.ArmorVal <= 0 ? 0 : (_rec.ArmorVal * 2 <= M.Armors[armorID].Armor ? 1 : 2)) : 2,
        armorID = armorID,
        armorVariant = armorVar,
        fallbackIcon = fallbackIcon
    };
};

S.resolveMountPromoTheme <- function( _newID, _kind )
{
    if (_newID == "bone_dragon" || _newID == "nightmare" || _newID == "nether_bone_wyvern" || _newID == "dread_gryphon" || _newID == "hellwolf_king")
        return "violet";
    if (_newID == "gilded_necroserpent" || _newID == "golden_eagle" || _newID == "royal_gryphon" || _newID == "royal_pegasus")
        return "gold";
    if (_kind == "bind_salt" || _newID.find("rotten_") != null || _newID == "vampiric_bat_mount" || _newID == "undead_wyvern_young" || _newID == "undead_wyvern")
        return "green";
    return "cyan";
};

S.buildMountUpgradeAnimSpec <- function( _oldRec, _newRec, _kind = "upgrade", _opts = null )
{
    if (!("Mounts" in this) || this.Mounts == null || _newRec == null || !("Mount" in _newRec))
        return null;
    local M = this.Mounts;
    if (!(_newRec.Mount in M.Mounts))
        return null;

    local oldRec = _oldRec;
    if ((oldRec == null || !("Mount" in oldRec) || !(oldRec.Mount in M.Mounts)) && _opts != null && ("ReqMount" in _opts) && (_opts.ReqMount in M.Mounts))
        oldRec = M.newRecord(_opts.ReqMount,{ SkipTraits=true });
    if (oldRec == null || !("Mount" in oldRec) || !(oldRec.Mount in M.Mounts))
        oldRec = _newRec;

    local oldDef = M.Mounts[oldRec.Mount];
    local newDef = M.Mounts[_newRec.Mount];
    local reqCount = (_opts != null && ("Count" in _opts) && typeof _opts.Count == "integer" && _opts.Count >= 2)
        ? _opts.Count
        : (_newRec.Mount == "bone_dragon" && oldRec.Mount == "nether_bone_wyvern" ? 2 : 1);
    local isBind = (_kind == "bind" || _kind == "bind_salt");
    local oldTier = oldDef.Tier;
    local newTier = newDef.Tier;
    local isHigh = (newTier >= 4) || (reqCount >= 2) || (_kind == "legend");
    local theme = this.resolveMountPromoTheme(_newRec.Mount, _kind);

    local oldName = oldDef.Name + (("Wreck" in oldRec && oldRec.Wreck) ? "残骸" : "");
    local newName = newDef.Name;
    local newVarIdx = M.clampVariant(_newRec.Mount, ("Variant" in _newRec && typeof _newRec.Variant == "integer") ? _newRec.Variant : 0);
    local newVarLbl = M.variantLabel(_newRec.Mount, newVarIdx, false);
    local newTitleName = (_newRec.Mount == "bone_dragon" && typeof newVarLbl == "string" && newVarLbl != "")
        ? (newName + " · " + newVarLbl)
        : newName;

    local headerStart = "";
    local headerMorph = "";
    if (reqCount >= 2)
    {
        headerStart = "两具【" + oldDef.Name + "】在魂炉深处轰然合流……";
        headerMorph = "冥渊龙魂吞噬双骸——终阶真龙即将降世！";
    }
    else if (isBind)
    {
        headerStart = "缚骨法阵锁死生魂——【" + oldName + "】正在化作亡灵……";
        headerMorph = "血肉褪尽、死气灌骨——【" + newName + "】即将重塑！";
    }
    else
    {
        headerStart = "魂火重铸兽骸——【" + oldName + "】即将蜕变……";
        headerMorph = "炉火焚尽旧骨——高阶坐骑【" + newName + "】正在成形！";
    }

    local badge = (newTier >= 5 || reqCount >= 2)
        ? "传 奇 铸 龙"
        : (newTier >= 4 ? "高 阶 重 铸" : (isBind ? "缚 骨 重 塑" : "坐 骑 升 阶"));
    local title = (newTier >= 4 || reqCount >= 2)
        ? ("【" + newTitleName + "】重铸降临！")
        : (isBind ? ("缚骨成器，化为【" + newName + "】！") : ("坐骑晋升为【" + newName + "】！"));
    local oldLabel = reqCount >= 2 ? (oldDef.Name + " ×" + reqCount) : oldName;
    local newDurMax = ("DurMax" in _newRec && _newRec.DurMax > 0) ? _newRec.DurMax : newDef.Durability;
    local subtitle = oldLabel + "  →  " + newName + "　|　" + oldTier + " 阶 → " + newTier + " 阶　耐久 " + newDurMax;

    return {
        kind = _kind,
        reqCount = reqCount,
        theme = theme,
        tier = newTier,
        oldTier = oldTier,
        isHigh = isHigh,
        oldName = oldName,
        newName = newName,
        headerStart = headerStart,
        headerMorph = headerMorph,
        badge = badge,
        title = title,
        subtitle = subtitle,
        before = this.buildMountPreviewVisual(oldRec, false),
        after = this.buildMountPreviewVisual(_newRec, true)
    };
};

S.playMountUpgradeSpecNow <- function( _spec )
{
    if (this.SuppressPromoAnim || _spec == null)
        return false;
    try
    {
        if ("Tactical" in ::getroottable() && ::Tactical != null && ::Tactical.isActive())
            return false;
        local st = ("World" in ::getroottable() && ::World != null && "State" in ::World) ? ::World.State : null;
        if (st == null || st.m.EventScreen == null || st.m.EventScreen.m.JSHandle == null)
            return false;
        if (!st.m.EventScreen.isVisible() && !st.m.EventScreen.isAnimating())
            return false;
        st.m.EventScreen.m.JSHandle.asyncCall("palePlayMountUpgradeAnim", _spec);
        this.playPromotionSound("start");
        return true;
    }
    catch (e)
    {
        ::logWarning("[PaleSovereign] playMountUpgradeSpecNow failed: " + e);
        return false;
    }
};

S.savePendingMountPromoFlag <- function( _oldRec, _newRec, _kind, _reqCount )
{
    try
    {
        if (!("World" in ::getroottable()) || ::World == null || !("Flags" in ::World) || ::World.Flags == null || !("Mounts" in this))
            return;
        local M = this.Mounts;
        local token = M.pack(_oldRec) + "~" + M.pack(_newRec) + "~" + _kind + "~" + _reqCount;
        ::World.Flags.set("PalePendingMountPromo", token);
    }
    catch (e) {}
};

S.clearPendingMountPromoFlag <- function()
{
    try
    {
        if ("World" in ::getroottable() && ::World != null && "Flags" in ::World && ::World.Flags != null)
            ::World.Flags.set("PalePendingMountPromo", "");
    }
    catch (e) {}
};

S.restorePendingMountPromoFromFlag <- function()
{
    if (this.PendingMountUpgradeAnims.len() > 0)
        return;
    try
    {
        if (!("World" in ::getroottable()) || ::World == null || !("Flags" in ::World) || ::World.Flags == null || !("Mounts" in this))
            return;
        local raw = ::World.Flags.get("PalePendingMountPromo");
        if (typeof raw != "string" || raw == "")
            return;
        local parts = split(raw, "~");
        if (parts.len() < 4)
        {
            this.clearPendingMountPromoFlag();
            return;
        }
        local M = this.Mounts;
        local oldRec = M.unpack(parts[0]);
        local newRec = M.unpack(parts[1]);
        local kind = parts[2];
        local cnt = parts[3].tointeger();
        local spec = this.buildMountUpgradeAnimSpec(oldRec, newRec, kind, { Count = cnt });
        if (spec != null)
            this.PendingMountUpgradeAnims.push(spec);
        else
            this.clearPendingMountPromoFlag();
    }
    catch (e)
    {
        this.clearPendingMountPromoFlag();
    }
};

S.flushPendingMountUpgradeAnim <- function( _allowSchedule = true )
{
    if (this.SuppressPromoAnim)
        return false;
    try
    {
        if ("Tactical" in ::getroottable() && ::Tactical != null && ::Tactical.isActive())
            return false;
    }
    catch (eT) { return false; }

    this.restorePendingMountPromoFromFlag();
    if (this.PendingMountUpgradeAnims.len() == 0)
        return false;

    local nextSpec = this.PendingMountUpgradeAnims[0];
    if (this.playMountUpgradeSpecNow(nextSpec))
    {
        this.PendingMountUpgradeAnims.remove(0);
        if (this.PendingMountUpgradeAnims.len() == 0)
            this.clearPendingMountPromoFlag();
        return true;
    }

    if (_allowSchedule && !this.MountPromoFlushScheduled && "Time" in ::getroottable() && ::Time != null)
    {
        this.MountPromoFlushScheduled = true;
        ::Time.scheduleEvent(::TimeUnit.Real, 120, function( _t )
        {
            ::PaleSovereign.MountPromoFlushScheduled = false;
            ::PaleSovereign.flushPendingMountUpgradeAnim(false);
        }, null);
    }
    return false;
};

S.triggerMountUpgradeAnimation <- function( _oldRec, _newRec, _kind = "upgrade", _opts = null )
{
    if (this.SuppressPromoAnim)
        return false;
    try
    {
        if ("Tactical" in ::getroottable() && ::Tactical != null && ::Tactical.isActive())
            return false;
    }
    catch (eT) { return false; }

    local spec = this.buildMountUpgradeAnimSpec(_oldRec, _newRec, _kind, _opts);
    if (spec == null)
        return false;
    if (this.playMountUpgradeSpecNow(spec))
        return true;

    while (this.PendingMountUpgradeAnims.len() >= 4)
        this.PendingMountUpgradeAnims.remove(0);
    this.PendingMountUpgradeAnims.push(spec);
    this.savePendingMountPromoFlag(_oldRec != null ? _oldRec : _newRec, _newRec, _kind, spec.reqCount);
    return false;
};

// Permanent undead tier ascension is exclusive to the Champion oath route.
S.canUseTierSystem <- function()
{
    return this.isActive() && this.oath() == this.Oath.Champion;
};

S.removeStashItem <- function( _id )
{
    local stash = ::World.Assets.getStash();
    foreach (item in stash.getItems())
    {
        if (item == null || item.getID() != _id)
            continue;
        stash.remove(item);
        return true;
    }
    return false;
};

S.tierCanPromote <- function( _bro, _branch )
{
    if (!this.canUseTierSystem())
        return false;
    if (this.FreeTier)
    {
        local baseBg = this.getUndeadBackground(_bro);
        return _bro != null && this.isUndead(_bro) && baseBg != null && _branch in this.TierBranches && this.tierChoicesFor(baseBg).find(_branch) != null;
    }
    if (_bro == null || !_bro.isAlive()
        || !this.isUndead(_bro) || _bro.getFlags().has("PaleSoulbound") || _bro.getLevel() < this.TierCost.Level
        || this.undead().find(_bro) == null || !(_branch in this.TierBranches))
        return false;
    local old = this.getUndeadBackground(_bro);
    if (old == null || this.tierChoicesFor(old).find(_branch) == null)
        return false;
    local cost = this.tierCostFor(_branch, old.m.PaleGhost);
    if (cost.Jade > 0 && this.countItems("misc.pale_jade") < cost.Jade)
        return false;
    if (cost.Money > 0 && ::World.Assets.getMoney() < cost.Money)
        return false;
    if (cost.GeistTear > 0 && this.countItems("misc.rf_geist_tear") < cost.GeistTear)
        return false;
    if (cost.Reserve > 0 && this.get("Reserve") < cost.Reserve)
        return false;
    return true;
};

S.planTierEquipment <- function( _bro, _branch )
{
    local slots = ::Const.ItemSlot;
    local items = _bro.getItems();
    local weapon = items.getItemAtSlot(slots.Mainhand);
    local ammo = items.getItemAtSlot(slots.Ammo);
    local plan = { Issue = [], Store = [] };
    if (::MSU.isNull(weapon) || !::MSU.isKindOf(weapon, "weapon") || !weapon.isWeaponType(_branch.AllowedWeapons))
    {
        if (!::MSU.isNull(weapon))
            plan.Store.push(weapon);
        weapon = ::new(this.ItemDir + _branch.Weapon);
        plan.Issue.push(weapon);
        if (weapon.getBlockedSlotType() == slots.Offhand)
        {
            local offhand = items.getItemAtSlot(slots.Offhand);
            if (!::MSU.isNull(offhand))
                plan.Store.push(offhand);
        }
    }
    foreach (kit in this.RangedTierKits)
    {
        if (!weapon.isWeaponType(kit.Type))
            continue;
        if (::MSU.isNull(ammo) || !::MSU.isKindOf(ammo, "ammo") || ammo.getAmmoType() != kit.Ammo || ammo.getAmmo() == 0)
        {
            if (!::MSU.isNull(ammo))
                plan.Store.push(ammo);
            plan.Issue.push(::new(this.ItemDir + kit.Quiver));
        }
        break;
    }
    return plan;
};

S.equipTierKit <- function( _items, _stash, _plan )
{
    local displaced = [];
    local stored = [];
    local issued = [];
    try
    {
        foreach (item in _plan.Store)
        {
            _items.unequip(item);
            displaced.push(item);
            if (_stash.add(item) == null)
                throw "no space for the displaced equipment";
            stored.push(item);
        }
        foreach (item in _plan.Issue)
        {
            if (!_items.equip(item))
                throw "could not equip " + item.getID();
            issued.push(item);
        }
    }
    catch (e)
    {
        foreach (item in issued)
            _items.unequip(item);
        foreach (item in stored)
            _stash.remove(item);
        foreach (item in displaced)
            _items.equip(item);
        throw e;
    }
};

S.resetTierArmor <- function( _bro )
{
    local flags = _bro.getFlags();
    if (!flags.has("PaleGilded"))
        return;
    foreach (slot in [::Const.ItemSlot.Body, ::Const.ItemSlot.Head])
    {
        local item = _bro.getItems().getItemAtSlot(slot);
        if (item != null && "PaleGildedBonus" in item.m)
        {
            item.m.ConditionMax -= item.m.PaleGildedBonus;
            delete item.m.PaleGildedBonus;
            item.setCondition(::Math.minf(item.getCondition(), item.getConditionMax()));
        }
        flags.remove("PaleGildedCondition." + slot);
    }
};

S.tierPromote <- function( _bro, _branch )
{
    if (!this.tierCanPromote(_bro, _branch))
        return "升阶条件已改变。请回到账簿检查人选与材料。";
    if (this.PendingPromoLook != null)
        this.commitPendingPromoLook();

    local oldBackground = _bro.getBackground();
    local oldLevel = _bro.getLevel();
    local oldHealth = _bro.getHitpointsPct();
    local oldImgPath = "";
    try { oldImgPath = _bro.getImagePath(); } catch (e) { oldImgPath = ""; }
    local oldBgName = "";
    try { oldBgName = oldBackground.getNameOnly(); } catch (e) { oldBgName = oldBackground.getName(); }
    if (oldBgName == null || oldBgName == "")
        oldBgName = oldBackground.getName();
    local oldIsGhost = false;
    try { oldIsGhost = oldBackground.m.PaleGhost == true; } catch (e) { oldIsGhost = false; }
    local oldFamily = oldIsGhost ? "ghost" : (oldBackground.m.PaleRanged ? "ranged" : (oldBackground.m.PaleSkeleton ? "skeleton" : "zombie"));
    local next = this.TierBranches[_branch];
    local stash = ::World.Assets.getStash();
    local kit = null;
    if ("RangedSkill" in next)
    {
        kit = this.planTierEquipment(_bro, next);
        if (stash.getNumberOfEmptySlots() < kit.Store.len())
            return "仓库没有足够空位存放换下的装备，升阶尚未开始。";
    }
    local isHeadlessBranch = ("Headless" in next) && next.Headless;
    local displacedHelmet = isHeadlessBranch ? _bro.getItems().getItemAtSlot(::Const.ItemSlot.Head) : null;
    if (displacedHelmet != null && stash.getNumberOfEmptySlots() < (kit != null ? kit.Store.len() + 1 : 1))
        return "仓库没有足够空位存放换下的头盔，升阶尚未开始。";
    local background = ::new(this.SkillDir + "backgrounds/pale_" + _branch + "_background");
    if (!::MSU.isKindOf(background, "pale_tier_background"))
        return "升阶失败，材料已退回账簿。";
    local skills = _bro.getSkills();
    local props = _bro.getBaseProperties();
    local oldStats = props.getClone();
    local prevMidBranch = _bro.getFlags().has("PaleMiddleBranch") ? _bro.getFlags().get("PaleMiddleBranch") : null;
    local broFlags = _bro.getFlags();
    local prevHeadless = broFlags.has("PaleHeadless");
    local helmetMovedToStash = false;
    local prevHorsemanshipOwned = broFlags.has("PaleHorsemanshipOwned");
    local prevHorsemanshipRolled = broFlags.has("PaleHorsemanshipRolled");
    local hadHorsemanshipBefore = prevHorsemanshipOwned || broFlags.has("PaleHorsemanshipTaught") || broFlags.has("PaleHorsemanshipForced");
    if (!hadHorsemanshipBefore && "Mounts" in this)
    {
        try
        {
            if (_bro.m.PerkTree != null && _bro.m.PerkTree.hasPerkGroup(this.Mounts.PerkGroupID))
                hadHorsemanshipBefore = true;
        }
        catch (e) {}
        if (!hadHorsemanshipBefore)
        {
            foreach (k, pID in this.Mounts.Perk)
                if (skills.hasSkill(pID))
                    hadHorsemanshipBefore = true;
        }
    }
    local saved = { Level = _bro.m.Level, XP = _bro.m.XP, LevelUps = _bro.m.LevelUps,
        Attributes = _bro.m.Attributes, Tree = _bro.m.PerkTree, MidBranch = prevMidBranch,
        HorsemanshipOwned = prevHorsemanshipOwned, HorsemanshipRolled = prevHorsemanshipRolled };
    local level = this.tierNewLevel(_bro, oldBackground);
    // Retain the fraction of progress within the level, using the new level's XP curve.
    local oldMinimum = ::Const.LevelXP[oldLevel - 1];
    local oldInterval = ::Math.max(1, _bro.getXPForNextLevel() - oldMinimum);
    local progress = ::Math.maxf(0.0, ::Math.minf(1.0, (_bro.getXP() - oldMinimum).tofloat() / oldInterval));
    local minimum = ::Const.LevelXP[level - 1];
    local interval = ::Const.LevelXP[level] - minimum;
    local statNames = ["Hitpoints", "MeleeSkill", "MeleeDefense", "RangedDefense", "Initiative", "ActionPoints"];

    try
    {
        skills.removeByID(oldBackground.getID());
        skills.add(background);
        _bro.m.Background = background;
        local sp = this.TierStatSpread;
        local isGhostBranch = ("Ghost" in next) && next.Ghost;
        props.Hitpoints = this.rollBranchStat(next, "Hitpoints", 0, sp.Hitpoints, 10);
        props.MeleeSkill = this.rollBranchStat(next, "MeleeSkill", 1, sp.MeleeSkill, 1);
        props.MeleeDefense = this.rollBranchStat(next, "MeleeDefense", 2, sp.MeleeDefense, -10);
        props.RangedDefense = isGhostBranch ? 999 : this.rollBranchStat(next, "RangedDefense", 3, sp.RangedDefense, 0);
        props.Initiative = this.rollBranchStat(next, "Initiative", 4, sp.Initiative, 1);
        props.ActionPoints = next.Stats[5];
        _bro.m.ActionPoints = props.ActionPoints;
        _bro.getFlags().set("PaleAPv3", 1);
        props.Bravery = ("StatRanges" in next && "Bravery" in next.StatRanges)
            ? ::Math.rand(next.StatRanges.Bravery[0], next.StatRanges.Bravery[1])
            : this.rollStat("Bravery" in next ? next.Bravery : (next.Tier == 2 ? 90 : 100), sp.Bravery, 1);
        props.Stamina = this.rollTierStamina(next);
        if (isGhostBranch)
        {
            props.RangedSkill = 0;
            _bro.m.ActionPointCosts = ::Const.SameMovementAPCost;
            _bro.m.MaxTraversibleLevels = 3;
            _bro.getFlags().set("PaleGhost", true);
        }
        else
        {
            local rangedBase = "RangedSkill" in next ? next.RangedSkill : (next.Skeleton ? 31 : 29);
            props.RangedSkill = this.rollStat(rangedBase, sp.RangedSkill, 1);
        }

        _bro.m.Level = level;
        _bro.m.XP = minimum + ::Math.min(interval - 1, ::Math.floor(interval * progress));
        _bro.m.LevelUps = level - 1;
        _bro.m.Attributes = [];
        _bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints - 1);
        if (next.Tier == 2)
            _bro.getFlags().set("PaleMiddleBranch", _branch);
        this.rebuildUndeadDescription(background);
        local promoGotHorsemanship = hadHorsemanshipBefore;
        local isGuaranteedKnight = this.isCavalryBranch(_branch);
        if ("Mounts" in this)
        {
            if (isGuaranteedKnight)
                promoGotHorsemanship = true;
            else if (!promoGotHorsemanship && this.Mounts.NaturalPerkRolls)
            {
                local rollsEnabled = !("Content" in this.Mounts) || !("arePerkRollsEnabled" in this.Mounts.Content) || this.Mounts.Content.arePerkRollsEnabled();
                if (rollsEnabled)
                {
                    local fullChance = ("Content" in this.Mounts && "getBranchPerkChance" in this.Mounts.Content)
                        ? this.Mounts.Content.getBranchPerkChance(_branch, next)
                        : 15.0;
                    // Single 10,000-basis-point half-rate reroll on promotion (e.g. 15% -> 750/10000, 25% -> 1250/10000).
                    local halfBps = ::Math.floor(fullChance * 50.0 + 0.5).tointeger();
                    if (halfBps >= 10000 || (halfBps > 0 && ::Math.rand(1, 10000) <= halfBps))
                        promoGotHorsemanship = true;
                }
            }
            if (promoGotHorsemanship)
                broFlags.set("PaleHorsemanshipOwned", true);
            broFlags.set("PaleHorsemanshipRolled", true);
            // Suppress native SpecialPerkGroup.roll during tree.build() so promotion never double-rolls.
            broFlags.set("PaleHorsemanshipSuppressRoll", true);
        }
        local tree = background.createPerkTreeBlueprint();
        tree.setActor(_bro);
        _bro.m.PerkTree = tree;
        tree.build();
        if ("Mounts" in this)
        {
            broFlags.remove("PaleHorsemanshipSuppressRoll");
            if (promoGotHorsemanship && !tree.hasPerkGroup(this.Mounts.PerkGroupID))
            {
                try { tree.addPerkGroup(this.Mounts.PerkGroupID); } catch (e) {}
            }
        }
        if (kit != null)
            this.equipTierKit(_bro.getItems(), stash, kit);
        if (isHeadlessBranch)
        {
            if (displacedHelmet != null)
            {
                _bro.getItems().unequip(displacedHelmet);
                if (stash.add(displacedHelmet) == null)
                {
                    _bro.getItems().equip(displacedHelmet);
                    throw "no space for displaced helmet";
                }
                helmetMovedToStash = true;
            }
            broFlags.set("PaleHeadless", true);
        }
    }
    catch (e)
    {
        if (helmetMovedToStash && displacedHelmet != null)
        {
            stash.remove(displacedHelmet);
            try { _bro.getItems().equip(displacedHelmet); } catch (e2) {}
        }
        if (prevHeadless)
            broFlags.set("PaleHeadless", true);
        else
            broFlags.remove("PaleHeadless");
        skills.removeByID(background.getID());
        _bro.m.Background = oldBackground;
        if (!skills.hasSkill(oldBackground.getID()))
            skills.add(oldBackground);
        foreach (key in statNames)
            props[key] = oldStats[key];
        foreach (key in ["Bravery", "Stamina", "RangedSkill"])
            props[key] = oldStats[key];
        _bro.m.Level = saved.Level;
        _bro.m.XP = saved.XP;
        _bro.m.LevelUps = saved.LevelUps;
        _bro.m.Attributes = saved.Attributes;
        _bro.m.PerkTree = saved.Tree;
        if (saved.MidBranch == null)
            _bro.getFlags().remove("PaleMiddleBranch");
        else
            _bro.getFlags().set("PaleMiddleBranch", saved.MidBranch);
        broFlags.remove("PaleHorsemanshipSuppressRoll");
        if (saved.HorsemanshipOwned)
            broFlags.set("PaleHorsemanshipOwned", true);
        else
            broFlags.remove("PaleHorsemanshipOwned");
        if (saved.HorsemanshipRolled)
            broFlags.set("PaleHorsemanshipRolled", true);
        else
            broFlags.remove("PaleHorsemanshipRolled");
        skills.update();
        ::logError("Pale Sovereign: could not prepare promotion to " + _branch + ": " + e);
        return "升阶失败，材料已退回账簿。";
    }

    local retainedKeys = "retainedUndeadPerkKeys" in this ? this.retainedUndeadPerkKeys(_bro) : [];
    local perks = skills.getSkillsByFunction(@(skill) skill.isType(::Const.SkillType.Perk) && ::MSU.isNull(skill.getItem()));
    foreach (perk in perks)
    {
        if ("isRetainedUndeadPerk" in this && this.isRetainedUndeadPerk(perk))
        {
            try { perk.m.IsRefundable = false; } catch (e) {}
            local key = "PaleKey" in perk.m ? perk.m.PaleKey : perk.getID().slice(13);
            if ("UndeadPerks" in this && key in this.UndeadPerks && retainedKeys.find(key) == null)
                retainedKeys.push(key);
            continue;
        }
        if (!::MSU.isIn("PaleTierSkill", perk.m, true) || !perk.m.PaleTierSkill)
            perk.removeSelf();
    }
    if ("saveRetainedUndeadPerkKeys" in this)
        this.saveRetainedUndeadPerkKeys(_bro, retainedKeys);
    local retainedNote = "";
    if (retainedKeys.len() > 0 && "UndeadPerks" in this)
    {
        local names = "";
        foreach (i, key in retainedKeys)
            if (key in this.UndeadPerks)
                names += (names == "" ? "" : "、") + "【" + this.UndeadPerks[key].Name + "】";
        if (names != "")
            retainedNote = "，并保留常驻亡灵专属特技：" + names;
    }
    local count;
    do
    {
        count = skills.m.Skills.len();
        skills.collectGarbage(false);
    }
    while (skills.m.Skills.len() < count);
    _bro.m.LevelUpsSpent = 0;
    _bro.m.PerkPoints = ::Math.min(level, ::Const.XP.MaxLevelWithPerkpoints) - 1;
    _bro.m.PerkPointsSpent = 0;
    _bro.resetPerkTier();

    local flags = _bro.getFlags();
    this.resetTierArmor(_bro);
    // 1.7.7 升阶清空魂玉统领与镀金护甲，可再次施加；宝石眼窝已改为永久特质，随特质保留且终生限一次
    foreach (key in ["PaleJade", "PaleLeader", "PaleGilded"])
        flags.remove(key);
    skills.removeByID("effects.pale_jade_leader");
    this.restoreTierSkills(_bro);
    if ("ensureCaptiveChampion" in this)
        this.ensureCaptiveChampion(_bro);
    local mountGiftNote = "";
    if (helmetMovedToStash && displacedHelmet != null)
        mountGiftNote += "；原佩戴头盔已自动卸下并存入仓库";
    local giftMountID = ("MountGift" in next) ? next.MountGift : null;
    if ("Mounts" in this && !this.FreeTier && this.oath() == this.Oath.Champion
        && giftMountID != null && giftMountID in this.Mounts.Mounts)
    {
        local M = this.Mounts;
        local mDef = M.Mounts[giftMountID];
        local giftRec = M.newRecord(giftMountID, { FactoryGiven = true, Source = "promotion_gift" });
        if (M.getBoundRecord(_bro) == null)
        {
            if (M.bind(_bro, giftRec))
                mountGiftNote += "；自动获赠并绑定 " + mDef.Tier + " 阶【" + mDef.Name + "】（不带马甲）";
            else
            {
                M.storeRecord(giftRec);
                mountGiftNote += "；自动获赠 " + mDef.Tier + " 阶【" + mDef.Name + "】（不带马甲，已存入坐骑仓库）";
            }
        }
        else
        {
            M.storeRecord(giftRec);
            mountGiftNote += "；已有绑定坐骑，原坐骑保留，获赠的 " + mDef.Tier + " 阶【" + mDef.Name + "】（不带马甲）已存入坐骑仓库";
        }
    }
    if ("Mounts" in this)
        this.Mounts.syncRider(_bro);
    local deferLook = !this.SuppressPromoAnim && !this.FreeTier;
    if (!deferLook)
        this.applyUndeadLook(_bro);
    skills.update();
    _bro.setHitpointsPct(::Math.maxf(oldHealth, 1.0 / _bro.getHitpointsMax()));

    if (!this.FreeTier)
    {
        local cost = this.tierCostFor(_branch, oldIsGhost);
        for (local j = 0; j < cost.Jade; ++j)
            this.removeMaterial("jade");
        for (local gt = 0; gt < cost.GeistTear; ++gt)
            this.removeStashItem("misc.rf_geist_tear");
        if (cost.Reserve > 0)
            this.changeReserve(-cost.Reserve);
        if (cost.Money > 0)
            ::World.Assets.addMoney(-cost.Money);
    }
    this.followerAwardXP("wight_captain", 2);
    ::World.State.updateTopbarAssets();
    if (deferLook)
    {
        this.PromoAnimSeq += 1;
        local animToken = this.PromoAnimSeq;
        this.PendingPromoLook = {
            Token = animToken,
            Bro = ::WeakTableRef(_bro),
            OldHealth = oldHealth
        };
        local started = this.triggerPromotionAnimation(oldImgPath, "", _bro.getName(), oldBgName, next.Name, oldFamily, _branch, next.Tier, oldLevel, level, animToken);
        if (!started)
        {
            this.commitPendingPromoLook(animToken);
        }
        else
        {
            ::Time.scheduleEvent(::TimeUnit.Real, 650, function( _t )
            {
                ::PaleSovereign.commitPendingPromoLook(animToken);
            }, null);
        }
    }
    else
    {
        local newImgPath = "";
        try { newImgPath = _bro.getImagePath(); } catch (e) { newImgPath = ""; }
        this.triggerPromotionAnimation(oldImgPath, newImgPath, _bro.getName(), oldBgName, next.Name, oldFamily, _branch, next.Tier, oldLevel, level, 0);
    }
    return "法阵里的碧火熄灭时，旧骨已重锻为新的形骸。" + _bro.getName() + " 拄着兵刃缓缓起身，眼窝里的魂火比从前更冷、也更沉。\n\n（"
        + _bro.getName() + " 已升阶为【" + next.Name + "】。等级 " + oldLevel + " → " + level
        + "，可重新分配 " + _bro.getLevelUps() + " 次属性增长与 " + _bro.getPerkPoints() + " 点特技" + retainedNote + mountGiftNote + "）";
};
