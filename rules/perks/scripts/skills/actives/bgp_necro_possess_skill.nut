// Possess Undead: base 4 AP, 18 Fatigue, range 99, base 2 turns (+1 with Grandmaster),
// targets an allied undead actor; integrates with Necromancy Mastery cost reduction.
this.bgp_necro_possess_skill <- ::inherit("scripts/skills/actives/possess_undead_skill", {
	m = {
		BaseAP = 4,
		BaseFatigue = 18
	},
	function create()
	{
		this.possess_undead_skill.create();
		this.m.Icon = "ui/perks/perk_bgp_necro_possess.png";
		this.m.IconDisabled = "ui/perks/perk_bgp_necro_possess_sw.png";
		this.m.ActionPointCost = 4;
		this.m.FatigueCost = 18;
		this.m.BaseAP = 4;
		this.m.BaseFatigue = 18;
		this.m.IsSerialized = false;
		this.m.AIBehaviorID = null;
		this.m.Description = "把意志灌进一个友方亡灵，让它获得巨额加成！";
	}

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();
		local actor = this.getContainer().getActor();
		local w = ::BGP.Necro.getWill(actor);
		local turns = 2 + ::BGP.Necro.spellDurationBonus(actor);
		ret.extend([
			{ id = 10, type = "text", icon = "ui/icons/vision.png", text = "施法距离 " + ::MSU.Text.colorPositive(this.getMaxRange()) + " 格，不需要视野；目标为一名友方亡灵" },
			{ id = 11, type = "text", icon = "ui/icons/action_points.png", text = "被支配者行动点上限变为 " + ::MSU.Text.colorPositive("12") + "（并立刻补满当回合行动点）、主动值 " + ::MSU.Text.colorPositive("+30") },
			{ id = 12, type = "text", icon = "ui/icons/melee_skill.png", text = "近战技能 " + ::MSU.Text.colorPositive("+" + ::BGP.Necro.WillScale.PossessMeleeSkill(w)) + "、近战 / 远程防御 " + ::MSU.Text.colorPositive("+6") + "、受到的伤害 " + ::MSU.Text.colorPositive("-" + ::Math.round(::BGP.Necro.WillScale.PossessReduction(w)) + "%") + ::BGP.Necro.willText(w) },
			{ id = 13, type = "text", icon = "ui/icons/special.png", text = "持续至目标第 " + ::MSU.Text.colorPositive(turns) + " 个回合结束（同一时间只能支配 1 名亡灵；施法者受重伤或目标阵亡时提前中断）" }
		]);
		return ret;
	}

	function onUse( _user, _targetTile )
	{
		local w = ::BGP.Necro.getWill(_user);
		local extra = ::BGP.Necro.spellDurationBonus(_user);
		local turns = 2 + extra;
		local target = _targetTile.getEntity();
		local ret = this.possess_undead_skill.onUse(_user, _targetTile);
		try
		{
			local fx = target.getSkills().getSkillByID("effects.possessed_undead");
			if (fx != null)
			{
				fx.m.BGP_Will = w;
				fx.m.BGP_TurnsLeft = turns;
				fx.m.BGP_Extended = (extra > 0);
				target.getSkills().update();
				target.setDirty(true);
			}
			local pfx = _user.getSkills().getSkillByID("effects.possessing_undead");
			if (pfx != null)
				pfx.m.BGP_KeepWhilePossessed = true;
		}
		catch (e)
		{
			::logError("mod_bg_unique_perks: 支配亡灵决心加成失败: " + e);
		}
		return ret;
	}

	function onAfterUpdate( _properties )
	{
		::BGP.Necro.applyCost(this, this.m.BaseAP, this.m.BaseFatigue);
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
		if (!_targetTile.IsOccupiedByActor)
			return false;
		if (!this.skill.onVerifyTarget(_originTile, _targetTile))
			return false;
		local target = _targetTile.getEntity();
		local user = this.getContainer().getActor();
		if (target.getID() == user.getID() || !target.isAlliedWith(user))
			return false;
		if (!target.getFlags().has("undead"))
			return false;
		if (target.getSkills().hasSkill("effects.possessed_undead"))
			return false;
		return true;
	}
});
