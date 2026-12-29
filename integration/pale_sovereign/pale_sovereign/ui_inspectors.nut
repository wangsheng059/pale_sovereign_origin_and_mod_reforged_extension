// Unified read-only backend data builders for Pale Sovereign camp UI panels:
//   1. Permanent Undead Promotion Atlas (24 branches across 4 families + retained perk groups)
//   2. Company Global Status Dashboard (rites, soul furnace queues, timers, enchants, refine, leaders, followers)
//   3. Soulbound 5-Class Archive & Limit-Break Inspector (Scourge route)
//   4. Stronghold Garrison, Conquest Cities & Pale Crusader Military Intel + 9 Boss Legendaries checklist
// Strictly read-only: performs zero flag, item, or roster mutations.
local S = ::PaleSovereign;

// ---------------------------------------------------------------------------
// Shared Read-Only Helpers
// ---------------------------------------------------------------------------

S.uiFmtRange <- function( _pair )
{
    if (_pair == null || _pair.len() < 2)
        return "—";
    if (_pair[0] == _pair[1])
        return "" + _pair[0];
    return _pair[0] + "–" + _pair[1];
};

S.uiResolvePerkMeta <- function( _perkID )
{
    local out = {
        id = _perkID,
        name = _perkID,
        icon = "",
        desc = "",
        isSignature = false
    };
    if (typeof _perkID != "string" || _perkID == "")
        return out;

    // 1. Check Pale Soulbound exclusive perks first
    if (_perkID.find("perk.pale_sb_") == 0 && ("SoulPerks" in this))
    {
        local key = _perkID.slice(13);
        if (key in this.SoulPerks)
        {
            local sp = this.SoulPerks[key];
            out.name = sp.Name;
            out.icon = sp.Icon + ".png";
            out.desc = ("stripBBCodeSimple" in this) ? this.stripBBCodeSimple(sp.Description) : sp.Description;
            out.isSignature = true;
            return out;
        }
    }

    // 2. Check Pale Permanent Undead exclusive perks
    if (_perkID.find("perk.pale_ud_") == 0 && ("UndeadPerks" in this))
    {
        local ukey = _perkID.slice(13);
        if (ukey in this.UndeadPerks)
        {
            local up = this.UndeadPerks[ukey];
            out.name = up.Name;
            out.icon = up.Icon + ".png";
            out.desc = ("stripBBCodeSimple" in this) ? this.stripBBCodeSimple(up.Description) : up.Description;
            out.isSignature = true;
            return out;
        }
    }

    // 3. Query DynamicPerks / Const.Perks registry
    local def = null;
    try
    {
        if (("DynamicPerks" in ::getroottable()) && ::DynamicPerks != null && ("Perks" in ::DynamicPerks))
            def = ::DynamicPerks.Perks.findById(_perkID);
    }
    catch (e) { def = null; }
    if (def == null)
    {
        try
        {
            if (("Const" in ::getroottable()) && ("Perks" in ::Const) && ("findById" in ::Const.Perks))
                def = ::Const.Perks.findById(_perkID);
        }
        catch (e2) { def = null; }
    }
    if (def == null)
    {
        try
        {
            if (("Const" in ::getroottable()) && ("Perks" in ::Const) && ("LookupMap" in ::Const.Perks) && (_perkID in ::Const.Perks.LookupMap))
                def = ::Const.Perks.LookupMap[_perkID];
        }
        catch (e3) { def = null; }
    }

    if (def != null)
    {
        try { if ("Name" in def && typeof def.Name == "string" && def.Name != "") out.name = def.Name; } catch (e) {}
        try { if ("Icon" in def && typeof def.Icon == "string") out.icon = def.Icon; } catch (e) {}
        try
        {
            if ("Tooltip" in def && typeof def.Tooltip == "string")
                out.desc = ("stripBBCodeSimple" in this) ? this.stripBBCodeSimple(def.Tooltip) : def.Tooltip;
        }
        catch (e) {}
    }

    return out;
};

S.uiFormatHoursLeft <- function( _hours )
{
    if (_hours <= 0)
        return "已完成 / 可领取";
    local d = ::Math.floor(_hours / 24.0).tointeger();
    local h = ::Math.round(_hours - d * 24).tointeger();
    if (h >= 24)
    {
        ++d;
        h -= 24;
    }
    if (d > 0 && h > 0)
        return d + " 天 " + h + " 小时";
    if (d > 0)
        return d + " 天";
    return ::Math.max(1, h) + " 小时";
};

S.uiReadForgeSlotsReadOnly <- function( _town, _nowHours )
{
    local list = [];
    if (_town == null || ::MSU.isNull(_town))
        return list;
    local flags = null;
    try { flags = _town.getFlags(); } catch (e) { flags = null; }
    if (flags == null)
        return list;

    local maxSlots = ("MaxForgeSlots" in this) ? this.MaxForgeSlots : 4;
    local jobs = ("CastleJobs" in this) ? this.CastleJobs : [];
    local defaultHours = ("ForgeHours" in this) ? this.ForgeHours : 120;

    local function resolveTargetLabel( _recipeKey, _targetName, _extra )
    {
        if (typeof _targetName == "string" && _targetName != "")
            return _targetName;
        if (_recipeKey == "enchant" && typeof _extra == "string" && ("Enchants" in S))
        {
            foreach (en in S.Enchants)
                if (en.Key == _extra)
                    return "术法·" + en.Name;
        }
        if ((_recipeKey == "desecrate" || _recipeKey == "named") && typeof _extra == "string" && _extra != "" && _extra != "gold")
        {
            try
            {
                if ("findStashItemByInstance" in S)
                {
                    local it = S.findStashItemByInstance(_extra);
                    if (it != null)
                        return it.getName();
                }
            }
            catch (e) {}
            return "仓库圣器/名器 #" + _extra;
        }
        if (_recipeKey == "named" && _extra == "gold")
            return "承誓武器重铸";
        return "待定目标";
    }

    local slot0Active = false;
    for (local s = 0; s < maxSlots; ++s)
    {
        local jobIdx = flags.getAsInt(this.forgeSlotFlag(s, "Job")) - 1;
        if (jobIdx < 0 || jobIdx >= jobs.len())
            continue;
        if (s == 0)
            slot0Active = true;
        local recipe = jobs[jobIdx];
        local endHour = flags.getAsInt(this.forgeSlotFlag(s, "End"));
        local tName = flags.get(this.forgeSlotFlag(s, "TargetName"));
        local extra = flags.get(this.forgeSlotFlag(s, "Extra"));
        if (typeof tName != "string") tName = "";
        if (typeof extra != "string") extra = "";
        local rawHours = ("Hours" in recipe && recipe.Hours > 0) ? recipe.Hours : defaultHours;
        local totalH = ("forgeHours" in this) ? this.forgeHours(rawHours) : rawHours;
        local leftH = ::Math.max(0, endHour - _nowHours);
        local pct = totalH > 0 ? ::Math.max(0, ::Math.min(100, ::Math.round((totalH - leftH) * 100.0 / totalH))) : 100;
        list.push({
            slot = s + 1,
            recipeKey = recipe.Key,
            recipeName = recipe.Name,
            targetLabel = resolveTargetLabel(recipe.Key, tName, extra),
            extra = extra,
            endHour = endHour,
            hoursLeft = leftH,
            hoursText = this.uiFormatHoursLeft(leftH),
            totalHours = totalH,
            pct = pct,
            ready = (leftH <= 0)
        });
    }

    // Legacy single-slot fallback peek (strictly read-only, never calls migrateLegacyCastleForge)
    if (!slot0Active)
    {
        local legacyJob = flags.getAsInt("PaleForge") - 1;
        if (legacyJob >= 0 && legacyJob < jobs.len())
        {
            local recipe = jobs[legacyJob];
            local endHour = flags.getAsInt("PaleForgeEnd");
            local extra = flags.get("PaleForgeExtra");
            if (typeof extra != "string") extra = "";
            local rawHours = ("Hours" in recipe && recipe.Hours > 0) ? recipe.Hours : defaultHours;
        local totalH = ("forgeHours" in this) ? this.forgeHours(rawHours) : rawHours;
            local leftH = ::Math.max(0, endHour - _nowHours);
            local pct = totalH > 0 ? ::Math.max(0, ::Math.min(100, ::Math.round((totalH - leftH) * 100.0 / totalH))) : 100;
            list.push({
                slot = 1,
                recipeKey = recipe.Key,
                recipeName = recipe.Name,
                targetLabel = resolveTargetLabel(recipe.Key, "", extra),
                extra = extra,
                endHour = endHour,
                hoursLeft = leftH,
                hoursText = this.uiFormatHoursLeft(leftH),
                totalHours = totalH,
                pct = pct,
                ready = (leftH <= 0)
            });
        }
    }

    return list;
};

S.uiCountPartyChampions <- function( _party )
{
    local troopsCount = 0;
    local champsCount = 0;
    if (_party == null || ::MSU.isNull(_party))
        return { troops = 0, champions = 0 };
    try
    {
        local troops = _party.getTroops();
        if (troops != null)
        {
            troopsCount = troops.len();
            foreach (tr in troops)
            {
                if (tr == null)
                    continue;
                local isChamp = false;
                try { if (("Variant" in tr) && tr.Variant > 0) isChamp = true; } catch (e1) {}
                try { if (!isChamp && ("PaleChampion" in tr) && tr.PaleChampion == true) isChamp = true; } catch (e2) {}
                if (isChamp)
                    ++champsCount;
            }
        }
    }
    catch (e) {}
    return { troops = troopsCount, champions = champsCount };
};

// ---------------------------------------------------------------------------
// Panel 2: Permanent Undead Promotion Atlas (24 Branches across 4 Families)
// ---------------------------------------------------------------------------

S.uiAllowedWeaponsLabel <- function( _mask )
{
    if (_mask == null || _mask == 0)
        return "";
    local w = ::Const.Items.WeaponType;
    local parts = [];
    if ((_mask & w.Bow) != 0) parts.push("弓");
    if ((_mask & w.Crossbow) != 0) parts.push("弩");
    if ((_mask & w.Firearm) != 0) parts.push("火炮");
    if ((_mask & w.Throwing) != 0) parts.push("投掷");
    local out = "";
    foreach (i, p in parts)
        out += (i == 0 ? "" : " / ") + p;
    return out;
};

S.buildTierAtlasData <- function()
{
    local costLevel = ("TierCost" in this) ? this.TierCost.Level : 7;
    local levelsSpent = ("tierLevelsSpent" in this) ? this.tierLevelsSpent() : 6;
    local costJade = ("TierCost" in this) ? this.TierCost.Jade : 1;
    local costReserve = ("tierReserveCost" in this) ? this.tierReserveCost() : 12;
    local costMoney = ("TierCost" in this) ? this.TierCost.Money : 500;
    local embalmerRank = this.followerRank("embalmer");
    local embalmerLevel = this.followerLevel("embalmer");

    // Live roster count by T1 family and T2/T3 branch (non-Soulbound permanent undead)
    local t1Counts = { skeleton = 0, archer = 0, zombie = 0, ghost = 0 };
    local branchCounts = {};
    local familyTotals = { skeleton = 0, archer = 0, zombie = 0, ghost = 0 };
    local familyReady = { skeleton = 0, archer = 0, zombie = 0, ghost = 0 };

    try
    {
        foreach (bro in this.undead())
        {
            if (bro == null || ::MSU.isNull(bro) || this.isSoulbound(bro))
                continue;
            local bg = null;
            try { bg = this.getUndeadBackground(bro); } catch (e) { bg = null; }
            local fam = "zombie";
            if (this.isGhost(bro)) fam = "ghost";
            else if (this.isRangedSkeleton(bro)) fam = "archer";
            else if (this.isSkeletonFamily(bro)) fam = "skeleton";

            familyTotals[fam] += 1;
            local tier = 1;
            local brKey = "";
            if (bg != null)
            {
                try { tier = bg.m.PaleTier; } catch (e1) { tier = 1; }
                try { if (typeof bg.m.PaleBranch == "string") brKey = bg.m.PaleBranch; } catch (e2) { brKey = ""; }
            }
            if (tier < 3 && bro.getLevel() >= costLevel)
                familyReady[fam] += 1;
            if (tier <= 1 || brKey == "")
                t1Counts[fam] += 1;
            else
            {
                if (!(brKey in branchCounts))
                    branchCounts[brKey] <- 0;
                branchCounts[brKey] += 1;
            }
        }
    }
    catch (e) {}

    local sp = this.TierStatSpread;

    local function buildBranchObj( _key, _isRanged, _isGhost )
    {
        local b = S.TierBranches[_key];
        local hpR = S.branchStatRange(b, "Hitpoints", 0, sp.Hitpoints, 10);
        local staR = S.tierStaminaRangeFor(b);
        local msR = S.branchStatRange(b, "MeleeSkill", 1, sp.MeleeSkill, 1);
        local mdR = S.branchStatRange(b, "MeleeDefense", 2, sp.MeleeDefense, -10);
        local rdStr = _isGhost ? "999" : S.uiFmtRange(S.branchStatRange(b, "RangedDefense", 3, sp.RangedDefense, 0));
        local initR = S.branchStatRange(b, "Initiative", 4, sp.Initiative, 1);
        local rsStr = _isGhost ? "—"
            : S.uiFmtRange(S.statRange(("RangedSkill" in b) ? b.RangedSkill : (b.Skeleton ? 31 : 29), sp.RangedSkill, 1));
        local brvBase = ("Bravery" in b) ? b.Bravery : (b.Tier == 2 ? 90 : 100);
        local brvStr = S.uiFmtRange(S.statRange(brvBase, sp.Bravery, 1));
        local ap = b.Stats[5];

        local skillsOut = [];
        foreach (sk in b.Skills)
        {
            if (sk in S.TierTalents)
            {
                local td = S.TierTalents[sk];
                skillsOut.push({
                    key = sk,
                    name = td.Name,
                    desc = ("stripBBCodeSimple" in S) ? S.stripBBCodeSimple(td.Description) : td.Description,
                    flavor = ("Flavor" in td) ? td.Flavor : "",
                    isActive = (td.Script.find("actives/") == 0)
                });
            }
        }

        local nextNames = [];
        if (_isRanged && b.Tier == 2 && ("RangedTierChoices" in S) && (_key in S.RangedTierChoices))
        {
            foreach (nk in S.RangedTierChoices[_key])
                if (nk in S.TierBranches)
                    nextNames.push(S.TierBranches[nk].Name);
        }

        local allowW = "";
        if (_isRanged && ("AllowedWeapons" in b))
            allowW = S.uiAllowedWeaponsLabel(b.AllowedWeapons);

        local isCav = S.isCavalryBranch(_key);
        local costText = "";
        local giftMountName = "";
        if (isCav)
        {
            local c = S.tierCostFor(_key, _isGhost);
            local cp = [];
            if (c.Jade > 0) cp.push(c.Jade + " 魂玉");
            if (c.GeistTear > 0) cp.push(c.GeistTear + " 幽灵之泪");
            if (c.Reserve > 0) cp.push(c.Reserve + " 尸骸");
            if (c.Money > 0) cp.push(c.Money + " 克朗");
            costText = cp.reduce(@(a, bb) a + " + " + bb);
            if ("MountGift" in b && "Mounts" in S && b.MountGift in S.Mounts.Mounts)
                giftMountName = S.Mounts.Mounts[b.MountGift].Name;
        }

        return {
            key = _key,
            name = b.Name,
            tier = b.Tier,
            icon = "ui/backgrounds/pale_" + _key + ".png",
            desc = b.Description,
            scale = b.Scale,
            count = (_key in branchCounts) ? branchCounts[_key] : 0,
            cavalry = isCav,
            costText = costText,
            giftMountName = giftMountName,
            stats = {
                hp = S.uiFmtRange(hpR),
                sta = S.uiFmtRange(staR),
                matk = S.uiFmtRange(msR),
                ratk = rsStr,
                mdef = S.uiFmtRange(mdR),
                rdef = rdStr,
                init = S.uiFmtRange(initR),
                brv = brvStr,
                ap = ap
            },
            skills = skillsOut,
            allowedWeapons = allowW,
            nextBranches = nextNames
        };
    }

    local function buildPerkGroupObj( _pgKey )
    {
        if (!("UndeadPerkGroups" in S) || !(_pgKey in S.UndeadPerkGroups))
            return null;
        local pg = S.UndeadPerkGroups[_pgKey];
        local tiers = [];
        foreach (idx, row in pg.Tree)
        {
            foreach (pid in row)
            {
                local meta = S.uiResolvePerkMeta(pid);
                tiers.push({
                    tier = idx + 1,
                    id = pid,
                    name = meta.name,
                    icon = meta.icon,
                    desc = meta.desc
                });
            }
        }
        return {
            key = _pgKey,
            name = pg.Name,
            desc = pg.Description,
            icon = pg.Icon,
            tiers = tiers
        };
    }

    local familySpecs = [
        {
            key = "skeleton",
            name = "常驻骷髅 · 近战",
            t1Name = "常驻骷髅（T1 起点）",
            t1Icon = "ui/backgrounds/pale_skeleton.png",
            costText = "常规：" + costJade + " 魂玉 + " + costReserve + " 尸骸 + " + costMoney + " 克朗 ｜ 死亡骑士：2 古代魂玉 + 20 防腐尸骸 + 1200 克朗 ｜ 墓地骑士：2 古代魂玉 + 22 防腐尸骸 + 1500 克朗",
            ruleText = "T1 达 7 级可任选 3 个 T2 分支；T2 达 7 级可任选 4 个 T3 分支（含死亡骑士、墓地骑士两个骑兵分支，必得骑术并赠裸骑）。T3 保留原 T2 专属技能并免费获【恐惧之容】；【枯骨本能】已学特技升阶永久保留。",
            t1Stats = { hp = "38–52", sta = "75–90", matk = "46–56", ratk = "30–40", mdef = "0–5", rdef = "0–8", init = "95–110", brv = "75–85", ap = 9 },
            t2Keys = this.TierChoices[1][0],
            t3Keys = this.TierChoices[1][1],
            isRanged = false,
            isGhost = false,
            pgKey = "skeleton"
        },
        {
            key = "archer",
            name = "骷髅弓手 · 远程",
            t1Name = "常驻骷髅弓手（T1 起点）",
            t1Icon = "ui/backgrounds/pale_skeleton_archer.png",
            costText = costJade + " 枚古代魂玉 + " + costReserve + " 点防腐尸骸 + " + costMoney + " 克朗",
            ruleText = "T2 → T3 遵循定向升阶路径（见各中阶卡片标注），T3 保留原 T2 远程天赋并免费获【恐惧之容】；【枯骨本能】已学特技升阶永久保留。",
            t1Stats = { hp = "31–45", sta = "75–90", matk = "40–54", ratk = "45–60", mdef = "-2–7", rdef = "0–8", init = "98–113", brv = "75–85", ap = 9 },
            t2Keys = this.RangedTierChoices.archer,
            t3Keys = ["death_omen", "nether_bombardier", "arrow_rain_weaver"],
            isRanged = true,
            isGhost = false,
            pgKey = "skeleton"
        },
        {
            key = "zombie",
            name = "缝合行尸",
            t1Name = "缝合行尸（T1 起点）",
            t1Icon = "ui/backgrounds/pale_zombie.png",
            costText = "常规：" + costJade + " 魂玉 + " + costReserve + " 尸骸 + " + costMoney + " 克朗 ｜ 无头骑士：2 古代魂玉 + 20 防腐尸骸 + 1200 克朗",
            ruleText = "行动点随阶位逐级跃升（T1 7 AP → T2 8 AP → T3 9 AP）；T2 达 7 级可任选 4 个 T3 分支（含无头骑士骑兵分支，必得骑术并赠腐尸战马）。T3 保留原 T2 专属技能并免费获【恐惧之容】；【腐尸本能】已学特技升阶永久保留。",
            t1Stats = { hp = "75–95", sta = "90–105", matk = "43–54", ratk = "30–40", mdef = "-3–5", rdef = "-3–5", init = "70–90", brv = "75–85", ap = 7 },
            t2Keys = this.TierChoices[0][0],
            t3Keys = this.TierChoices[0][1],
            isRanged = false,
            isGhost = false,
            pgKey = "zombie"
        },
        {
            key = "ghost",
            name = "无根幽魂",
            t1Name = "无根幽魂（T1 起点）",
            t1Icon = "ui/backgrounds/pale_ghost.png",
            costText = "常规：" + costJade + " 魂玉 + 1 幽灵之泪 + " + costMoney + " 克朗 ｜ 缚灵骑士：2 古代魂玉 + 1 幽灵之泪 + 8 防腐尸骸 + 1200 克朗",
            ruleText = "远程防御恒定 999，无法穿戴头盔、身甲与副手，自带物理护盾与 50% 先天物理抗性"+(::Elemental.enabled()?"，幽魂全系上限 60%":"")+"。T3 含缚灵骑士骑兵分支（必得骑术并赠骸骨战马）。T3 保留原 T2 专属技能并免费获【恐惧之容】；【幽冥本能】已学特技升阶永久保留。",
            t1Stats = { hp = "35–45", sta = "90–100", matk = "45–57", ratk = "—", mdef = "2–12", rdef = "999", init = "85–95", brv = "75–85", ap = 9 },
            t2Keys = this.GhostTierChoices[0],
            t3Keys = this.GhostTierChoices[1],
            isRanged = false,
            isGhost = true,
            pgKey = "ghost"
        }
    ];

    local familiesOut = [];
    foreach (fs in familySpecs)
    {
        local t2List = [];
        foreach (k in fs.t2Keys)
            t2List.push(buildBranchObj(k, fs.isRanged, fs.isGhost));
        local t3List = [];
        foreach (k in fs.t3Keys)
            t3List.push(buildBranchObj(k, fs.isRanged, fs.isGhost));

        familiesOut.push({
            key = fs.key,
            name = fs.name,
            t1Name = fs.t1Name,
            t1Icon = fs.t1Icon,
            t1Count = t1Counts[fs.key],
            totalCount = familyTotals[fs.key],
            readyCount = familyReady[fs.key],
            costText = fs.costText,
            ruleText = fs.ruleText,
            t1Stats = fs.t1Stats,
            t2 = t2List,
            t3 = t3List,
            perkGroup = buildPerkGroupObj(fs.pgKey)
        });
    }

    return {
        oath = this.oath(),
        isChampion = (this.oath() == this.Oath.Champion),
        costLevel = costLevel,
        levelsSpent = levelsSpent,
        startLevelAfter = ::Math.max(1, costLevel - levelsSpent),
        embalmerRank = embalmerRank,
        embalmerLevel = embalmerLevel,
        stock = {
            jade = this.countItems("misc.pale_jade"),
            reserve = this.get("Reserve"),
            reserveCap = this.reserveLimit(),
            money = ::World.Assets.getMoney(),
            geistTear = this.countItems("misc.rf_geist_tear")
        },
        families = familiesOut
    };
};

// ---------------------------------------------------------------------------
// Panel 3: Company Global Status Dashboard (Both Routes)
// ---------------------------------------------------------------------------

S.buildDashboardData <- function()
{
    local oathVal = this.oath();
    local oathLabel = oathVal == this.Oath.Champion ? "亡灵勇士路线"
        : (oathVal == this.Oath.Scourge ? "亡灵天灾路线" : "尚未立誓");
    local today = 0;
    local curHour = 0;
    try { today = ::World.getTime().Days; curHour = ::World.getTime().Hours; } catch (e) {}
    local nowDays = today + curHour / 24.0;
    local nowHours = this.worldHours();

    local undeadAll = this.undead();
    local soulboundList = undeadAll.filter(@(_, b) S.isSoulbound(b));
    local permUndead = undeadAll.filter(@(_, b) !S.isSoulbound(b));
    local humanList = this.humans();

    local rosterSize = 0;
    local rosterMax = 24;
    local combatMax = 12;
    try { rosterSize = ::World.getPlayerRoster().getSize(); } catch (e) {}
    try { rosterMax = ::World.Assets.getBrothersMax(); } catch (e) {}
    try { combatMax = ::World.Assets.getBrothersMaxInCombat(); } catch (e) {}

    // 1. Ascension & 3 Major Legends
    local majorLegends = [
        { key = "Hunt", name = "冰原狩猎场 · 伊吉罗克", done = (this.get("Legend.Hunt") != 0) },
        { key = "Goblin", name = "地精王城", done = (this.get("Legend.Goblin") != 0) },
        { key = "Monolith", name = "黑色巨石", done = (this.get("Legend.Monolith") != 0) }
    ];
    local majorDone = 0;
    foreach (lg in majorLegends)
        if (lg.done) ++majorDone;
    local minorDone = 0;
    if ("MinorLegendSites" in this)
    {
        local seenMinor = {};
        foreach (_, mk in this.MinorLegendSites)
        {
            if (mk in seenMinor) continue;
            seenMinor[mk] <- true;
            if (this.get("LegendMinor." + mk) != 0)
                ++minorDone;
        }
    }

    // 2. Active Embalming Rites (6 Rites summary + per-unit charges)
    local riteSummary = [];
    local riteUnits = [];
    local coveredUnitCount = 0;
    if ("Rites" in this)
    {
        foreach (rite in this.Rites)
        {
            local cnt = 0;
            local minLeft = 99;
            local maxLeft = 0;
            foreach (bro in undeadAll)
            {
                local left = this.riteCharges(bro, rite.Key);
                if (left > 0)
                {
                    ++cnt;
                    if (left < minLeft) minLeft = left;
                    if (left > maxLeft) maxLeft = left;
                }
            }
            riteSummary.push({
                key = rite.Key,
                name = rite.Name,
                icon = rite.Icon,
                effect = rite.Effect,
                maxBattles = rite.Battles,
                costSingle = rite.Single + " 尸骸 + " + this.riteSaltCost(rite, false) + " 矿盐",
                costAll = rite.All + " 尸骸 + " + this.riteSaltCost(rite, true) + " 矿盐",
                activeUnits = cnt,
                minLeft = cnt > 0 ? minLeft : 0,
                maxLeft = maxLeft
            });
        }
        foreach (bro in undeadAll)
        {
            local activeList = [];
            foreach (rite in this.Rites)
            {
                local left = this.riteCharges(bro, rite.Key);
                if (left > 0)
                {
                    activeList.push({
                        key = rite.Key,
                        name = rite.Name,
                        icon = rite.Icon,
                        left = left,
                        max = rite.Battles
                    });
                }
            }
            if (activeList.len() > 0)
            {
                ++coveredUnitCount;
                local bgName = "";
                try { bgName = bro.getBackground().m.Name; } catch (e) {}
                riteUnits.push({
                    name = bro.getName(),
                    bgName = bgName,
                    level = bro.getLevel(),
                    isSoulbound = this.isSoulbound(bro),
                    rites = activeList
                });
            }
        }
    }

    // 3. Castles: Soul Furnace Slots + Periodic Timers
    local castlesOut = [];
    local totalActiveForgeSlots = 0;
    local totalForgeCap = 0;
    if (("Stronghold" in ::getroottable()) && ("castles" in this))
    {
        try
        {
            foreach (town in this.castles())
            {
                if (town == null || ::MSU.isNull(town))
                    continue;
                local flags = town.getFlags();
                local tier = ("effectiveCastleTier" in this) ? this.effectiveCastleTier(town) : 1;
                local upgrading = false;
                try { upgrading = town.isUpgrading(); } catch (e) {}
                local hasFurnace = this.castleHas(town, "pale_soul_furnace");
                local hasSalt = this.castleHas(town, "pale_salt_cellar");
                local hasAnvil = this.castleHas(town, "pale_soul_anvil");
                local hasBarracks = this.castleHas(town, "pale_dead_barracks");
                local hasMausoleum = this.castleHas(town, "pale_mausoleum");
                local fCap = hasFurnace ? this.castleForgeCap(town) : 0;
                local fSlots = hasFurnace ? this.uiReadForgeSlotsReadOnly(town, nowHours) : [];
                totalActiveForgeSlots += fSlots.len();
                totalForgeCap += fCap;

                local notice = flags.get("PaleForgeNotice");
                if (typeof notice != "string") notice = "";

                local timers = [];
                // Periodic Soul Jade cellar (10d default, 9d with Mason)
                local jadePeriod = ("castleJadePeriodDays" in this) ? this.castleJadePeriodDays() : 10;
                local jadeDay = flags.getAsInt("PaleJadeDay");
                if (jadeDay > 0)
                {
                    local remJ = ::Math.max(0, jadeDay - today);
                    timers.push({
                        label = "地窖古代魂玉（每 " + jadePeriod + " 天）",
                        value = remJ <= 0 ? "今日产出" : ("剩余 " + remJ + " 天（第 " + jadeDay + " 天）"),
                        tone = remJ <= 1 ? "green" : "cyan"
                    });
                }
                else
                {
                    timers.push({ label = "地窖古代魂玉（每 " + jadePeriod + " 天）", value = "待首日结算初始化", tone = "muted" });
                }

                // Periodic Salt cellar (5d default, 4d with Miner)
                if (hasSalt)
                {
                    local saltPeriod = ("saltCellarPeriodDays" in this) ? this.saltCellarPeriodDays() : 5;
                    local saltDay = flags.getAsInt("PaleSaltDay");
                    local remS = saltDay > 0 ? ::Math.max(0, saltDay - today) : saltPeriod;
                    timers.push({
                        label = "盐窖矿盐产出（每 " + saltPeriod + " 天）",
                        value = saltDay <= 0 ? "待首日结算初始化" : (remS <= 0 ? "今日产出" : ("剩余 " + remS + " 天（第 " + saltDay + " 天）")),
                        tone = remS <= 1 ? "green" : "cyan"
                    });
                }

                // Sacrifice Pit passive daily corpse output (+2/day)
                if (this.castleHas(town, "pale_sacrifice_pit"))
                {
                    local pitDaily = ("SacrificePitDailyCorpse" in this) ? this.SacrificePitDailyCorpse : 2;
                    timers.push({
                        label = "献祭坑自动封存",
                        value = "每日 +" + pitDaily + " 点防腐尸骸",
                        tone = "green"
                    });
                }

                // Soul Anvil cooldown
                if (hasAnvil)
                {
                    local anvilAfter = flags.getAsInt("PaleAnvilAfter");
                    local remA = ::Math.max(0, anvilAfter - nowHours);
                    timers.push({
                        label = "缚魂锻台铸链",
                        value = remA <= 0 ? "已就绪（可锻造）" : ("冷却中 · 剩 " + this.uiFormatHoursLeft(remA)),
                        tone = remA <= 0 ? "green" : "gold"
                    });
                }

                // Gold Mine / Ore Smelters attached locations
                foreach (res in [
                    { Loc = "attached_location.gold_mine", Flag = "PaleGoldDay", Label = "金矿金锭（驻堡每 7 天）" },
                    { Loc = "attached_location.ore_smelters", Flag = "PaleMetalDay", Label = "冶炼厂铜锭（驻堡每 3 天）" }
                ])
                {
                    local activeSite = false;
                    try
                    {
                        local loc = town.getLocation(res.Loc);
                        activeSite = (loc != null && loc.isActive());
                    }
                    catch (e) { activeSite = false; }
                    if (activeSite)
                    {
                        local rDay = flags.getAsInt(res.Flag);
                        local remR = ::Math.max(0, rDay - today);
                        timers.push({
                            label = res.Label,
                            value = (rDay <= 0 || remR <= 0) ? "驻堡即领" : ("剩余 " + remR + " 天（第 " + rDay + " 天）"),
                            tone = (rDay <= 0 || remR <= 0) ? "green" : "cyan"
                        });
                    }
                }

                // Barracks recruit pool refresh
                if (hasBarracks)
                {
                    local recDay = flags.getAsInt("PaleRecruitDay");
                    local remRec = recDay > 0 ? ::Math.max(0, recDay - today) : 0;
                    timers.push({
                        label = "亡者兵营待选名单" + (flags.get("PaleBarracksUpgraded") == true ? "（已升 +2 级）" : "") + (tier >= 3 ? " · 中阶直募" : ""),
                        value = (recDay <= 0 || remRec <= 0) ? "随时刷新" : ("剩 " + remRec + " 天刷新（第 " + recDay + " 天）"),
                        tone = "cyan"
                    });
                }

                // Raid immunity
                local raidUntil = flags.getAsInt("PaleRaidImmuneUntil");
                if (raidUntil > today)
                {
                    timers.push({
                        label = "前哨拔除免袭期",
                        value = "剩 " + (raidUntil - today) + " 天（至第 " + raidUntil + " 天）",
                        tone = "green"
                    });
                }

                castlesOut.push({
                    name = town.getName(),
                    tier = tier,
                    upgrading = upgrading,
                    hasFurnace = hasFurnace,
                    hasSalt = hasSalt,
                    hasAnvil = hasAnvil,
                    hasBarracks = hasBarracks,
                    hasMausoleum = hasMausoleum,
                    mausoleumCount = hasMausoleum ? this.castleTombs(town).len() : 0,
                    forgeCap = fCap,
                    forgeSlots = fSlots,
                    forgeNotice = notice,
                    timers = timers
                });
            }
        }
        catch (e) {}
    }

    // 4. Conquest Cities Periodic Timers (Undead City recruit refresh, cemeteries, siege delay)
    local cityTimersOut = [];
    if ("Conquest" in ::getroottable())
    {
        try
        {
            foreach (town in ::Conquest.getOwnedSettlements())
            {
                local spec = this.conquestSpec(town);
                if (!spec.Governed)
                    continue;
                local flags = town.getFlags();
                local cemeteries = 0;
                try
                {
                    foreach (att in town.getActiveAttachedLocations())
                        if (att != null && att.getTypeID() == "attached_location.pale_cemetery")
                            ++cemeteries;
                }
                catch (e) {}
                local recDay = flags.getAsInt("PaleRecruitDay");
                local siegeDelay = flags.getAsInt("PaleSiegeDelayUntil");
                cityTimersOut.push({
                    name = town.getName(),
                    mode = spec.Mode,
                    modeLabel = spec.Label,
                    cemeteries = cemeteries,
                    recruitRefreshDays = (spec.Undead && recDay > today) ? (recDay - today) : 0,
                    recruitRefreshDay = recDay,
                    freeUpkeep = (flags.get("PaleFreeUpkeepWeek") == true),
                    siegeDelayDays = siegeDelay > today ? (siegeDelay - today) : 0
                });
            }
        }
        catch (e) {}
    }

    // 5. Mentor & Camp Cooldown / Debuff Timers
    local mentorTimers = [];
    local function pushFloatDayTimer( _flagName, _label, _desc, _tone )
    {
        local until = 0.0;
        try { until = ::World.Flags.getAsFloat("Pale." + _flagName); } catch (e) { until = 0.0; }
        if (until > nowDays)
        {
            local hLeft = ::Math.max(1, ::Math.ceil((until - nowDays) * 24.0).tointeger());
            mentorTimers.push({
                label = _label,
                desc = _desc,
                hoursLeft = hLeft,
                value = "剩余 " + S.uiFormatHoursLeft(hLeft),
                active = true,
                tone = _tone
            });
        }
    }
    pushFloatDayTimer("RefineWeakUntil", "炼化虚弱期", "导师决心与疲劳值上限 −15%，结束前无法再次炼化常驻亡灵。", "red");
    pushFloatDayTimer("RitualUntil", "仪式反噬 / 调息", "近期高阶仪式余波尚未散去。", "gold");
    pushFloatDayTimer("WhispersUntil", "亡语低徊", "亡者低语环绕营地，影响导师状态。", "violet");

    local stenchUntil = this.get("StenchUntil");
    if (stenchUntil > nowHours)
    {
        local sh = stenchUntil - nowHours;
        mentorTimers.push({
            label = "缝合台腐臭",
            desc = "每日降低队中活人弟兄士气。",
            hoursLeft = sh,
            value = "剩余 " + this.uiFormatHoursLeft(sh),
            active = true,
            tone = "red"
        });
    }
    local smithAfter = this.get("SmithAfter");
    if (smithAfter > nowHours)
    {
        local smh = smithAfter - nowHours;
        mentorTimers.push({
            label = "城镇铁匠代铸缚魂锁链冷却",
            desc = "冷却结束后方可再请活人城镇铁匠代铸缚魂锁链。",
            hoursLeft = smh,
            value = "剩余 " + this.uiFormatHoursLeft(smh),
            active = true,
            tone = "gold"
        });
    }

    // 6. Scourge Enchants (术法淬玉)
    local enchantsList = [];
    local activeEnchantCount = 0;
    local enchantCapVal = ("enchantCap" in this) ? this.enchantCap() : 1;
    if ("Enchants" in this)
    {
        foreach (en in this.Enchants)
        {
            local act = (this.get("Enchant." + en.Key) != 0);
            if (act) ++activeEnchantCount;
            enchantsList.push({
                key = en.Key,
                name = en.Name,
                desc = en.Desc,
                active = act
            });
        }
    }

    // 7. Scourge Refine (死灵精炼) by kind & per unit
    local refineKinds = [
        { key = "zombie", label = "常驻行尸", gainText = "每阶 生命值 +10，近战技能 +2，近战防御 +2，疲劳值上限 +5（3 阶 行动点 7 → 8）", total = 0, s0 = 0, s1 = 0, s2 = 0, s3 = 0, ready = 0 },
        { key = "skeleton", label = "常驻骷髅", gainText = "每阶 生命值 +5，近战技能 +4，近战防御 +3，疲劳值上限 +4", total = 0, s0 = 0, s1 = 0, s2 = 0, s3 = 0, ready = 0 },
        { key = "archer", label = "常驻骷髅弓手", gainText = "每阶 生命值 +5，远程技能 +5，近战防御 +2，疲劳值上限 +4", total = 0, s0 = 0, s1 = 0, s2 = 0, s3 = 0, ready = 0 },
        { key = "ghost", label = "无根幽魂", gainText = "每阶 生命值 +5，近战技能 +4，近战防御 +3，疲劳值上限 +4", total = 0, s0 = 0, s1 = 0, s2 = 0, s3 = 0, ready = 0 }
    ];
    local kindIdx = { zombie = 0, skeleton = 1, archer = 2, ghost = 3 };
    local refineUnits = [];
    if ("scourgeRefineStage" in this)
    {
        foreach (bro in permUndead)
        {
            local k = this.scourgeRefineKind(bro);
            local st = this.scourgeRefineStage(bro);
            local chk = this.canScourgeRefineUnit(bro);
            local bucket = refineKinds[k in kindIdx ? kindIdx[k] : 0];
            bucket.total += 1;
            if (st <= 0) bucket.s0 += 1;
            else if (st == 1) bucket.s1 += 1;
            else if (st == 2) bucket.s2 += 1;
            else bucket.s3 += 1;
            if (chk.Ok) bucket.ready += 1;

            refineUnits.push({
                name = bro.getName(),
                kindLabel = ("undeadDisplayKindLabel" in this) ? this.undeadDisplayKindLabel(bro) : bucket.label,
                level = bro.getLevel(),
                stage = st,
                canRefineNow = chk.Ok,
                reason = chk.Reason
            });
        }
        refineUnits.sort(function( _a, _b )
        {
            if (_a.stage != _b.stage) return _b.stage <=> _a.stage;
            return _b.level <=> _a.level;
        });
    }

    // 8. Jade Leaders (魂玉统领)
    local leadersList = [];
    local leaderCapVal = ("leaderCap" in this) ? this.leaderCap() : 3;
    if ("leaderAura" in this)
    {
        foreach (bro in undeadAll)
        {
            local auraId = this.leaderAura(bro);
            if (auraId <= 0 || auraId >= this.LeaderAuras.len() || this.LeaderAuras[auraId] == null)
                continue;
            local slot = -1;
            try { slot = bro.getPlaceInFormation(); } catch (e) { slot = -1; }
            local bgName = "";
            try { bgName = bro.getBackground().m.Name; } catch (e) {}
            local sharedName = "";
            local sharedDesc = "";
            if (auraId == 1 && ("firstPositivePaleTrait" in this))
            {
                local tr = this.firstPositivePaleTrait(bro);
                if (tr != null)
                {
                    try { sharedName = tr.getName(); } catch (e) {}
                    try
                    {
                        local rawSd = tr.getDescription();
                        sharedDesc = ("stripBBCodeSimple" in this) ? this.stripBBCodeSimple(rawSd) : rawSd;
                    }
                    catch (e) {}
                }
            }
            leadersList.push({
                name = bro.getName(),
                bgName = bgName,
                level = bro.getLevel(),
                deployed = (slot >= 0 && slot < 18),
                auraId = auraId,
                auraName = this.LeaderAuras[auraId].Name,
                auraDesc = this.LeaderAuras[auraId].Desc,
                sharedTraitName = sharedName,
                sharedTraitDesc = sharedDesc
            });
        }
    }

    // 9. Champion quick summary
    local mainPetObj = this.mainPet();
    local resPetObj = this.reservePet();
    local champSummary = {
        mainName = mainPetObj != null ? mainPetObj.m.Name : "",
        mainLevel = mainPetObj != null ? mainPetObj.m.Level : 0,
        mainDevours = (mainPetObj != null && mainPetObj.m.PaleID != 0) ? this.petGet(mainPetObj, "Devours") : 0,
        mainDevourCap = mainPetObj != null ? this.devourCap(mainPetObj) : 3,
        reserveName = resPetObj != null ? resPetObj.m.Name : "",
        twinMode = this.get("TwinMode"),
        markThreshold = this.markThreshold()
    };

    // 10. Pale Retinue Followers (5 exclusive followers, 1-6 levels)
    local followersOut = [];
    if ("FollowerData" in this)
    {
        foreach (fk in ["embalmer", "gravekeeper", "blood_steward", "wight_captain", "banshee"])
        {
            if (!(fk in this.FollowerData))
                continue;
            local fd = this.FollowerData[fk];
            local fObj = this.getFollowerObj(fk);
            local level = fObj != null ? fObj.getPaleLevel() : 0;
            local rank = fObj != null ? fObj.getPaleRank() : 0;
            local xp = 0;
            local nextXp = 0;
            if (fObj != null)
            {
                try { xp = ::Math.floor(fObj.m.XP).tointeger(); } catch (e) { xp = 0; }
                try
                {
                    if (!fObj.isMaxLevel())
                        nextXp = fObj.getXPForNextLevel();
                }
                catch (e) {}
            }
            local activeEffs = [];
            for (local lvIdx = 0; lvIdx < level && lvIdx < fd.Effects.len(); ++lvIdx)
                activeEffs.push(fd.Effects[lvIdx]);
            local nextEff = (level < fd.Effects.len()) ? fd.Effects[level] : "";
            followersOut.push({
                key = fk,
                name = fd.Name,
                image = fd.Image + ".png",
                hired = (level > 0),
                level = level,
                maxLevel = fd.Effects.len(),
                rank = rank,
                xp = xp,
                nextXp = nextXp,
                activeEffects = activeEffs,
                nextEffect = nextEff
            });
        }
    }

    return {
        day = today,
        hour = curHour,
        oath = oathVal,
        oathLabel = oathLabel,
        ascended = this.isAscended(),
        rosterSize = rosterSize,
        rosterMax = rosterMax,
        combatMax = combatMax,
        undeadCount = permUndead.len(),
        soulboundCount = soulboundList.len(),
        humanCount = humanList.len(),
        resources = {
            reserve = this.get("Reserve"),
            reserveCap = this.reserveLimit(),
            jade = this.countItems("misc.pale_jade"),
            chains = this.countItems("misc.pale_chain"),
            salt = this.countItems("misc.salt"),
            goldIngots = this.countItems("loot.pale_gold_ingot"),
            copperIngots = this.countItems("misc.copper_ingots"),
            geistTear = this.countItems("misc.rf_geist_tear"),
            money = ::World.Assets.getMoney(),
            tools = ::World.Assets.getArmorParts()
        },
        ascension = {
            ascended = this.isAscended(),
            staffEvolved = (this.get("Evolved") != 0),
            majorDone = majorDone,
            majorTotal = majorLegends.len(),
            legends = majorLegends,
            minorDone = minorDone
        },
        rites = {
            totalUndead = undeadAll.len(),
            coveredCount = coveredUnitCount,
            summary = riteSummary,
            units = riteUnits
        },
        castles = castlesOut,
        forgeTotals = {
            active = totalActiveForgeSlots,
            cap = totalForgeCap
        },
        cityTimers = cityTimersOut,
        mentorTimers = mentorTimers,
        enchants = {
            cap = enchantCapVal,
            activeCount = activeEnchantCount,
            list = enchantsList
        },
        scourgeRefine = {
            maxStage = ("ScourgeRefineMax" in this) ? this.ScourgeRefineMax : 3,
            costText = "1 古代魂玉 + 300 克朗 + 8 防腐尸骸（解锁：5 / 8 / 11 级或飞升）",
            byKind = refineKinds,
            units = refineUnits
        },
        leaders = {
            cap = leaderCapVal,
            count = leadersList.len(),
            commonAura = "2 格内友方常驻亡灵近战技能 +4、远程技能 +4、近战防御 +3（不叠加）",
            list = leadersList
        },
        championSummary = champSummary,
        followers = followersOut,
        livingCrafts = ("livingCraftSummary" in this) ? this.livingCraftSummary() : []
    };
};

// ---------------------------------------------------------------------------
// Panel 4: Soulbound 5-Class Archive & Limit-Break Inspector (Scourge Route)
// ---------------------------------------------------------------------------

S.buildSoulboundArchiveData <- function()
{
    local oathVal = this.oath();
    local fatiguePer = ("soulboundFatigueCostPerUnit" in this)
        ? this.soulboundFatigueCostPerUnit()
        : (("SoulboundFatigueCost" in this) ? this.SoulboundFatigueCost : 10);
    local deployedCount = ("countDeployedSoulbound" in this) ? this.countDeployedSoulbound() : 0;

    local classRosterCounts = {};
    foreach (ck in this.SoulboundOrder)
        classRosterCounts[ck] <- 0;

    // 1. Collect all Soulbound brothers in player roster (read-only)
    local unitsOut = [];
    local sbBros = this.undead().filter(@(_, b) S.isSoulbound(b));
    sbBros.sort(function( _a, _b )
    {
        local sa = -1;
        local sb = -1;
        try { sa = _a.getPlaceInFormation(); } catch (e) {}
        try { sb = _b.getPlaceInFormation(); } catch (e) {}
        local da = (sa >= 0 && sa < 18) ? 1 : 0;
        local db = (sb >= 0 && sb < 18) ? 1 : 0;
        if (da != db) return db <=> da;
        return _b.getLevel() <=> _a.getLevel();
    });

    local attrIndexMap = {
        Hitpoints = ::Const.Attributes.Hitpoints,
        Bravery = ::Const.Attributes.Bravery,
        Stamina = ::Const.Attributes.Fatigue,
        Initiative = ::Const.Attributes.Initiative,
        MeleeSkill = ::Const.Attributes.MeleeSkill,
        RangedSkill = ::Const.Attributes.RangedSkill,
        MeleeDefense = ::Const.Attributes.MeleeDefense,
        RangedDefense = ::Const.Attributes.RangedDefense
    };

    foreach (idx, bro in sbBros)
    {
        local flags = bro.getFlags();
        local cls = flags.get("PaleSoulbound");
        if (typeof cls != "string" || !(cls in this.SoulboundClasses))
            cls = "legion";
        classRosterCounts[cls] += 1;
        local cDef = this.SoulboundClasses[cls];

        local slot = -1;
        try { slot = bro.getPlaceInFormation(); } catch (e) { slot = -1; }
        local deployed = (slot >= 0 && slot < 18);
        local lb = this.limitBreaks(bro);

        // Base attributes + talent stars
        local bp = bro.getBaseProperties();
        local talents = [];
        try { talents = bro.getTalents(); } catch (e) { talents = []; }
        local function getStar( _k )
        {
            local ai = attrIndexMap[_k];
            return (talents != null && ai < talents.len()) ? talents[ai] : 0;
        }
        local stats = {
            Hitpoints = ::Math.round(bp.Hitpoints),
            Stamina = ::Math.round(bp.Stamina),
            Bravery = ::Math.round(bp.Bravery),
            Initiative = ::Math.round(bp.Initiative),
            MeleeSkill = ::Math.round(bp.MeleeSkill),
            RangedSkill = ::Math.round(bp.RangedSkill),
            MeleeDefense = ::Math.round(bp.MeleeDefense),
            RangedDefense = ::Math.round(bp.RangedDefense),
            ActionPoints = ::Math.round(bp.ActionPoints)
        };
        local stars = {
            Hitpoints = getStar("Hitpoints"),
            Stamina = getStar("Stamina"),
            Bravery = getStar("Bravery"),
            Initiative = getStar("Initiative"),
            MeleeSkill = getStar("MeleeSkill"),
            RangedSkill = getStar("RangedSkill"),
            MeleeDefense = getStar("MeleeDefense"),
            RangedDefense = getStar("RangedDefense")
        };

        // Legacy perk
        local legacyName = flags.get("PaleLegacy");
        local legacyScript = flags.get("PaleLegacyScript");
        if (typeof legacyName != "string") legacyName = "";
        if (typeof legacyScript != "string") legacyScript = "";
        local legacyDesc = "";
        if (legacyScript != "")
        {
            try
            {
                local lp = ::new(legacyScript);
                if (legacyName == "" && ("getName" in lp)) legacyName = lp.getName();
                if ("extractSkillHoverDesc" in this)
                    legacyDesc = this.extractSkillHoverDesc(lp, "");
                else if ("getDescription" in lp)
                    legacyDesc = this.stripBBCodeSimple(lp.getDescription());
                else if ("Tooltip" in lp.m)
                    legacyDesc = this.stripBBCodeSimple(lp.m.Tooltip);
            }
            catch (e) {}
        }

        // Traits
        local traitsOut = [];
        try
        {
            foreach (tr in this.pureTraits(bro, false))
            {
                local tid = tr.getID();
                local tDesc = ("extractSkillHoverDesc" in this) ? this.extractSkillHoverDesc(tr, tid) : tr.getDescription();
                traitsOut.push({
                    id = tid,
                    name = tr.getName(),
                    desc = tDesc,
                    isNegative = this.isNegativeUndeadTrait(tid)
                });
            }
        }
        catch (e) {}

        // 7-Tier class perk tree with learned flags
        local skills = bro.getSkills();
        local treeSet = {};
        local treeRows = [];
        local learnedClassPerks = 0;
        foreach (tIdx, row in cDef.Tree)
        {
            local rowPerks = [];
            foreach (pid in row)
            {
                treeSet[pid] <- true;
                local meta = this.uiResolvePerkMeta(pid);
                local learned = skills.hasSkill(pid);
                if (learned) ++learnedClassPerks;
                rowPerks.push({
                    tier = tIdx + 1,
                    id = pid,
                    name = meta.name,
                    icon = meta.icon,
                    desc = meta.desc,
                    isSignature = meta.isSignature,
                    learned = learned
                });
            }
            treeRows.push({ tier = tIdx + 1, perks = rowPerks });
        }

        // Other learned perks outside class tree
        local extraPerks = [];
        try
        {
            foreach (sk in skills.query(::Const.SkillType.Perk))
            {
                if (sk == null || sk.isGarbage()) continue;
                local pid = sk.getID();
                if (pid in treeSet) continue;
                local pDesc = ("extractSkillHoverDesc" in this) ? this.extractSkillHoverDesc(sk, pid) : "";
                extraPerks.push({
                    id = pid,
                    name = sk.getName(),
                    desc = pDesc,
                    icon = ("Icon" in sk.m && typeof sk.m.Icon == "string") ? sk.m.Icon : ""
                });
            }
        }
        catch (e) {}

        // Read-only equipped gear + bag + shackle check
        local gearSlots = [];
        local bagGear = [];
        local hasShackle = false;
        local items = bro.getItems();
        if (items != null)
        {
            local slotDefs = [
                [::Const.ItemSlot.Head, "头盔", "head"],
                [::Const.ItemSlot.Body, "身甲", "body"],
                [::Const.ItemSlot.Mainhand, "主手", "mainhand"],
                [::Const.ItemSlot.Offhand, "副手", "offhand"],
                [::Const.ItemSlot.Accessory, "饰品", "accessory"]
            ];
            foreach (sd in slotDefs)
            {
                local it = null;
                try { it = items.getItemAtSlot(sd[0]); } catch (e) { it = null; }
                if (sd[0] == ::Const.ItemSlot.Accessory && it != null && it.getID() == "accessory.pale_soul_shackle")
                    hasShackle = true;
                if (it != null)
                {
                    local srcTag = "";
                    try
                    {
                        if ("isDesecratedItem" in this && this.isDesecratedItem(it))
                            srcTag = "堕圣重铸";
                        else if (it.isItemType(::Const.Items.ItemType.Legendary))
                            srcTag = "传奇";
                        else if (it.isItemType(::Const.Items.ItemType.Named))
                            srcTag = "名器";
                    }
                    catch (e) {}
                    gearSlots.push(this.inspectGearItem(it, sd[1], sd[2], srcTag, false, 0));
                }
                else
                {
                    gearSlots.push({
                        slot = sd[1],
                        slotKey = sd[2],
                        name = "空槽位",
                        icon = "",
                        source = "",
                        isNamed = false,
                        isTwoHanded = false,
                        empty = true,
                        occupiedNote = "当前未穿戴装备。",
                        tags = []
                    });
                }
            }
            try
            {
                foreach (bItem in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                {
                    if (bItem != null)
                    {
                        local bi = this.inspectGearItem(bItem, "背包", "bag", "随身背包", false, 0);
                        if (bi != null) bagGear.push(bi);
                    }
                }
            }
            catch (e) {}
        }

        local hpCur = 0;
        local hpMax = 0;
        try { hpCur = ::Math.round(bro.getHitpoints()); hpMax = ::Math.round(bro.getHitpointsMax()); } catch (e) {}
        local perkPts = 0;
        try { perkPts = bro.m.PerkPoints; } catch (e) {}

        unitsOut.push({
            index = idx,
            name = bro.getName(),
            title = bro.getTitle(),
            classKey = cls,
            className = cDef.Name,
            classIcon = "ui/backgrounds/pale_sb_" + cls + ".png",
            level = bro.getLevel(),
            perkPoints = perkPts,
            hp = hpCur,
            hpMax = hpMax,
            deployed = deployed,
            limitBreak = lb,
            hasShackle = hasShackle,
            shackleMergeActive = (lb >= 2 && hasShackle),
            hasDarkflight = skills.hasSkill("actives.darkflight"),
            legacyName = legacyName,
            legacyDesc = legacyDesc,
            stats = stats,
            stars = stars,
            traits = traitsOut,
            tree = treeRows,
            learnedClassPerks = learnedClassPerks,
            extraPerks = extraPerks,
            slots = gearSlots,
            bagGear = bagGear
        });
    }

    // 2. Pending Soulbound queue (waiting to recruit)
    local pendingOut = [];
    try
    {
        foreach (rec in this.soulboundPending())
        {
            local cName = (rec.Class in this.SoulboundClasses) ? this.SoulboundClasses[rec.Class].Name : rec.Class;
            pendingOut.push({
                name = rec.Name,
                classKey = rec.Class,
                className = cName,
                legacyName = rec.LegacyName
            });
        }
    }
    catch (e) {}

    // 3. 5-Class Compendium
    local classesOut = [];
    foreach (ck in this.SoulboundOrder)
    {
        local cDef = this.SoulboundClasses[ck];
        local isBlood = (ck == "blood");
        local treeOut = [];
        foreach (tIdx, row in cDef.Tree)
        {
            local rowPerks = [];
            foreach (pid in row)
            {
                local meta = this.uiResolvePerkMeta(pid);
                rowPerks.push({
                    tier = tIdx + 1,
                    id = pid,
                    name = meta.name,
                    icon = meta.icon,
                    desc = meta.desc,
                    isSignature = meta.isSignature
                });
            }
            treeOut.push({ tier = tIdx + 1, perks = rowPerks });
        }

        classesOut.push({
            key = ck,
            name = cDef.Name,
            icon = "ui/backgrounds/pale_sb_" + ck + ".png",
            skeleton = cDef.Skeleton,
            scale = cDef.Scale,
            desc = cDef.Description,
            rosterCount = classRosterCounts[ck],
            statRule = isBlood
                ? "生前属性 80% 浮动，生命值 −15、近战技能 −2、近战防御 −5、主动值 +18，疲劳 ≥ 95（常规 95–120），决心 85–105；天生自带主动技【暗夜飞行】。"
                : (ck == "hex"
                    ? "生前属性 80% 浮动，额外生命值 +10、近战技能 +6，疲劳 ≥ 95（常规 95–120），决心 85–105。"
                    : ((ck == "knight" || ck == "barrow")
                        ? "生前属性 80% 浮动，生命值 −5、近战技能 +6、主动值 +12，疲劳 ≥ 95（常规 95–120），决心 85–105。"
                        : "生前属性 80% 浮动，生命值 −5、近战技能 +6，疲劳 ≥ 95（常规 95–120），决心 85–105。")),
            innateSkill = isBlood ? "暗夜飞行（Darkflight）" : "",
            enemies = this.enemyLabelsForScripts(cDef.Scripts),
            tree = treeOut
        });
    }

    return {
        oath = oathVal,
        isScourge = (oathVal == this.Oath.Scourge),
        ascended = this.isAscended(),
        totalCount = unitsOut.len(),
        deployedCount = deployedCount,
        reserveCount = ::Math.max(0, unitsOut.len() - deployedCount),
        pendingCount = pendingOut.len(),
        fatigueCostPerUnit = fatiguePer,
        totalFatigueDrain = deployedCount * fatiguePer,
        jadeCount = this.countItems("misc.pale_jade"),
        chainCount = this.countItems("misc.pale_chain"),
        shackleInStash = this.countItems("accessory.pale_soul_shackle"),
        units = unitsOut,
        pending = pendingOut,
        classes = classesOut
    };
};

// ---------------------------------------------------------------------------
// Panel 5: Stronghold Garrison, Conquest Cities & Crusader Military Intel
// ---------------------------------------------------------------------------

S.CrusaderLegendaryCatalog <- [
    {
        bossKey = "grandmaster",
        bossName = "圣廷大团长 · 瓦勒里安",
        bossTitle = "净世圣廷最高统帅 · 前排重装圣殿领主",
        items = [
            {
                id = "weapon.pale_crusader_dawnstar_sword",
                stem = "pale_crusader_dawnstar_sword",
                slot = "主手双手剑",
                name = "净世晨星",
                icon = "ui/items/pale/pc_dawnstar_sword_70.png",
                stats = "伤害 105–130 ｜ 穿甲伤害比例 42% ｜ 护甲伤害 130% ｜ 命中 +10 ｜ 疲劳值上限 −14",
                effect = "击杀敌人恢复 10 点疲劳并提振士气；堕圣重铸后对圣教军伤害 +20%，亡灵可佩戴或熔入勇士主手。"
            },
            {
                id = "armor.pale_crusader_eternal_plate",
                stem = "pale_crusader_eternal_plate",
                slot = "身甲",
                name = "圣廷永昼板甲",
                icon = "ui/items/pale/pc_eternal_plate_70.png",
                stats = "护甲 425 ｜ 疲劳值上限 −35",
                effect = "免疫毒素；每回合首次受到攻击的总伤害 −15%。"
            },
            {
                id = "helmet.pale_crusader_eternal_helm",
                stem = "pale_crusader_eternal_helm",
                slot = "头盔",
                name = "永昼炽翼圣盔",
                icon = "ui/items/pale/pc_eternal_helm_70.png",
                stats = "护甲 400 ｜ 疲劳值上限 −20 ｜ 视野 −1",
                effect = "免疫眩晕；头部受到的总伤害 −15%。"
            }
        ]
    },
    {
        bossKey = "cardinal",
        bossName = "红衣主教 · 塞巴斯蒂安",
        bossTitle = "圣光祝圣司铎 · 团队士气与净化核心",
        items = [
            {
                id = "weapon.pale_crusader_radiant_scepter",
                stem = "pale_crusader_radiant_scepter",
                slot = "双手长柄权杖",
                name = "圣廷辉耀大权杖",
                icon = "ui/items/pale/pc_radiant_scepter_70.png",
                stats = "伤害 76–99 ｜ 穿甲伤害比例 50% ｜ 护甲伤害 145% ｜ 远程防御 +8 ｜ 疲劳值上限 −12",
                effect = "回合开始令自身及 2 格内友军回复 3 疲劳，4 格内友军决心 +6；堕圣重铸后对圣教军伤害 +20%。"
            },
            {
                id = "armor.pale_crusader_cardinal_vestment",
                stem = "pale_crusader_cardinal_vestment",
                slot = "身甲",
                name = "枢机圣焰金袍",
                icon = "ui/items/pale/pc_cardinal_vestment_70.png",
                stats = "护甲 255 ｜ 疲劳值上限 −11",
                effect = "远程受击伤害 −20%；回合开始回复 4 疲劳并净化 1 个流血/中毒/灼烧。"
            },
            {
                id = "helmet.pale_crusader_cardinal_tiara",
                stem = "pale_crusader_cardinal_tiara",
                slot = "头盔",
                name = "净世至高冠冕",
                icon = "ui/items/pale/pc_cardinal_tiara_70.png",
                stats = "护甲 225 ｜ 疲劳值上限 −5",
                effect = "士气检定决心 +10；回合开始士气低于沉着时恢复 1 级士气。"
            }
        ]
    },
    {
        bossKey = "witch_hunter",
        bossName = "首席猎巫人 · 马尔科姆",
        bossTitle = "异端审讯团首脑 · 超远程点杀与削防专家",
        items = [
            {
                id = "weapon.pale_crusader_judgement_crossbow",
                stem = "pale_crusader_judgement_crossbow",
                slot = "重弩",
                name = "终焉审判银弩",
                icon = "ui/items/pale/pc_judgement_crossbow_70.png",
                stats = "伤害 80–102 ｜ 穿甲伤害比例 80% ｜ 护甲伤害 130% ｜ 命中 +8 ｜ 射程 7",
                effect = "解锁主动技【诉罪】：标记目标使其近战与远程防御 −22（每场 2 次）；堕圣重铸后对圣教军伤害 +20%。"
            },
            {
                id = "armor.pale_crusader_judgement_coat",
                stem = "pale_crusader_judgement_coat",
                slot = "身甲",
                name = "断罪银扣猎魔风衣",
                icon = "ui/items/pale/pc_judgement_coat_70.png",
                stats = "护甲 265 ｜ 疲劳值上限 −11",
                effect = "远程攻击带负面状态的目标时，总伤害与穿甲伤害比例各 +10%。"
            },
            {
                id = "helmet.pale_crusader_judgement_hat",
                stem = "pale_crusader_judgement_hat",
                slot = "头盔",
                name = "破妄鹰眼审判帽",
                icon = "ui/items/pale/pc_judgement_hat_70.png",
                stats = "护甲 220 ｜ 疲劳值上限 −4 ｜ 视野 +2",
                effect = "免疫夜战视野与命中惩罚；目标掩体阻挡 −25%；爆头率 +10%。"
            }
        ]
    }
];

S.uiScanCrusaderLegendaries <- function( _nowHours )
{
    // Map itemID -> best discovered record (priority: desecrated > fused > forging > consecrated)
    local found = {};
    local prio = { missing = 0, consecrated = 1, forging = 2, fused = 3, desecrated = 4 };

    local function recordStatus( _itemID, _status, _locLabel )
    {
        if (!(_itemID in found) || prio[_status] > prio[found[_itemID].status])
            found[_itemID] <- { status = _status, location = _locLabel };
    }

    // Build lookup of active desecrate slots across all castles: instanceID_str -> { castleName, hoursText }
    local forgingByInstance = {};
    if (("Stronghold" in ::getroottable()) && ("castles" in this))
    {
        try
        {
            foreach (town in this.castles())
            {
                if (!this.castleHas(town, "pale_soul_furnace"))
                    continue;
                foreach (sl in this.uiReadForgeSlotsReadOnly(town, _nowHours))
                {
                    if (sl.recipeKey == "desecrate" && sl.extra != "")
                        forgingByInstance[sl.extra] <- { castle = town.getName(), hoursText = sl.hoursText, ready = sl.ready };
                }
            }
        }
        catch (e) {}
    }

    // Build stem -> itemID lookup for pet fused named gear detection
    local stemToID = {};
    local idSet = {};
    foreach (boss in this.CrusaderLegendaryCatalog)
    {
        foreach (itDef in boss.items)
        {
            stemToID[itDef.stem] <- itDef.id;
            idSet[itDef.id] <- true;
        }
    }

    local function inspectOneItem( _item, _locPrefix )
    {
        if (_item == null)
            return;
        local iid = "";
        try { iid = _item.getID(); } catch (e) { iid = ""; }
        if (!(iid in idSet))
            return;
        local instStr = "";
        try { instStr = _item.getInstanceID() + ""; } catch (e) { instStr = ""; }
        if (instStr != "" && (instStr in forgingByInstance))
        {
            local fg = forgingByInstance[instStr];
            local fgTxt = fg.ready ? (fg.castle + " 魂炉亵渎已完成（待领）") : (fg.castle + " 魂炉亵渎中 · 剩 " + fg.hoursText);
            recordStatus(iid, "forging", fgTxt);
            return;
        }
        if (("isDesecratedItem" in S) && S.isDesecratedItem(_item))
            recordStatus(iid, "desecrated", "已堕圣 · " + _locPrefix);
        else
            recordStatus(iid, "consecrated", "祝圣未亵渎 · " + _locPrefix);
    }

    // 1. Player Stash
    try
    {
        foreach (it in ::World.Assets.getStash().getItems())
            inspectOneItem(it, "战团仓库");
    }
    catch (e) {}

    // 2. Player Roster (equipped + bag)
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro)) continue;
            local items = bro.getItems();
            if (items == null) continue;
            foreach (it in items.getAllItems())
            {
                if (it == null) continue;
                local inBag = false;
                try { inBag = (it.getCurrentSlotType() == ::Const.ItemSlot.Bag); } catch (e) {}
                inspectOneItem(it, bro.getName() + (inBag ? " 背包" : " 穿戴"));
            }
        }
    }
    catch (e) {}

    // 3. Stronghold Castles stashes / warehouses
    if (("Stronghold" in ::getroottable()) && ("castles" in this))
    {
        try
        {
            foreach (town in this.castles())
            {
                local stashes = [];
                try { if (town.getStash() != null) stashes.push(town.getStash()); } catch (e1) {}
                try
                {
                    local wh = town.getWarehouse();
                    if (wh != null && ("getStash" in wh) && wh.getStash() != null && stashes.find(wh.getStash()) == null)
                        stashes.push(wh.getStash());
                }
                catch (e2) {}
                try { if (town.m.Stash != null && stashes.find(town.m.Stash) == null) stashes.push(town.m.Stash); } catch (e3) {}
                foreach (st in stashes)
                    foreach (it in st.getItems())
                        inspectOneItem(it, town.getName() + " 仓库");
                // Also scan garrisoned player brothers stored in castle roster if present
                try
                {
                    local cRoster = ::World.getRoster(town.getID());
                    if (cRoster != null)
                    {
                        foreach (cBro in cRoster.getAll())
                        {
                            if (cBro == null || ::MSU.isNull(cBro)) continue;
                            local cItems = cBro.getItems();
                            if (cItems == null) continue;
                            foreach (cIt in cItems.getAllItems())
                                inspectOneItem(cIt, town.getName() + " 驻员 " + cBro.getName());
                        }
                    }
                }
                catch (e4) {}
            }
        }
        catch (e) {}
    }

    // 4. Undead Champion Pets' fused named weapon / helmet / armor (read-only)
    try
    {
        local petList = [];
        local main = this.mainPet();
        local reserve = this.reservePet();
        if (main != null) petList.push(main);
        if (reserve != null) petList.push(reserve);
        try
        {
            foreach (it in ::World.Assets.getStash().getItems())
                if (it != null && this.isCoffin(it))
                    petList.push(it);
        }
        catch (e1) {}
        foreach (tm in this.collectMausoleumCoffinsReadOnly())
            if (tm.Item != null)
                petList.push(tm.Item);

        local wFlags = ::World.Flags;
        foreach (pet in petList)
        {
            if (pet == null || pet.m.PaleID == 0)
                continue;
            local prefix = "Pale." + this.petKey(pet.m.PaleID, "");
            foreach (fKey in ["Weapon", "NamedHelmet", "NamedArmor"])
            {
                local path = wFlags.get(prefix + fKey);
                if (typeof path != "string" || path == "")
                    continue;
                local stem = this.scriptBase(path);
                if (stem in stemToID)
                    recordStatus(stemToID[stem], "fused", "已熔铸 · 勇士 " + pet.m.Name);
            }
        }
    }
    catch (e) {}

    local bossesOut = [];
    local ownedTotal = 0;
    local fallenTotal = 0;
    foreach (boss in this.CrusaderLegendaryCatalog)
    {
        local itemsOut = [];
        local bOwned = 0;
        foreach (itDef in boss.items)
        {
            local rec = (itDef.id in found) ? found[itDef.id] : { status = "missing", location = "未获取" };
            if (rec.status != "missing")
            {
                ++bOwned;
                ++ownedTotal;
            }
            if (rec.status == "desecrated" || rec.status == "fused")
                ++fallenTotal;
            local effTxt = itDef.effect;
            if (itDef.id == "weapon.pale_crusader_dawnstar_sword" && this.oath() == this.Oath.Scourge)
                effTxt = "击杀敌人恢复 10 点疲劳并提振士气；堕圣重铸后对圣教军伤害 +20%，亡灵亦可佩戴。";
            itemsOut.push({
                id = itDef.id,
                slot = itDef.slot,
                name = itDef.name,
                icon = itDef.icon,
                stats = itDef.stats,
                effect = effTxt,
                status = rec.status,
                location = rec.location
            });
        }
        bossesOut.push({
            bossKey = boss.bossKey,
            bossName = boss.bossName,
            bossTitle = boss.bossTitle,
            ownedCount = bOwned,
            totalCount = boss.items.len(),
            items = itemsOut
        });
    }

    return {
        ownedTotal = ownedTotal,
        fallenTotal = fallenTotal,
        totalCount = 9,
        bosses = bossesOut
    };
};

S.buildMilitaryIntelData <- function()
{
    local today = 0;
    try { today = ::World.getTime().Days; } catch (e) {}
    local nowHours = this.worldHours();

    // 1. Active Retinue Parties (Stronghold patrol/merc following player)
    local retinueActive = [];
    local shUnits = null;
    if (("Stronghold" in ::getroottable()) && ("getPlayerStrongholdUnits" in this))
    {
        try { shUnits = this.getPlayerStrongholdUnits(); } catch (e) { shUnits = null; }
    }
    if ("getActiveRetinueParties" in this)
    {
        try
        {
            foreach (p in this.getActiveRetinueParties())
            {
                if (p == null || ::MSU.isNull(p) || !p.isAlive()) continue;
                local tc = this.uiCountPartyChampions(p);
                local home = ("findPartyHomeCastle" in this) ? this.findPartyHomeCastle(p) : null;
                local str = 0;
                try { str = ::Math.round(p.getStrength()); } catch (e) {}
                local isMerc = false;
                try { isMerc = p.getFlags().get("Stronghold_Mercenaries") == true; } catch (e) {}
                retinueActive.push({
                    name = p.getName(),
                    homeCastle = home != null ? home.getName() : "亡灵古堡",
                    troops = tc.troops,
                    champions = tc.champions,
                    strength = str,
                    kindLabel = isMerc ? "冥卫团" : "随军巡逻队"
                });
            }
        }
        catch (e) {}
    }

    // Active castle siege contract check
    local activeSiegeContract = ("castleSiege" in this) ? this.castleSiege() : null;
    local siegeTownID = -1;
    local siegeInfoGlobal = null;
    if (activeSiegeContract != null)
    {
        try
        {
            if ("Home" in activeSiegeContract.m && activeSiegeContract.m.Home != null && !::MSU.isNull(activeSiegeContract.m.Home))
                siegeTownID = activeSiegeContract.m.Home.getID();
        }
        catch (e) {}
        local held = 0;
        local totalW = 2;
        local tgtLv = 1;
        try { held = ::Math.max(0, activeSiegeContract.m.Flags.getAsInt("PaleWavesHeld")); } catch (e) {}
        try { totalW = this.castleTotalWaves(activeSiegeContract); } catch (e) {}
        try { tgtLv = activeSiegeContract.m.TargetLevel; } catch (e) {}
        siegeInfoGlobal = { held = held, totalWaves = totalW, targetLevel = tgtLv };
    }

    // 2. Stronghold Pale Castles
    local castlesOut = [];
    local biomeLabels = { desert = "荒漠古墓风貌", snow = "北境霜冢风貌", heartland = "中原古帝风貌" };
    local tierNotes = {
        [1] = "1 级驻军：纯 T1/T2 兵池（无真冠军）",
        [2] = "2 级驻军：每队至多 2 名 T3，T3 冠军率 12%（至多 1 冠军）",
        [3] = "3 级驻军：开放 T3/T4（至多 2 名 T4），T4 18% / T3 10%（至多 1 冠军）",
        [4] = "4 级驻军：开放 T5 领主（至多 1 名且 100% 真冠军）+ 至多 1 名额外高阶冠军"
    };

    if (("Stronghold" in ::getroottable()) && ("castles" in this))
    {
        local baseIdFlag = ("Flags" in ::Stronghold && "BaseID" in ::Stronghold.Flags) ? ::Stronghold.Flags.BaseID : "BaseID";
        try
        {
            foreach (castle in this.castles())
            {
                if (castle == null || ::MSU.isNull(castle)) continue;
                local cid = castle.getID();
                local flags = castle.getFlags();
                local tier = ("effectiveCastleTier" in this) ? this.effectiveCastleTier(castle) : 1;
                local upgrading = false;
                try { upgrading = castle.isUpgrading(); } catch (e) {}
                local biome = ("settlementBiome" in this) ? this.settlementBiome(castle) : "heartland";

                // Pale buildings list
                local bldNames = [];
                if ("CastleBuildings" in this)
                {
                    foreach (bk in ["pale_soul_furnace", "pale_salt_cellar", "pale_soul_anvil", "pale_mausoleum", "pale_dead_barracks", "pale_sacrifice_pit"])
                        if (this.castleHas(castle, bk) && (bk in this.CastleBuildings))
                            bldNames.push(this.CastleBuildings[bk].Name);
                }

                // Mausoleum coffins
                local hasMaus = this.castleHas(castle, "pale_mausoleum");
                local tombNames = [];
                if (hasMaus)
                {
                    foreach (c in this.castleTombs(castle))
                        if (c != null) tombNames.push(c.m.Name);
                }

                // Live garrison guards & field parties attached to this castle
                local guards = { count = 0, troops = 0, champions = 0, strength = 0 };
                local fieldParties = [];
                if (shUnits != null)
                {
                    foreach (u in shUnits)
                    {
                        if (u == null || ::MSU.isNull(u) || !u.isAlive()) continue;
                        local uf = u.getFlags();
                        local uBase = -1;
                        try { uBase = uf.get(baseIdFlag); } catch (e) { uBase = -1; }
                        if (uBase != cid) continue;

                        local tc = this.uiCountPartyChampions(u);
                        local str = 0;
                        try { str = ::Math.round(u.getStrength()); } catch (e) {}

                        if (uf.get("StrongholdGuards") == true)
                        {
                            guards.count += 1;
                            guards.troops += tc.troops;
                            guards.champions += tc.champions;
                            guards.strength += str;
                        }
                        else
                        {
                            local isFollow = (uf.get("PalePatrolFollowing") == true);
                            local isRet = (uf.get("PaleReturning") == true);
                            local isMerc = (uf.get("Stronghold_Mercenaries") == true);
                            local isCaravan = (uf.get("Stronghold_Caravan") == true || uf.get("IsCaravan") == true);
                            local kLabel = isCaravan ? "亡灵商队" : (isMerc ? "冥卫团" : "巡逻队");
                            local sLabel = isFollow ? "随军出征中" : (isRet ? "奉命归建中" : (isCaravan ? "商路往返" : "领地巡弋"));
                            fieldParties.push({
                                name = u.getName(),
                                kindLabel = kLabel,
                                statusLabel = sLabel,
                                troops = tc.troops,
                                champions = tc.champions,
                                strength = str,
                                following = isFollow
                            });
                        }
                    }
                }

                local raidImmuneDays = ::Math.max(0, flags.getAsInt("PaleRaidImmuneUntil") - today);
                local siegeHere = (siegeTownID == cid && siegeInfoGlobal != null) ? siegeInfoGlobal : null;

                castlesOut.push({
                    name = castle.getName(),
                    tier = tier,
                    upgrading = upgrading,
                    biome = biome,
                    biomeLabel = (biome in biomeLabels) ? biomeLabels[biome] : "中原古帝风貌",
                    tierNote = (tier in tierNotes) ? tierNotes[tier] : "",
                    buildings = bldNames,
                    mausoleum = {
                        built = hasMaus,
                        count = tombNames.len(),
                        cap = 3,
                        names = tombNames
                    },
                    guards = guards,
                    parties = fieldParties,
                    raidImmuneDays = raidImmuneDays,
                    activeSiege = siegeHere
                });
            }
        }
        catch (e) {}
    }

    // 3. Conquest Owned Cities (Ruled / Undead City)
    local citiesOut = [];
    if ("Conquest" in ::getroottable())
    {
        try
        {
            foreach (town in ::Conquest.getOwnedSettlements())
            {
                local spec = this.conquestSpec(town);
                if (!spec.Governed) continue;
                local flags = town.getFlags();
                local effGarrison = ::Conquest.getGarrisonLevel(town);
                local baseGarrison = flags.getAsInt("ConquestGarrison");
                local isMil = false;
                try { isMil = town.isMilitary(); } catch (e) {}
                local reserveBonus = ("conquestTownReserveBonus" in this) ? this.conquestTownReserveBonus(town) : 30;

                local leaderType = "none";
                local leaderName = "";
                if (flags.get("PaleGovernor") == true)
                {
                    leaderType = "governor";
                    leaderName = flags.get("PaleGovernorName");
                    if (typeof leaderName != "string") leaderName = "亡灵勇士";
                }
                else if (flags.get("PaleOverlord") == true)
                {
                    leaderType = "overlord";
                    leaderName = flags.get("PaleOverlordName");
                    if (typeof leaderName != "string") leaderName = "亡灵督军";
                }

                local freeUpkeep = (flags.get("PaleFreeUpkeepWeek") == true);
                local hungry = (flags.get("PaleGarrisonHungry") == true);
                local upkeepStatus = "无驻军维护";
                local upkeepTone = "muted";
                if (baseGarrison > 0 || leaderType != "none")
                {
                    if (freeUpkeep)
                    {
                        upkeepStatus = "本周免维护（边疆巡狩）";
                        upkeepTone = "green";
                    }
                    else if (hungry)
                    {
                        upkeepStatus = "驻军饥饿 · 面临降级";
                        upkeepTone = "red";
                    }
                    else
                    {
                        upkeepStatus = "每周 3 点防腐尸骸";
                        upkeepTone = "cyan";
                    }
                }

                local cemeteries = 0;
                try
                {
                    foreach (att in town.getActiveAttachedLocations())
                        if (att != null && att.getTypeID() == "attached_location.pale_cemetery")
                            ++cemeteries;
                }
                catch (e) {}

                local besieged = false;
                try { besieged = ::Conquest.isBesieged(town); } catch (e) {}
                local isHolySiege = (flags.get("PaleHolySiege") == true);
                local siegeWeakened = (flags.get("PaleSiegeWeakened") == true);
                local siegeDelayDays = ::Math.max(0, flags.getAsInt("PaleSiegeDelayUntil") - today);

                citiesOut.push({
                    name = town.getName(),
                    mode = spec.Mode,
                    modeLabel = spec.Label,
                    isMilitary = isMil,
                    reserveBonus = reserveBonus,
                    garrisonLevel = effGarrison,
                    baseGarrison = baseGarrison,
                    leaderType = leaderType,
                    leaderName = leaderName,
                    upkeepStatus = upkeepStatus,
                    upkeepTone = upkeepTone,
                    cemeteries = cemeteries,
                    besieged = besieged,
                    isHolySiege = isHolySiege,
                    siegeWeakened = siegeWeakened,
                    siegeDelayDays = siegeDelayDays
                });
            }
        }
        catch (e) {}
    }

    // 4. Pale Crusaders Faction Intel
    local crEnabled = ("isCrusadersEnabled" in this) ? this.isCrusadersEnabled() : false;
    local crStage = ("crusaderStage" in this) ? this.crusaderStage() : 0;
    local stageLabels = [
        "阶段 0 · 常规清剿（圣教哨站初现，尚未发起全境审判猎杀）",
        "阶段 1 · 净世大猎杀（圣廷开启全境通缉，高阶审判团主动追猎战团）",
        "阶段 2 · 圣廷陷落（净世圣廷已被摧毁，教团营地与巡逻上限收缩）"
    ];
    local camps = ("countCrusaderCamps" in this) ? this.countCrusaderCamps() : { Small = 0, Large = 0, Total = 0, HQ = 0 };
    local campCaps = ("crusaderCampCaps" in this) ? this.crusaderCampCaps() : { MaxTotal = 8, MaxSmall = 5, MaxLarge = 4 };
    local partyCaps = ("crusaderPartyCaps" in this) ? this.crusaderPartyCaps() : { MaxUnits = 6, MaxHunters = 0 };
    local inqActive = ("countCrusaderInquisitionUnits" in this) ? this.countCrusaderInquisitionUnits() : 0;
    local totalUnits = 0;
    try
    {
        local cfac = ("getCrusaderFaction" in this) ? this.getCrusaderFaction() : null;
        if (cfac != null)
        {
            foreach (u in cfac.getUnits())
                if (u != null && !::MSU.isNull(u) && u.isAlive())
                    ++totalUnits;
        }
    }
    catch (e) {}

    local hqObj = ("findCrusaderHQ" in this) ? this.findCrusaderHQ() : null;
    local hqData = {
        alive = (hqObj != null),
        discovered = false,
        name = "净世圣廷",
        statusText = crStage >= 2 ? "已攻破夷平" : "尚未现世（随战役进程与阶段解锁）"
    };
    if (hqObj != null)
    {
        try { hqData.name = hqObj.getName(); } catch (e) {}
        try { hqData.discovered = hqObj.isDiscovered(); } catch (e) {}
        hqData.statusText = hqData.discovered ? "已在大地图显露坐标，可随时进军攻伐" : "已在北方疆域落成，尚未被战团视野揭露";
    }

    local intensityPct = ("crusaderIntensityMult" in this) ? ::Math.round(this.crusaderIntensityMult() * 100.0) : 100;
    local lateGamePct = ("crusaderLateGameResourceMult" in this) ? ::Math.round(this.crusaderLateGameResourceMult() * 100.0) : 100;

    local oathVal = this.oath();
    return {
        oath = oathVal,
        retinue = {
            cap = this.retinueLimit(),
            hotkey = this.getPatrolCommandKeyLabel(),
            dailyCost = "巡逻队及王庭分队每日 1 点防腐尸骸 + 300 克朗",
            hireText = this.retinueHireText(),
            active = retinueActive
        },
        castles = castlesOut,
        cities = citiesOut,
        crusaders = {
            enabled = crEnabled,
            stage = crStage,
            stageLabel = (crStage >= 0 && crStage < stageLabels.len()) ? stageLabels[crStage] : stageLabels[0],
            camps = { small = camps.Small, large = camps.Large, total = camps.Total, hq = camps.HQ },
            campCaps = { maxTotal = campCaps.MaxTotal, maxSmall = campCaps.MaxSmall, maxLarge = campCaps.MaxLarge },
            patrols = totalUnits,
            inquisitionActive = inqActive,
            partyCaps = { maxUnits = partyCaps.MaxUnits, maxHunters = partyCaps.MaxHunters },
            inquisitionDefeated = this.get("InquisitionDefeated"),
            hq = hqData,
            intensityPct = intensityPct,
            lateGamePct = lateGamePct,
            avengeSanctumDone = this.ambitionDone("avenge_sanctum")
        },
        legendaries = this.uiScanCrusaderLegendaries(nowHours)
    };
};

// ---------------------------------------------------------------------------
// Camp Pages & Entry Buttons
// ---------------------------------------------------------------------------

S.soulboundInspectorPanel <- function( _event, _screen )
{
    this.LastPageHint = "INSPECT:soulbound:" + this.oath();
    _screen.Text = "锁魂者的属性、破限状态与五职业特技树。";
    return "camp";
};

S.paleHubPanel <- function( _event, _screen )
{
    this.LastPageHint = "INSPECT:dashboard:" + this.oath();
    _screen.Text = "战团状态、升阶图谱与圣教军情。";
    return "camp";
};

S.addPage("x_sb_inspect", "锁魂者档案", "camp", @(_event, _screen) S.soulboundInspectorPanel(_event, _screen), "@camp");
S.addPage("x_pale_hub", "冥府总览", "camp", @(_event, _screen) S.paleHubPanel(_event, _screen), "@camp");

local campPanelHub = S.campPanel;
S.campPanel = function( _event, _screen )
{
    // Place all read-only UI archive entries at the very top of the right-hand camp menu.
    local o = this.oath();
    if (o == this.Oath.Champion)
    {
        this.option(_screen, "检阅亡灵勇士 · 吞魂与装备", @() "@x_pet_inspect",
            "全部亡灵宠物的属性、已吞魂质与装备，以及完整的可缚之魂图鉴。");
    }
    if (o == this.Oath.Scourge)
    {
        this.option(_screen, "检阅锁魂者 · 职业与破限", @() "@x_sb_inspect",
            "全部锁魂者的属性、天赋星、破限状态与装备，以及 5 职业完整特技树。");
    }
    local hubDesc = o == this.Oath.Champion
        ? "战团状态看板（防腐秘仪/魂炉队列/倒计时/专属随从）、27 升阶分支图谱、古堡亡城驻防与净世圣教军情传奇图鉴。"
        : (o == this.Oath.Scourge
            ? "战团状态看板（防腐秘仪/魂炉队列/倒计时/术法/精炼/统领/专属随从）、古堡亡城驻防与净世圣教军情传奇图鉴。"
            : "战团状态看板（防腐秘仪/魂炉队列/倒计时/专属随从）、古堡亡城驻防与净世圣教军情传奇图鉴。");
    this.option(_screen, "冥府总览 · 看板、图谱与军情", @() "@x_pale_hub", hubDesc);
    campPanelHub.call(this, _event, _screen);
};
