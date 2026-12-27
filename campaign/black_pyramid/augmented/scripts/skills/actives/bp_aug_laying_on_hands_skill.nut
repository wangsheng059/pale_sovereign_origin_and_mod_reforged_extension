// =============================================================================
//  Laying on Hands - actives.bp_aug.laying_on_hands
//  Granted to actors that own perk.bp_aug.qi_energy.
//
//  Effect: target an adjacent ALLY. Heal them for an amount equal to
//  20% of the MONK's current Resolve (not target's HP) — so the heal
//  scales with the monk's spirit, not with the patient's bulk. A monk
//  with 130 Resolve heals for 26; charmed/feared and his heal drops with him.
//
//  Also removes:
//    - all DamageOverTime status effects (poison, bleeding)
//    - effects.charmed    (charm_skill: alp / hexe charm)
//    - effects.hex_slave  (hex_skill: hexe witch's "slave" hex - v1.5.34)
//
//  Range: 1..1 - adjacent allies only. Self-heal was intentionally disabled
//  for balance: Spiritual Armor (T6) already provides massive damage reduction
//  on the unarmored monk, and granting in-combat self-heal on top would make
//  him near-immortal. Laying on Hands therefore only targets ALLIES.
// =============================================================================

this.bp_aug_laying_on_hands_skill <- ::inherit("scripts/skills/skill", {
	m = {
		HealResolveCoeff = 0.20,
		// IDs of charm-style and witch-curse effects we cleanse. Verified
		// against vanilla source (charm_skill.nut line 143-146, hex_skill.nut
		// line 124) — these are the exact IDs the skills add. No defensive
		// padding needed.
		CharmEffectIDs = [
			"effects.charmed",   // charm_skill (alp, hexe)
			"effects.hex_slave"  // hex_skill (hexe witch's slave hex)
		],
		// Poisons removed explicitly by ID. removeByType(DamageOverTime) below only
		// catches effects flagged DoT — and goblin_poison is a plain StatusEffect
		// (it drains fatigue rather than ticking as standard DoT), so it slips past
		// the type sweep and must be named here. spider_poison IS DoT-flagged and is
		// already caught, but listing it keeps "removes all poisons" true even if its
		// flags ever change.
		PoisonEffectIDs = [
			"effects.goblin_poison",   // goblin weapons — StatusEffect, NOT DoT
			"effects.spider_poison"    // spiders — DoT (redundant with the sweep, kept for safety)
		],

		// Once-per-turn lockout. Reset by onTurnStart(). Pattern lifted from
		// Reforged's rf_cheap_trick_skill — same mechanism, same vanilla-style
		// tooltip warning.
		IsSpent = false
	},
	function create()
	{
		this.m.ID = "actives.bp_aug.laying_on_hands";
		this.m.Name = "覆手疗愈";
		this.m.Description = "将内在能量传导给盟友，驱散中毒、流血和黑暗控制效果。每回合只能使用一次。";
		this.m.Icon = "skills/perk_573_active.png";
		this.m.IconDisabled = "skills/perk_573_sw.png";
		this.m.Overlay = "bp_laying_on_hands_skill";	// registered brush (gfx/mod_bp_augmenteds atlas)
		this.m.SoundOnUse = [
			"sounds/healing_1.wav",
			"sounds/healing_2.wav",
			"sounds/healing_3.wav"
		];
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.UtilityTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsIgnoredAsAOO = true;
		this.m.IsUsingHitchance = false;
		this.m.ActionPointCost = 6;
		this.m.FatigueCost = 40;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
	}

	function getHealAmount()
	{
		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull()) return 0;
		return ::Math.floor(actor.getBravery() * this.m.HealResolveCoeff);
	}

	function getTooltip()
	{
		local heal = this.getHealAmount();
		local ret = this.skill.getDefaultUtilityTooltip();
		ret.push({
			id = 10,
			type = "text",
			icon = "ui/icons/health.png",
			text = "为目标恢复相当于你当前决心值[color=" + ::Const.UI.Color.PositiveValue + "]"
				+ ::Math.floor(this.m.HealResolveCoeff * 100) + "%[/color]的生命值 "
				+ "（当前约恢复[color=" + ::Const.UI.Color.PositiveValue + "]" + heal + "[/color]点）"
		});
		ret.push({
			id = 11,
			type = "text",
			icon = "ui/icons/special.png",
			text = "移除目标身上的[color=" + ::Const.UI.Color.PositiveValue + "]所有中毒、流血、魅惑效果以及女巫的诅咒[/color]。"
		});
		ret.push({
			id = 12,
			type = "text",
			icon = "ui/icons/warning.png",
			text = this.m.IsSpent
				? "[color=" + ::Const.UI.Color.NegativeValue + "]本回合已使用——下一回合才能再次使用。[/color]"
				: "每回合[color=" + ::Const.UI.Color.NegativeValue + "]只能使用一次[/color]。"
		});

		return ret;
	}

	// Hidden if the granting perk is not active (no perk, or stance broken —
	// monks lose their qi, lose their healing).
	function isHidden()
	{
		local container = this.getContainer();
		if (!container.hasSkill("perk.bp_aug.qi_energy")) return true;

		local actor = container.getActor();
		if (actor == null || actor.isNull()) return true;

		local items = actor.getItems();
		local body = items.getItemAtSlot(::Const.ItemSlot.Body);
		if (body != null && body.getConditionMax() > 20) return true;

		local head = items.getItemAtSlot(::Const.ItemSlot.Head);
		if (head != null && head.getConditionMax() > 30) return true;

		if (items.getItemAtSlot(::Const.ItemSlot.Mainhand) != null) return true;
		if (items.getItemAtSlot(::Const.ItemSlot.Offhand)  != null) return true;

		return false;
	}

	// Chain isUsable() so the once-per-turn lockout stacks on top of the
	// engine's default usability checks (AP/Fatigue/etc).
	function isUsable()
	{
		return this.skill.isUsable() && !this.m.IsSpent;
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
		if (!this.skill.onVerifyTarget(_originTile, _targetTile))
		{
			return false;
		}

		local user = this.m.Container.getActor();
		local target = _targetTile.getEntity();
		if (target == null) return false;

		// Self-target intentionally disabled — see file header.
		// To re-enable, replace the next line with `return true;`.
		if (target.getID() == user.getID()) return false;

		// Allies only — EXCEPT a charmed/hexed ally, who is flipped onto the
		// enemy faction while the effect lasts. The plain alliance check would
		// reject the very unit this skill exists to free, making the charm/hex
		// cleanse in onUse() unreachable. So allow a non-allied adjacent target
		// ONLY when it carries one of the charm/hex effects we can cleanse — you
		// can lay hands on a charmed brother, but not heal ordinary enemies.
		if (!user.isAlliedWith(target))
		{
			local tskills = target.getSkills();
			local cleansable = false;
			if (tskills != null)
			{
				foreach (effectID in this.m.CharmEffectIDs)
				{
					if (tskills.hasSkill(effectID)) { cleansable = true; break; }
				}
			}
			if (!cleansable) return false;
		}

		return true;
	}

	function onUse( _user, _targetTile )
	{
		local target = _targetTile.getEntity();

		this.spawnIcon(this.m.Overlay, _targetTile);

		// 1. Heal based on monk's current Resolve, up to MaxHP. (recoverHitpoints exists only in the Hardened mod.)
		local healAmount = ::Math.min(this.getHealAmount(), target.getHitpointsMax() - target.getHitpoints());
		if (healAmount > 0)
		{
			target.setHitpoints(target.getHitpoints() + healAmount);
			::Tactical.EventLog.logEx(::Const.UI.getColorizedEntityName(target) + "恢复了" + healAmount + "点生命值");
		}

		// 2. Remove DoT effects (bleeding, spider poison). Same approach as nine_lives.
		target.getSkills().removeByType(::Const.SkillType.DamageOverTime);

		// 2b. Remove poisons that are NOT flagged DoT and so slip past the sweep
		//     above (goblin poison is a plain StatusEffect). Cleansed by ID.
		foreach (effectID in this.m.PoisonEffectIDs)
		{
			target.getSkills().removeByID(effectID);
		}

		// 3. Remove charm-style effects (witch hex etc).
		foreach (effectID in this.m.CharmEffectIDs)
		{
			target.getSkills().removeByID(effectID);
		}

		target.getSkills().update();
		target.setDirty(true);

		// 4. Lock out further uses this turn.
		this.m.IsSpent = true;

		return true;
	}

	function onTurnStart()
	{
		this.m.IsSpent = false;
	}
});
