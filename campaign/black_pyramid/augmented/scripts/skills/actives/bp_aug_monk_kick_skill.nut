// =============================================================================
//  Monk's Kick - actives.bp_aug.monk_kick
//  Granted by Monastery Training (perk.bp_aug.monk_training); usable only in
//  Monk Stance (light armor, empty hands) — hidden otherwise.
//
//  5 AP, 25 Fatigue, range 1, standard melee hit roll.
//
//  Damage = monk's current Resolve - target's current Resolve (0 if <= 0).
//    * without Energy of Qi: a normal blow — into the armor first;
//    * with Energy of Qi:    straight into Hitpoints, past the armor
//                            (same principle as the Qi bonus).
//  The Qi per-hit bonus itself does NOT apply to the kick (see qi_energy).
//
//  Knock back on hit (body armor only, max armor value):
//    body armor > 300 or a shield weighing 16+  -> not moved
//    any other shield                          -> 1 tile
//    body armor <= 130                         -> 2 tiles (1 if there is no room)
//    body armor 131..300, no shield            -> 1 tile
//  Never moves targets immune to knock back / grab (big beasts, Anchor ...) or rooted.
//  Knock back path search: own copy of Hardened's rules (works with or without Hardened).
// =============================================================================
this.bp_aug_monk_kick_skill <- ::inherit("scripts/skills/skill", {
	m = {
		HeavyArmor = 300,      // body armor above this: not moved
		LightArmor = 130,      // body armor up to this: 2 tiles
		HeavyShield = 16,      // shield weight from this: not moved
		Damage = 0             // computed at use time
	},

	function create()
	{
		this.m.ID = "actives.bp_aug.monk_kick";
		this.m.Name = "僧侣踢击";
		this.m.Description = "以僧侣的精神而非肌肉力量发动的迅捷踢击。敌人的意志越薄弱，受到的打击就越重，被踢退得也越远。";
		this.m.KilledString = "被踢死";
		this.m.Icon = "skills/bp_monk_kick.png";
		this.m.IconDisabled = "skills/bp_monk_kick_sw.png";
		this.m.Overlay = "bp_monk_kick_skill";     // brush sprite (gfx/mod_bp_augmenteds): the square skill icon
		this.m.SoundOnUse = [
			"sounds/combat/hand_01.wav",
			"sounds/combat/hand_02.wav",
			"sounds/combat/hand_03.wav"
		];
		this.m.SoundOnHit = [
			"sounds/combat/knockback_hit_01.wav",
			"sounds/combat/knockback_hit_02.wav",
			"sounds/combat/knockback_hit_03.wav"
		];
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsAttack = true;
		this.m.IsStacking = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.InjuriesOnBody = ::Const.Injury.BluntBody;
		this.m.InjuriesOnHead = ::Const.Injury.BluntHead;
		this.m.DirectDamageMult = 0.0;
		this.m.ActionPointCost = 5;
		this.m.FatigueCost = 25;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
		// AI: enemy monks (MSU adds behaviors/ai_rr_monk_kick to AI actors that have this skill)
		if ("RRKick" in ::Const.AI.Behavior.ID) this.m.AIBehaviorID = ::Const.AI.Behavior.ID.RRKick;
	}

	// ---------------------------------------------------------------------
	//  Rules
	// ---------------------------------------------------------------------
	function hasQi()
	{
		return this.getContainer().hasSkill("perk.bp_aug.qi_energy");
	}

	function getDamageAgainst( _target )
	{
		local actor = this.getContainer().getActor();
		if (actor == null || _target == null) return 0;
		return ::Math.max(0, actor.getBravery() - _target.getBravery());
	}

	// 0, 1 or 2 tiles for this target.
	function getKnockBackDistance( _target )
	{
		local items = _target.getItems();
		local armor = 0;
		local body = items.getItemAtSlot(::Const.ItemSlot.Body);
		if (body != null)
		{
			try { armor = body.getArmorMax(); } catch (e) { armor = body.getConditionMax(); }
		}

		local shield = null;
		local off = items.getItemAtSlot(::Const.ItemSlot.Offhand);
		if (off != null && off.isItemType(::Const.Items.ItemType.Shield)) shield = off;
		local shieldWeight = shield == null ? 0 : ::Math.abs(shield.getStaminaModifier());

		if (armor > this.m.HeavyArmor || shieldWeight >= this.m.HeavyShield) return 0;
		if (shield != null) return 1;
		if (armor <= this.m.LightArmor) return 2;
		return 1;
	}

	// Tile to knock the target to: up to _distance tiles away from the monk.
	// Each step: an empty neighbour farther from the monk, at most one level up;
	// steps along the monk -> target line come first. If the second step is
	// blocked, the first tile is used (2 -> 1). Same rules as Hardened's
	// findTileToKnockBackTo, own copy so it works without Hardened too.
	function findKnockBackTile( _userTile, _targetTile, _distance, _originalTile = null )
	{
		if (_distance <= 0) return null;
		if (_originalTile == null) _originalTile = _targetTile;

		local dist = _userTile.getDistanceTo(_targetTile);
		local others = [];
		for (local i = 0; i < 6; i++)
		{
			if (!_targetTile.hasNextTile(i)) continue;
			local t = _targetTile.getNextTile(i);
			if (!t.IsEmpty) continue;
			if (_userTile.getDistanceTo(t) <= dist) continue;
			if (t.Level - _targetTile.Level > 1) continue;

			if (this.isOnSameAxis(_userTile, t))
			{
				if (_distance == 1) return t;
				local deeper = this.findKnockBackTile(_userTile, t, _distance - 1, _originalTile);
				if (deeper != null) return deeper;
			}
			others.push(t);
		}

		while (others.len() > 0)
		{
			local t = others.remove(::Math.rand(0, others.len() - 1));
			if (_distance == 1) return t;
			local deeper = this.findKnockBackTile(_userTile, t, _distance - 1, _originalTile);
			if (deeper != null) return deeper;
		}

		// could not move further: the tile reached so far (or nothing at all)
		return _targetTile.isSameTileAs(_originalTile) ? null : _targetTile;
	}

	function isOnSameAxis( _a, _b )
	{
		return _a.X == _b.X || _a.Y == _b.Y || _a.X + _a.Y == _b.X + _b.Y;
	}

	// ---------------------------------------------------------------------
	//  Monk Stance (same rule as the other Martial Arts Master skills)
	// ---------------------------------------------------------------------
	function isHidden()
	{
		local container = this.getContainer();
		if (!container.hasSkill("perk.bp_aug.monk_training")) return true;
		local actor = container.getActor();
		if (actor == null || actor.isNull()) return true;

		local items = actor.getItems();
		local body = items.getItemAtSlot(::Const.ItemSlot.Body);
		if (body != null && body.getConditionMax() > 20) return true;
		local head = items.getItemAtSlot(::Const.ItemSlot.Head);
		if (head != null && head.getConditionMax() > 30) return true;
		if (items.getItemAtSlot(::Const.ItemSlot.Mainhand) != null) return true;
		if (items.getItemAtSlot(::Const.ItemSlot.Offhand) != null) return true;
		return false;
	}

	function isUsable()
	{
		return !this.isHidden() && this.skill.isUsable();
	}

	// ---------------------------------------------------------------------
	//  Tooltip
	// ---------------------------------------------------------------------
	function getTooltip()
	{
		local ret = this.getDefaultUtilityTooltip();
		local actor = this.getContainer().getActor();
		local pos = function( _s ) { return "[color=" + ::Const.UI.Color.PositiveValue + "]" + _s + "[/color]"; };
		local neg = function( _s ) { return "[color=" + ::Const.UI.Color.NegativeValue + "]" + _s + "[/color]"; };

		ret.push({ id = 10, type = "text", icon = "ui/icons/regular_damage.png",
			text = "伤害等于你的决心（" + pos(actor.getBravery()) + "）减去目标的决心。若目标决心等于或高于你的决心，则不会造成伤害。" });

		if (this.hasQi())
			ret.push({ id = 11, type = "text", icon = "ui/icons/direct_damage.png",
				text = "气之能量：伤害将" + pos("直接作用于生命值") + "，无视护甲。" });
		else
			ret.push({ id = 11, type = "text", icon = "ui/icons/armor_damage.png",
				text = "与普通攻击一样，先对护甲造成伤害（拥有气之能量时则直接伤害生命值）。" });

		ret.push({ id = 12, type = "text", icon = "ui/icons/special.png",
			text = "根据目标身体护甲和盾牌的重量将其击退：护甲不超过" + this.m.LightArmor + "时击退" + pos("2格") + "；护甲不超过" + this.m.HeavyArmor + "或装备盾牌时击退" + pos("1格")
				+ "；护甲高于" + this.m.HeavyArmor + "或盾牌重量达到" + this.m.HeavyShield + "及以上时" + neg("无法击退") + "。" });

		if (this.isHidden())
			ret.push({ id = 20, type = "hint", icon = "ui/icons/icon_locked.png", text = "需要僧侣架势" });
		return ret;
	}

	// ---------------------------------------------------------------------
	//  Use
	// ---------------------------------------------------------------------
	function onAnySkillUsed( _skill, _targetEntity, _properties )
	{
		if (_skill != this) return;
		local dmg = _targetEntity == null ? 0 : this.getDamageAgainst(_targetEntity);
		this.m.Damage = dmg;
		local regular = this.hasQi() ? 0 : dmg;    // with Qi the damage is dealt in onTargetHit
		_properties.DamageRegularMin = regular;
		_properties.DamageRegularMax = regular;
		_properties.DamageRegularMult = 1.0;
		_properties.DamageTotalMult = 1.0;
		_properties.MeleeDamageMult = 1.0;
		_properties.DamageArmorMult = 1.0;
	}

	function onUse( _user, _targetTile )
	{
		local target = _targetTile.getEntity();
		if (target == null) return false;
		try { this.spawnAttackEffect(_targetTile, ::Const.Tactical.AttackEffectBash); } catch (e) {}
		local hit = this.attackEntity(_user, target);
		if (!hit || !_user.isAlive() || !target.isAlive() || target.isDying()) return hit;

		try { this.spawnIcon("bp_monk_kick_effect", target.getTile()); } catch (e) {}
		this.knockBack(_user, target);
		return hit;
	}

	// With Energy of Qi: the Resolve damage goes straight into Hitpoints.
	function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
	{
		if (_skill != this || !this.hasQi()) return;
		if (_targetEntity == null || !_targetEntity.isAlive()) return;
		local dmg = this.m.Damage;
		if (dmg <= 0) return;

		// Lorekeeper / Nine Lives / IsAbleToDie are respected (see ::BP_applyDirectHPDamage)
		::BP_applyDirectHPDamage(_targetEntity, dmg, this.getContainer().getActor(), this);
	}

	function knockBack( _user, _target )
	{
		local p = _target.getCurrentProperties();
		if (p.IsImmuneToKnockBackAndGrab || p.IsRooted) return;
		local distance = this.getKnockBackDistance(_target);
		if (distance <= 0) return;

		local fromTile = _target.getTile();
		local toTile = this.findKnockBackTile(_user.getTile(), fromTile, distance);
		if (toTile == null) return;

		if (!_user.isHiddenToPlayer() && (fromTile.IsVisibleForPlayer || toTile.IsVisibleForPlayer))
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 踢退了 " + ::Const.UI.getColorizedEntityName(_target));

		local skills = _target.getSkills();
		skills.removeByID("effects.shieldwall");
		skills.removeByID("effects.spearwall");
		skills.removeByID("effects.riposte");

		::Tactical.State.handleInvoluntaryMovement(_target, _user, fromTile, toTile, this, null, null);
	}
});
