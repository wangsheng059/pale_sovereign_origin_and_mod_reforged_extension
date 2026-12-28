local S = ::PaleSovereign;

// 盐窖：每 5 天产出 1 袋矿盐（trade/salt_item），并可用防腐尸骸 + 矿盐为常驻亡灵施加临时防腐秘仪（数据与效果在 embalm_craft.nut）
S.CastleBuildings.pale_salt_cellar.Page = "castle_salt";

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
    local pay = function( _rite, _all )
    {
        local out = S.craftCost(_all ? _rite.All : _rite.Single);
        out.push(S.craftSalt(S.riteSaltCost(_rite, _all)));
        return out;
    };
    local units = this.undead(), effect = @(_rite) [{ name = "效果", desc = _rite.Effect, bad = false }];
    if (id == "castle_salt")
    {
        this.craftPage(_screen, "为常驻亡灵施加防腐秘仪，持续参战 5 场，重复施加刷新场数。盐窖每 " + period + " 天产出 1 袋矿盐，下一袋在第 " + saltDay + " 天。");
        foreach (i, rite in this.Rites)
        {
            local index = i, key = rite.Key, count = units.filter(@(_, bro) S.riteCharges(bro, key) > 0).len();
            this.craftRow(_screen, { verb = "选定秘仪", open = true, name = rite.Name, icon = rite.Icon, sub = "生效中 " + count + " / " + units.len() + " 名", state = " ", kind = "防腐秘仪 · " + rite.Battles + " 场", lore = this.RiteFlavor[i], traits = effect(rite), cost = pay(rite, false) },
                @() "@castle_rite_" + index);
        }
        this.option(_screen, "回到亡灵古堡", @() "@castle");
        return;
    }

    local index = id.slice(12).tointeger(), rite = this.Rites[index];
    this.craftPage(_screen, "【" + rite.Name + "】持续参战 " + rite.Battles + " 场，重复施加刷新场数。", units.len() == 0 ? "战团里没有常驻亡灵。" : "");
    if (units.len() > 0)
        this.craftRow(_screen, { verb = "全体施加", name = "全体常驻亡灵", icon = rite.Icon, sub = units.len() + " 名", kind = rite.Name + " · " + units.len() + " 名", lore = this.RiteFlavor[index], traits = effect(rite), cost = pay(rite, true) }, @() S.applyRite(index, null));
    units.sort(@(a, b) b.getLevel() <=> a.getLevel());
    foreach (unit in units)
    {
        local bro = unit, left = this.riteCharges(bro, rite.Key);
        this.unitRow(_screen, bro, { verb = "施加", state = left > 0 ? "还剩 " + left + " 场" : "", traits = [{ name = rite.Name, desc = rite.Effect, bad = false }], cost = pay(rite, false) }, @() S.applyRite(index, bro));
    }
    this.option(_screen, "回到盐窖", @() "@castle_salt");
};
