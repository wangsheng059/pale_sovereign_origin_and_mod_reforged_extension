local S = ::PaleSovereign;

// Scourge-route permanent undead refinement (3 stages) and dynamic effect synchronization.
S.ScourgeRefineMax <- 3;
S.ScourgeRefineCost <- { Jade = 1, Crowns = 300, Reserve = 8 };
S.ScourgeRefineReqLevel <- [0, 5, 8, 11];
S.ScourgeRefineGains <- {
    zombie = { Hitpoints = 10, MeleeSkill = 2, MeleeDefense = 2, Stamina = 5, Stage3AP = 8 },
    skeleton = { Hitpoints = 5, MeleeSkill = 4, MeleeDefense = 3, Stamina = 4, Stage3AP = 0 },
    archer = { Hitpoints = 5, RangedSkill = 5, MeleeDefense = 2, Stamina = 4, Stage3AP = 0 },
    ghost = { Hitpoints = 5, MeleeSkill = 4, MeleeDefense = 3, Stamina = 4, Stage3AP = 0 }
};

S.scourgeRefineStage <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return 0;
    try
    {
        if (_bro.getFlags().has("PaleScourgeRefine"))
            return _bro.getFlags().getAsInt("PaleScourgeRefine");
    }
    catch (e) {}
    return 0;
};

S.scourgeRefineKind <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro))
        return "zombie";
    local bg = null;
    try { bg = _bro.getBackground(); } catch (e) { bg = null; }
    local isGhostUnit = false;
    try { isGhostUnit = this.isGhost(_bro); } catch (e) { isGhostUnit = false; }
    if (!isGhostUnit)
    {
        try { isGhostUnit = _bro.getFlags().has("PaleGhost"); } catch (e) {}
    }
    if (!isGhostUnit && bg != null)
    {
        try { isGhostUnit = bg.m.PaleGhost == true; } catch (e) {}
    }
    if (isGhostUnit)
        return "ghost";

    local isArcherUnit = false;
    try { isArcherUnit = this.isRangedSkeleton(_bro); } catch (e) { isArcherUnit = false; }
    if (!isArcherUnit)
    {
        try
        {
            local fk = _bro.getFlags().get("PaleUndeadKind");
            if (typeof fk == "string" && fk == "archer")
                isArcherUnit = true;
        }
        catch (e) {}
    }
    if (!isArcherUnit && bg != null)
    {
        try { isArcherUnit = bg.m.PaleRanged == true; } catch (e) {}
    }
    if (isArcherUnit)
        return "archer";

    local isSkelUnit = false;
    try { isSkelUnit = _bro.getFlags().has("skeleton"); } catch (e) {}
    if (!isSkelUnit)
    {
        try
        {
            local fk = _bro.getFlags().get("PaleUndeadKind");
            if (typeof fk == "string" && fk == "skeleton")
                isSkelUnit = true;
        }
        catch (e) {}
    }
    if (!isSkelUnit && bg != null)
    {
        try { isSkelUnit = bg.m.PaleSkeleton == true; } catch (e) {}
    }
    if (isSkelUnit)
        return "skeleton";

    return "zombie";
};

S.scourgeRefineKindLabel <- function( _kind )
{
    if (_kind == "skeleton") return "常驻骷髅";
    if (_kind == "archer") return "常驻骷髅弓手";
    if (_kind == "ghost") return "无根幽魂";
    return "常驻行尸";
};

S.undeadDisplayKindLabel <- function( _bro )
{
    if (_bro != null && !::MSU.isNull(_bro) && ("getUndeadTier" in this))
    {
        local tier = this.getUndeadTier(_bro);
        if (tier >= 2 && _bro.getBackground() != null)
        {
            local bgName = "";
            try { bgName = _bro.getBackground().getNameOnly(); } catch (e) { bgName = ""; }
            if (bgName == null || bgName == "")
                try { bgName = _bro.getBackground().getNameOnly(); } catch (e) { bgName = ""; }
            if (bgName != null && bgName != "")
                return (tier >= 3 ? "高阶 · " : "中阶 · ") + bgName;
        }
    }
    return this.scourgeRefineKindLabel(this.scourgeRefineKind(_bro));
};

S.canScourgeRefineUnit <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || !this.isUndead(_bro))
        return { Ok = false, Reason = "仅限常驻亡灵", NextStage = 0, ReqLevel = 0 };
    if (this.isSoulbound(_bro))
        return { Ok = false, Reason = "不含锁魂者", NextStage = 0, ReqLevel = 0 };
    local stage = this.scourgeRefineStage(_bro);
    if (stage >= this.ScourgeRefineMax)
        return { Ok = false, Reason = "已达最高阶", NextStage = stage, ReqLevel = 0 };
    local nextStage = stage + 1;
    local req = this.ScourgeRefineReqLevel[nextStage];
    local levelOk = _bro.getLevel() >= req || (nextStage == 3 && this.isAscended());
    if (!levelOk)
        return { Ok = false, Reason = "需 " + req + " 级" + (nextStage == 3 ? "或导师飞升" : ""), NextStage = nextStage, ReqLevel = req };
    return { Ok = true, Reason = "", NextStage = nextStage, ReqLevel = req };
};

S.syncScourgeUndeadEffects <- function( _bro )
{
    if (_bro == null || ::MSU.isNull(_bro) || !this.isUndead(_bro))
        return;
    if ("migrateLegacyLeader" in this)
        this.migrateLegacyLeader(_bro);
    local skills = _bro.getSkills();
    if (skills == null)
        return;
    if (this.scourgeRefineStage(_bro) > 0 && !skills.hasSkill("effects.pale_scourge_refine"))
        skills.add(::new(this.SkillDir + "effects/pale_scourge_refine_effect"));
    if (this.isActive() && this.oath() == this.Oath.Scourge && !this.isSoulbound(_bro) && !skills.hasSkill("effects.pale_scourge_formation"))
        skills.add(::new(this.SkillDir + "effects/pale_scourge_formation_effect"));
    if (this.isActive() && this.isAscended() && this.oath() == this.Oath.Scourge && !skills.hasSkill("effects.pale_scourge_ascend"))
        skills.add(::new(this.SkillDir + "effects/pale_scourge_ascend_effect"));
};

S.syncAllScourgeUndeadEffects <- function()
{
    if (!this.isActive())
        return;
    foreach (bro in this.undead())
    {
        this.syncScourgeUndeadEffects(bro);
        if ("syncFollowerBuffsOnBro" in this)
            this.syncFollowerBuffsOnBro(bro, false);
        else
            bro.getSkills().update();
    }
};

S._RefreshingScourgeFormation <- false;
S.refreshScourgeFormation <- function()
{
    if (this._RefreshingScourgeFormation)
        return;
    if (this.Battle == null || !::Tactical.isActive() || !this.isActive() || this.oath() != this.Oath.Scourge)
        return;
    this._RefreshingScourgeFormation = true;
    try
    {
        foreach (bro in ::World.getPlayerRoster().getAll())
        {
            if (bro == null || ::MSU.isNull(bro) || !this.isUndead(bro) || this.isSoulbound(bro))
                continue;
            if (!bro.isAlive() || bro.isDying() || !bro.isPlacedOnMap())
                continue;
            local skills = bro.getSkills();
            if (!skills.hasSkill("effects.pale_scourge_formation"))
                skills.add(::new(this.SkillDir + "effects/pale_scourge_formation_effect"));
            skills.update();
        }
    }
    catch (e)
    {
        ::logError("[PaleSovereign] refreshScourgeFormation: " + e);
    }
    this._RefreshingScourgeFormation = false;
};

S.KillHooks.push(function( _killer, _victim )
{
    if ("refreshScourgeFormation" in S)
        S.refreshScourgeFormation();
});

S.Mod.hook("scripts/entity/tactical/actor", function(q)
{
    q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
    {
        __original(_killer, _skill, _tile, _fatalityType);
        if (S.Battle != null && ::Tactical.isActive() && S.isActive() && S.oath() == S.Oath.Scourge)
            S.refreshScourgeFormation();
    };
});

S.applyScourgeRefine <- function( _bro )
{
    if (!this.isActive() || this.oath() != this.Oath.Scourge)
        return null;
    local check = this.canScourgeRefineUnit(_bro);
    if (!check.Ok)
        return null;
    local cost = this.ScourgeRefineCost;
    if (this.countItems("misc.pale_jade") < cost.Jade || ::World.Assets.getMoney() < cost.Crowns || this.get("Reserve") < cost.Reserve)
        return null;
    for (local i = 0; i < cost.Jade; ++i)
        this.removeMaterial("jade");
    ::World.Assets.addMoney(-cost.Crowns);
    this.set("Reserve", this.get("Reserve") - cost.Reserve);

    local kind = this.scourgeRefineKind(_bro);
    local gains = this.ScourgeRefineGains[kind];
    local nextStage = check.NextStage;
    local props = _bro.getBaseProperties();
    props.Hitpoints += gains.Hitpoints;
    local statText = "最大生命值 +" + gains.Hitpoints;
    if ("MeleeSkill" in gains && gains.MeleeSkill > 0)
    {
        props.MeleeSkill += gains.MeleeSkill;
        statText += "、近战技能 +" + gains.MeleeSkill;
    }
    if ("RangedSkill" in gains && gains.RangedSkill > 0)
    {
        props.RangedSkill += gains.RangedSkill;
        statText += "、远程技能 +" + gains.RangedSkill;
    }
    props.MeleeDefense += gains.MeleeDefense;
    statText += "、近战防御 +" + gains.MeleeDefense;
    props.Stamina += gains.Stamina;
    statText += "、疲劳值上限 +" + gains.Stamina;

    if (kind == "zombie" && nextStage == 3 && props.ActionPoints < 8)
    {
        props.ActionPoints = 8;
        _bro.m.ActionPoints = 8;
        statText += "、行动点上限 7 → 8";
    }

    _bro.getFlags().set("PaleScourgeRefine", nextStage);
    this.syncScourgeUndeadEffects(_bro);
    _bro.getSkills().update();
    _bro.setHitpoints(::Math.min(_bro.getHitpointsMax(), _bro.getHitpoints() + gains.Hitpoints));
    this.followerAwardXP("embalmer", 2);

    local romans = ["", "I", "II", "III"];
    return "防腐秘药与魂玉碎屑一同融入 " + _bro.getName() + " 的躯壳，骨缝间泛起一层沉冷的青光。\n\n（"
        + _bro.getName() + " 完成死灵精炼 " + romans[nextStage] + " 阶：" + statText + "）";
};

S.scourgeRefinePanel <- function( _event, _screen )
{
    local units = this.undead().filter(@(_, bro) !S.isSoulbound(bro)), cost = this.ScourgeRefineCost, names = { Hitpoints = "生命值", MeleeSkill = "近战技能", RangedSkill = "远程技能", MeleeDefense = "近战防御", Stamina = "疲劳值上限" };
    this.craftPage(_screen, "用古代魂玉与防腐尸骸逐阶重塑常驻亡灵的筋骨，每名最多 " + this.ScourgeRefineMax + " 阶。", units.len() == 0 ? "没有可精炼的常驻亡灵。" : "");
    units.sort(@(a, b) b.getLevel() <=> a.getLevel());
    foreach (unit in units)
    {
        local bro = unit, stage = this.scourgeRefineStage(bro), check = this.canScourgeRefineUnit(bro), done = stage >= this.ScourgeRefineMax, kind = this.scourgeRefineKind(bro), gains = this.ScourgeRefineGains[kind], text = "";
        foreach (key in ["Hitpoints", "MeleeSkill", "RangedSkill", "MeleeDefense", "Stamina"])
            if (key in gains)
                text += (text == "" ? "" : "，") + names[key] + " +" + gains[key];
        local traits = done ? [] : [{ name = "精炼 " + (stage + 1) + " 阶", desc = text + (kind == "zombie" && stage == 2 ? "，行动点 7 → 8" : ""), bad = false }];
        this.unitRow(_screen, bro, { verb = "精炼", traits = traits, cost = this.craftCost(cost.Reserve, cost.Crowns, cost.Jade), time = "已精炼 " + stage + " / " + this.ScourgeRefineMax + " 阶",
            need = done ? [] : [{ text = check.ReqLevel + " 级" + (stage == 2 ? "或导师飞升" : ""), short = "需 " + check.ReqLevel + " 级", ok = check.Ok }], state = done ? "已满阶" : "", off = done ? "已完成全部精炼" : "" }, @() S.applyScourgeRefine(bro));
    }
};

S.addPage("x_scourge_refine", "死灵精炼", "reserve_workshop", @(_event, _screen) S.scourgeRefinePanel(_event, _screen));

local campPanelScourgeRefine = S.campPanel;
S.campPanel = function( _event, _screen )
{
    if (this.oath() == this.Oath.Scourge && this.undead().filter(@(_, bro) !S.isSoulbound(bro)).len() > 0)
        this.option(_screen, "死灵精炼", function() { return "@x_scourge_refine"; });
    return campPanelScourgeRefine.call(this, _event, _screen);
};
