// Resolve-anchored taming probability (Plan 1B: 100 Resolve = 50% anchor, living humans only)
// and UI hit-chance visibility for companions_tame.
// Keeps Const.Companions.TameChance.Default (30.0) untouched so actor.nut death drops stay 3%.
::BGP.Tame <- {};

::BGP.Tame.AnchorMaxPct <- 50.0;
::BGP.Tame.DefaultMult <- 15.0;
::BGP.Tame.BeastmasterMult <- 1.35;
::BGP.Tame.RootedMult <- 1.20;

::BGP.Tame.isUndeadTamer <- function( _actor )
{
	if (_actor == null)
		return true;
	try
	{
		local f = _actor.getFlags();
		if (f.has("undead") || f.has("PalePermanentUndead") || f.has("PaleSoulbound"))
			return true;
	}
	catch (e)
	{
	}
	return false;
};

// Resolve anchor: 100 Resolve = 1.00 (capped), linear R/100 down to 0.20 floor (R <= 20).
::BGP.Tame.getResolveMult <- function( _actor )
{
	local r = ::BGP.Necro.getResolve(_actor);
	return ::Math.minf(1.0, ::Math.maxf(0.20, r.tofloat() / 100.0));
};

::BGP.Tame.isBeastmaster <- function( _actor )
{
	return _actor != null && _actor.getSkills().hasSkill("background.companions_beastmaster");
};

::BGP.Tame.getMult <- function()
{
	try
	{
		if ("AC" in ::getroottable() && "getTameChanceMult" in ::AC)
			return ::AC.getTameChanceMult();
	}
	catch (e)
	{
	}
	try
	{
		if ("TameChanceMult" in ::Const.Companions)
			return ::Const.Companions.TameChanceMult;
	}
	catch (e)
	{
	}
	return ::BGP.Tame.DefaultMult;
};

::BGP.Tame.getAnchorPct <- function( _actor )
{
	local anchor = ::BGP.Tame.AnchorMaxPct * (::BGP.Tame.getMult().tofloat() / ::BGP.Tame.DefaultMult);
	if (::BGP.Tame.isBeastmaster(_actor))
		anchor *= ::BGP.Tame.BeastmasterMult;
	return anchor;
};

::BGP.Tame.calcChancePct <- function( _actor, _target )
{
	if (_actor == null || _target == null || ::BGP.Tame.isUndeadTamer(_actor))
		return 0.0;
	local missing = ::Math.maxf(0.0, 1.0 - _target.getHitpointsPct());
	local pct = missing * ::BGP.Tame.getAnchorPct(_actor) * ::BGP.Tame.getResolveMult(_actor);
	try
	{
		if (_target.getCurrentProperties().IsRooted)
			pct *= ::BGP.Tame.RootedMult;
	}
	catch (e)
	{
	}
	return ::Math.minf(100.0, ::Math.maxf(0.0, pct));
};

::BGP.Tame.calcRefPct <- function( _actor, _remainPct )
{
	if (_actor == null || ::BGP.Tame.isUndeadTamer(_actor))
		return 0.0;
	local missing = ::Math.maxf(0.0, 1.0 - _remainPct);
	local pct = missing * ::BGP.Tame.getAnchorPct(_actor) * ::BGP.Tame.getResolveMult(_actor);
	return ::Math.minf(100.0, ::Math.maxf(0.0, pct));
};

::BGP.Tame.formatPct <- function( _pct )
{
	return (::Math.round(_pct * 10.0) / 10.0) + "%";
};

if (::BGP.HasAC)
{
	::LocalNecroAC.hook("scripts/companions/player/companions_tame", function(q)
	{
		q.create = @(__original) function()
		{
			__original();
			this.m.IsUsingHitchance = true;
		};

		// Only living human brothers may tame beasts/undead; permanent undead and soulbound cannot.
		q.isHidden = @(__original) function()
		{
			local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
			if (::BGP.Tame.isUndeadTamer(actor))
				return true;
			return __original();
		};

		q.isUsable = @(__original) function()
		{
			local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
			if (::BGP.Tame.isUndeadTamer(actor))
				return false;
			return __original();
		};

		q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
		{
			local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
			if (::BGP.Tame.isUndeadTamer(actor))
				return false;
			return __original(_originTile, _targetTile);
		};

		q.getTameChancePct <- function( _targetEntity )
		{
			return ::BGP.Tame.calcChancePct(this.getContainer().getActor(), _targetEntity);
		};

		q.getHitchance = @(__original) function( _targetEntity )
		{
			return ::Math.round(this.getTameChancePct(_targetEntity)).tointeger();
		};

		q.getHitFactors <- function( _targetTile )
		{
			local ret = [];
			if (_targetTile == null || !_targetTile.IsOccupiedByActor)
				return ret;
			local target = _targetTile.getEntity();
			local actor = this.getContainer().getActor();
			if (target == null || actor == null)
				return ret;

			local isBM = ::BGP.Tame.isBeastmaster(actor);
			local mult = ::BGP.Tame.getMult();
			local anchor = ::BGP.Tame.formatPct(::BGP.Tame.getAnchorPct(actor));
			ret.push({
				icon = "ui/tooltips/positive.png",
				text = (isBM ? "驯兽师专精上限 " : "满额锚点上限 ") + anchor + "（当前倍率 " + mult + "×）"
			});

			local remainPct = ::Math.round(target.getHitpointsPct() * 100.0);
			local lostPct = ::Math.max(0, 100 - remainPct);
			ret.push({
				icon = lostPct > 0 ? "ui/tooltips/positive.png" : "ui/tooltips/negative.png",
				text = "目标剩余生命 " + remainPct + "%（已损失 " + lostPct + "%）"
			});

			local resolve = ::BGP.Necro.getResolve(actor);
			local rMult = ::BGP.Tame.getResolveMult(actor);
			local rStr = (::Math.round(rMult * 100.0) / 100.0) + "";
			ret.push({
				icon = rMult >= 0.80 ? "ui/tooltips/positive.png" : "ui/tooltips/negative.png",
				text = "当前决心 " + resolve + "（以 100 为锚点，决心系数 ×" + rStr + "）"
			});

			try
			{
				if (target.getCurrentProperties().IsRooted)
					ret.push({ icon = "ui/tooltips/positive.png", text = "目标已被定身（×1.20）" });
			}
			catch (e)
			{
			}
			return ret;
		};

		q.getTooltip = @(__original) function()
		{
			local ret = __original();
			local actor = this.getContainer().getActor();
			local resolve = ::BGP.Necro.getResolve(actor);
			local rMult = ::BGP.Tame.getResolveMult(actor);
			local rStr = (::Math.round(rMult * 100.0) / 100.0) + "";
			local isBM = ::BGP.Tame.isBeastmaster(actor);
			ret.push({
				id = 8,
				type = "text",
				icon = "ui/icons/bravery.png",
				text = "当前决心 " + ::MSU.Text.colorPositive(resolve + "") + "（以 100 为满额锚点 50%，当前系数 ×" + rStr + "）" + (isBM ? "，驯兽师额外 ×1.35" : "")
			});
			ret.push({
				id = 9,
				type = "text",
				icon = "ui/icons/hitchance.png",
				text = "未定身参考成功率：目标剩 50% 血 " + ::BGP.Tame.formatPct(::BGP.Tame.calcRefPct(actor, 0.50))
					+ " / 25% 血 " + ::BGP.Tame.formatPct(::BGP.Tame.calcRefPct(actor, 0.25))
					+ " / 10% 血 " + ::MSU.Text.colorPositive(::BGP.Tame.formatPct(::BGP.Tame.calcRefPct(actor, 0.10)))
					+ " / 5% 血 " + ::MSU.Text.colorPositive(::BGP.Tame.formatPct(::BGP.Tame.calcRefPct(actor, 0.05)))
			});
			local s = actor.getSkills();
			local hasGrandmaster = s.hasSkill("perk.bgp_necro_grandmaster");
			local showNecroHint = (s.hasSkill("background.bgp_necromancer") || s.hasSkill("background.pale_necromancer")) && !hasGrandmaster;
			local injuryClause = ::BGP.NecroPet.isPermanentInjuryEnabled() ? ("，并随机带有 " + ::MSU.Text.colorNegative("1") + " 处永久伤") : "";
			local penPct = ::BGP.NecroPet.getPetStatPenaltyPct();
			local restraintClause = penPct > 0 ? ("；出战时受制约，生命外 7 项正值属性 " + ::MSU.Text.colorNegative("-" + penPct + "%")) : "";
			ret.push({
				id = 11,
				type = "text",
				icon = "ui/icons/special.png",
				text = "仅活人兄弟可用；目标被定身时额外 ×1.20；驯服所得宠物保留完整生命" + restraintClause + injuryClause + (showNecroHint ? "；学会“亡灵法术大师”后可驯服亡灵" : "")
			});
			if (hasGrandmaster)
			{
				ret.push({
					id = 12,
					type = "text",
					icon = "ui/icons/warning.png",
					text = "成功驯服亡灵后施法者进入 " + ::MSU.Text.colorNegative("3") + " 天「驯化亡灵」状态（全属性 " + ::MSU.Text.colorNegative("-50%") + "、行动点 " + ::MSU.Text.colorNegative("-3") + "；驯服普通野兽不受影响）"
				});
			}
			return ret;
		};
	});
}
