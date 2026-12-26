// Flight System Tactical & Camp UI Backend (§7.7.1–§7.7.5).
// Loaded in Late queue after mounts_ui.nut, flight.nut, flight_hooks.nut, flight_charge.nut, and flight_visuals.nut.
// Follows P1 Freeze Contract: wraps existing Mounts / Mounts.UI functions externally without editing mounts*.nut,
// and delegates all flight math exclusively to ::PaleSovereign.Flight (single source of truth).
local S = ::PaleSovereign;
local M = S.Mounts;
local U = M.UI;
local mod = S.Mod;

local FU = {
    Version = 1,
    WarnColor = "#e2b448",
    LastInvalidChargePreviewTileID = -1
};
U.Flight <- FU;

// ---------------------------------------------------------------------------
// 1. Safe Helpers & Single-Source-of-Truth Bridge to ::PaleSovereign.Flight
// ---------------------------------------------------------------------------

FU.F <- function()
{
    return ("Flight" in S && S.Flight != null) ? S.Flight : null;
};

FU.unwrap <- function( _obj )
{
    if (_obj == null || ::MSU.isNull(_obj))
        return null;
    return _obj instanceof ::WeakTableRef ? _obj.get() : _obj;
};

FU.colorWarn <- function( _text )
{
    return ::Const.UI.getColorized(_text, this.WarnColor);
};

FU.isEnabled <- function()
{
    local F = this.F();
    if (F != null && "isEnabled" in F)
    {
        try { return F.isEnabled() == true; } catch (e) {}
    }
    try
    {
        if ("MSU" in S && S.MSU != null && S.MSU.ModSettings != null && S.MSU.ModSettings.hasSetting("PaleFlight_Enabled"))
            return S.MSU.ModSettings.getSetting("PaleFlight_Enabled").getValue() == true;
    }
    catch (e2) {}
    return false;
};

// Catalog-level check (always active even when PaleFlight_Enabled is false, so the 37 ground mounts
// keep their exact sorted atlas indices in mpShowcase whenever flying mounts are registered).
FU.isCatalogFlyingFamily <- function( _famID )
{
    if (typeof _famID != "string" || _famID == "")
        return false;
    local F = this.F();
    if (F != null && "isFlyingFamily" in F)
    {
        try { return F.isFlyingFamily(_famID) == true; } catch (e) {}
    }
    if (_famID in M.Families)
    {
        local fam = M.Families[_famID];
        if ("IsFlying" in fam && fam.IsFlying)
            return true;
    }
    return false;
};

FU.isCatalogFlyingMount <- function( _mountID )
{
    if (typeof _mountID != "string" || _mountID == "")
        return false;
    local F = this.F();
    if (F != null && "isFlyingMount" in F)
    {
        try { return F.isFlyingMount(_mountID) == true; } catch (e) {}
    }
    if (_mountID in M.Mounts)
    {
        local def = M.Mounts[_mountID];
        if (("IsFlying" in def && def.IsFlying) || this.isCatalogFlyingFamily(def.Family))
            return true;
    }
    return false;
};

FU.isCatalogWingArmor <- function( _armorID )
{
    if (typeof _armorID != "string" || !(_armorID in M.Armors))
        return false;
    local def = M.Armors[_armorID];
    if ("IsWingArmor" in def && def.IsWingArmor)
        return true;
    if (def.Families.len() == 0)
        return false;
    foreach (fid in def.Families)
        if (!this.isCatalogFlyingFamily(fid))
            return false;
    return true;
};

FU.isAirborne <- function( _actor )
{
    local actor = this.unwrap(_actor);
    local F = this.F();
    if (actor == null || F == null || !this.isEnabled() || !("isAirborne" in F))
        return false;
    try { return F.isAirborne(actor) == true; } catch (e) { return false; }
};

FU.isFlyingRider <- function( _actor )
{
    local actor = this.unwrap(_actor);
    local F = this.F();
    if (actor == null || F == null || !this.isEnabled() || !("isFlyingRider" in F))
        return false;
    try { return F.isFlyingRider(actor) == true; } catch (e) { return false; }
};

FU.isSoloFlyer <- function( _actor )
{
    local actor = this.unwrap(_actor);
    local F = this.F();
    if (actor == null || F == null || !this.isEnabled() || !("isSoloFlyer" in F))
        return false;
    try { return F.isSoloFlyer(actor) == true; } catch (e) { return false; }
};

FU.isFlyer <- function( _actor )
{
    local actor = this.unwrap(_actor);
    local F = this.F();
    if (actor == null || F == null || !this.isEnabled() || !("isFlyer" in F))
        return false;
    try { return F.isFlyer(actor) == true; } catch (e) { return false; }
};

FU.hasWingInjury <- function( _actor )
{
    local actor = this.unwrap(_actor);
    local F = this.F();
    if (actor == null || F == null || !("hasWingInjury" in F))
        return false;
    try { return F.hasWingInjury(actor) == true; } catch (e) { return false; }
};

FU.hasFlyerOnField <- function()
{
    if (!this.isEnabled() || !U.isInCombat())
        return false;
    local F = this.F();
    if (F == null)
        return false;
    if ("anyAirborne" in F)
    {
        try { if (F.anyAirborne()) return true; } catch (e) {}
    }
    try
    {
        foreach (faction in ::Tactical.Entities.getAllInstances())
            foreach (ent in faction)
                if (ent != null && !::MSU.isNull(ent) && ent.isAlive() && !ent.isDying() && ent.isPlacedOnMap() && this.isFlyer(ent))
                    return true;
    }
    catch (e2) {}
    return false;
};

FU.tooltipContains <- function( _tooltip, _substr )
{
    if (typeof _tooltip != "array" || typeof _substr != "string" || _substr == "")
        return false;
    foreach (entry in _tooltip)
    {
        if (typeof entry == "table" && ("text" in entry) && typeof entry.text == "string" && entry.text.find(_substr) != null)
            return true;
    }
    return false;
};

FU.isNetOrWebSkill <- function( _skillID )
{
    if (typeof _skillID != "string")
        return false;
    return _skillID == "actives.throw_net"
        || _skillID == "actives.pale_mount_web"
        || _skillID.find("throw_net") != null;
};

// ---------------------------------------------------------------------------
// 2. MSU Settings Registration (§7.7.4 #18 & §8.2 — PaleFlight_Enabled false in P1-P2)
// ---------------------------------------------------------------------------

FU.registerSettings <- function()
{
    local F = this.F();
    if (F != null && "registerSettings" in F)
    {
        try { F.registerSettings(); } catch (e) {}
    }
    try
    {
        if (!("MSU" in S) || S.MSU == null || S.MSU.ModSettings == null)
            return;
        local page = null;
        try { page = S.MSU.ModSettings.getPage("Mounts"); } catch (e0) { page = null; }
        if (page == null)
            page = S.MSU.ModSettings.addPage("Mounts", "骑兵系统");

        if (!S.MSU.ModSettings.hasSetting("PaleFlight_Enabled"))
            page.addBooleanSetting("PaleFlight_Enabled", false,
                "飞行系统",
                "关闭后不再刷新飞行单位；已有的飞行坐骑保留，按落地姿态作战");
        if (!S.MSU.ModSettings.hasSetting("PaleFlight_Bob"))
            page.addBooleanSetting("PaleFlight_Bob", true,
                "空中浮沉动画",
                "关闭后腾空单位停在固定高度，适合容易头晕或电脑较慢的玩家");
        if (!S.MSU.ModSettings.hasSetting("PaleFlight_FX"))
            page.addBooleanSetting("PaleFlight_FX", true,
                "飞行特效",
                "关闭羽毛、余烬、霜屑和俯冲拖影；投影和姿态图标不受影响");
    }
    catch (e2)
    {
        ::logWarning("[PaleSovereign][FlightUI] registerSettings error: " + e2);
    }
};
FU.registerSettings();

// ---------------------------------------------------------------------------
// 3. #1 Tactical Flight Bar & Mount Fatigue Preview (§7.7.3 ① & ⑩)
// ---------------------------------------------------------------------------

FU.buildFlightBarSnapshot <- function( _actor, _previewMountFat = null )
{
    local actor = this.unwrap(_actor);
    local F = this.F();
    if (actor == null || F == null || !this.isEnabled() || !M.isMounted(actor) || !this.isFlyingRider(actor))
        return null;
    local state = M.getState(actor);
    if (state == null || !state.Riding)
        return null;

    local airborne = this.isAirborne(actor);
    local wingInj = this.hasWingInjury(actor);
    local fat = _previewMountFat != null ? _previewMountFat : state.MountFat;
    local fatMax = state.MountFatMax;
    local hoverFat = ("getHoverFatigue" in F) ? F.getHoverFatigue(actor) : 0;

    local lockInfo = ("getStanceLockState" in F) ? F.getStanceLockState(actor) : null;
    local cdLeft = (lockInfo != null && "CooldownLeft" in lockInfo) ? lockInfo.CooldownLeft
        : (("getStanceCooldownLeft" in F) ? F.getStanceCooldownLeft(actor) : 0);
    local landLockLeft = (lockInfo != null && "LandLockLeft" in lockInfo) ? lockInfo.LandLockLeft
        : (("getLandLockTurnsLeft" in F) ? F.getLandLockTurnsLeft(actor) : 0);
    local canDive = (lockInfo != null && "CanDive" in lockInfo) ? lockInfo.CanDive
        : (("canDiveChargeThisTurn" in F) ? F.canDiveChargeThisTurn(actor) : airborne);

    local stanceIcon = airborne
        ? "ui/icons/pale_stance_airborne.png"
        : (wingInj ? "ui/icons/pale_stance_wing_injury.png" : "ui/icons/pale_stance_grounded.png");

    local airborneEffID = ("AirborneID" in F) ? F.AirborneID : "effects.pale_airborne";
    local wingEffID = ("WingInjuryID" in F) ? F.WingInjuryID : "effects.pale_wing_injury";
    local tooltipEff = M.RacialID;
    try
    {
        local skills = actor.getSkills();
        if (airborne && skills.hasSkill(airborneEffID))
            tooltipEff = airborneEffID;
        else if (wingInj && skills.hasSkill(wingEffID))
            tooltipEff = wingEffID;
    }
    catch (eTip) {}

    local midText = "";
    local midState = "normal";
    local lockText = "";
    local lockState = "normal";

    if (airborne)
    {
        local turns = ("getHoverTurnsLeft" in F) ? F.getHoverTurnsLeft(actor, fat) : 0;
        if (turns == null || turns <= 0)
        {
            midText = "下回合力竭迫降";
            midState = "danger";
        }
        else
        {
            midText = "还能滞空 " + turns + " 回合（每回合 " + hoverFat + "）";
            midState = turns == 1 ? "warn" : "normal";
        }

        local waitLand = ::Math.max(landLockLeft, cdLeft);
        if (waitLand > 0)
        {
            lockText = waitLand + " 回合后能落地";
            lockState = "warn";
        }
        else
        {
            lockText = "可落地";
            lockState = "ready";
        }
    }
    else
    {
        local postTurns = 0;
        if (fat == state.MountFat && ("getPostTakeOffHoverTurns" in F))
        {
            postTurns = F.getPostTakeOffHoverTurns(actor);
        }
        else if ("getHoverTurnsLeft" in F && "getTakeOffFatigue" in F)
        {
            local afterTakeOff = ::Math.min(fatMax, fat + F.getTakeOffFatigue(actor));
            local tVal = F.getHoverTurnsLeft(actor, afterTakeOff);
            postTurns = tVal != null ? tVal : 0;
        }
        if (postTurns == null || postTurns < 0)
            postTurns = 0;
        midText = "起飞后约能滞空 " + postTurns + " 回合";
        midState = postTurns < 2 ? "warn" : "normal";

        if (wingInj)
        {
            lockText = "翼伤，飞不起来";
            lockState = "danger";
        }
        else if (cdLeft > 0)
        {
            lockText = cdLeft + " 回合后能起飞";
            lockState = "warn";
        }
        else
        {
            lockText = "可起飞";
            lockState = "ready";
        }
    }

    local chargeSk = actor.getSkills().getSkillByID(M.ChargeID);
    local chargeCD = chargeSk == null ? -1 : M.chargeCooldownLeft(state, actor);
    local chargeCost = chargeSk == null ? 0 : chargeSk.getMountFatigueCost();
    local tired = (fatMax - fat) < chargeCost;
    local chargeText = "";
    local chargeState = "";
    if (chargeCD > 0)
    {
        chargeText = chargeCD + "回合后冲";
    }
    else if (chargeCD == 0)
    {
        if (tired)
        {
            chargeText = "太累难冲";
            chargeState = "tired";
        }
        else if (airborne)
        {
            if (canDive)
            {
                chargeText = "可俯冲";
                chargeState = "ready";
            }
            else
            {
                chargeText = "下回合俯冲";
                chargeState = "warn";
            }
        }
        else
        {
            chargeText = "冲锋就绪";
            chargeState = "ready";
        }
    }

    local wingExempt = (state.Rider == "spectral");
    local nextFat = fat + hoverFat;
    local upkeepExceeds = airborne && (nextFat > fatMax);
    local upkeepPct = (airborne && fatMax > 0)
        ? ::Math.min(100, ::Math.max(0, ::Math.round(nextFat * 100.0 / fatMax).tointeger()))
        : 0;

    return {
        active = true,
        stance = airborne ? "airborne" : "grounded",
        stanceIcon = stanceIcon,
        tooltipEffect = tooltipEff,
        midText = midText,
        midState = midState,
        lockText = lockText,
        lockState = lockState,
        showWingTick = !wingExempt,
        wingThresholdPct = 35,
        showUpkeepTick = airborne,
        upkeepPct = upkeepPct,
        upkeepExceeds = upkeepExceeds,
        chargeText = chargeText,
        chargeState = chargeState
    };
};

local origMountBarData = M.mountBarData;
M.mountBarData = function( _actor )
{
    local ret = origMountBarData.call(this, _actor);
    if (ret != null && FU.isFlyingRider(_actor))
        ret.flight <- FU.buildFlightBarSnapshot(_actor, ret.fatigue);
    return ret;
};

local origPreviewMountFatigue = M.previewMountFatigue;
M.previewMountFatigue = function( _actor, _costs )
{
    local state = this.getState(_actor);
    if (state != null && _costs != null)
    {
        if (("SkillID" in _costs) && _costs.SkillID == "actives.recover" && FU.isAirborne(_actor))
            return state.MountFat;
        if ("PaleMountCost" in _costs)
            return ::Math.min(state.MountFatMax, state.MountFat + _costs.PaleMountCost);
    }
    return origPreviewMountFatigue.call(this, _actor, _costs);
};

mod.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q)
{
    q.setActiveEntityCostsPreview = @(__original) function( _costsPreview )
    {
        local active = this.getActiveEntity();
        if (_costsPreview != null && active != null && M.isMounted(active) && FU.isFlyingRider(active))
        {
            if (this.m.ActiveEntityCostsPreview == null)
                this.m.ActiveEntityCostsPreview = {};
            local previewFat = M.previewMountFatigue(active, _costsPreview);
            this.m.ActiveEntityCostsPreview.paleFlightPreview <- FU.buildFlightBarSnapshot(active, previewFat);
        }
        else if (this.m.ActiveEntityCostsPreview != null && ("paleFlightPreview" in this.m.ActiveEntityCostsPreview))
        {
            delete this.m.ActiveEntityCostsPreview.paleFlightPreview;
        }
        return __original(_costsPreview);
    };
});

// ---------------------------------------------------------------------------
// 4. #7 Unit Hover Tooltip Line (M.riderLine & player.getTooltip, §7.7.3 ⑦)
// ---------------------------------------------------------------------------

local origRiderLine = M.riderLine;
M.riderLine = function( _actor )
{
    local actor = FU.unwrap(_actor);
    local F = FU.F();
    if (actor == null || F == null || !FU.isEnabled() || !FU.isFlyer(actor))
        return origRiderLine.call(this, _actor);

    local wingInj = FU.hasWingInjury(actor);
    local cdLeft = ("getStanceCooldownLeft" in F) ? F.getStanceCooldownLeft(actor) : 0;

    if (FU.isSoloFlyer(actor))
    {
        local soloText = "";
        if (FU.isAirborne(actor))
            soloText = "腾空，不会力竭";
        else if (wingInj)
            soloText = "已落地";
        else if (cdLeft > 0)
            soloText = "已落地，" + cdLeft + " 回合后能再起飞";
        else
            soloText = "已落地，可以起飞";

        if (wingInj)
            soloText += " · " + ::MSU.Text.colorNegative("翼伤：落地后飞不起来");
        return soloText;
    }

    local baseLine = origRiderLine.call(this, actor);
    if (baseLine == null)
        return null;

    if (FU.isAirborne(actor))
    {
        local turns = ("getHoverTurnsLeft" in F) ? F.getHoverTurnsLeft(actor) : 0;
        if (turns == null) turns = 0;
        local isEnemy = !actor.isPlayerControlled() && !actor.isAlliedWithPlayer();
        if (isEnemy && turns <= 1)
            baseLine += "；腾空，快飞不动了";
        else
            baseLine += "；腾空，还能滞空 " + turns + " 回合";
    }
    else
    {
        if (wingInj)
            baseLine += "；已落地";
        else if (cdLeft > 0)
            baseLine += "；已落地，" + cdLeft + " 回合后能再起飞";
        else
            baseLine += "；已落地，可以起飞";
    }

    if (wingInj)
        baseLine += " · " + ::MSU.Text.colorNegative("翼伤：落地后飞不起来");
    return baseLine;
};

// Guard player.getTooltip in case ModMaxiTooltips replaces player.getTooltip without chaining actor.getTooltip.
mod.hook("scripts/entity/tactical/player", function(q)
{
    q.getTooltip = @(__original) function( _targetedWithSkill = null )
    {
        local ret = __original(_targetedWithSkill);
        if (typeof ret != "array" || !this.isPlacedOnMap() || !this.isDiscovered() || this.isHiddenToPlayer())
            return ret;
        foreach (entry in ret)
            if (typeof entry == "table" && ("id" in entry) && entry.id == 90)
                return ret;
        local line = M.riderLine(this);
        if (line == null)
            return ret;
        local at = ret.len();
        foreach (i, entry in ret)
            if (typeof entry == "table" && ("type" in entry) && entry.type == "progressbar")
                at = i + 1;
        ret.insert(at, { id = 90, type = "text", icon = "ui/icons/special.png", text = line });
        return ret;
    };
});

// ---------------------------------------------------------------------------
// 5. #2, #5, #8, #10 Skill Tooltips, All 4 Recover Places & Fly-Over Selection
// ---------------------------------------------------------------------------

// Recover Place #1: scripts/skills/actives/recover_skill tooltip (§7.7.3 ⑩)
mod.hook("scripts/skills/actives/recover_skill", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local c = this.getContainer();
        if (c == null || ::MSU.isNull(c) || typeof ret != "array")
            return ret;
        local actor = FU.unwrap(c.getActor());
        if (actor == null || !FU.isAirborne(actor))
            return ret;

        if (M.isMounted(actor))
        {
            local replaced = false;
            foreach (entry in ret)
            {
                if (typeof entry == "table" && (("id" in entry && entry.id == 22) || ("text" in entry && typeof entry.text == "string" && entry.text.find("骑乘时坐骑累积疲劳一并减半") != null)))
                {
                    entry.icon <- "ui/tooltips/warning.png";
                    entry.text <- FU.colorWarn("在空中只减自己的疲劳，坐骑要落地才歇得过来");
                    replaced = true;
                }
            }
            if (!replaced)
                ret.push({ id = 22, type = "text", icon = "ui/tooltips/warning.png", text = FU.colorWarn("在空中只减自己的疲劳，坐骑要落地才歇得过来") });
        }
        else if (FU.isSoloFlyer(actor) && !FU.tooltipContains(ret, "在空中不能用"))
        {
            ret.push({ id = 90, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("在空中不能用") });
        }
        return ret;
    };
});

// Recover Place #2: scripts/skills/racial/pale_mounted_racial tooltip (§7.7.3 ⑩)
mod.hook("scripts/skills/racial/pale_mounted_racial", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local actor = FU.unwrap(this.getRider());
        if (actor == null || typeof ret != "array" || !FU.isAirborne(actor))
            return ret;
        local F = FU.F();
        local hoverFat = (F != null && "getHoverFatigue" in F) ? F.getHoverFatigue(actor) : 0;
        local loadWeight = M.getLoadWeight(actor);

        foreach (entry in ret)
        {
            if (typeof entry != "table" || !("text" in entry) || typeof entry.text != "string")
                continue;
            if (entry.text.find("坐骑疲劳恢复") != null)
            {
                entry.text = "坐骑在空中不恢复疲劳，每回合付滞空费 " + ::MSU.Text.colorNegative("" + hoverFat) + "（总负重 " + loadWeight + "）";
            }
            else if (entry.text.find("远程防御 ") == 0)
            {
                entry.text = "远程防御 " + ::MSU.Text.colorNegative("−20") + "（腾空展翼），移动仅耗坐骑疲劳（骑手 0 耗）";
            }
        }
        return ret;
    };
});

// Bogged status hidden while airborne (§7.7.3 ⑩)
mod.hook("scripts/skills/effects/pale_mounted_bogged_effect", function(q)
{
    q.isHidden = @(__original) function()
    {
        local c = this.getContainer();
        if (c != null && !::MSU.isNull(c) && FU.isAirborne(c.getActor()))
            return true;
        return __original();
    };
});

// Spearwall active & status tooltip flight line (§7.7.3 ⑩)
mod.hook("scripts/skills/actives/spearwall", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
        if (typeof ret == "array" && (actor == null || !M.isMounted(actor)) && FU.hasFlyerOnField() && !FU.tooltipContains(ret, "拦不住从头顶飞过的"))
            ret.push({ id = 92, type = "text", icon = "ui/icons/special.png", text = "拦不住从头顶飞过的，但俯冲落在矛墙前承伤 " + ::MSU.Text.colorPositive("×2.00") });
        return ret;
    };
});

mod.hook("scripts/skills/effects/spearwall_effect", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (typeof ret == "array" && FU.hasFlyerOnField() && !FU.tooltipContains(ret, "拦不住从头顶飞过的"))
            ret.push({ id = 92, type = "text", icon = "ui/icons/special.png", text = "拦不住从头顶飞过的，但俯冲落在矛墙前承伤 " + ::MSU.Text.colorPositive("×2.00") });
        return ret;
    };
});

// Throw Net & Spider Web tooltip flight line (§7.7.3 ⑩)
foreach (netScript in ["throw_net", "pale_mount_web"])
{
    mod.hook("scripts/skills/actives/" + netScript, function(q)
    {
        q.getTooltip = @(__original) function()
        {
            local ret = __original();
            if (typeof ret == "array" && FU.hasFlyerOnField() && !FU.tooltipContains(ret, "能把空中目标拽下来"))
                ret.push({ id = 92, type = "text", icon = "ui/icons/special.png", text = "能把空中目标拽下来（对空走远程命中检定，命中强制坠落并受高空坠落伤；巨型飞兽免疫）" });
            return ret;
        };
    });
}

// Charge, Spectral Charge & Wheel About flight tooltip notes (§7.7.3 ⑩)
mod.hook("scripts/skills/actives/pale_mounted_charge", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local c = this.getContainer();
        if (typeof ret != "array" || c == null || ::MSU.isNull(c) || this.isHidden())
            return ret;
        local actor = FU.unwrap(c.getActor());
        local F = FU.F();
        local state = M.getState(actor);
        if (actor == null || F == null || state == null || !FU.isFlyingRider(actor))
            return ret;

        local isSpectral = false;
        try { isSpectral = this.m.SpectralPhase == true; } catch (e0) {}
        if (FU.isAirborne(actor))
        {
            local diveMult = ("getRamMult" in F) ? F.getRamMult(state.Family.ID, "dive") : 1.0;
            local canDive = ("canDiveChargeThisTurn" in F) ? F.canDiveChargeThisTurn(actor) : true;
            if (!FU.tooltipContains(ret, "空中发动"))
                ret.push({ id = 84, type = "text", icon = "ui/icons/action_points.png", text = "空中发动：相比地面冲锋额外 " + ::MSU.Text.colorNegative("+1") + " 行动点，可飞越树木、石墙、深水与地面单位" });
            if (canDive)
            {
                local diveText = isSpectral
                    ? "对地面目标为「俯冲」：仅命中所选目标（途经不伤地面），结算后强制落地并进入 2 回合起飞冷却"
                    : ("对地面目标为「俯冲」：冲撞段 " + ::MSU.Text.colorPositive(format("×%.2f", diveMult)) + "，结算后强制落地并进入 2 回合起飞冷却；对空中目标保持飞行姿态");
                if (!FU.tooltipContains(ret, "强制落地"))
                    ret.push({ id = 85, type = "text", icon = "ui/icons/special.png", text = diveText });
            }
            else if (!FU.tooltipContains(ret, "下回合才能俯冲"))
            {
                ret.push({ id = 85, type = "text", icon = "ui/tooltips/warning.png", text = FU.colorWarn("本回合刚起飞，下回合才能俯冲（本回合仍可对空中目标发动空中冲锋）") });
            }
        }
        else if (!isSpectral)
        {
            local grdMult = ("getRamMult" in F) ? F.getRamMult(state.Family.ID, "grounded") : 0.75;
            if (!FU.tooltipContains(ret, "落地冲撞"))
                ret.push({ id = 85, type = "text", icon = "ui/icons/special.png", text = "落地冲撞段倍率 " + ::MSU.Text.colorNegative(format("×%.2f", grdMult)) + "（最远 3 格，落地后不能冲锋空中目标）" });
        }
        return ret;
    };
});

mod.hook("scripts/skills/actives/pale_wheel_about", function(q)
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        local actor = FU.unwrap(this.getRider());
        if (typeof ret == "array" && actor != null && FU.isAirborne(actor) && !FU.tooltipContains(ret, "保持飞行姿态"))
            ret.push({ id = 85, type = "text", icon = "ui/icons/special.png", text = "空中回马：中间格可飞越树木、石墙与地面单位，脱离至空中敌方控制区外并保持飞行姿态" });
        return ret;
    };
});

// Companions Unleash tooltip hook (must run in AfterHooks after mod_AC per guide §1.3)
FU.isFlyingCompanionItem <- function( _item )
{
    local item = this.unwrap(_item);
    if (item == null || !this.isEnabled())
        return false;
    local F = this.F();
    if (F != null && "isFlyingCompanionItem" in F)
    {
        try { return F.isFlyingCompanionItem(item) == true; } catch (e) {}
    }
    // Check flying-mounted coffin record
    try
    {
        if ("Coffins" in M && M.Coffins != null && "getMountSummary" in M.Coffins)
        {
            local sum = M.Coffins.getMountSummary(item);
            if (typeof sum == "table")
            {
                local rec = ("ActiveRecord" in sum) ? sum.ActiveRecord : (("Record" in sum) ? sum.Record : null);
                local rides = ("Rides" in sum) ? sum.Rides : (rec != null && ("Rides" in rec) ? rec.Rides : true);
                if (rec != null && rides && !rec.Wreck && rec.Dur > 0 && this.isCatalogFlyingMount(rec.Mount))
                    return true;
            }
        }
    }
    catch (e2) {}
    try
    {
        local packed = item.m.PaleCoffinMount;
        if (typeof packed == "string" && packed != "")
        {
            local rec2 = M.unpack(packed);
            if (rec2 != null && rec2.Rides && !rec2.Wreck && rec2.Dur > 0 && this.isCatalogFlyingMount(rec2.Mount))
                return true;
        }
    }
    catch (e3) {}
    // Check solo flying beast companion script
    try
    {
        local script = "";
        try { script = item.getScript(); } catch (eS0) {}
        if (F != null && "isFlyingEntityScript" in F && script != "" && F.isFlyingEntityScript(script))
            return true;
    }
    catch (e4) {}
    return false;
};

local hookUnleashTooltip = function( q )
{
    q.getTooltip = @(__original) function()
    {
        local ret = __original();
        if (typeof ret != "array" || !FU.isEnabled())
            return ret;
        local c = this.getContainer();
        local actor = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
        local petItem = null;
        try { petItem = ("getUnleashPetItem" in this) ? FU.unwrap(this.getUnleashPetItem(actor)) : null; } catch (eU) { petItem = null; }
        if (petItem == null)
        {
            try { petItem = FU.unwrap(this.m.Item); } catch (e0) { petItem = null; }
        }
        local petFlies = FU.isFlyingCompanionItem(petItem);
        if (petFlies && !FU.tooltipContains(ret, "放出即腾空"))
            ret.push({ id = 92, type = "text", icon = "ui/icons/special.png", text = "放出即腾空，当回合可以俯冲" });
        else if (!petFlies && actor != null && FU.isAirborne(actor) && !FU.tooltipContains(ret, "在空中不能"))
            ret.push({ id = 93, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("在空中不能用") });
        return ret;
    };
};

if (::Hooks.hasMod("mod_AC"))
{
    mod.hook("scripts/companions/onequip/companions_unleash", hookUnleashTooltip);
}
if (::Hooks.hasMod("mod_bg_unique_perks"))
{
    mod.hook("scripts/skills/actives/bgp_unleash_pet", hookUnleashTooltip);
}

// #2 Stance skill tooltip guarantees & #5 Fly-Over tile selection / cost preview
FU.countGroundZoCEnemiesAdjacent <- function( _actor )
{
    local actor = this.unwrap(_actor);
    if (actor == null || !actor.isPlacedOnMap())
        return 0;
    local tile = actor.getTile(), cnt = 0;
    for (local d = 0; d < 6; ++d)
    {
        if (!tile.hasNextTile(d)) continue;
        local nt = tile.getNextTile(d);
        if (!nt.IsOccupiedByActor) continue;
        local other = nt.getEntity();
        if (other != null && other.isAlive() && !other.isDying() && !other.isAlliedWith(actor)
            && !this.isAirborne(other) && other.hasZoneOfControl())
            ++cnt;
    }
    return cnt;
};

FU.hasAnyRedBlockLine <- function( _tooltip )
{
    if (typeof _tooltip != "array")
        return false;
    foreach (entry in _tooltip)
    {
        if (typeof entry != "table" || !("text" in entry) || typeof entry.text != "string")
            continue;
        if (("icon" in entry && entry.icon == "ui/tooltips/warning.png") && entry.text.find(::Const.UI.Color.NegativeValue) != null)
            return true;
    }
    return false;
};

FU.computeFirstTakeOffBlock <- function( _actor, _skill )
{
    local actor = this.unwrap(_actor);
    if (actor == null) return null;
    local F = this.F();
    if (F != null && "getTakeOffBlock" in F)
    {
        local b = F.getTakeOffBlock(actor);
        if (b != null && b != "") return b;
    }
    if (this.hasWingInjury(actor))
        return "翼伤，修好前飞不起来";
    local props = actor.getCurrentProperties();
    if (props != null && props.IsRooted)
        return "被定住了";
    local grdAdj = this.countLayerHostilesAround(actor, actor.isPlacedOnMap() ? actor.getTile() : null, false);
    if (grdAdj >= 3)
        return "贴身敌人有 " + grdAdj + " 个";
    local cd = (F != null && "getStanceCooldownLeft" in F) ? F.getStanceCooldownLeft(actor) : 0;
    if (cd > 0)
        return "还需 " + cd + " 回合";
    if (this.isFlyingRider(actor))
    {
        local needFat = (F != null && "getTakeOffFatigue" in F) ? F.getTakeOffFatigue(actor) : 10;
        if (M.getMountFatigueAvailable(actor) < needFat)
            return "坐骑太累";
    }
    if (_skill != null && actor.getActionPoints() < _skill.getActionPointCost())
        return "行动点不够";
    return null;
};

FU.computeFirstLandBlock <- function( _actor, _skill )
{
    local actor = this.unwrap(_actor);
    if (actor == null) return null;
    local F = this.F();
    if (F != null && "getLandBlock" in F)
    {
        local b = F.getLandBlock(actor);
        if (b != null && b != "") return b;
    }
    local lockLeft = (F != null && "getLandLockTurnsLeft" in F) ? F.getLandLockTurnsLeft(actor) : 0;
    if (lockLeft > 0)
        return "起飞后第 3 回合才能落地（还差 " + lockLeft + " 回合）";
    local cd = (F != null && "getStanceCooldownLeft" in F) ? F.getStanceCooldownLeft(actor) : 0;
    if (cd > 0)
        return "还需 " + cd + " 回合";
    if (_skill != null && actor.getActionPoints() < _skill.getActionPointCost())
        return "行动点不够";
    return null;
};

FU.computeFirstPassUnderBlock <- function( _actor )
{
    local actor = this.unwrap(_actor);
    if (actor == null || !actor.isPlacedOnMap()) return null;
    local props = actor.getCurrentProperties();
    if (props != null && props.IsRooted)
        return "被定住了";
    local F = this.F();
    if (F == null || !("getPassUnderPlan" in F))
        return null;
    local origin = actor.getTile();
    local anyExitRoom = false;
    local anyAffordable = false;
    for (local d = 0; d < 6; ++d)
    {
        if (!origin.hasNextTile(d)) continue;
        local nt = origin.getNextTile(d);
        if (!nt.IsOccupiedByActor || !this.isAirborne(nt.getEntity())) continue;
        local cur = nt;
        for (local step = 1; step <= 2; ++step)
        {
            if (!cur.hasNextTile(d)) break;
            local exitTile = cur.getNextTile(d);
            if (exitTile.IsOccupiedByActor && this.isAirborne(exitTile.getEntity()) && step == 1)
            {
                cur = exitTile;
                continue;
            }
            if (exitTile.IsEmpty && exitTile.Type != ::Const.Tactical.TerrainType.Impassable && exitTile.Type != ::Const.Tactical.TerrainType.DeepWater)
            {
                anyExitRoom = true;
                local p = F.getPassUnderPlan(actor, exitTile);
                if (typeof p == "table" && ("Valid" in p) && p.Valid)
                    anyAffordable = true;
            }
            break;
        }
    }
    if (!anyExitRoom)
        return "对面那格站不下";
    if (!anyAffordable)
        return "行动点不够";
    return null;
};

FU.installFlightSkillUIHooks <- function()
{
    // 1) Take Off (起飞) — §7.7.3 ②
    mod.hook("scripts/skills/actives/pale_take_off", function(q)
    {
        q.getTooltip = @(__original) function()
        {
            local ret = __original();
            if (typeof ret != "array") return ret;
            local c = this.getContainer();
            local actor = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
            local F = FU.F();
            if (actor == null || F == null) return ret;

            if (FU.isFlyingRider(actor))
            {
                local takeOffFat = ("getTakeOffFatigue" in F) ? F.getTakeOffFatigue(actor) : 0;
                if (!FU.tooltipContains(ret, "坐骑疲劳"))
                    ret.push({ id = 59, type = "text", icon = "ui/icons/fatigue.png", text = "消耗坐骑疲劳 " + ::MSU.Text.colorNegative("" + takeOffFat) + " 点" });
                local postTurns = ("getPostTakeOffHoverTurns" in F) ? F.getPostTakeOffHoverTurns(actor) : 0;
                if (!FU.tooltipContains(ret, "起飞后约能滞空"))
                    ret.push({ id = 60, type = "text", icon = "ui/icons/fatigue.png", text = "起飞后约能滞空 " + ::MSU.Text.colorPositive("" + postTurns) + " 回合" });
                if (postTurns < 2 && !FU.tooltipContains(ret, "会力竭迫降"))
                    ret.push({ id = 64, type = "text", icon = "ui/tooltips/warning.png", text = FU.colorWarn("只够滞空 1 回合，会力竭迫降") });
            }
            if (!FU.tooltipContains(ret, "2 回合内不能主动落地"))
                ret.push({ id = 61, type = "text", icon = "ui/icons/special.png", text = "起飞后 2 回合内不能主动落地，本回合不能俯冲" });

            local block = FU.computeFirstTakeOffBlock(actor, this);
            if (block != null)
            {
                if (!FU.hasAnyRedBlockLine(ret) && !FU.tooltipContains(ret, block))
                    ret.push({ id = 68, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative(block) });
            }
            else
            {
                local zocCnt = FU.countGroundZoCEnemiesAdjacent(actor);
                if (zocCnt >= 1 && zocCnt <= 2 && !FU.tooltipContains(ret, "起飞会挨一下"))
                    ret.push({ id = 65, type = "text", icon = "ui/tooltips/warning.png", text = FU.colorWarn("贴身有 " + zocCnt + " 名敌人，起飞会挨一下") });
            }
            return ret;
        };
    });

    // 2) Land (落地) — §7.7.3 ②
    mod.hook("scripts/skills/actives/pale_land", function(q)
    {
        q.getTooltip = @(__original) function()
        {
            local ret = __original();
            if (typeof ret != "array") return ret;
            local c = this.getContainer();
            local actor = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
            if (actor == null) return ret;

            if (!FU.tooltipContains(ret, "恢复控制区"))
                ret.push({ id = 60, type = "text", icon = "ui/icons/special.png", text = "恢复控制区，2 回合内不能再起飞" });
            if (!FU.tooltipContains(ret, "脚下的火焰或沼泽"))
                ret.push({ id = 61, type = "text", icon = "ui/icons/special.png", text = "脚下的火焰或沼泽会马上生效" });

            local block = FU.computeFirstLandBlock(actor, this);
            if (block != null && !FU.hasAnyRedBlockLine(ret) && !FU.tooltipContains(ret, block))
                ret.push({ id = 68, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative(block) });
            return ret;
        };
    });

    // 3) Fly Over (飞越) — §7.7.3 ② & ⑤
    mod.hook("scripts/skills/actives/pale_fly_over", function(q)
    {
        q.getTooltip = @(__original) function()
        {
            local ret = __original();
            if (typeof ret != "array") return ret;
            local c = this.getContainer();
            local actor = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
            if (actor == null) return ret;

            local isRider = FU.isFlyingRider(actor);
            if (!FU.tooltipContains(ret, "疲劳 3"))
                ret.push({ id = 60, type = "text", icon = "ui/icons/fatigue.png", text = (isRider ? "每格坐骑疲劳 3" : "每格疲劳 3") + "，最远 " + this.getMaxRange() + " 格" });

            if (!this.isUsable() && !FU.hasAnyRedBlockLine(ret))
            {
                local minAP = M.isLight(actor) && M.getState(actor) != null && M.getState(actor).Turn.Refunded < 2 ? 1 : 2;
                local reason = null;
                if (actor.getActionPoints() < minAP)
                    reason = "行动点不够";
                else if (isRider && M.getMountFatigueAvailable(actor) < 3)
                    reason = "坐骑太累";
                if (reason != null && !FU.tooltipContains(ret, reason))
                    ret.push({ id = 68, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative(reason) });
            }
            return ret;
        };

        q.onTargetSelected = @(__original) function( _targetTile )
        {
            local F = FU.F();
            local c = this.getContainer();
            local actor = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
            if (F == null || actor == null || _targetTile == null || !actor.isPlacedOnMap())
                return __original(_targetTile);

            local origin = actor.getTile();
            local path = ("traceFlyOverPath" in F) ? F.traceFlyOverPath(origin, _targetTile) : null;
            local hl = ::Tactical.getHighlighter();
            if (hl != null && typeof path == "array" && path.len() > 0)
            {
                local airZocLeave = origin.hasZoneOfControlOtherThan(actor.getAlliedFactions());
                local flyBrush = ::doesBrushExist("pale_charge_flyover_clear")
                    ? (airZocLeave && ::doesBrushExist("pale_charge_flyover_caution") ? "pale_charge_flyover_caution" : "pale_charge_flyover_clear")
                    : "pale_charge_step_caution";
                for (local i = 0; i < path.len(); ++i)
                {
                    local t = path[i];
                    if (t == null) continue;
                    if (i == path.len() - 1)
                    {
                        hl.addOverlayIcon(::Const.Tactical.Settings.AreaOfEffectIcon, t, t.Pos.X, t.Pos.Y);
                    }
                    else if (("canHoverAt" in F) && !F.canHoverAt(t))
                    {
                        hl.addOverlayIcon(flyBrush, t, t.Pos.X, t.Pos.Y);
                    }
                    else
                    {
                        local stepBrush = ::doesBrushExist("pale_charge_step_clear") ? "pale_charge_step_clear" : ::Const.Tactical.Settings.AreaOfEffectIcon;
                        hl.addOverlayIcon(stepBrush, t, t.Pos.X, t.Pos.Y);
                    }
                }
            }
            else
            {
                __original(_targetTile);
            }

            try
            {
                local dist = origin.getDistanceTo(_targetTile);
                if (dist >= 1 && ("getFlyOverCost" in F) && ::Tactical.TurnSequenceBar != null)
                {
                    local cost = F.getFlyOverCost(actor, dist);
                    if (typeof cost == "table")
                    {
                        local isRider = FU.isFlyingRider(actor);
                        local mFat = ("MountFatigue" in cost) ? cost.MountFatigue : (isRider ? dist * 3 : 0);
                        local rFat = isRider ? 0 : (("Fatigue" in cost) ? cost.Fatigue : dist * 3);
                        local apCost = ("AP" in cost) ? cost.AP : dist * 2;
                        ::Tactical.TurnSequenceBar.setActiveEntityCostsPreview({
                            ActionPoints = apCost,
                            ActionPointsRequired = apCost,
                            Fatigue = rFat,
                            FatigueRequired = rFat,
                            SkillID = this.getID(),
                            PaleMountCost = mFat
                        });
                    }
                }
            }
            catch (ePrev) {}
        };

        q.onQueryTileTooltip = @(__original) function( _tile, _tooltip )
        {
            if (__original != null)
                __original(_tile, _tooltip);
            local F = FU.F();
            if (F == null || _tile == null || typeof _tooltip != "array")
                return;
            local selID = null;
            try { if (::Tactical.State != null) selID = ::Tactical.State.m.SelectedSkillID; } catch (e0) { selID = null; }
            if (selID != this.getID())
                return;
            local c = this.getContainer();
            local actor = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
            if (actor == null || !actor.isPlacedOnMap())
                return;
            local dist = actor.getTile().getDistanceTo(_tile);
            if (dist >= 1 && dist <= this.getMaxRange()
                && ("canHoverAt" in F) && !F.canHoverAt(_tile)
                && ("canFlyThrough" in F) && F.canFlyThrough(_tile)
                && !FU.tooltipContains(_tooltip, "能飞过，不能停"))
            {
                _tooltip.push({
                    id = 95,
                    type = "text",
                    icon = "ui/tooltips/warning.png",
                    text = ::MSU.Text.colorNegative("能飞过，不能停")
                });
            }
        };
    });

    // 4) Pass Under (从下方穿过) — §7.7.3 ②
    mod.hook("scripts/skills/actives/pale_pass_under", function(q)
    {
        q.getTooltip = @(__original) function()
        {
            local ret = __original();
            if (typeof ret != "array") return ret;
            local c = this.getContainer();
            local actor = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
            if (actor == null) return ret;

            if (!FU.tooltipContains(ret, "脚下"))
                ret.push({ id = 60, type = "text", icon = "ui/icons/special.png", text = "从相邻 1–2 名空中单位脚下穿过，落到同方向下一格（行动点与疲劳按途经各格普通移动之和计算）" });

            if (!this.isUsable() && !FU.hasAnyRedBlockLine(ret))
            {
                local reason = FU.computeFirstPassUnderBlock(actor);
                if (reason != null && !FU.tooltipContains(ret, reason))
                    ret.push({ id = 68, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative(reason) });
            }
            return ret;
        };

        q.onQueryTileTooltip = @(__original) function( _tile, _tooltip )
        {
            if (__original != null)
                __original(_tile, _tooltip);
            local F = FU.F();
            if (F == null || _tile == null || typeof _tooltip != "array" || !("getPassUnderPlan" in F))
                return;
            local selID = null;
            try { if (::Tactical.State != null) selID = ::Tactical.State.m.SelectedSkillID; } catch (e0) { selID = null; }
            if (selID != this.getID())
                return;
            local c = this.getContainer();
            local actor = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
            if (actor == null || !actor.isPlacedOnMap())
                return;
            local plan = F.getPassUnderPlan(actor, _tile);
            if (typeof plan != "table")
                return;
            if (("Valid" in plan) && plan.Valid)
            {
                local names = [];
                if ("PassedActors" in plan && typeof plan.PassedActors == "array")
                {
                    foreach (pa in plan.PassedActors)
                    {
                        local u = FU.unwrap(pa);
                        if (u != null) names.push(u.getName());
                    }
                }
                local whoTxt = names.len() > 0 ? U.joinArr(names, "、") : "空中单位";
                local fatTxt = M.isMounted(actor) && ("MountFatigue" in plan)
                    ? ("坐骑疲劳 " + plan.MountFatigue)
                    : ("疲劳 " + (("Fatigue" in plan) ? plan.Fatigue : 0));
                if (!FU.tooltipContains(_tooltip, "脚下穿过"))
                    _tooltip.push({
                        id = 95,
                        type = "text",
                        icon = "ui/icons/action_points.png",
                        text = "从 " + whoTxt + " 脚下穿过：" + plan.AP + " 行动点，" + fatTxt
                    });
            }
            else if (("BlockReason" in plan) && typeof plan.BlockReason == "string" && plan.BlockReason != "" && !FU.tooltipContains(_tooltip, plan.BlockReason))
            {
                _tooltip.push({
                    id = 95,
                    type = "text",
                    icon = "ui/tooltips/warning.png",
                    text = ::MSU.Text.colorNegative(plan.BlockReason)
                });
            }
        };
    });
};
FU.installFlightSkillUIHooks();

// General skill tooltip decorator for airborne units (§7.7.3 ②: "在空中不能用" & "现在在空中：只能打空中的目标")
FU.isCrossLayerCapableMeleeOrUtility <- function( _skill )
{
    if (_skill == null)
        return false;
    local F = this.F();
    local sid = _skill.getID();
    if (sid == M.ChargeID || sid == "actives.pale_spectral_charge")
        return true;
    if (F != null)
    {
        if (("BeastChargeID" in F && sid == F.BeastChargeID)
            || ("EagleMarkID" in F && sid == F.EagleMarkID)
            || ("LandID" in F && sid == F.LandID)
            || ("FlyOverID" in F && sid == F.FlyOverID))
            return true;
        if ("canSkillTargetCrossLayer" in F)
        {
            try { return F.canSkillTargetCrossLayer(_skill) == true; } catch (e) {}
        }
    }
    try { if (_skill.m.CanTargetAirborne == true) return true; } catch (e2) {}
    if (this.isNetOrWebSkill(sid)
        || sid == "actives.throw_daze_bomb"
        || sid == "actives.throw_holy_water"
        || sid == "actives.throw_acid_flask"
        || sid == "actives.rf_throw_grave_chill_bomb")
        return true;
    return false;
};

mod.hook("scripts/skills/skill_container", function(q)
{
    q.onQueryTooltip = @(__original) function( _skill, _tooltip )
    {
        __original(_skill, _tooltip);
        if (_skill == null || typeof _tooltip != "array")
            return;

        // Guard against empty IconDisabled on any flight skill/effect (guide §1.4)
        try
        {
            if (_skill.m.Icon != "" && _skill.m.IconDisabled == "")
                _skill.m.IconDisabled = _skill.m.Icon;
        }
        catch (eIcon) {}

        local actor = FU.unwrap(this.getActor());
        if (actor == null)
            return;
        local F = FU.F();
        local sid = _skill.getID();

        // #8 Flight Status Effect Tooltips (single source of truth via F)
        if (!_skill.isActive() && F != null)
        {
            local airID = ("AirborneID" in F) ? F.AirborneID : "effects.pale_airborne";
            local wingID = ("WingInjuryID" in F) ? F.WingInjuryID : "effects.pale_wing_injury";
            local forceID = ("ForcedLandingID" in F) ? F.ForcedLandingID : "effects.pale_forced_landing";
            local stunAloftID = ("RiderStunnedAloftID" in F) ? F.RiderStunnedAloftID : "effects.pale_rider_stunned_aloft";
            local eagleMarkedID = ("EagleMarkedID" in F) ? F.EagleMarkedID : "effects.pale_eagle_marked";

            if (sid == airID)
            {
                if (!FU.tooltipContains(_tooltip, "视野"))
                    _tooltip.push({ id = 70, type = "text", icon = "ui/icons/vision.png", text = "视野 " + ::MSU.Text.colorPositive("+3") + "，远程防御 " + ::MSU.Text.colorNegative("−20") + "，免疫地面近战与控制区" });
                if (FU.isFlyingRider(actor))
                {
                    local hov = ("getHoverFatigue" in F) ? F.getHoverFatigue(actor) : 0;
                    local turns = ("getHoverTurnsLeft" in F) ? F.getHoverTurnsLeft(actor) : 0;
                    if (!FU.tooltipContains(_tooltip, "滞空费"))
                        _tooltip.push({ id = 71, type = "text", icon = "ui/icons/fatigue.png", text = "每回合滞空费 " + ::MSU.Text.colorNegative("" + hov) + "，还能滞空 " + ::MSU.Text.colorPositive("" + (turns != null ? turns : 0)) + " 回合" });
                }
                else if (FU.isSoloFlyer(actor) && !FU.tooltipContains(_tooltip, "不会力竭"))
                {
                    _tooltip.push({ id = 71, type = "text", icon = "ui/icons/fatigue.png", text = "独立飞兽空中照常恢复疲劳（扣除滞空费），不会力竭" });
                }
                return;
            }
            if (sid == wingID)
            {
                if (!FU.tooltipContains(_tooltip, "滞空费"))
                    _tooltip.push({ id = 70, type = "text", icon = "ui/icons/fatigue.png", text = "滞空费 " + ::MSU.Text.colorNegative("+5") + "，空中冲锋距离 " + ::MSU.Text.colorNegative("−1") });
                if (!FU.tooltipContains(_tooltip, "落地后"))
                    _tooltip.push({ id = 71, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("落地后禁止再次起飞") });
                return;
            }
            if (sid == forceID && !FU.tooltipContains(_tooltip, "行动点"))
            {
                _tooltip.push({ id = 70, type = "text", icon = "ui/icons/action_points.png", text = "滞空力竭迫降：本回合与下一回合行动点各 " + ::MSU.Text.colorNegative("−2") });
                return;
            }
            if (sid == stunAloftID && !FU.tooltipContains(_tooltip, "坐骑"))
            {
                _tooltip.push({ id = 70, type = "text", icon = "ui/tooltips/warning.png", text = FU.colorWarn("骑手眩晕，坐骑自带技能与「落地」仍可用") });
                return;
            }
            if (sid == eagleMarkedID && !FU.tooltipContains(_tooltip, "远程防御"))
            {
                _tooltip.push({ id = 70, type = "text", icon = "ui/icons/ranged_defense.png", text = "远程防御 " + ::MSU.Text.colorNegative("−10") + "（施放者落地或阵亡即解除）" });
                return;
            }
            return;
        }

        if (!_skill.isActive() || _skill.isHidden() || !FU.isAirborne(actor))
            return;

        if (sid == "actives.recover")
            return;
        if (F != null && (("TakeOffID" in F && sid == F.TakeOffID)
            || ("LandID" in F && sid == F.LandID)
            || ("FlyOverID" in F && sid == F.FlyOverID)
            || ("PassUnderID" in F && sid == F.PassUnderID)))
            return;

        if (!_skill.isUsable())
        {
            // Check whether unusable specifically due to airborne stance / rider stunned aloft
            local airBlocked = false;
            if (F != null && "getSkillBlock" in F)
            {
                try { airBlocked = F.getSkillBlock(_skill) != null; } catch (e0) { airBlocked = false; }
            }
            if (!airBlocked && F != null && "isSkillBlockedAloft" in F)
            {
                try { airBlocked = F.isSkillBlockedAloft(_skill, actor) == true; } catch (e1) { airBlocked = false; }
            }
            if (!airBlocked && M.getSkillBlock(_skill) == null)
            {
                // Fallback known airborne-disabled skills
                if (sid == "actives.spearwall" || sid == "actives.shieldwall" || sid == "actives.riposte"
                    || sid == "actives.footwork" || sid == "actives.lunge" || sid == "actives.rf_net_pull"
                    || sid == "actives.throw_fire_bomb" || sid == "actives.throw_smoke_bomb"
                    || sid == "actives.fire_mortar" || sid == "actives.pale_corpse_hurl"
                    || sid == "actives.bandage_ally" || sid.find("actives.rf_swordmaster_") == 0
                    || sid == "actives.rf_passing_step" || sid == "actives.rf_gain_ground"
                    || sid == "actives.rf_line_breaker" || sid == "actives.rf_pummel" || sid == "actives.rf_move_under_cover")
                {
                    airBlocked = true;
                }
            }
            if (airBlocked && !FU.tooltipContains(_tooltip, "在空中不能用") && !FU.tooltipContains(_tooltip, "骑手眩晕"))
                _tooltip.push({ id = 96, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("在空中不能用") });
        }
        else if (_skill.isAttack() && !_skill.isRanged() && !FU.isCrossLayerCapableMeleeOrUtility(_skill))
        {
            if (!FU.tooltipContains(_tooltip, "现在在空中：只能打空中的目标"))
                _tooltip.push({ id = 96, type = "text", icon = "ui/icons/special.png", text = FU.colorWarn("现在在空中：只能打空中的目标") });
        }
    };
});

// ---------------------------------------------------------------------------
// 6. #3 & #4 Charge Preview Panel & Ground Marks (§7.7.3 ③ & ④)
// ---------------------------------------------------------------------------

FU.countLayerHostilesAround <- function( _actor, _tile, _wantAirborne )
{
    local actor = this.unwrap(_actor);
    if (actor == null || _tile == null)
        return 0;
    local cnt = 0;
    for (local d = 0; d < 6; ++d)
    {
        if (!_tile.hasNextTile(d)) continue;
        local nt = _tile.getNextTile(d);
        if (!nt.IsOccupiedByActor) continue;
        local other = nt.getEntity();
        if (other == null || !other.isAlive() || other.isDying() || other.isAlliedWith(actor))
            continue;
        if (actor.isPlayerControlled() && other.isHiddenToPlayer())
            continue;
        local otherAir = this.isAirborne(other);
        if (_wantAirborne)
        {
            if (otherAir) ++cnt;
        }
        else
        {
            if (!otherAir && ::Math.abs(nt.Level - _tile.Level) <= 1) ++cnt;
        }
    }
    return cnt;
};

FU.classifyObstacleTile <- function( _actor, _tile )
{
    local F = this.F();
    if (_tile == null || F == null || !("canHoverAt" in F) || F.canHoverAt(_tile))
        return null;
    if (_tile.Type == ::Const.Tactical.TerrainType.DeepWater)
        return "深水";
    if (_tile.IsOccupiedByActor)
    {
        local occ = _tile.getEntity();
        if (occ != null && !(_actor.isPlayerControlled() && occ.isHiddenToPlayer()))
            return this.isAirborne(occ) ? null : "地面单位";
        return null;
    }
    local hint = "";
    try
    {
        local ent = _tile.getEntity();
        if (ent != null)
            hint = (::IO.scriptFilenameByHash(ent.ClassNameHash) + " " + ent.getName()).tolower();
    }
    catch (e) {}
    if (hint.find("wall") != null || hint.find("ruin") != null || hint.find("石墙") != null)
        return "石墙";
    if (hint.find("palisade") != null || hint.find("fence") != null || hint.find("栅栏") != null)
        return "栅栏";
    if (hint.find("tree") != null || hint.find("bush") != null || hint.find("树") != null || _tile.Type == ::Const.Tactical.TerrainType.Forest)
        return "树木";
    if (hint.find("rock") != null || hint.find("stone") != null || hint.find("boulder") != null || hint.find("石") != null)
        return "巨石";
    return "障碍";
};

FU.formatFlyOverSummary <- function( _actor, _plan )
{
    if (_plan == null || !("Path" in _plan) || typeof _plan.Path != "array")
        return "";
    if ("FlyOverObstacles" in _plan && typeof _plan.FlyOverObstacles == "table")
    {
        local fo = _plan.FlyOverObstacles;
        local parts0 = [];
        if ("Walls" in fo && fo.Walls > 0) parts0.push("石墙 " + fo.Walls + " 格");
        if ("Trees" in fo && fo.Trees > 0) parts0.push("树木 " + fo.Trees + " 格");
        if ("Rocks" in fo && fo.Rocks > 0) parts0.push("巨石 " + fo.Rocks + " 格");
        if ("Water" in fo && fo.Water > 0) parts0.push("深水 " + fo.Water + " 格");
        if ("Units" in fo && fo.Units > 0) parts0.push("地面单位 " + fo.Units + " 格");
        if (parts0.len() > 0)
            return "飞越" + U.joinArr(parts0, "、");
    }

    local order = [];
    local counts = {};
    local lastIdx = _plan.Path.len() - 1;
    for (local i = 0; i < lastIdx; ++i)
    {
        local kind = this.classifyObstacleTile(_actor, _plan.Path[i]);
        if (kind == null) continue;
        if (!(kind in counts))
        {
            counts[kind] <- 0;
            order.push(kind);
        }
        counts[kind] += 1;
    }
    if (order.len() == 0)
        return "";
    local parts = [];
    foreach (k in order)
        parts.push(k + " " + counts[k] + " 格");
    return "飞越" + U.joinArr(parts, "、");
};

FU.countAirborneTransitZoC <- function( _actor, _plan )
{
    local actor = this.unwrap(_actor);
    if (actor == null || _plan == null || !("Path" in _plan))
        return 0;
    local cnt = 0;
    local lastIdx = _plan.Path.len() - 1;
    for (local i = 0; i < lastIdx; ++i)
    {
        local t = _plan.Path[i];
        if (t != null && this.countLayerHostilesAround(actor, t, true) > 0)
            ++cnt;
    }
    return cnt;
};

local origInspectPathHazards = U.inspectPathHazards;
U.inspectPathHazards = function( _actor, _plan )
{
    local ret = origInspectPathHazards.call(this, _actor, _plan);
    if (!FU.isAirborne(_actor) || ret == null)
        return ret;

    // While airborne, ground ZoC and ground terrain along transit path do NOT affect flight (§7.7.3 ③).
    local targetAir = ("Target" in _plan && _plan.Target != null) ? FU.isAirborne(_plan.Target) : false;
    local cleanHazards = [];
    local lastIdx = _plan.Path.len() - 1;
    if (lastIdx >= 0 && !targetAir)
    {
        local landTile = _plan.Path[lastIdx];
        try
        {
            if (landTile.Properties != null && landTile.Properties.Effect != null)
            {
                local etype = ("Type" in landTile.Properties.Effect) ? landTile.Properties.Effect.Type : "";
                if (etype != "" && etype != "smoke")
                    cleanHazards.push("落点存在危险地面效果（" + etype + "）");
            }
        }
        catch (e) {}
        if (landTile.Type == ::Const.Tactical.TerrainType.Swamp)
            cleanHazards.push("落点为沼泽地形");
    }
    ret.hazards = cleanHazards;

    foreach (i, step in ret.steps)
    {
        local tile = _plan.Path[i];
        if (!step.isLanding)
        {
            local airZoc = FU.countLayerHostilesAround(_actor, tile, true) > 0;
            step.hasZoc = airZoc;
            step.hasEffect = false;
            step.kind = airZoc ? "zoc" : (step.isTurn ? "turn" : "clear");
        }
        else if (targetAir)
        {
            step.hasEffect = false;
            step.kind = "clear";
        }
    }
    if (targetAir)
        ret.hazardSources = [];
    return ret;
};

local origPlanRisk = U.planRisk;
U.planRisk = function( _plan, _hazards, _turnDowngrade, _bogLevel )
{
    local mode = (_plan != null && "ChargeMode" in _plan) ? _plan.ChargeMode : "";
    if (mode != "dive" && mode != "air")
        return origPlanRisk.call(this, _plan, _hazards, _turnDowngrade, _bogLevel);

    if (mode == "air")
    {
        local airZones = ("AirZones" in _plan) ? _plan.AirZones : 0;
        if (airZones > 0 || _turnDowngrade)
            return { Tier = "caution", Label = airZones > 0 ? "空中控区×" + airZones : "转向降档" };
        return { Tier = "clear", Label = "畅通" };
    }

    // Dive (air-to-ground)
    if (_plan.Hazard > 0 || _plan.Brace)
        return { Tier = "danger", Label = _plan.Hazard > 0 ? "矛墙×" + _plan.Hazard : "警戒迎刺" };
    local airZones2 = ("AirZones" in _plan) ? _plan.AirZones : 0;
    if (airZones2 > 0 || _plan.Startled || _turnDowngrade || _hazards.hazards.len() > 0 || _bogLevel >= 2)
        return { Tier = "caution", Label = airZones2 > 0 ? "空中控区×" + airZones2 : (_plan.Startled ? "惊马减半" : (_turnDowngrade ? "转向降档" : "风险落点")) };
    return { Tier = "clear", Label = "畅通" };
};

local origMarkPlan = U.markPlan;
U.markPlan = function( _actor, _plan, _isActive )
{
    if (!FU.isAirborne(_actor))
        return origMarkPlan.call(this, _actor, _plan, _isActive);

    local F = FU.F();
    local state = M.getState(_actor);
    if (F == null || state == null)
        return origMarkPlan.call(this, _actor, _plan, _isActive);

    local targetAir = ("Target" in _plan && _plan.Target != null) ? FU.isAirborne(_plan.Target) : false;
    local mode = ("ChargeMode" in _plan) ? _plan.ChargeMode : (targetAir ? "air" : "dive");
    _plan.ChargeMode <- mode;
    _plan.AirZones <- FU.countAirborneTransitZoC(_actor, _plan);

    local info = this.inspectPathHazards(_actor, _plan);
    local skill = _actor.getSkills().getSkillByID(M.ChargeID);
    local isSpec = skill != null && ("SpectralPhase" in skill.m) && skill.m.SpectralPhase;
    local landHostiles = mode == "air" ? 0 : FU.countLayerHostilesAround(_actor, _plan.Landing, false);
    local bog = mode == "air" ? { Level = 0 } : M.bog(state.Family.Reach, landHostiles, state.Mount.BogTolerance, M.hasPerk(_actor, "Combat"));
    local risk = this.planRisk(_plan, info, !isSpec && _plan.Turned && state.Family.Charge.TurnDowngrades, bog.Level);

    local hl = ::Tactical.getHighlighter();
    if (hl == null)
        return;
    local addBrush = function( _brush, _fallback, _tile )
    {
        local useBrush = ::doesBrushExist(_brush) ? _brush : _fallback;
        hl.addOverlayIcon(useBrush, _tile, _tile.Pos.X, _tile.Pos.Y);
    };

    if (_isActive)
    {
        if (mode == "dive")
            addBrush("pale_charge_dive_" + risk.Tier, "pale_charge_land_" + risk.Tier, _plan.Landing);
        else
            addBrush("pale_charge_land_" + risk.Tier, "pale_charge_land_" + risk.Tier, _plan.Landing);

        foreach (i, step in info.steps)
        {
            if (step.isLanding) continue;
            local stepTile = _plan.Path[i];
            if (("canHoverAt" in F) && !F.canHoverAt(stepTile))
            {
                local foTier = step.hasZoc ? "caution" : "clear";
                addBrush("pale_charge_flyover_" + foTier, "pale_charge_step_" + foTier, stepTile);
            }
            else
            {
                local sTier = this.StepMarks[step.kind];
                addBrush("pale_charge_step_" + sTier, "pale_charge_step_" + sTier, stepTile);
            }
        }
    }
    else
    {
        addBrush("pale_charge_alt_" + risk.Tier, "pale_charge_alt_" + risk.Tier, _plan.Landing);
    }
};

local origBuildChargePreview = U.buildChargePreview;
U.buildChargePreview = function( _actor, _targetTile, _skill = null )
{
    local ret = origBuildChargePreview.call(this, _actor, _targetTile, _skill);
    if (ret == null || !FU.isEnabled())
        return ret;
    local actor = this.unwrap(_actor);
    local F = FU.F();
    if (actor == null || F == null || _targetTile == null || !_targetTile.IsOccupiedByActor)
        return ret;
    local target = _targetTile.getEntity();
    local state = M.getState(actor);
    if (target == null || state == null)
        return ret;

    local actorAir = FU.isAirborne(actor);
    local targetAir = FU.isAirborne(target);
    local flyingRider = FU.isFlyingRider(actor);
    if (!actorAir && !targetAir && !flyingRider)
        return ret;

    ret.flightCharge <- true;
    local mode = actorAir ? (targetAir ? "air" : "dive") : "ground";

    if (mode == "dive")
        ret.skillName = ret.isSpectralPhase ? "灵体贯阵 · 俯冲" : "俯冲";
    else if (mode == "air")
        ret.skillName = ret.isSpectralPhase ? "灵体贯阵 · 空中冲锋" : "空中冲锋";

    if (!ret.valid)
    {
        if (!actorAir && targetAir)
            ret.blockReason = "目标在空中，落地后冲不到";
        else if (actorAir && !targetAir && ("canDiveChargeThisTurn" in F) && !F.canDiveChargeThisTurn(actor) && !M.isArenaChargeLocked())
            ret.blockReason = "本回合刚起飞，下回合才能俯冲";
        return ret;
    }

    local chargeSkill = _skill != null ? _skill : actor.getSkills().getSkillByID(M.ChargeID);
    local rawPlans = chargeSkill != null ? this.collectUniqueLandingPlans(chargeSkill.getPlans(_targetTile)) : [];
    local hasCombat = M.hasPerk(actor, "Combat");
    local wingInj = FU.hasWingInjury(actor);

    for (local idx = 0; idx < ret.plans.len(); ++idx)
    {
        local pOut = ret.plans[idx];
        local rawP = idx < rawPlans.len() ? rawPlans[idx] : null;
        local pMode = (rawP != null && "ChargeMode" in rawP) ? rawP.ChargeMode : mode;
        pOut.chargeMode <- pMode;

        local ramMult = (rawP != null && "RamMult" in rawP)
            ? rawP.RamMult
            : (flyingRider && ("getRamMult" in F) ? F.getRamMult(state.Family.ID, pMode == "ground" ? "grounded" : pMode) : 1.0);
        pOut.ramMultSuffix <- pMode == "dive"
            ? format(" ·俯冲 ×%.2f", ramMult)
            : (pMode == "ground" && flyingRider ? format(" ·落地冲撞 ×%.2f", ramMult) : "");

        if (rawP != null && (pMode == "dive" || pMode == "air"))
        {
            rawP.ChargeMode <- pMode;
            rawP.AirZones <- FU.countAirborneTransitZoC(actor, rawP);
            pOut.zones = rawP.AirZones;
            if (pMode == "air")
            {
                pOut.airAdjacentEnemies <- FU.countLayerHostilesAround(actor, rawP.Landing, true);
                pOut.landingHostiles = pOut.airAdjacentEnemies;
                pOut.bogLevel = 0;
                pOut.bogDefense = 0;
                pOut.hazard = 0;
                pOut.brace = false;
            }
            else
            {
                local grdEnemies = FU.countLayerHostilesAround(actor, rawP.Landing, false);
                local bogPost = M.bog(state.Family.Reach, grdEnemies, state.Mount.BogTolerance, hasCombat);
                pOut.landingHostiles = grdEnemies;
                pOut.bogLevel = bogPost.Level;
                pOut.bogDefense = bogPost.Defense;
            }
            local hInfo = this.inspectPathHazards(actor, rawP);
            local risk = this.planRisk(rawP, hInfo, pOut.turnDowngrade, pOut.bogLevel);
            pOut.riskTier = risk.Tier;
            pOut.riskLabel = risk.Label;
            pOut.terrainHazards = hInfo.hazards;
        }

        // Build exact §7.7.3 ③ alert lines
        local fAlerts = [];
        if (pOut.pincerTier > 0 && pMode != "air")
        {
            local pLabel = pOut.pincerLabel != "" ? pOut.pincerLabel : (pOut.pincerTier == 2 ? "180° 正背" : "120° 侧背");
            local pParts = [];
            if (pOut.pincerRamPct > 0) pParts.push("冲撞 +" + pOut.pincerRamPct + "%");
            if (pOut.pincerHitBonus > 0) pParts.push("命中 +" + pOut.pincerHitBonus + "%");
            if (pOut.pincerShieldPct > 0)
                pParts.push("无视盾牌近战防御 " + pOut.pincerShieldPct + "%" + (pOut.pincerShieldBypass > 0 ? ("（−" + pOut.pincerShieldBypass + "）") : ""));
            if (pOut.pincerMorale < 0) pParts.push("士气 " + pOut.pincerMorale);
            fAlerts.push({ tier = "pos", text = pLabel + "：" + U.joinArr(pParts, "，") });
        }

        if (pMode == "dive")
            fAlerts.push({ tier = "caution", text = "俯冲后落地，2 回合内不能起飞" });

        if (rawP != null && (pMode == "dive" || pMode == "air"))
        {
            local obsSummary = FU.formatFlyOverSummary(actor, rawP);
            if (obsSummary != "")
                fAlerts.push({ tier = "caution", text = obsSummary });
        }

        if (pOut.hazard > 0 && pMode != "air")
        {
            local hSrc = (pOut.hazardSources != null && pOut.hazardSources.len() > 0) ? ("（" + U.joinArr(pOut.hazardSources, "、") + "）") : "";
            if (pMode == "dive")
                fAlerts.push({ tier = "danger", text = "落点有矛墙，俯冲承伤 ×2.00" + hSrc });
            else
                fAlerts.push({ tier = "danger", text = "落点 " + pOut.hazard + " 道矛墙拦截" + hSrc });
        }

        if (pOut.brace && pMode != "air")
        {
            if (pMode == "dive")
                fAlerts.push({ tier = "danger", text = "警戒迎刺，承伤 ×1.60" + (ret.isSpectralPhase ? "" : ("（冲撞降至 " + pOut.bracedRam.total + " 点）")) });
            else
                fAlerts.push({ tier = "danger", text = ret.isSpectralPhase ? "迎刺警戒：命中后主攻距离与阶值加成清零" : ("迎刺警戒：命中后冲撞伤害降至 " + pOut.bracedRam.total + " 点") });
        }

        if (wingInj && (pMode == "dive" || pMode == "air"))
            fAlerts.push({ tier = "caution", text = "翼伤：冲锋距离 −1" });

        if (pMode == "air")
        {
            local postTurns = (rawP != null && "PostHoverTurns" in rawP && rawP.PostHoverTurns != null)
                ? rawP.PostHoverTurns
                : (("getHoverTurnsLeft" in F) ? F.getHoverTurnsLeft(actor, state.MountFat + ret.costFatigue) : null);
            if (postTurns != null)
            {
                local pTierCls = postTurns <= 0 ? "danger" : (postTurns == 1 ? "caution" : "pos");
                fAlerts.push({ tier = pTierCls, text = "冲完还能滞空 " + postTurns + " 回合" });
            }
        }

        if (pOut.zones > 0)
            fAlerts.push({ tier = "caution", text = (pMode == "ground" ? "途经 " : "途经空中 ") + pOut.zones + " 格敌方控制区" });

        if (pOut.startled && pMode != "air")
            fAlerts.push({ tier = "caution", text = "骆驼惊马：距离伤害减半，骑乘触及 −1" });

        if (pOut.terrainHazards != null && pOut.terrainHazards.len() > 0)
            fAlerts.push({ tier = "caution", text = U.joinArr(pOut.terrainHazards, "；") });

        if (pOut.mayDismountOnRam)
            fAlerts.push({ tier = "caution", text = "冲撞可能导致坠马，武器段按步兵重判" });

        if (pOut.trampleMax > 0)
            fAlerts.push({ tier = "pos", text = "践踏附加 " + pOut.trampleMin + "–" + pOut.trampleMax + "（30% 穿甲）" });

        if (pOut.hitEffects != null && pOut.hitEffects.len() > 0)
            fAlerts.push({ tier = "pos", text = "命中附加：" + U.joinArr(pOut.hitEffects, "、") });

        pOut.flightAlerts <- fAlerts;
    }

    ret.active = ret.plans[ret.activeIndex];
    return ret;
};

// Show blocked charge preview HUD when hovering an enemy with Charge selected and 0 plans exist
// (e.g., "本回合刚起飞，下回合才能俯冲" or "目标在空中，落地后冲不到").
mod.hook("scripts/ui/screens/tooltip/tooltip_events", function(q)
{
    q.tactical_queryTileTooltipData = @(__original) function()
    {
        local ret = __original();
        if (!FU.isEnabled() || !U.isInCombat())
            return ret;
        try
        {
            local selID = ::Tactical.State != null ? ::Tactical.State.m.SelectedSkillID : null;
            if (selID == M.ChargeID || selID == "actives.pale_spectral_charge")
            {
                local active = ::Tactical.TurnSequenceBar != null ? FU.unwrap(::Tactical.TurnSequenceBar.getActiveEntity()) : null;
                local tile = ::Tactical.State != null ? ::Tactical.State.getLastTileHovered() : null;
                if (active != null && active.isPlayerControlled() && tile != null && tile.IsOccupiedByActor)
                {
                    local ent = tile.getEntity();
                    if (ent != null && ent.isAlive() && !ent.isAlliedWith(active) && !ent.isHiddenToPlayer())
                    {
                        local sk = active.getSkills().getSkillByID(selID);
                        if (sk != null && sk.getPlan(tile) == null)
                        {
                            local prev = U.buildChargePreview(active, tile, sk);
                            if (prev != null && !prev.valid)
                            {
                                FU.LastInvalidChargePreviewTileID = tile.ID;
                                U.ChargeHover.Active = true;
                                U.ChargeHover.ActorID = active.getID();
                                U.ChargeHover.SkillID = selID;
                                U.ChargeHover.TargetTileID = tile.ID;
                                U.pushChargePreviewToJS(prev);
                            }
                        }
                    }
                    else if (FU.LastInvalidChargePreviewTileID >= 0)
                    {
                        FU.LastInvalidChargePreviewTileID = -1;
                        U.clearChargeHover(true, false);
                    }
                }
                else if (FU.LastInvalidChargePreviewTileID >= 0)
                {
                    FU.LastInvalidChargePreviewTileID = -1;
                    U.clearChargeHover(true, false);
                }
            }
        }
        catch (e) {}
        return ret;
    };
});

// ---------------------------------------------------------------------------
// 7. #6 Hit Factors & Cross-Layer Hit% Hiding / Net Hit% Display (§7.7.3 ⑥)
// ---------------------------------------------------------------------------

FU.isGiantNetTarget <- function( _target )
{
    local target = this.unwrap(_target);
    if (target == null)
        return false;
    local F = this.F();
    if (F != null && "isGiantNetImmune" in F)
    {
        try { return F.isGiantNetImmune(target) == true; } catch (e) {}
    }
    try { return target.getBaseProperties().Reach >= ::Reforged.Reach.Default.NetImmune; }
    catch (e2) { return target.getBaseProperties().Reach >= 9; }
};

FU.getNetAirborneHitchance <- function( _attacker, _target, _skill )
{
    local F = this.F();
    if (F != null && "getNetHitchance" in F)
    {
        try { return F.getNetHitchance(_attacker, _target, _skill).tointeger(); } catch (e) {}
    }
    if (_skill != null)
    {
        try
        {
            local h = _skill.getHitchance(_target);
            if (typeof h == "integer" || typeof h == "float")
                return h.tointeger();
        }
        catch (e2) {}
    }
    return 0;
};

// Returns red block string when cross-layer melee or giant net blocks targeting (hides hit%!).
FU.getCrossLayerOrNetHitBlock <- function( _skill, _actor, _target )
{
    if (!this.isEnabled() || _skill == null || _actor == null || _target == null)
        return null;
    local sid = _skill.getID();
    if (this.isNetOrWebSkill(sid))
    {
        if (this.isGiantNetTarget(_target))
            return "体型过大，网不住";
        return null;
    }
    if (sid == "actives.rf_net_pull" && this.isAirborne(_target))
        return "目标在空中，近战够不到";

    if (!_skill.isAttack() || _skill.isRanged() || this.isCrossLayerCapableMeleeOrUtility(_skill))
        return null;

    local actorAir = this.isAirborne(_actor);
    local targetAir = this.isAirborne(_target);
    if (!actorAir && targetAir)
        return "目标在空中，近战够不到";
    if (actorAir && !targetAir)
        return "目标在地面，空中近战够不到";
    return null;
};

FU.applyFlightHitFactors <- function( _skill, _targetTile, _factors )
{
    if (!this.isEnabled() || _skill == null || _targetTile == null || !_targetTile.IsOccupiedByActor || typeof _factors != "array")
        return;
    local sid = _skill.getID();
    if (sid == M.ChargeID || sid == "actives.pale_spectral_charge")
        return;
    local c = _skill.getContainer();
    if (c == null || ::MSU.isNull(c))
        return;
    local actor = this.unwrap(c.getActor());
    local target = this.unwrap(_targetTile.getEntity());
    if (actor == null || target == null || target.isAlliedWith(actor))
        return;

    local blockReason = this.getCrossLayerOrNetHitBlock(_skill, actor, target);
    if (blockReason != null)
    {
        _factors.clear();
        _factors.push({ icon = "ui/tooltips/negative.png", text = ::MSU.Text.colorNegative(blockReason) });
        return;
    }

    local F = this.F();
    local actorAir = this.isAirborne(actor);
    local targetAir = this.isAirborne(target);
    local isNet = this.isNetOrWebSkill(sid);
    local isRangedAtk = _skill.isAttack() && _skill.isRanged();
    local positive = "ui/tooltips/positive.png";

    if (targetAir && (isRangedAtk || isNet))
    {
        if (!this.tooltipContains(_factors, "目标在空中：远程防御 −20"))
            _factors.push({ icon = positive, text = ::MSU.Text.colorPositive("目标在空中：远程防御 −20") });
        if (isNet)
        {
            // Remove ground-only "必定命中" line on pale_mount_web when targeting airborne
            for (local i = _factors.len() - 1; i >= 0; --i)
                if ("text" in _factors[i] && _factors[i].text.find("必定命中") != null)
                    _factors.remove(i);
            local netPct = this.getNetAirborneHitchance(actor, target, _skill);
            if (!this.tooltipContains(_factors, "对空投网命中"))
                _factors.push({ icon = "ui/icons/hitchance.png", text = "对空投网命中率 " + ::MSU.Text.colorPositive(netPct + "%") });
        }
    }

    if (actorAir && !targetAir && isRangedAtk && sid != "actives.pale_mount_wyvern_spit" && sid != "actives.orc_shaman_totem_gaze")
    {
        if (!this.tooltipContains(_factors, "俯射 +5"))
            _factors.push({ icon = positive, text = ::MSU.Text.colorPositive("俯射 +5") });
    }

    local eagleMarkID = (F != null && "EagleMarkedID" in F) ? F.EagleMarkedID : "effects.pale_eagle_marked";
    if ((isRangedAtk || isNet) && target.getSkills().hasSkill(eagleMarkID))
    {
        if (!this.tooltipContains(_factors, "巨鹰标记：远程防御 −10"))
            _factors.push({ icon = positive, text = ::MSU.Text.colorPositive("巨鹰标记：远程防御 −10") });
    }

    if (targetAir && isRangedAtk && this.isFlyingRider(target))
    {
        if (!this.tooltipContains(_factors, "展翼暴露：坐骑承伤 +25%"))
            _factors.push({ icon = positive, text = ::MSU.Text.colorPositive("展翼暴露：坐骑承伤 +25%") });
    }
};

local origExtendHitFactors = M.extendHitFactors;
M.extendHitFactors = function( _skill, _targetTile, _factors )
{
    origExtendHitFactors.call(this, _skill, _targetTile, _factors);
    FU.applyFlightHitFactors(_skill, _targetTile, _factors);
};

// pale_mount_web overrides getHitFactors directly without calling skill.getHitFactors
mod.hook("scripts/skills/actives/pale_mount_web", function(q)
{
    q.getHitFactors = @(__original) function( _targetTile )
    {
        local ret = __original(_targetTile);
        if (typeof ret == "array")
        {
            foreach (entry in ret)
                if (typeof entry == "table" && ("text" in entry) && entry.text == "体型过大，不会被网住")
                    entry.text = ::MSU.Text.colorNegative("体型过大，网不住");
            FU.applyFlightHitFactors(this, _targetTile, ret);
        }
        return ret;
    };
});

// Patch ModMaxiTooltips.TacticalTooltip.hitChanceTooltip so:
// 1) Cross-layer melee & giant net show red block reason WITHOUT hit% header;
// 2) throw_net / pale_mount_web vs airborne enemy show hit% header + hit factors!
FU.installFlightMaxiTooltipPatch <- function()
{
    try
    {
        if (!("ModMaxiTooltips" in ::getroottable()) || !("TacticalTooltip" in ::ModMaxiTooltips) || !("hitChanceTooltip" in ::ModMaxiTooltips.TacticalTooltip))
            return;
        local tt = ::ModMaxiTooltips.TacticalTooltip;
        if ("_paleFlightHitWrapped" in tt && tt._paleFlightHitWrapped)
            return;
        local origHitChance = tt.hitChanceTooltip;
        tt.hitChanceTooltip = function( _entity, _skill )
        {
            if (FU.isEnabled() && _entity != null && !_entity.isPlayerControlled() && _skill != null && ::isKindOf(_skill, "skill"))
            {
                local tile = _entity.getTile();
                local c = _skill.getContainer();
                local attacker = (c != null && !::MSU.isNull(c)) ? FU.unwrap(c.getActor()) : null;
                if (tile != null && tile.IsVisibleForEntity && attacker != null)
                {
                    local blockReason = FU.getCrossLayerOrNetHitBlock(_skill, attacker, _entity);
                    if (blockReason != null)
                    {
                        return [{
                            id = 10,
                            type = "text",
                            icon = "ui/tooltips/negative.png",
                            text = ::MSU.Text.colorNegative(blockReason)
                        }];
                    }
                    if (FU.isNetOrWebSkill(_skill.getID()) && FU.isAirborne(_entity) && _skill.isUsableOn(tile))
                    {
                        local netPct = FU.getNetAirborneHitchance(attacker, _entity, _skill);
                        local children = _skill.getHitFactors(tile);
                        return [{
                            id = 10,
                            type = "headerText",
                            icon = "ui/icons/hitchance.png",
                            text = "[color=" + ::Const.UI.Color.PositiveValue + "]" + netPct + "%[/color] 几率命中",
                            children = children
                        }];
                    }
                }
            }
            return origHitChance.call(this, _entity, _skill);
        };
        tt._paleFlightHitWrapped <- true;
    }
    catch (e)
    {
        ::logWarning("[PaleSovereign][FlightUI] installFlightMaxiTooltipPatch error: " + e);
    }
};
FU.installFlightMaxiTooltipPatch();

mod.hook("scripts/states/tactical_state", function(q)
{
    q.onInit = @(__original) function()
    {
        FU.installFlightMaxiTooltipPatch();
        FU.LastInvalidChargePreviewTileID = -1;
        return __original();
    };
});

// ---------------------------------------------------------------------------
// 8. #9 Combat EventLog Listeners (§7.7.3 ⑨ — Zero Spam on Fly-Over / Upkeep)
// ---------------------------------------------------------------------------

FU.logEvent <- function( _actor, _text )
{
    local actor = this.unwrap(_actor);
    if (actor == null || !U.isInCombat())
        return;
    if (!actor.isHiddenToPlayer())
        ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + _text);
};

FU.installEventLogListeners <- function()
{
    local F = this.F();
    if (F == null || !("on" in F))
        return;

    F.on("stance", function( _ctx )
    {
        if (_ctx == null || ("Logged" in _ctx && _ctx.Logged))
            return;
        local actor = ("Actor" in _ctx) ? FU.unwrap(_ctx.Actor) : null;
        if (actor == null)
            return;
        local instant = ("Instant" in _ctx) && _ctx.Instant == true;
        local reason = ("Reason" in _ctx && typeof _ctx.Reason == "string") ? _ctx.Reason : "";
        local newStance = ("NewStance" in _ctx) ? _ctx.NewStance : "";

        if (newStance == "airborne")
        {
            if (instant)
                return;
            if (reason == "wing_buffet")
                FU.logEvent(actor, "振翼掀起气浪，腾空而起！");
            else
                FU.logEvent(actor, "展翼起飞！");
            _ctx.Logged <- true;
        }
        else if (newStance == "grounded")
        {
            if (instant)
                return;
            if (reason == "forced_exhaust" || reason == "exhausted" || reason == "forced_landing")
            {
                FU.logEvent(actor, "滞空力竭迫降，" + ::MSU.Text.colorNegative("本回合和下回合行动点 −2") + "！");
                _ctx.Logged <- true;
            }
            else if (reason == "land" || reason == "active_land")
            {
                FU.logEvent(actor, "收翼平稳落地。");
                _ctx.Logged <- true;
            }
        }
    });

    F.on("crash", function( _ctx )
    {
        if (_ctx == null || ("Logged" in _ctx && _ctx.Logged))
            return;
        local actor = ("Actor" in _ctx) ? FU.unwrap(_ctx.Actor) : null;
        if (actor == null)
            return;
        local riderLoss = ("RiderLoss" in _ctx && _ctx.RiderLoss != null) ? _ctx.RiderLoss : 0;
        local mountLoss = ("MountLoss" in _ctx && _ctx.MountLoss != null) ? _ctx.MountLoss : 0;
        local soloLoss = ("SoloLoss" in _ctx && _ctx.SoloLoss != null) ? _ctx.SoloLoss : 0;
        local reason = ("Reason" in _ctx && typeof _ctx.Reason == "string") ? _ctx.Reason : "";

        if (reason == "mount_destroyed")
            FU.logEvent(actor, "的坐骑在空中倒下，骑手坠地受到 [b]" + riderLoss + "[/b] 点高空坠落伤害！");
        else if (soloLoss > 0 || FU.isSoloFlyer(actor))
            FU.logEvent(actor, "从空中坠落，受到 [b]" + soloLoss + "[/b] 点高空坠落伤害！");
        else
            FU.logEvent(actor, "人马从空中坠落，骑手受 [b]" + riderLoss + "[/b] 点伤害、坐骑受 [b]" + mountLoss + "[/b] 点伤害！");
        _ctx.Logged <- true;
    });

    F.on("wing_injury", function( _ctx )
    {
        if (_ctx == null || ("Logged" in _ctx && _ctx.Logged))
            return;
        local actor = ("Actor" in _ctx) ? FU.unwrap(_ctx.Actor) : null;
        if (actor == null)
            return;
        local injured = ("Injured" in _ctx) ? (_ctx.Injured == true) : true;
        if (injured)
            FU.logEvent(actor, "双翼受创，陷入" + ::MSU.Text.colorNegative("【翼伤】") + "（滞空费 +5，落地后无法再次起飞）！");
        else
            FU.logEvent(actor, "伤势恢复，解除了【翼伤】。");
        _ctx.Logged <- true;
    });

    F.on("eagle_mark", function( _ctx )
    {
        if (_ctx == null || ("Logged" in _ctx && _ctx.Logged))
            return;
        local actor = ("Actor" in _ctx) ? FU.unwrap(_ctx.Actor) : null;
        local target = ("Target" in _ctx) ? FU.unwrap(_ctx.Target) : null;
        local removed = ("Removed" in _ctx) && _ctx.Removed == true;
        if (!removed && actor != null && target != null && (!actor.isHiddenToPlayer() || !target.isHiddenToPlayer()))
        {
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 施加【巨鹰标记】，锁定了 " + ::Const.UI.getColorizedEntityName(target) + "（远程防御 −10）");
            _ctx.Logged <- true;
        }
    });
};
FU.installEventLogListeners();

// ---------------------------------------------------------------------------
// 9. P3 Camp Prep, Item Tooltips & Workshop/Furnace Grouping Scaffolds (#12–#14)
// ---------------------------------------------------------------------------

FU.sizeLabelOf <- function( _sizeVal )
{
    local F = this.F();
    if (F != null && "SizeLabels" in F && _sizeVal in F.SizeLabels)
        return F.SizeLabels[_sizeVal];
    if (_sizeVal <= 3) return "小型";
    if (_sizeVal <= 5) return "中型";
    if (_sizeVal <= 7) return "大型";
    if (_sizeVal <= 9) return "巨型";
    return "超巨型";
};

FU.mountSizeOf <- function( _mountID )
{
    local F = this.F();
    if (F != null && "getMountSizeValue" in F)
    {
        try { return F.getMountSizeValue(_mountID); } catch (e) {}
    }
    return 7;
};

local origFormatRecordSummary = U.formatRecordSummary;
U.formatRecordSummary = function( _rec )
{
    local ret = origFormatRecordSummary.call(this, _rec);
    if (ret != null)
        ret.flying <- FU.isCatalogFlyingMount(ret.mountID);
    return ret;
};

local origBuildSnapshot = U.buildSnapshot;
U.buildSnapshot = function()
{
    local snap = origBuildSnapshot.call(this);
    if (snap == null)
        return snap;

    // Append any registered flying families not in the 8 ground families list
    local seenFam = {};
    foreach (fEntry in snap.families)
    {
        seenFam[fEntry.id] <- true;
        fEntry.flying <- FU.isCatalogFlyingFamily(fEntry.id);
    }
    foreach (fid, f in M.Families)
    {
        if (fid in seenFam)
            continue;
        local drop = (fid in M.Visuals.SeatDrop) ? M.Visuals.SeatDrop[fid] : 0;
        snap.families.push({
            id = f.ID,
            name = f.Name,
            reach = f.Reach,
            share = f.Share,
            initiative = f.Initiative,
            light = f.Light,
            seatDrop = drop,
            limitWeight = f.LimitWeight,
            hasCharge = f.Charge != null,
            flying = FU.isCatalogFlyingFamily(fid)
        });
    }

    // Group flying mounts per family for 24-sheet preview indexing while keeping ground mounts isolated
    local byFlyFam = {};
    foreach (mid, mCat in snap.mountCatalog)
    {
        local isFly = FU.isCatalogFlyingMount(mid);
        mCat.flying <- isFly;
        if (isFly)
        {
            if (!(mCat.family in byFlyFam))
                byFlyFam[mCat.family] <- [];
            byFlyFam[mCat.family].push(mid);
        }
    }
    foreach (famKey, arr in byFlyFam)
    {
        arr.sort();
        foreach (idx, mid in arr)
        {
            local entry = snap.mountCatalog[mid];
            entry.familyPreviewIndex <- idx;
            entry.familyPreviewCount <- arr.len();
            entry.hasFlightPreviewSheet <- ("HasFlightPreviewSheet" in M.Mounts[mid]) && M.Mounts[mid].HasFlightPreviewSheet == true;
        }
    }

    foreach (aid, aCat in snap.armorCatalog)
        aCat.wingArmor <- FU.isCatalogWingArmor(aid);

    return snap;
};

local origComputeRidePreview = U.computeRidePreview;
U.computeRidePreview = function( _riderInfo, _mountRec, _armorRec, _rides )
{
    local out = origComputeRidePreview.call(this, _riderInfo, _mountRec, _armorRec, _rides);
    if (out == null)
        return out;
    local isFly = _mountRec != null && M.isKnown(_mountRec) && FU.isCatalogFlyingMount(_mountRec.Mount);
    out.flying <- isFly;
    out.hoverFatigue <- null;
    out.openHoverTurns <- null;
    out.takeOffFatigue <- null;
    out.maxDiveRam <- null;
    if (!isFly || !out.riding)
        return out;

    local F = FU.F();
    if (F == null)
        return out;

    local armorID = _armorRec != null ? _armorRec.Armor : _mountRec.Armor;
    local loadWeight = ("loadWeight" in _riderInfo && _riderInfo.loadWeight != null) ? _riderInfo.loadWeight : _riderInfo.weight;
    local wingInj = out.durMax > 0 && (out.dur * 100 <= 35 * out.durMax);
    local bro = ("id" in _riderInfo && !_riderInfo.isCoffin) ? this.findBroByID(_riderInfo.id) : null;

    if ("getHoverFatigue" in F)
        out.hoverFatigue = F.getHoverFatigue(bro != null ? bro : loadWeight, _mountRec.Mount, armorID, wingInj, false);
    if ("getOpenBattleHoverTurns" in F)
        out.openHoverTurns = F.getOpenBattleHoverTurns(bro != null ? bro : loadWeight, _mountRec.Mount, armorID, _riderInfo.isSpectral);
    if ("getTakeOffFatigue" in F)
        out.takeOffFatigue = F.getTakeOffFatigue(bro != null ? bro : loadWeight, _mountRec.Mount, armorID);
    if ("getMaxDivePreviewDamage" in F)
        out.maxDiveRam = F.getMaxDivePreviewDamage(bro != null ? bro : _riderInfo, _mountRec.Mount, armorID);
    else if (out.ramMax > 0 && "getRamMult" in F)
        out.maxDiveRam = M.floor(out.ramMax * F.getRamMult(M.Mounts[_mountRec.Mount].Family, "dive")).tointeger();

    if (wingInj)
        out.notes.insert(0, { text = "当前耐久 ≤ 35%（带翼伤）：进场只能落地，修好前不能起飞", kind = "bad" });
    else if (out.hoverFatigue != null && out.openHoverTurns != null)
        out.notes.insert(0, { text = "开战即腾空：每回合滞空费 " + out.hoverFatigue + "，约能滞空 " + out.openHoverTurns + " 回合（背包与饰品栏的宠物均计入滞空重量）", kind = "good" });

    out.skills.push({ icon = "skills/pale_take_off.png", name = "起飞 / 落地", tip = "2 行动点，姿态切换共享 2 回合冷却；起飞后 2 回合内不能主动落地", on = !wingInj });
    out.skills.push({ icon = "skills/pale_fly_over.png", name = "飞越", tip = "腾空时可飞越树木、石墙、深水与地面单位（每格坐骑疲劳 3）", on = !wingInj });
    return out;
};

// #13 Mount & Wing-Armor Item Tooltips (§7.7.4 ⑬)
local origRecordTooltip = M.recordTooltip;
M.recordTooltip = function( _record )
{
    local ret = origRecordTooltip.call(this, _record);
    if (_record == null || !this.isKnown(_record) || !FU.isCatalogFlyingMount(_record.Mount) || typeof ret != "array")
        return ret;
    local F = FU.F();
    local def = this.Mounts[_record.Mount];
    local sizeVal = FU.mountSizeOf(_record.Mount);
    local sizeLbl = FU.sizeLabelOf(sizeVal);
    local emptyHover = (F != null && "getHoverFatigue" in F)
        ? F.getHoverFatigue(0, _record.Mount, _record.Armor, false, false)
        : (sizeVal + 4);

    ret.insert(2, {
        id = 5,
        type = "text",
        icon = "ui/icons/vision.png",
        text = "会飞 · 体型 " + sizeLbl + "　空载滞空费 " + ::MSU.Text.colorNegative("" + emptyHover)
    });

    if (("MountFatBonus" in def) && def.MountFatBonus > 0 && !FU.tooltipContains(ret, "坐骑疲劳值上限 +" + def.MountFatBonus))
        ret.push({ id = 6, type = "text", icon = "ui/icons/fatigue.png", text = "坐骑疲劳值上限 " + ::MSU.Text.colorPositive("+" + def.MountFatBonus) });

    if (!_record.Wreck && _record.Dur > 0 && F != null && ("getSelectedCharacterScreenBro" in this))
    {
        local bro = null;
        try { bro = this.getSelectedCharacterScreenBro(); } catch (e0) { bro = null; }
        if (bro != null && !::MSU.isNull(bro) && this.checkRide(bro, _record.Mount).OK)
        {
            local broHover = ("getHoverFatigue" in F) ? F.getHoverFatigue(bro, _record.Mount, _record.Armor, false, false) : emptyHover;
            local broTurns = ("getOpenBattleHoverTurns" in F) ? F.getOpenBattleHoverTurns(bro, _record.Mount, _record.Armor, false) : 0;
            ret.push({
                id = 63,
                type = "text",
                icon = "ui/icons/fatigue.png",
                text = "给他骑：滞空费 " + ::MSU.Text.colorNegative("" + broHover) + "，开战能滞空 " + ::MSU.Text.colorPositive("" + broTurns) + " 回合"
            });
        }
    }
    return ret;
};

local origArmorTooltip = M.armorTooltip;
M.armorTooltip = function( _armorID, _value )
{
    local ret = origArmorTooltip.call(this, _armorID, _value);
    if (!FU.isCatalogWingArmor(_armorID) || typeof ret != "array")
        return ret;
    local def = this.Armors[_armorID];
    local fatPen = this.ArmorClasses[def.Class].MountFatPenalty;
    local hoverAdd = this.floor(fatPen * 0.15).tointeger();
    local wNote = "只有会飞的坐骑能披；鞍甲重量 " + fatPen + (hoverAdd > 0 ? ("（滞空费约 +" + hoverAdd + "）") : "（不增加滞空费）");
    ret.insert(2, { id = 5, type = "text", icon = "ui/icons/special.png", text = wNote });
    return ret;
};

// #14 Workshop / Camp Bone-Binding Ground vs Flight Grouping Scaffold (§7.7.4 ⑭)
// Zero change when no flying recipes/candidates exist; groups cleanly into 地面 / 飞行 once P3+ adds flying entries.
if ("Content" in M && M.Content != null)
{
    local MC = M.Content;
    if ("workshopCraftPanel" in MC)
    {
        local origCraftPanel = MC.workshopCraftPanel;
        MC.workshopCraftPanel = function( _event, _screen )
        {
            local hasFlyingRecipe = false;
            foreach (r in this.WorkshopMountRecipes)
                if (FU.isCatalogFlyingMount(r.ID)) { hasFlyingRecipe = true; break; }
            if (!hasFlyingRecipe)
                foreach (a in this.WorkshopArmorRecipes)
                    if (FU.isCatalogWingArmor(a.ID)) { hasFlyingRecipe = true; break; }
            if (!hasFlyingRecipe)
                return origCraftPanel.call(this, _event, _screen);

            local savedM = this.WorkshopMountRecipes;
            local savedU = this.WorkshopUpgradeRecipes;
            local savedA = this.WorkshopArmorRecipes;

            this.WorkshopMountRecipes = savedM.filter(@(_, r) !FU.isCatalogFlyingMount(r.ID));
            this.WorkshopUpgradeRecipes = savedU.filter(@(_, u) !FU.isCatalogFlyingMount(u.To));
            this.WorkshopArmorRecipes = savedA.filter(@(_, a) !FU.isCatalogWingArmor(a.ID));
            origCraftPanel.call(this, _event, _screen);

            local flyM = savedM.filter(@(_, r) FU.isCatalogFlyingMount(r.ID));
            local flyU = savedU.filter(@(_, u) FU.isCatalogFlyingMount(u.To));
            local flyA = savedA.filter(@(_, a) FU.isCatalogWingArmor(a.ID));
            this.WorkshopMountRecipes = savedM;
            this.WorkshopUpgradeRecipes = savedU;
            this.WorkshopArmorRecipes = savedA;

            local cdLeft = this.workshopMountCooldownLeftHours();
            local resting = cdLeft > 0 ? "工坊歇工中，" + this.formatWorkshopCooldown(cdLeft) : "";
            local sworn = S.oath() != S.Oath.None;
            foreach (r in flyM)
            {
                local recipe = r;
                this.recipeOption(_screen, "【飞行】制作【" + M.Mounts[recipe.ID].Name + "】", recipe, recipe.ID, @() MC.craftWorkshopMount(recipe), recipe.RequireOath && !sworn ? "要先立下誓约" : resting);
            }
            foreach (u in flyU)
            {
                local up = u, from = M.Mounts[up.From].Name;
                local mats = this.stashMountItems(@(it, rec) rec.Mount == up.From && !rec.Wreck), uid = mats.len() > 0 ? mats[0].Record.UID : "";
                this.recipeOption(_screen, "【飞行】升级【" + from + " → " + M.Mounts[up.To].Name + "】", up, up.To, @() MC.upgradeWorkshopMount(up, uid),
                    up.RequireOath && !sworn ? "要先立下誓约" : (uid == "" ? "仓库里没有完好的" + from : ""));
            }
            foreach (a in flyA)
            {
                local recipe = a;
                this.recipeOption(_screen, "【飞行】制作【" + M.Armors[recipe.ID].Name + "】", recipe, recipe.ID, @() MC.craftWorkshopArmor(recipe), recipe.RequireOath && !sworn ? "要先立下誓约" : "");
            }
        };
    }

    if ("workshopBindPanel" in MC)
    {
        local origBindPanel = MC.workshopBindPanel;
        MC.workshopBindPanel = function( _event, _screen )
        {
            local hasFlyCand = false;
            foreach (entry in this.stashMountItems(@(it, r) !M.Mounts[r.Mount].Undead && (r.Mount in MC.BoneBindMap)))
                if (FU.isCatalogFlyingMount(entry.Record.Mount)) { hasFlyCand = true; break; }
            if (!hasFlyCand)
            {
                foreach (bro in ::World.getPlayerRoster().getAll())
                {
                    local rec = M.getBoundRecord(bro);
                    if (rec != null && !M.Mounts[rec.Mount].Undead && (rec.Mount in MC.BoneBindMap) && FU.isCatalogFlyingMount(rec.Mount))
                    {
                        hasFlyCand = true;
                        break;
                    }
                }
            }
            if (!hasFlyCand)
                return origBindPanel.call(this, _event, _screen);

            local chief = S.chief();
            local weak = this.isMentorWeak();
            _screen.Text = "营地缚骨可立即将活坐骑转化为同阶亡灵坐骑（保留原耐久比例，最低 50%，原鞍甲退回仓库；活人骑手自动解绑，导师保持绑定）。\n"
                + "· 燃魂缚骨：令导师陷入虚弱（与炼化魂玉互斥）\n"
                + "· 盐封缚骨：以矿盐代替虚弱，但压不住祝圣坐骑\n\n"
                + S.resourceLine() + "　资金 " + ::World.Assets.getMoney() + " 克朗　矿盐 " + this.countKeyItems("salt");
            if (chief == null)
                _screen.Text += "\n（导师不在队中：燃魂缚骨不可用）";
            else if (weak)
                _screen.Text += "\n（导师正处于虚弱期：燃魂缚骨不可用）";

            local grdList = [], flyList = [];
            foreach (entry in this.stashMountItems(@(it, r) !M.Mounts[r.Mount].Undead && (r.Mount in MC.BoneBindMap)))
            {
                local obj = { Kind = "stash", Ref = entry.Record.UID, Record = entry.Record, Label = M.Mounts[entry.Record.Mount].Name + "（仓库）" };
                if (FU.isCatalogFlyingMount(entry.Record.Mount)) flyList.push(obj); else grdList.push(obj);
            }
            foreach (bro in ::World.getPlayerRoster().getAll())
            {
                local rec = M.getBoundRecord(bro);
                if (rec != null && !M.Mounts[rec.Mount].Undead && (rec.Mount in MC.BoneBindMap))
                {
                    local obj2 = { Kind = "bound", Ref = bro.getID(), Record = rec, Label = M.Mounts[rec.Mount].Name + "（" + bro.getName() + " 绑定）" };
                    if (FU.isCatalogFlyingMount(rec.Mount)) flyList.push(obj2); else grdList.push(obj2);
                }
            }
            local emitGroup = function( _list, _prefix )
            {
                foreach (c in _list)
                {
                    local cand = c, out = MC.BoneBindMap[cand.Record.Mount], tail = cand.Label + " → " + M.Mounts[out].Name;
                    local petWarn = cand.Record.Source == "pet" ? "（宠物转化后变不回来）" : "";
                    local sb = MC.getBoneBindCost(cand.Record.Mount, "soulburn"), ss = MC.getBoneBindCost(cand.Record.Mount, "saltseal");
                    MC.recipeOption(_screen, _prefix + "燃魂：" + tail, { Reserve = sb.Reserve, Money = sb.Money, Items = [["pale_jade", sb.Jade]] }, out,
                        @() MC.executeCampBoneBind(cand.Kind, cand.Ref, "soulburn"), chief == null ? "导师不在队中" : (weak ? "导师还在虚弱" : ""), petWarn);
                    if (ss != null && ss.Allowed)
                        MC.recipeOption(_screen, _prefix + "盐封：" + tail, { Reserve = ss.Reserve, Money = ss.Money, Items = [["salt", ss.Salt]] }, out,
                            @() MC.executeCampBoneBind(cand.Kind, cand.Ref, "saltseal"), "", petWarn);
                }
            };
            emitGroup(grdList, "【地面】");
            emitGroup(flyList, "【飞行】");
        };
    }

    if ("forgeJobPanel" in S)
    {
        local origForgePanel = S.forgeJobPanel;
        S.forgeJobPanel = function( _event, _screen )
        {
            local town = this.castleHere();
            if (town != null && this.castleHas(town, "pale_soul_furnace") && MC.isMountForgeJob(this.ForgeJob))
            {
                local recipe = this.CastleJobs[this.ForgeJob];
                if (recipe.Key == "mount_craft")
                {
                    local hasFlyForge = false;
                    foreach (fr in MC.ForgeRecipes)
                    {
                        if ((fr.Kind == "mount" && FU.isCatalogFlyingMount(fr.Output)) || (fr.Kind == "armor" && FU.isCatalogWingArmor(fr.Output)))
                        {
                            hasFlyForge = true;
                            break;
                        }
                    }
                    if (hasFlyForge)
                    {
                        local job = this.ForgeJob;
                        local tier = MC.castleTierOf(town);
                        _screen.Text = "【" + recipe.Name + "】" + recipe.Desc + "\n\n当前古堡等级：Lv." + tier + "\n"
                            + this.resourceLine() + "　资金 " + ::World.Assets.getMoney() + " 克朗";
                        local emitForgeGroup = function( _wantFly, _prefix )
                        {
                            foreach (fr in MC.ForgeRecipes)
                            {
                                local r = fr;
                                local isFlyR = (r.Kind == "mount" && FU.isCatalogFlyingMount(r.Output)) || (r.Kind == "armor" && FU.isCatalogWingArmor(r.Output));
                                if (isFlyR != _wantFly) continue;
                                local extra = r.Key;
                                local block = tier < r.MinCastle ? "需要古堡 " + r.MinCastle + " 级" : "";
                                if (block == "" && "UnlockBlockFn" in r && typeof r.UnlockBlockFn == "function")
                                {
                                    local ub = r.UnlockBlockFn();
                                    if (typeof ub == "string" && ub != "") block = ub;
                                }
                                local need = "";
                                if (r.ReqMount != null)
                                {
                                    need = "ReqLabel" in r && r.ReqLabel != null ? r.ReqLabel : M.Mounts[r.ReqMount].Name + ("ReqWreck" in r && r.ReqWreck ? "残骸" : "");
                                    local mats = MC.stashMountItems(@(it, rec) MC.matchesForgeReqMount(r, rec));
                                    if (mats.len() > 0)
                                        extra = r.Key + ":" + mats[0].Record.UID;
                                    else if (block == "")
                                        block = "仓库里没有" + need;
                                }
                                local outName = r.Kind == "weapon" ? r.Name : (r.Kind == "armor" ? M.Armors : M.Mounts)[r.Output].Name;
                                local label = (("IsUpgrade" in r) && r.IsUpgrade && r.ReqMount != null && r.ReqMount in M.Mounts)
                                    ? (_prefix + "升级【" + M.Mounts[r.ReqMount].Name + " → " + outName + "】")
                                    : (_prefix + "淬炼【" + outName + "】");
                                MC.recipeOption(_screen, label, r, r.Output,
                                    @() S.queueCastleForge(town, job, null, false, extra), block, (need == "" ? "" : " + 1 具" + need) + "（5 天）");
                            }
                        };
                        emitForgeGroup(false, "【地面】");
                        emitForgeGroup(true, "【飞行】");
                        return "fort_forge";
                    }
                }
            }
            return origForgePanel.call(this, _event, _screen);
        };
    }
}
