// =============================================================================
//  Camouflage — actives.bp_aug.cloak
//  Granted to actors that own perk.bp_aug.disguise_master.
//
//  Self-cast. Camouflages the user (adds effects.bp_aug.cloak). See that effect
//  for everything camouflage does.
//
//  No per-battle limit: it can be used as often as you like, BUT only while no
//  enemy is within SafeRange tiles — you cannot melt away with a foe breathing
//  down your neck. Costs 6 AP, so re-camouflaging is a commitment turn.
// =============================================================================

this.bp_aug_cloak_skill <- ::inherit("scripts/skills/skill", {
	m = {
		// You may only camouflage when the nearest enemy is farther than this.
		SafeRange = 3
	},

	function create()
	{
		this.m.ID = "actives.bp_aug.cloak";
		this.m.Name = "伪装";
		this.m.Description = "融入周围地形，在你选择出手前，远处的敌人无法发现你。";
		this.m.Icon = "skills/perk_580_active.png";
		this.m.IconDisabled = "skills/perk_580_active_sw.png";
		this.m.Overlay = "bp_camouflage_skill";	// registered brush (gfx/mod_bp_augmenteds atlas)
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.NonTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.IsUsingHitchance = false;
		this.m.ActionPointCost = 4;
		this.m.FatigueCost = 25;
		this.m.AIBehaviorID = null;	// enemies never use this
	}

	// True if a hostile actor is within SafeRange tiles of the user.
	function isEnemyTooClose()
	{
		local c = this.getContainer();
		if (c == null) return false;
		local actor = c.getActor();
		if (actor == null || actor.isNull() || actor.getTile() == null) return false;
		return ::Tactical.Entities.getHostileActors(actor.getFaction(), actor.getTile(), this.m.SafeRange).len() > 0;
	}

	// Warhorse (Reforged): верхом не замаскироваться — коня не спрячешь.
	// Без мода с лошадьми perk.horsemanship нет, проверка всегда false.
	function isMounted( _actor )
	{
		if (_actor == null || _actor.isNull()) return false;
		local horse = _actor.getSkills().getSkillByID("perk.horsemanship");
		if (horse == null) return false;
		try { return horse.m.Ride == 1; } catch (e) { return false; }
	}

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();

		ret.push({
			id = 10,
			type = "text",
			icon = "ui/icons/special.png",
			text = "进入[color=" + ::Const.UI.Color.PositiveValue + "]伪装[/color]状态：远处的敌人将无法发现你，你的首次攻击还会获得强力的伏击加成。"
		});
		ret.push({
			id = 11,
			type = "text",
			icon = "ui/icons/vision.png",
			text = this.isEnemyTooClose()
				? "[color=" + ::Const.UI.Color.NegativeValue + "]有敌人在" + this.m.SafeRange + "格范围内[/color]——距离太近，无法悄然脱身。"
				: "仅当[color=" + ::Const.UI.Color.PositiveValue + "]" + this.m.SafeRange + "格范围内没有敌人[/color]时才能使用。"
		});
		ret.push({
			id = 12,
			type = "text",
			icon = "ui/icons/special.png",
			text = "仅根据与最近敌人的距离判断（与当前是谁的回合无关）。只要走出敌人的范围，本技能就会在同一回合重新亮起。"
		});
		ret.push({
			id = 13,
			type = "text",
			icon = "ui/icons/vision.png",
			text = "已经发现你的敌人不会立刻忘记你：本回合他们仍记得你[color=" + ::Const.UI.Color.NegativeValue + "]最后出现的位置[/color]，并会前往那里搜索。到了[color=" + ::Const.UI.Color.PositiveValue + "]下一回合[/color]，他们就会失去你的踪迹，不再知道你身在何处。"
		});

		local c = this.getContainer();
		if (c != null && this.isMounted(c.getActor()))
		{
			ret.push({
				id = 14,
				type = "text",
				icon = "ui/tooltips/warning.png",
				text = "[color=" + ::Const.UI.Color.NegativeValue + "]无法在马背上隐藏[/color]——马是没法伪装的"
			});
		}

		return ret;
	}

	// Visible only to actors that own the perk.
	function isHidden()
	{
		local c = this.getContainer();
		return c == null || !c.hasSkill("perk.bp_aug.disguise_master");
	}

	function isUsable()
	{
		if (!this.skill.isUsable()) return false;
		local c = this.getContainer();
		if (c == null) return false;
		if (c.hasSkill("effects.bp_aug.cloak")) return false;	// already camouflaged
		if (this.isMounted(c.getActor())) return false;			// on horseback (Warhorse)
		if (this.isEnemyTooClose()) return false;				// a foe is too near
		return true;
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
		return true;
	}

	function onUse( _user, _targetTile )
	{
		local skills = _user.getSkills();
		if (skills.hasSkill("effects.bp_aug.cloak")) return false;

		skills.add(::new("scripts/skills/effects/effect_bp_aug_cloak"));

		// A small puff of "dust" as he slips out of sight. Reuses the vanilla
		// raise-undead particle set (always present), tinted nothing special.
		local tile = _user.getTile();
		if (tile != null && tile.IsVisibleForPlayer && ::Const.Tactical.RaiseUndeadParticles.len() != 0)
		{
			for (local i = 0; i < ::Const.Tactical.RaiseUndeadParticles.len(); i++)
			{
				::Tactical.spawnParticleEffect(true,
					::Const.Tactical.RaiseUndeadParticles[i].Brushes, tile,
					::Const.Tactical.RaiseUndeadParticles[i].Delay,
					::Const.Tactical.RaiseUndeadParticles[i].Quantity,
					::Const.Tactical.RaiseUndeadParticles[i].LifeTimeQuantity,
					::Const.Tactical.RaiseUndeadParticles[i].SpawnRate,
					::Const.Tactical.RaiseUndeadParticles[i].Stages);
			}
		}

		return true;
	}
});
