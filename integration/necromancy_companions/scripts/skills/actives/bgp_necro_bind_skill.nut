// Bind shares its destination, acquisition and identity checks with taming.
this.bgp_necro_bind_skill <- ::inherit("scripts/skills/skill", {
	m = { Limit = 3 },
	function create()
	{
		this.m.ID = "actives.bgp_necro_bind";
		this.m.Name = "驱役亡灵";
		this.m.Description = "以意志锁住亡灵的魂火。你可以收回亲手复活的仆从，也可以趁敌方亡灵虚弱时将它收入棺椁，成为战团的亡灵宠物。";
		this.m.Icon = "skills/bgp_necro_bind_skill.png";
		this.m.IconDisabled = "skills/bgp_necro_bind_skill_sw.png";
		this.m.Overlay = "";
		this.m.SoundOnUse = [
			"sounds/enemies/necromancer_01.wav",
			"sounds/enemies/necromancer_02.wav",
			"sounds/enemies/necromancer_03.wav"
		];
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.UtilityTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsTargetingActor = true;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.ActionPointCost = 4;
		this.m.FatigueCost = 18;
		this.m.MinRange = 1;
		this.m.MaxRange = 6;
		this.m.MaxLevelDifference = 8;
		this.m.AIBehaviorID = null;
	}

	function getEnemyHpThresholdPct( _user )
	{
		return ::Math.min(30, 5 + ::Math.floor(::BGP.Necro.getWill(_user) / 8.0));
	}

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();
		local user = this.getContainer().getActor();
        ret.push({id=9,type="text",icon="ui/icons/special.png",text="每场最多成功驱役 "+this.m.Limit+" 次，本场剩余 "+(this.m.Limit-this.used(user))+" 次。"});
		local pct = this.getEnemyHpThresholdPct(user);
		local resolve = ::BGP.Necro.getResolve(user);
		local injuryClause = ::BGP.NecroPet.isPermanentInjuryEnabled() ? ("，并随机获得 " + ::MSU.Text.colorNegative("1") + " 处永久伤") : "";
		local penPct = ::BGP.NecroPet.getPetStatPenaltyPct();
		local restraintClause = penPct > 0 ? ("，出战时受「魂缚制约」（生命外 7 项正值属性 " + ::MSU.Text.colorNegative("-" + penPct + "%") + "）") : "";
		ret.extend([
			{ id = 10, type = "text", icon = "ui/icons/special.png", text = "目标为 " + ::MSU.Text.colorPositive("6") + " 格内你亲手复活的友军（不含临时召唤的僵尸与骷髅，不限生命），或生命不高于 " + ::MSU.Text.colorPositive(pct + "%") + "（5% + ⌊(当前决心 " + resolve + " − 20) / 8⌋%，上限 30%）的敌方亡灵（含吸血巨蝠、霜翼渡鸦、荒坟鸦群和地狱犬，须有对应宠物类型）" },
            { id = 11, type = "text", icon = "ui/icons/special.png", text = (::AC.Acquire.destination(user, "bind") == "stash" ?
                "保留当前棺椁，新棺椁直接入库。" : "饰品栏空时直接装备，本场不能再放出。") +
                "保留属性、名字、生命上限和当前伤势" + restraintClause + injuryClause },
			{ id = 12, type = "text", icon = "ui/icons/special.png", text = "之后和其他饰品栏的宠物一样放出、收回、升级，升级时从亡灵特质池抽特质，11 级得到死灵契约" },
			{ id = 13, type = "text", icon = "ui/icons/special.png", text = "保留目标的武器和护甲，每次放出时恢复满耐久，装备不会掉落。收服骑兵只获得骑手，坐骑与鞍甲按战后规则另行结算。" },
			{ id = 14, type = "text", icon = "ui/icons/warning.png", text = "每成功收服一只，施法者的「驯化亡灵」延长 " + ::MSU.Text.colorNegative("3") + " 天（只累计天数，全属性 " + ::MSU.Text.colorNegative("-50%") + "、行动点 " + ::MSU.Text.colorNegative("-3") + "）" }
		]);
		if (!this.hasDestination(user))
            ret.push({ id=20, type="text", icon="ui/icons/warning.png", text=::MSU.Text.colorNegative(
                "需要空饰品栏，或佩戴亡灵宠物并留出一格仓库") });
		return ret;
	}

    function hasDestination(_user)
    {
        return ::AC.Acquire.destination(_user, "bind") != "";
    }

    function onCombatStarted()
    {
        local actor=this.getContainer().getActor();
        actor.m.BGP_BindCount <- 0;
    }

    function used(user)
    {
        return "BGP_BindCount" in user.m ? user.m.BGP_BindCount : 0;
    }

    function spent(user)
    {
        return this.used(user) >= this.m.Limit;
    }

	function isUsable()
	{
		return !this.spent(this.getContainer().getActor()) && this.skill.isUsable() && this.hasDestination(this.getContainer().getActor());
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
        if (_originTile==null || _targetTile == null || !_targetTile.IsOccupiedByActor || _originTile.getDistanceTo(_targetTile)>6)
			return false;
		if (!this.skill.onVerifyTarget(_originTile, _targetTile))
			return false;
		return this.canCommand(this.getContainer().getActor(), _targetTile.getEntity());
	}

	function canCommand( user, target )
	{
        if (this.spent(user) || target.getFlags().get("FH_SoulMark")==true || !::AC.Acquire.eligible(user,target,"bind") || user.getID() == target.getID()) return false;
		// Temporary zombies/skeletons created by Summon Zombie / Summon Skeleton cannot be bound into coffins.
		if (target.getFlags().has("PaleSummoned") || target.getFlags().has("PaleFormationSummon"))
			return false;
		if (target.isAlliedWith(user))
		{
			local master = ::BGP.Necro.getMaster(target);
			if (master == null || master.getID() != user.getID())
				return false;
		}
		else
		{
			local pct = this.getEnemyHpThresholdPct(user);
			if (!::BGP.NecroPet.requiresBind(target) || target.getHitpoints() * 100 > target.getHitpointsMax() * pct)
				return false;
		}
		try
		{
			if (target.m.Item != null)
				return false;
		}
		catch (e)
		{
		}
		return ::BGP.NecroPet.getTypeForEntity(target, false) != null;
	}

    function onUse( _user, _targetTile )
    {
        if (_user == null || _user.getID() != this.getContainer().getActor().getID() ||
            !this.hasDestination(_user) || !this.onVerifyTarget(_user.getTile(), _targetTile)) return false;
        local target = _targetTile.getEntity();
        local type = ::BGP.NecroPet.getTypeForEntity(target, false);
        if (type == null || !::AC.Acquire.commit(_user, target, type, "bind")) return false;
        _user.m.BGP_BindCount <- this.used(_user) + 1;
        return true;
    }
});
