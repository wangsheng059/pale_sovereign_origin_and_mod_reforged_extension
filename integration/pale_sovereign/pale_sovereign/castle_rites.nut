local S = ::PaleSovereign;

// 盐窖：每 5 天产出 1 袋矿盐（trade/salt_item），并可用防腐尸骸 + 矿盐为常驻亡灵施加临时防腐秘仪（数据与效果在 embalm_craft.nut）
S.CastleBuildings.pale_salt_cellar.Page = "castle_salt";
S.CastleBuildings.pale_salt_cellar.Effect = "防腐尸骸上限 +20，每 5 天产出 1 袋矿盐。在古堡停留时，每天免费修补全体常驻亡灵；可消耗防腐尸骸与矿盐为常驻亡灵施加防腐秘仪（5 场）。";
S.CastleBuildings.pale_salt_cellar.Description = S.CastleBuildings.pale_salt_cellar.Flavor + S.CastleBuildings.pale_salt_cellar.Effect;

local castlePanelRites = S.castlePanel;
S.castlePanel = function( _screen )
{
    local id = _screen.ID;
    castlePanelRites.call(this, _screen);
    if (id != "castle_salt" && id.find("castle_rite_") != 0)
        return;
    local town = this.castleHere();
    // 去掉原面板补的返回按钮，换成本页的选项
    if (_screen.Options.len() > 0)
        _screen.Options.pop();
    if (town == null || !this.castleHas(town, "pale_salt_cellar"))
    {
        _screen.Text = "这座古堡还没有盐窖。";
        this.option(_screen, "回到亡灵古堡", @() "@castle");
        return;
    }
    local flags = town.getFlags();
    local today = ::World.getTime().Days;
    local period = ("saltCellarPeriodDays" in this) ? this.saltCellarPeriodDays() : (("SaltCellarPeriodDays" in this) ? this.SaltCellarPeriodDays : 5);
    if (flags.getAsInt("PaleSaltDay") == 0)
        flags.set("PaleSaltDay", today + period);
    local saltDay = flags.getAsInt("PaleSaltDay");
    local salts = this.countItems("misc.salt");

    if (id == "castle_salt")
    {
        _screen.Text = this.CastleBuildings.pale_salt_cellar.Flavor
            + "\n\n防腐师在盐桶之间支起了工作台。盐窖地脉每 " + period + " 天可凝集产出 1 袋矿盐（下一袋在战役第 " + saltDay + " 天）。"
            + "只要尸骸与矿盐齐备，他们可以在出征前为常驻亡灵做些额外的防腐处理。每种秘仪持续参战 5 场，重复施加刷新场数。"
            + "\n\n防腐尸骸　" + this.get("Reserve") + " / " + this.reserveLimit()
            + "　矿盐　" + salts + " 袋"
            + "　常驻亡灵　" + this.undead().len();
        local active = [];
        foreach (bro in this.undead())
        {
            local summary = this.riteSummary(bro);
            if (summary != "")
                active.push(bro.getName() + summary);
        }
        if (active.len() > 0)
            _screen.Text += "\n\n生效中：" + active.reduce(@(a, b) a + "；" + b);
        foreach (i, rite in this.Rites)
        {
            local index = i;
            local sSalt = this.riteSaltCost(rite, false);
            local aSalt = this.riteSaltCost(rite, true);
            this.option(_screen, rite.Name + " · 单名 " + rite.Single + " 尸骸+" + sSalt + " 矿盐 / 全体 " + rite.All + " 尸骸+" + aSalt + " 矿盐",
                function() { S.EmbalmPage = 0; return "@castle_rite_" + index; });
        }
        this.option(_screen, "回到亡灵古堡", @() "@castle");
        return;
    }

    local index = id.slice(12).tointeger();
    local rite = this.Rites[index];
    local sSalt = this.riteSaltCost(rite, false);
    local aSalt = this.riteSaltCost(rite, true);
    _screen.Text = this.RiteFlavor[index] + "\n\n【" + rite.Name + "】" + rite.Effect + "（" + rite.Battles + " 场）。"
        + "\n\n指定 1 名：" + rite.Single + " 点防腐尸骸 + " + sSalt + " 袋矿盐"
        + "　全体常驻亡灵：" + rite.All + " 点防腐尸骸 + " + aSalt + " 袋矿盐"
        + "\n（当前库存：防腐尸骸 " + this.get("Reserve") + " 点、矿盐 " + salts + " 袋）";
    local units = this.undead();
    if (units.len() == 0)
        _screen.Text += "\n\n战团里没有常驻亡灵。";
    else
    {
        if (this.get("Reserve") >= rite.All && salts >= aSalt)
            this.option(_screen, "为全体 " + units.len() + " 名常驻亡灵施加（" + rite.All + " 尸骸 + " + aSalt + " 矿盐）", @() S.applyRite(index, null));
        if (this.get("Reserve") >= rite.Single && salts >= sSalt)
        {
            units.sort(@(a, b) b.getLevel() <=> a.getLevel());
            this.pagedUnits(_screen, units, this.EmbalmPage,
                function( bro )
                {
                    local left = S.riteCharges(bro, rite.Key);
                    return bro.getName() + "（" + bro.getLevel() + " 级" + (left > 0 ? "，还剩 " + left + " 场" : "") + "）";
                },
                @(bro) S.applyRite(index, bro));
        }
        else
        {
            if (this.get("Reserve") < rite.Single)
                _screen.Text += "\n\n防腐尸骸不足（单名至少需 " + rite.Single + " 点）。";
            if (salts < sSalt)
                _screen.Text += "\n\n仓库中的矿盐不足（单名至少需 " + sSalt + " 袋矿盐，可通过盐窖产出或商队采买获取）。";
        }
    }
    this.option(_screen, "回到盐窖", @() "@castle_salt");
};
