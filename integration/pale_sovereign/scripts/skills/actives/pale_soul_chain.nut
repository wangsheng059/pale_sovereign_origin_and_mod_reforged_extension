this.pale_soul_chain <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "actives.pale_soul_chain";
        this.m.Name = "缚魂锁链";
        this.m.Description = "甩出黄铜锁链缠住垂死的强敌，锁住它不散的魂火。只要战后遗骸尚存，便可把它的力量灌入勇士体内。";
        this.m.Icon = "skills/pale_chain.png";
        this.m.IconDisabled = "skills/pale_chain_sw.png";
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsSerialized = false;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 16;
        this.m.MinRange = 1;
        this.m.MaxRange = 6;
        this.m.MaxLevelDifference = 8;
        this.m.IsVisibleTileNeeded = false;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local count = ::PaleSovereign.countItems("misc.pale_chain");
        ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "标记 6 格内生命值 ≤" + ::PaleSovereign.markThreshold() + "% 的【可缚之魂】目标（1 血灵体等无法压血者可直接标记）并施加【锁链牵制】（无法溃逃、近战防御 −10、对导师伤害 −20%），无需视野。胜利且头颅完整（灵体无此限制）即可注魂，每场 1 名。" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "战团持有 " + count + " 根缚魂锁链。需由导师放出勇士后使用，完成注魂时才消耗。" });
        return ret;
    }

    function isHidden()
    {
        local s = ::PaleSovereign;
        return !s.isActive() || s.oath() != s.Oath.Champion;
    }

    function isUsable()
    {
        local s = ::PaleSovereign;
        return !this.isHidden() && this.skill.isUsable() && s.canMarkSoul();
    }

    function onVerifyTarget( _origin, _tile )
    {
        local user = this.getContainer().getActor();
        return this.skill.onVerifyTarget(_origin, _tile) && ::PaleSovereign.isEnemy(user, _tile) && ::PaleSovereign.canMarkEnemy(_tile.getEntity());
    }

    function onUse( _user, _tile )
    {
        if (!this.onVerifyTarget(_user.getTile(), _tile) || !this.isUsable())
            return false;
        local marked = ::PaleSovereign.markSoul(_tile.getEntity());
        if (marked) _tile.getEntity().getFlags().set("FH_SoulMark",true);
        if (marked)
            ::PaleSovereign.playBattleArt("chain", _tile, 30);
        return marked;
    }
});
