this.pale_soul_chain <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "actives.pale_soul_chain";
        this.m.Name = "缚魂锁链";
        this.m.Description = "以黄铜锁链标记濒死强敌。本战击杀目标并获胜后，勇士可注魂，天灾可收编锁魂者。";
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
        local s=::PaleSovereign, scourge=s.oath()==s.Oath.Scourge;
        ret.push({ id=10,type="text",icon="ui/icons/special.png",text="每场 1 次，标记 1–6 格内生命值不高于 "+s.markThreshold()+"% 的强敌。"+(scourge?"可标记古帝军团、堕落骑士、墓穴恶鬼、禁咒师和血族。标记后死亡的目标无法复活。"+(s.isAscended()?"":"每类锁魂者每队限 1 名，导师飞升后不限。"):"导师须佩戴主力棺椁，勇士无需出战。可直接标记无法压低生命的灵体。斩首不影响注魂。") });
        ret.push({ id=11,type="text",icon="ui/icons/special.png",text="锁链牵制使目标无法溃逃，近战防御 −10，对导师伤害 −20%。" });
        ret.push({ id=12,type="text",icon="ui/icons/special.png",text="现有锁链 "+count+" 根。标记免费，战后确认"+(scourge?"收编":"注魂")+"才扣 1 根，放弃不扣。"+(s.Battle!=null && s.Battle.SoulUsed?"本场已使用。":"") });
        return ret;
    }

    function isHidden()
    {
        local s = ::PaleSovereign;
        return !s.isActive() || s.oath()==s.Oath.None || this.getContainer()==null || !s.isChief(this.getContainer().getActor());
    }

    function isUsable()
    {
        local s = ::PaleSovereign;
        return !this.isHidden() && this.skill.isUsable() && s.canMarkSoul();
    }

    function onVerifyTarget( _origin, _tile )
    {
        local user = this.getContainer().getActor();
        return _origin!=null && _tile!=null && _origin.getDistanceTo(_tile)>=1 && _origin.getDistanceTo(_tile)<=6 && ::PaleSovereign.canMarkSoul() && this.skill.onVerifyTarget(_origin, _tile) && ::PaleSovereign.isEnemy(user, _tile) && ::PaleSovereign.canMarkEnemy(_tile.getEntity());
    }

    function onUse( _user, _tile )
    {
        if (_tile==null || _user==null || !::PaleSovereign.isChief(_user) || !this.onVerifyTarget(_user.getTile(), _tile) || !this.isUsable())
            return false;
        local marked = ::PaleSovereign.markSoul(_tile.getEntity());
        if (marked)
            ::PaleSovereign.playBattleArt("chain", _tile, 30);
        return marked;
    }
});
