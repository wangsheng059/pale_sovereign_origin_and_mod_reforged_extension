// ============================================================
// Black Pyramid: Smith — Smith (tier 7, requires Apprentice).
//
// Opens the anvil once the brother reaches SmithMinLevel. A crippling
// permanent injury (see config) makes the perk go dark: it stays learned,
// but the brother can no longer forge.
//
// Also a status effect, so the state is visible on the character screen.
// ============================================================
this.perk_bp_smith <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "perk.bp_smith";
		this.m.Name = "铁匠";
		this.m.Description = "";
		this.m.Icon = "ui/perks/bp_smith.png";
		this.m.IconDisabled = "ui/perks/bp_smith_sw.png";
		this.m.Type = ::Const.SkillType.Perk | ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	function getName()
	{
		return ::BPSmith.T("SmithName");
	}

	function getDescription()
	{
		local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
		local reached = false;
		try { reached = actor != null && actor.getLevel() >= ::BPSmith.Config.SmithMinLevel; } catch (e) {}
		return ::BPSmith.Tf(reached ? "SmithDescReady" : "SmithDesc", "" + ::BPSmith.Config.SmithMinLevel);
	}

	// +5% XP on top of Apprentice's +5%: the two add up to +10% (not 1.05 * 1.05).
	function onUpdate( _properties )
	{
		local c = ::BPSmith.Config;
		local apprentice = this.getContainer() != null && this.getContainer().hasSkill(::BPSmith.PerkApprentice);
		local baseMult = apprentice ? c.ApprenticeXPMult : 1.0;
		_properties.XPGainMult *= (baseMult + c.SmithXPBonus) / baseMult;
	}

	function isCrippled()
	{
		local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
		if (actor == null) return false;
		return ::BPSmith.isCrippled(actor);
	}

	function getIcon()
	{
		return this.isCrippled() ? this.m.IconDisabled : this.m.Icon;
	}

	function getTooltip()
	{
		local ret = [
			{ id = 1, type = "title", text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
		if (actor == null) return ret;

		if (::BPSmith.isCrippled(actor))
		{
			ret.push({ id = 10, type = "text", icon = "ui/tooltips/warning.png",
				text = "[color=" + ::Const.UI.Color.NegativeValue + "]" + ::BPSmith.T("SmithBlocked") + "[/color]" });
		}
		else if (actor.getLevel() < ::BPSmith.Config.SmithMinLevel)
		{
			ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
				text = ::BPSmith.Tf("SmithTooLow", "" + ::BPSmith.Config.SmithMinLevel) });
		}
		else
		{
			ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
				text = ::BPSmith.Tf("SmithReady", "" + ::BPSmith.getBonusCap(actor.getLevel())) });
		}

		local c = ::BPSmith.Config;
		ret.push({ id = 11, type = "text", icon = "ui/icons/special.png",
			text = ::BPSmith.Tf("SmithGrowthInfo", "" + c.GrowthChanceForge, "" + c.GrowthChanceFamed, "" + c.GrowthChanceTemper) });

		ret.push({ id = 13, type = "text", icon = "ui/icons/fatigue.png", text = ::BPSmith.T("SmithExhaustInfo") });

		local totals = ::BPSmith.growthTotals(actor);
		if (totals != null)
			ret.push({ id = 12, type = "text", icon = "ui/icons/plus.png", text = ::BPSmith.Tf("SmithGrowthTotal", totals) });
		return ret;
	}
});
