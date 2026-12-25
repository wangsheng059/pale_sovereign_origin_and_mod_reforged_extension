// Combat status effect applied to tamed/dominated undead pets (excludes Pale Sovereign Barrow Guard / Lich King).
// Reduces the 7 non-HP positive attributes by the configurable MSU slider percentage (default 15%, range 0-30%).
// Hitpoints, Armor, DamageTotalMult, and negative defense values are left untouched.
this.bgp_bound_restraint_effect <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "effects.bgp_bound_restraint";
		this.m.Name = "魂缚制约";
		this.m.Description = "强行封入棺椁并受主仆死灵契约钳制的魂火难以自由奔涌，使其部分战力受到压制。";
		this.m.Icon = "skills/bgp_necro_bind_skill.png";
		this.m.IconMini = "";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.VeryLast;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = true;
		this.m.IsSerialized = false;
	}

	function getPenaltyPct()
	{
		if ("BGP" in ::getroottable() && ::BGP != null && "NecroPet" in ::BGP && ::BGP.NecroPet != null && "getPetStatPenaltyPct" in ::BGP.NecroPet)
			return ::BGP.NecroPet.getPetStatPenaltyPct();
		if ("AC_PH_Compat" in ::getroottable() && ::AC_PH_Compat != null && "getPetStatPenaltyPct" in ::AC_PH_Compat)
			return ::AC_PH_Compat.getPetStatPenaltyPct();
		return 15;
	}

	function isHidden()
	{
		return this.getPenaltyPct() <= 0;
	}

	function getTooltip()
	{
		local pct = this.getPenaltyPct();
		return [
			{
				id = 1,
				type = "title",
				text = this.getName()
			},
			{
				id = 2,
				type = "description",
				text = this.getDescription()
			},
			{
				id = 10,
				type = "text",
				icon = "ui/icons/special.png",
				text = ::MSU.Text.colorNegative("-" + pct + "%") + " 非生命 7 项正值属性（疲劳值上限、决心、主动值、近战技能、远程技能、近战防御、远程防御）"
			},
			{
				id = 11,
				type = "hint",
				icon = "ui/icons/special.png",
				text = "生命值、护甲、伤害倍率与负值防御不受影响；可在「配件兄弟 → 驯兽」设置中调整（0%–30%）。"
			}
		];
	}

	function onUpdate( _properties )
	{
		local pct = this.getPenaltyPct();
		if (pct <= 0)
			return;
		local mult = 1.0 - pct * 0.01;
		if (_properties.Stamina > 0) _properties.StaminaMult *= mult;
		if (_properties.Bravery > 0) _properties.BraveryMult *= mult;
		if (_properties.Initiative > 0) _properties.InitiativeMult *= mult;
		if (_properties.MeleeSkill > 0) _properties.MeleeSkillMult *= mult;
		if (_properties.RangedSkill > 0) _properties.RangedSkillMult *= mult;
		if (_properties.MeleeDefense > 0) _properties.MeleeDefenseMult *= mult;
		if (_properties.RangedDefense > 0) _properties.RangedDefenseMult *= mult;
	}
});
