local S = ::PaleSovereign;
local mod = S.Mod;

// 1.6.18 捕奴联动：本起源里俘虏（misc.hsc_captive）双击转化为常驻行尸，右键仍按捕奴 mod 招募为活人兄弟。
// 双击和右键在后端都走“使用物品”→ onUse；双击前 JS 先调 pale_markCaptiveConvert 记下物品编号（构建补丁 patches/hsc/）。
S.CaptiveConvertMark <- null;
S.CaptiveConvertKind <- "zombie";

S.takeCaptiveConvertMark <- function( _item )
{
    local mark = this.CaptiveConvertMark;
    this.CaptiveConvertMark = null;
    return mark != null && mark.ID == _item.getInstanceID() && ::Time.getRealTimeF() - mark.Time < 3.0;
};

S.convertCaptive <- function( _item )
{
    if (!this.isActive() || _item.m.HSC_Used || (::Tactical != null && ::Tactical.isActive()) || !this.hasUndeadSlot())
        return false;
    local bro = this.createUndead(this.CaptiveConvertKind);
    local maxLvl = ("HSC_ChampionRules" in ::getroottable() && "MaxRecruitLevel" in ::HSC_ChampionRules) ? ::HSC_ChampionRules.MaxRecruitLevel : 5;
    local level = _item.m.HSC_Level == null ? 1 : ::Math.min(maxLvl, ::Math.max(1, _item.m.HSC_Level));
    local execBonus = ("executionerCaptiveLevelBonus" in this) ? this.executionerCaptiveLevelBonus() : 0;
    if (execBonus > 0)
        level = ::Math.min(11, level + execBonus);
    if (level > 1)
        this.castleTrain(bro, level - 1);
    if (_item.m.HSC_ExtraPerkPoints != null && _item.m.HSC_ExtraPerkPoints > 0)
        bro.m.PerkPoints += _item.m.HSC_ExtraPerkPoints;
    if (_item.m.HSC_Champion)
    {
        bro.getFlags().set("PaleCaptiveChampion", true);
        this.ensureCaptiveChampion(bro);
    }
    bro.getSkills().update();
    bro.setHitpointsPct(1.0);
    _item.m.HSC_Used = true;
    ::World.Assets.updateFormation(true);
    return true;
};

S.useTarnishedCaptiveChampion <- function()
{
    try
    {
        if (("HSC_ChampionRules" in ::getroottable()) && ::HSC_ChampionRules != null)
            return ::HSC_ChampionRules.getSetting("TarnishedChampionRecruit", true);
    }
    catch (e) {}
    return true;
};

// Converted captive champions use Tarnished Champion (no Resolve penalty on undead) when the HSC toggle is on,
// falling back to vanilla/Reforged racial.champion when disabled. Also migrates existing saves idempotently.
S.ensureCaptiveChampion <- function( _bro )
{
    if (_bro == null || !_bro.getFlags().has("PaleCaptiveChampion"))
        return false;
    local skills = _bro.getSkills();
    local changed = false;
    if (this.useTarnishedCaptiveChampion())
    {
        if (skills.hasSkill("racial.champion"))
        {
            skills.removeByID("racial.champion");
            changed = true;
        }
        if (!skills.hasSkill("trait.hsc_tarnished_champion"))
        {
            try
            {
                skills.add(::new("scripts/skills/traits/hsc_tarnished_champion_trait"));
                changed = true;
            }
            catch (e) { ::logError("[PaleSovereign] 俘虏冠军蒙尘特质: " + e); }
        }
    }
    else
    {
        if (skills.hasSkill("trait.hsc_tarnished_champion"))
        {
            skills.removeByID("trait.hsc_tarnished_champion");
            changed = true;
        }
        if (!skills.hasSkill("racial.champion"))
        {
            try
            {
                skills.add(::new("scripts/skills/racial/champion_racial"));
                changed = true;
            }
            catch (e) { ::logError("[PaleSovereign] 俘虏冠军词条: " + e); }
        }
    }
    return changed;
};

S.syncCaptiveChampionsOnRoster <- function()
{
    if (!this.isActive())
        return 0;
    local migrated = 0;
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null)
                continue;
            if (this.ensureCaptiveChampion(bro))
            {
                bro.getSkills().update();
                if (bro.getHitpoints() > bro.getHitpointsMax())
                    bro.setHitpoints(bro.getHitpointsMax());
                ++migrated;
            }
        }
    }
    catch (e)
    {
        ::logError("[PaleSovereign] syncCaptiveChampionsOnRoster: " + e);
    }
    return migrated;
};

S.getCaptiveUsageText <- function( _isCrusader )
{
    local champNote = this.useTarnishedCaptiveChampion() ? "冠军获得蒙尘冠军" : "冠军仍为冠军";
    local maxLvl = ("HSC_ChampionRules" in ::getroottable() && "MaxRecruitLevel" in ::HSC_ChampionRules) ? ::HSC_ChampionRules.MaxRecruitLevel : 5;
    local execBonus = ("executionerCaptiveLevelBonus" in this) ? this.executionerCaptiveLevelBonus() : 0;
    local execNote = execBonus > 0 ? "（刽子手专长额外 +" + execBonus + " 级）" : "";
    local slaughterGain = ("slaughterGain" in this) ? this.slaughterGain() : 1;
    if (_isCrusader)
        return "双击：转化为常驻行尸（最高 " + maxLvl + " 级" + execNote + "；" + champNote + "）。净世圣廷俘虏宁死不屈，不可招募。立誓后可在尸骸工坊宰杀，防腐尸骸 +" + slaughterGain + "。";
    return "双击：转化为常驻行尸（最高 " + maxLvl + " 级" + execNote + "；" + champNote + "）。右键：招募为活人兄弟（最高 " + maxLvl + " 级）。立誓后可在尸骸工坊宰杀，防腐尸骸 +" + slaughterGain + "。";
};

S.isCrusaderCaptive <- function( _item )
{
    try
    {
        return ("HSC_BgExt" in ::getroottable()) && ::HSC_BgExt != null && ("isPaleCrusaderCaptive" in ::HSC_BgExt) && ::HSC_BgExt.isPaleCrusaderCaptive(_item);
    }
    catch (e) {}
    return false;
};

mod.hook("scripts/ui/screens/character/character_screen", function(q)
{
    q.pale_markCaptiveConvert <- function( _itemId )
    {
        S.CaptiveConvertMark = { ID = _itemId, Time = ::Time.getRealTimeF() };
        return true;
    };
});

mod.hook("scripts/items/misc/hsc_captive_item", function(q)
{
    q.onUse = @(__original) function( _actor, _item = null )
    {
        if (S.takeCaptiveConvertMark(this) && S.isActive())
            return S.convertCaptive(this);
        if (S.isCrusaderCaptive(this))
            return false;
        return __original(_actor, _item);
    };

    q.HSC_buildDescription = @(__original) function()
    {
        local desc = __original();
        if (!S.isActive() || this.HSC_isEN())
            return desc;
        local cut = desc.find("双击（或右键使用）");
        if (cut == null)
            return desc;
        local trimmed = desc.slice(0, cut);
        while (trimmed.len() > 0 && (trimmed[trimmed.len() - 1] == '\n' || trimmed[trimmed.len() - 1] == '\r' || trimmed[trimmed.len() - 1] == ' '))
            trimmed = trimmed.slice(0, trimmed.len() - 1);
        return trimmed;
    };

    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (!S.isActive() || this.HSC_isEN())
            return ret;
        foreach (row in ret)
            if ("id" in row && row.id == 65)
                row.text = "使用方式：" + S.getCaptiveUsageText(S.isCrusaderCaptive(this));
        if (!S.hasUndeadSlot())
            ret.push({ id = 67, type = "hint", icon = "ui/icons/warning.png", text = "常驻亡灵已达上限或战团已满，现在无法转化。" });
        return ret;
    };
});

// Manhunter living craft: +5% in-battle capture chance (normal & netted) and suppress captive riot/escape events.
if ("HumanSlaveCapture" in ::getroottable() && ::HumanSlaveCapture != null && "getCfg" in ::HumanSlaveCapture && !("PaleManhunterWrapped" in ::HumanSlaveCapture))
{
    ::HumanSlaveCapture.PaleManhunterWrapped <- true;
    local origHscGetCfg = ::HumanSlaveCapture.getCfg;
    ::HumanSlaveCapture.getCfg = function( _id, _default )
    {
        local val = origHscGetCfg.call(this, _id, _default);
        if ((_id == "CaptureChance" || _id == "NetCaptureChance")
            && ::Tactical != null && ::Tactical.isActive()
            && S.isActive() && ("manhunterCaptureBonus" in S))
        {
            local bonus = S.manhunterCaptureBonus();
            if (bonus > 0 && (typeof val == "integer" || typeof val == "float"))
                return ::Math.min(100, val + bonus);
        }
        return val;
    };
}

foreach (evScript in ["scripts/events/events/hsc_event_03_night_of_riot", "scripts/events/events/hsc_event_08_torn_shackles"])
{
    mod.hook(evScript, function(q)
    {
        q.onUpdateScore = @(__original) function()
        {
            if (S.isActive() && ("hasCraft" in S) && S.hasCraft("manhunter"))
            {
                this.m.Score = 0;
                return;
            }
            return __original();
        };
    });
}
