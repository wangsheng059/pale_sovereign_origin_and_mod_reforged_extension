local S = ::PaleSovereign;

S.tierLedgerTargets <- function()
{
    if (!this.canUseTierSystem())
        return [];
    local units = this.undead().filter(@(_, bro) bro.isAlive() && bro.getLevel() >= S.TierCost.Level
        && !bro.getFlags().has("PaleSoulbound") && S.getUndeadTier(bro) > 0 && S.getUndeadTier(bro) < 3);
    units.sort(@(a, b) b.getLevel() <=> a.getLevel());
    return units;
};

S.tierLedgerPanel <- function( _event, _screen )
{
    if (!this.canUseTierSystem())
    {
        _screen.Text = "常驻亡灵升阶仅限【亡灵勇士】路线。";
        return;
    }
    local units = this.tierLedgerTargets();
    _screen.Text = "空地上以骨灰与粗盐画好重铸法阵。历经血战、达到 7 级的常驻骷髅、行尸与无根幽魂可以踏入其中，重塑更凶悍的亡者形骸。\n\n"
        + "常规升阶：骷髅 / 行尸需古代魂玉 " + this.TierCost.Jade + " 枚、防腐尸骸 " + this.tierReserveCost() + " 点、" + this.TierCost.Money + " 克朗；无根幽魂需古代魂玉 " + this.TierCost.Jade + " 枚、幽灵之泪 1 颗、" + this.TierCost.Money + " 克朗。\n"
        + "三阶骑兵分支（死亡骑士、无头骑士、缚灵骑士、墓地骑士）需更高阶材料，升阶必得骑术特技组并自动获赠对应坐骑（不带马甲）。"
        + "\n\n古代魂玉　" + this.countItems("misc.pale_jade") + "　防腐尸骸　" + this.get("Reserve") + "　幽灵之泪　" + this.countItems("misc.rf_geist_tear");
    if (units.len() == 0)
        _screen.Text += "\n\n没有可升阶的常驻亡灵（需 7 级且未达高阶）。";
    for (local i = 0; i < units.len(); ++i)
    {
        local target = units[i];
        this.option(_screen, target.getName() + " · " + target.getBackground().getNameOnly() + "（" + target.getLevel() + " 级）", function()
        {
            _event.m.TierUnit = target.getID();
            return "@tier_branch";
        });
    }
};

S.tierBranchPanel <- function( _event, _screen )
{
    local units = this.tierLedgerTargets().filter(@(_, bro) bro.getID() == _event.m.TierUnit);
    if (units.len() == 0)
    {
        _screen.Text = "该单位当前无法升阶。";
        this.option(_screen, "返回选择亡灵", @() "@tier_roster");
        return;
    }

    local target = units[0];
    local background = target.getBackground();
    local choices = this.tierChoicesFor(background);
    local nextLevel = this.tierNewLevel(target, background);
    _screen.Text = target.getName() + " · " + background.getNameOnly() + "　" + target.getLevel() + " → " + nextLevel + " 级";
    if (_screen.ID == "tier_confirm" && choices.find(_event.m.TierBranch) != null)
    {
        this.prepPromotionPortrait(target);
        local chosen = _event.m.TierBranch;
        local branch = this.TierBranches[chosen];
        local cost = this.tierCostFor(chosen, background.m.PaleGhost);
        local costParts = [];
        if (cost.Jade > 0) costParts.push("古代魂玉 " + cost.Jade + " 枚");
        if (cost.GeistTear > 0) costParts.push("幽灵之泪 " + cost.GeistTear + " 颗");
        if (cost.Reserve > 0) costParts.push("防腐尸骸 " + cost.Reserve + " 点");
        if (cost.Money > 0) costParts.push(cost.Money + " 克朗");
        local costLine = "\n\n消耗：" + costParts.reduce(@(a, b) a + "、" + b) + "。";
        local extraNote = "";
        if ("MountGift" in branch && "Mounts" in this && branch.MountGift in this.Mounts.Mounts)
        {
            local mDef = this.Mounts.Mounts[branch.MountGift];
            extraNote += "\n\n骑兵专享：必得【骑术】特技组，并自动获赠 " + mDef.Tier + " 阶【" + mDef.Name + "】（不带马甲；若已有绑定坐骑则原坐骑保留、新坐骑存入仓库）。";
        }
        if ("Headless" in branch && branch.Headless)
            extraNote += "\n\n无首特性：升阶后无法佩戴头盔，当前佩戴的头盔将自动卸下并存入仓库。";
        _screen.Text += "\n\n" + this.tierBranchSummary(chosen)
            + "\n\n升阶会重置基础属性与特技，按新等级返还属性点与特技点；保留天赋星、特质、已学的常驻亡灵专属特技、装备与中阶专长。镀金骨甲清空，升阶后可再次进行。"
            + (background.m.PaleRanged ? "\n\n武器不合用时配发分支武器与弹药，换下的装备送入仓库。" : "")
            + extraNote
            + costLine;
        if (this.tierCanPromote(target, chosen))
            this.option(_screen, "确认升阶为" + branch.Name, @() S.tierPromote(target, chosen));
        else
            _screen.Text += "\n\n材料不足。";
        this.option(_screen, "返回选择分支", @() "@tier_branch");
        return;
    }

    _screen.Text += "\n\n选择" + (background.m.PaleTier == 1 ? "中阶" : "高阶") + "分支。";
    foreach (key in choices)
    {
        local choice = key;
        _screen.Text += "\n\n" + this.tierBranchSummary(choice);
        this.option(_screen, "选择" + this.TierBranches[choice].Name, function()
        {
            _event.m.TierBranch = choice;
            return "@tier_confirm";
        });
    }
    this.option(_screen, "返回选择亡灵", @() "@tier_roster");
};

S.tierBranchSummary <- function( _key )
{
    local branch = this.TierBranches[_key];
    local stats = branch.Stats;
    local sp = this.TierStatSpread;
    local fmt = @(r) r[0] + "–" + r[1];
    local hp = this.branchStatRange(branch, "Hitpoints", 0, sp.Hitpoints, 10);
    local sta = this.tierStaminaRangeFor(branch);
    local ms = this.branchStatRange(branch, "MeleeSkill", 1, sp.MeleeSkill, 1);
    local md = this.branchStatRange(branch, "MeleeDefense", 2, sp.MeleeDefense, -10);
    local isGhost = ("Ghost" in branch) && branch.Ghost;
    local rdText = isGhost ? "999" : fmt(this.branchStatRange(branch, "RangedDefense", 3, sp.RangedDefense, 0));
    local ini = this.branchStatRange(branch, "Initiative", 4, sp.Initiative, 1);
    local brv = this.statRange("Bravery" in branch ? branch.Bravery : (branch.Tier == 2 ? 90 : 100), sp.Bravery, 1);
    local text = "【" + branch.Name + "】" + branch.Description
        + "\n生命 " + fmt(hp) + "　疲劳 " + fmt(sta) + "　近战 " + fmt(ms)
        + ("RangedSkill" in branch ? "　远程 " + fmt(this.statRange(branch.RangedSkill, sp.RangedSkill, 1)) : "")
        + "　近战防御 " + fmt(md) + "　远程防御 " + rdText + "　主动值 " + fmt(ini)
        + "　决心 " + fmt(brv) + "　行动点 " + stats[5];
    foreach (key in branch.Skills)
    {
        local talent = this.TierTalents[key];
        text += "\n" + talent.Name + "　" + talent.Description;
    }
    if (this.isCavalryBranch(_key))
    {
        local c = this.tierCostFor(_key, isGhost);
        local cp = [];
        if (c.Jade > 0) cp.push(c.Jade + " 魂玉");
        if (c.GeistTear > 0) cp.push(c.GeistTear + " 幽灵之泪");
        if (c.Reserve > 0) cp.push(c.Reserve + " 尸骸");
        if (c.Money > 0) cp.push(c.Money + " 克朗");
        local gift = ("MountGift" in branch && "Mounts" in this && branch.MountGift in this.Mounts.Mounts)
            ? ("，赠【" + this.Mounts.Mounts[branch.MountGift].Name + "】（不带马甲）") : "";
        text += "\n骑兵升阶　必得【骑术】" + gift + "；消耗 " + cp.reduce(@(a, b) a + " + " + b) + "。";
    }
    return text;
};
