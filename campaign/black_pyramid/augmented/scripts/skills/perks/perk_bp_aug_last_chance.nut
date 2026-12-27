// =============================================================================
//  Last Chance - perk.bp_aug.last_chance
//  Tier 7 of pg.rf_heavy_armor (alongside Body Fortress; alternatives).
//  Hard-gated behind perk.battle_forged.
//
//  Activates while below 45% Hitpoints — a "cornered hero" defensive surge.
//  Grants +1 Melee Defense and +1 Ranged Defense for every Hitpoint missing
//  past the 45% threshold, capped at +20 OR at two-thirds of the activation
//  threshold for hardier men, whichever is higher.
//
//    Formula: threshold = floor(maxHP * ActivationPct)
//             cap       = max(20, floor(threshold * CapToThresholdRatio))
//             bonus     = min(cap, threshold - currentHP)
//
//  Why a scaling cap: the activation threshold already scales with maxHP
//  (it's a percentage), but a flat +20 cap meant that a 100-HP champion
//  spent his entire last 25 HP locked at the cap, getting no further
//  reward for the HP investment.
//
//  Why two-thirds of the threshold specifically: it ties the cap directly
//  to the same anchor as the activation gate. The "danger zone" runs from
//  45%->0% HP; the cap is reached at the two-thirds mark of that zone,
//  i.e. when the bro has burned through two-thirds of his "below-threshold"
//  HP budget. If the activation gate ever moves, the cap follows on its own
//  and the perk's character is preserved — no second magic number to retune.
//
//    Examples (max HP 60, line trooper — unchanged behaviour):
//      Threshold = floor(60 * 0.45)        = 27
//      Cap       = max(20, floor(27*0.66)) = 20   (the floor binds)
//      HP 27 -> 0
//      HP  7 -> 20 (cap)
//      HP  1 -> 20 (cap)
//
//    Examples (max HP 80):
//      Threshold = floor(80 * 0.45)        = 36
//      Cap       = max(20, floor(36*0.66)) = 23
//      HP 36 -> 0
//      HP 25 -> 11
//      HP 13 -> 23 (cap)
//      HP  1 -> 23 (cap)
//
//    Examples (max HP 100, rare champion):
//      Threshold = floor(100 * 0.45)       = 45
//      Cap       = max(20, floor(45*0.66)) = 29
//      HP 45 -> 0
//      HP 25 -> 20
//      HP 16 -> 29 (cap)
//      HP  1 -> 29 (cap)
//
//  Deep-trouble layer (HP < 20%): immunity to fresh injuries AND to morale
//  loss from losing HP. The bro hits a calm, focused state where pain and
//  fear no longer register — pure flow.
//
//  Hidden from the active-effect strip while dormant (HP >= 45%); the perk
//  itself remains visible on the character screen.
// =============================================================================

this.perk_bp_aug_last_chance <- this.inherit("scripts/skills/skill", {
	m = {
		ActivationPct        = 0.45,   // HP% at which the MD/RD bonus engages
		ImmunityPct          = 0.20,   // HP% at which the immunity layer engages
		BonusCapMin          = 20,     // floor on the MD/RD bonus cap (line trooper baseline)
		CapToThresholdRatio  = 0.66    // cap = two-thirds of the activation threshold
	},

	function create()
	{
		this.m.ID          = "perk.bp_aug.last_chance";
		this.m.Name        = "最后机会";
		this.m.Description = "\"活得最久的人，并非那个死得最多的人。\"\n\n"
			+ "多年挨过醉汉斗殴者的拳头、刀战幸存者的利刃，以及兽人棍棒的重击，"
			+ "反而赋予你一种奇异的天赋：处境越糟，你就越冷静。"
			+ "当大多数人视野收窄、双手颤抖时，你却稳住了心神，甚至能提前一瞬看清"
			+ "下一击的轨迹——接着是再下一击，一次又一次。"
			+ "身体会受伤，但身体记得每一次挨打。\n\n"
			+ "当生命值低于[color=" + ::Const.UI.Color.PositiveValue + "]45%[/color]时，"
			+ "每低于45%生命值阈值一点，便获得[color=" + ::Const.UI.Color.PositiveValue + "]+1近战防御[/color]和"
			+ "[color=" + ::Const.UI.Color.PositiveValue + "]+1远程防御[/color]。"
			+ "该加成最高为[color="
			+ ::Const.UI.Color.PositiveValue + "]+20[/color]；对于生命值上限较高的角色，上限则为45%生命值阈值的三分之二，两者取较高值（例如生命值上限为100的冠军，最高可获得[color="
			+ ::Const.UI.Color.PositiveValue + "]+29[/color]）。\n\n"
			+ "当生命值低于[color=" + ::Const.UI.Color.PositiveValue + "]20%[/color]时，你还将免疫"
			+ "[color=" + ::Const.UI.Color.PositiveValue + "]新受伤[/color]的效果，以及通常因受伤而产生的"
			+ "[color=" + ::Const.UI.Color.PositiveValue + "]士气损失[/color]。";
		this.m.Icon         = "ui/perks/BP_Augmenteds/perk_577.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_577_sw.png";
		this.m.Type         = ::Const.SkillType.Perk;
		this.m.Order        = ::Const.SkillOrder.Perk;
		this.m.IsActive     = false;
		this.m.IsStacking   = false;
		this.m.IsHidden     = false;
	}

	// Activation threshold in absolute HP: floor(maxHP * ActivationPct).
	// Single source of truth used by both getDefenseBonus() and getBonusCap()
	// so the two values can never drift apart.
	function getThreshold()
	{
		local maxHP = this.getContainer().getActor().getHitpointsMax();
		return ::Math.floor(maxHP * this.m.ActivationPct);
	}

	// Per-bro defense cap: max(BonusCapMin, floor(threshold * CapToThresholdRatio)).
	// Anchoring the cap to the threshold (rather than to maxHP directly)
	// keeps the "danger zone" and the "max payoff point" in fixed
	// proportion: the bro hits the cap when he has burned through
	// two-thirds of his below-threshold HP budget, regardless of how
	// high his maxHP is. If ActivationPct is ever retuned, the cap
	// follows automatically.
	function getBonusCap()
	{
		return ::Math.max(this.m.BonusCapMin,
		                  ::Math.floor(this.getThreshold() * this.m.CapToThresholdRatio));
	}

	// HP missing past the 45% threshold, clamped to [0, getBonusCap()].
	function getDefenseBonus()
	{
		local curHP     = this.getContainer().getActor().getHitpoints();
		local threshold = this.getThreshold();
		if (curHP >= threshold) return 0;
		return ::Math.min(this.getBonusCap(), threshold - curHP);
	}

	function isImmunityActive()
	{
		return this.getContainer().getActor().getHitpointsPct() < this.m.ImmunityPct;
	}

	function isHidden()
	{
		// Hide from the active-effect strip while dormant; the perk itself
		// remains visible on the character screen.
		return this.getDefenseBonus() == 0;
	}

	function getTooltip()
	{
		local tooltip = this.skill.getTooltip();
		local bonus   = this.getDefenseBonus();
		local cap     = this.getBonusCap();

		if (bonus > 0)
		{
			tooltip.push({
				id = 10, type = "text", icon = "ui/icons/melee_defense.png",
				text = "当前提供[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ bonus + "[/color]点近战防御和[color="
					+ ::Const.UI.Color.PositiveValue + "]+" + bonus + "[/color]点远程防御"
					+ "（该角色的加成上限：[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ cap + "[/color])"
			});

			if (this.isImmunityActive())
			{
				tooltip.push({
					id = 11, type = "text", icon = "ui/icons/special.png",
					text = "免疫新受伤效果，并免疫因生命值损失造成的士气下降"
				});
			}
		}
		else
		{
			tooltip.push({
				id = 10, type = "hint", icon = "ui/icons/icon_locked.png",
				text = "未生效——生命值低于45%时激活（该角色的加成上限：[color="
					+ ::Const.UI.Color.PositiveValue + "]+" + cap + "[/color])"
			});
		}

		return tooltip;
	}

	function onUpdate( _properties )
	{
		local bonus = this.getDefenseBonus();
		if (bonus > 0)
		{
			_properties.MeleeDefense  += bonus;
			_properties.RangedDefense += bonus;
		}

		// Deep-trouble layer: at HP < 20% the bro tunes pain and fear out
		// entirely. Vanilla BB consults these _properties flags during:
		//   - the post-damage morale check
		//   - the fresh-injury malus application
		// Setting them false here suppresses both. Stacks gracefully with
		// other perks/effects that read the same flags.
		if (this.isImmunityActive())
		{
			_properties.IsAffectedByFreshInjuries   = false;
			_properties.IsAffectedByLosingHitpoints = false;
		}
	}

	// ----- Under-portrait status indicator --------------------------------
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.last_chance_active"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_last_chance_active"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.last_chance_active"))
		{
			container.removeByID("effects.bp_aug.last_chance_active");
		}
	}
});
