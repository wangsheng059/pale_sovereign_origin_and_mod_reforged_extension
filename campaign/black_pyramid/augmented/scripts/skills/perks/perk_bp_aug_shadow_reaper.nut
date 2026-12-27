this.perk_bp_aug_shadow_reaper <- this.inherit("scripts/skills/skill", {
	m = {
		EffectID = "effects.bp_aug.shadow_reaper_night"
	},
	function create()
	{
		this.m.ID = "perk.bp_aug.shadow_reaper";
		this.m.Name = "暗影收割者";
		this.m.Description = "如同幽灵般穿梭于黑暗的褶皱之间。\n\n"
			+ "夜间战斗时，近战技能、远程技能、最大主动值和决心提高 [color="
			+ ::Const.UI.Color.PositiveValue + "]+10%[/color]，每回合疲劳恢复提高 [color="
			+ ::Const.UI.Color.PositiveValue + "]+3[/color]点每回合疲劳恢复。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_565.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_565_sw.png";
		this.m.Type = ::Const.SkillType.Perk;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
	}

	// All bonuses live in the status effect, which is attached by onCombatStarted/onTurnStart
	// when the world is in night-time. The perk itself is a passive marker.
	function isNightTime()
	{
		if (!("World" in getroottable()) || ::World == null) return false;
		local t = ::World.getTime();
		return !t.IsDaytime;
	}

	function refreshNightEffect()
	{
		local container = this.getContainer();
		local hasEffect = container.hasSkill(this.m.EffectID);
		local night = this.isNightTime();

		if (night && !hasEffect)
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_shadow_reaper_night"));
		}
		else if (!night && hasEffect)
		{
			container.removeByID(this.m.EffectID);
		}
	}

	function onCombatStarted()
	{
		this.skill.onCombatStarted();
		this.refreshNightEffect();
	}

	function onTurnStart()
	{
		this.skill.onTurnStart();
		this.refreshNightEffect();
	}

	function onCombatFinished()
	{
		this.skill.onCombatFinished();
		local container = this.getContainer();
		if (container.hasSkill(this.m.EffectID))
		{
			container.removeByID(this.m.EffectID);
		}
	}
});
