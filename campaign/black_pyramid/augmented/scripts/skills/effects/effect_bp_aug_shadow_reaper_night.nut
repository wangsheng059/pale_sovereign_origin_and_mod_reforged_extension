// Attached by perk.bp_aug.shadow_reaper at the start of a night-time battle,
// removed when the battle ends or when day-time is detected.

this.effect_bp_aug_shadow_reaper_night <- this.inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "effects.bp_aug.shadow_reaper_night";
		this.m.Name = "暗影收割者";
		this.m.Description = "黑夜是此角色的主场。近战技能、远程技能、主动值、决心和疲劳恢复加成均已生效。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_565.png";
		this.m.IconMini = "perk_bp_shadow_reaper_mini";
		this.m.Overlay = "perk_bp_shadow_reaper";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
		this.m.IsRemovedAfterBattle = true;
		this.m.IsSerialized = false;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();

		ret.push({
			id = 10,
			type = "text",
			icon = "ui/icons/melee_skill.png",
			text = "[color=" + ::Const.UI.Color.PositiveValue + "]+10%[/color] 近战技能"
		});
		ret.push({
			id = 11,
			type = "text",
			icon = "ui/icons/ranged_skill.png",
			text = "[color=" + ::Const.UI.Color.PositiveValue + "]+10%[/color] 远程技能"
		});
		ret.push({
			id = 12,
			type = "text",
			icon = "ui/icons/initiative.png",
			text = "[color=" + ::Const.UI.Color.PositiveValue + "]+10%[/color] 主动值"
		});
		ret.push({
			id = 13,
			type = "text",
			icon = "ui/icons/bravery.png",
			text = "[color=" + ::Const.UI.Color.PositiveValue + "]+10%[/color] 决心"
		});
		ret.push({
			id = 14,
			type = "text",
			icon = "ui/icons/fatigue.png",
			text = "[color=" + ::Const.UI.Color.PositiveValue + "]+3[/color] 每回合疲劳恢复"
		});

		return ret;
	}

	function onUpdate( _properties )
	{
		_properties.MeleeSkillMult  *= 1.10;
		_properties.RangedSkillMult *= 1.10;
		_properties.InitiativeMult  *= 1.10;
		_properties.BraveryMult     *= 1.10;
		_properties.FatigueRecoveryRate += 3;
	}
});
