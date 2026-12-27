// =============================================================================
//  Cloak — effects.bp_aug.cloak
//
//  The active half of "Art of Camouflage". Added to the actor by
//  actives.bp_aug.cloak. While present:
//
//   * The actor reads as ALLIED to any enemy farther away than the current
//     reveal range (see getRevealRange) — done by the isAlliedWith hook in the
//     preload, checked in both directions so it holds whichever side the AI
//     asks alliance from. Enemy AI that filters targets by alliance skips him.
//     He stays in Faction.Player and remains fully player-controlled.
//   * He gains an enormous Melee/Ranged Defense bonus and near-zero target
//     attraction, so even an enemy that still somehow surfaces him as a target
//     almost never connects — and a landed hit reveals him anyway.
//   * His FIRST attack out of the cloak deals AmbushDamageMult extra damage.
//
//  The cloak ends the moment ANY of these happens:
//   * he makes an attack (hit OR miss),
//   * he takes damage,
//   * at the start of a round an enemy is within the reveal range,
//   * combat ends (IsRemovedAfterBattle).
//
//  Visual: every body silhouette layer (incl. the "socket" pedestal) AND the
//  held weapon/shield layers are tinted and made translucent via sprite.Color
//  + sprite.Alpha. The original colour/alpha of each layer is snapshotted on
//  add and restored on remove.
//  NOTE: the held weapon/shield ARE reachable as script sprites in this build
//  (Aura Power's weapon-coating tints exactly these layers). The actor-wide
//  setBrushAlpha that Legends uses does not exist here, so per-sprite tinting
//  is the path — we simply include the weapon/shield layer names too. Their
//  exact names are build-dependent, so we cast a wide net (WeaponLayers) and
//  log which ones actually exist once, so the list can be pruned. Bloodied
//  swap is a non-issue here: attacking ends the cloak, so the held weapon
//  never turns *_bloodied while this effect is live.
// =============================================================================

this.effect_bp_aug_cloak <- this.inherit("scripts/skills/skill", {
	m = {
		// +40% on the first strike out of stealth.
		AmbushDamageMult = 1.40,
		// While cloaked, defense is jacked up so stray attacks whiff.
		DefenseBonus = 1000,
		// Reveal range with the Master of Disguise perk alone.
		RevealRangeBase = 2,
		// With The Shadow Reaper, the reveal range tightens to this.
		RevealRangeSharpened = 1,
		ShadowReaperPerkID = "perk.bp_aug.shadow_reaper",
		// Spectral tint applied to the silhouette + how translucent it is.
		TintHex = "#eff0db",
		TintAlpha = 72,
		// Held weapon/shield render on top of the whole figure, so at the same
		// alpha they read denser. Drop them ~30% more transparent (72 * 0.7).
		WeaponAlpha = 50,
		// Snapshot of each sprite layer's original {Color, Alpha} so we can
		// restore it exactly when the cloak drops.
		SavedSprites = null,
		// Silhouette layers we tint (the mod's full figure set incl. the
		// "socket" pedestal). Layers a given actor lacks are skipped via hasSprite.
		TintedLayers = [
			"background", "socket", "quiver",
			"body", "tattoo_body", "scar_body", "injury_body",
			"armor", "surcoat", "armor_upgrade_back",
			"bandage_1", "bandage_2", "bandage_3",
			"shaft",
			"head", "eye_rings", "closed_eyes",
			"tattoo_head", "scar_head",
			"injury",
			"permanent_injury_1", "permanent_injury_2",
			"permanent_injury_3", "permanent_injury_4",
			"beard", "hair", "helmet", "helmet_damage",
			"accessory", "accessory_special", "beard_top",
			"armor_upgrade_front",
			"body_blood", "dirt",
			"legs_back", "legs_front"
		],
		// Held weapon / shield layers, confirmed by the diagnostic log for this
		// build (Reforged/Hardened): the weapon draws on "arms_icon", the
		// shield on "shield_icon". Tinted at WeaponAlpha (more transparent than
		// the body). Names skipped via hasSprite if absent, so extras are safe.
		WeaponLayers = [
			"arms_icon", "shield_icon"
		],
		// Guards the one-time "which weapon layers exist" diagnostic log.
		DiagLogged = false
	},

	function create()
	{
		this.m.ID = "effects.bp_aug.cloak";
		this.m.Name = "伪装中";
		this.m.Description = "融入周围地形。远处的敌人难以察觉，并伺机发动突袭。";
		this.m.Icon = "ui/perks/BP_Augmenteds/perk_580.png";
		this.m.IconMini = "perk_bp_camouflage_mini";
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsHidden = false;
		this.m.IsRemovedAfterBattle = true;
		this.m.IsSerialized = false;
	}

	// Reveal range: tightened to RevealRangeSharpened if the actor owns The
	// Shadow Reaper, otherwise RevealRangeBase.
	function getRevealRange()
	{
		local c = this.getContainer();
		if (c != null && c.hasSkill(this.m.ShadowReaperPerkID)) return this.m.RevealRangeSharpened;
		return this.m.RevealRangeBase;
	}

	function getTooltip()
	{
		local ret = this.skill.getTooltip();

		ret.push({
			id = 10,
			type = "text",
			icon = "ui/icons/regular_damage.png",
			text = "脱离伪装后的首次攻击造成[color=" + ::Const.UI.Color.PositiveValue + "]+"
				+ ::Math.floor((this.m.AmbushDamageMult - 1.0) * 100) + "%[/color]伤害"
		});
		ret.push({
			id = 11,
			type = "text",
			icon = "ui/icons/vision.png",
			text = "距离你超过[color=" + ::Const.UI.Color.PositiveValue + "]" + this.getRevealRange()
				+ "[/color]格的敌人无法发现你"
				+ (this.getContainer() != null && this.getContainer().hasSkill(this.m.ShadowReaperPerkID)
					? "（受到‘暗影收割者’特技强化）" : "")
		});
		ret.push({
			id = 12,
			type = "text",
			icon = "ui/icons/warning.png",
			text = "攻击、受到伤害或战斗结束时，此效果终止。"
		});

		return ret;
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

	function onUpdate( _properties )
	{
		// Сел на коня, будучи замаскированным, — маскировка спадает.
		if (this.isMounted(this.getContainer().getActor()))
		{
			this.removeSelf();
			return;
		}

		// Ambush damage — consumed by the first attack (cloak removed after).
		_properties.DamageTotalMult *= this.m.AmbushDamageMult;

		// Hard to hit and unattractive as a target — a safety layer for the brief
		// windows where an adjacent foe can still resolve an attack before the
		// cloak's proximity check (onNewRound) drops it. The actual hiding from
		// distant enemy AI is done by the isAlliedWith hook in the preload (foes
		// outside getRevealRange read this fighter as an ally and skip him).
		_properties.MeleeDefense  += this.m.DefenseBonus;
		_properties.RangedDefense += this.m.DefenseBonus;
		_properties.TargetAttractionMult *= 0.0;
	}

	// First attack (hit or miss) reveals us.
	function onAnySkillExecutedFully( _skill, _targetTile, _targetEntity, _forFree )
	{
		if (_skill != null && _skill.isAttack())
		{
			this.removeSelf();
		}
	}

	// Taking damage reveals us.
	function onDamageReceived( _attacker, _damageHitpoints, _damageArmor )
	{
		if (_damageHitpoints > 0 || _damageArmor > 0)
		{
			this.removeSelf();
		}
	}

	// Proximity reveal at the start of each round.
	function onNewRound()
	{
		local range = this.getRevealRange();
		if (range <= 0) return;

		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull() || actor.getTile() == null) return;

		if (::Tactical.Entities.getHostileActors(actor.getFaction(), actor.getTile(), range).len() > 0)
		{
			this.removeSelf();
		}
	}

	function onAdded()
	{
		this.applyCloakVisual();
	}

	function onRemoved()
	{
		this.removeCloakVisual();
	}

	// BB resets sprite Alpha to opaque when the actor moves/animates, so we
	// re-apply the tint after every step, when movement ends, and at turn start.
	function onMovementStep( _tile, _levelDifference )
	{
		this.retintSprites();
	}

	function onMovementFinished()
	{
		this.retintSprites();
	}

	function onTurnStart()
	{
		this.retintSprites();
	}

// ---------------------------------------------------------------------------
//  Visuals
// ---------------------------------------------------------------------------

	// Body silhouette layers + held weapon/shield layers, in one list, so the
	// snapshot / tint / restore machinery covers all of them uniformly.
	function getAllLayers()
	{
		local all = clone this.m.TintedLayers;
		all.extend(this.m.WeaponLayers);
		return all;
	}

	// One-time: log which of the candidate weapon/shield layers this actor
	// actually owns, so the WeaponLayers list can be trimmed to the real names
	// for this build. Filter the game log with: findstr BP_AUG_CLOAK
	function logExistingWeaponLayers()
	{
		if (this.m.DiagLogged) return;
		this.m.DiagLogged = true;

		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull()) return;

		local found = [];
		foreach (layer in this.m.WeaponLayers)
			if (actor.hasSprite(layer)) found.push(layer);

		::logInfo("BP_AUG_CLOAK: weapon/shield layers present on this actor = ["
			+ (found.len() > 0 ? found.reduce(@(a, b) a + ", " + b) : "<none>") + "]");
	}

	// Re-apply the tint to every layer. Called on add AND again after movement,
	// because BB resets sprite Alpha back to opaque when the actor re-animates
	// (the Color survives, the Alpha does not). Does NOT touch SavedSprites:
	// re-snapshotting would capture the already-tinted state.
	function retintSprites()
	{
		if (this.m.SavedSprites == null) return;	// only while the cloak is active

		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull()) return;

		local tint = this.createColor(this.m.TintHex);
		this.applyTintToLayers(actor, this.m.TintedLayers, tint, this.m.TintAlpha);
		this.applyTintToLayers(actor, this.m.WeaponLayers, tint, this.m.WeaponAlpha);
		actor.setDirty(true);
	}

	// Tint one set of layers to a colour + alpha, skipping any the actor lacks.
	function applyTintToLayers( _actor, _layers, _tint, _alpha )
	{
		foreach (layer in _layers)
		{
			if (!_actor.hasSprite(layer)) continue;
			local spr = _actor.getSprite(layer);
			if (spr == null) continue;
			spr.Color = _tint;
			spr.Alpha = _alpha;
		}
	}

	function applyCloakVisual()
	{
		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull()) return;

		// Snapshot each layer's original colour + alpha ONCE, before tinting.
		this.m.SavedSprites = {};
		foreach (layer in this.getAllLayers())
		{
			if (!actor.hasSprite(layer)) continue;
			local spr = actor.getSprite(layer);
			if (spr == null) continue;
			this.m.SavedSprites[layer] <- { Color = spr.Color, Alpha = spr.Alpha };
		}

		this.logExistingWeaponLayers();
		this.retintSprites();
	}

	function removeCloakVisual()
	{
		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull() || this.m.SavedSprites == null) return;

		local saved = this.m.SavedSprites;
		this.m.SavedSprites = null;
		this.restoreLayers(actor, saved);

		// Маскировку часто снимает попадание (в т. ч. кровотечение). Тряска
		// от удара (Tactical.getShaker) запоминает цвета слоёв ДО нашего
		// восстановления и по окончании возвращает их — тело снова
		// «невидимое», а лицо, оружие и подставка уже открыты. Поэтому
		// повторяем восстановление после того, как тряска закончится.
		local ref = ::MSU.asWeakTableRef(actor);
		local self = this;
		foreach (delay in [400, 900])
		{
			::Time.scheduleEvent(::TimeUnit.Real, delay, function( _d ) {
				if (ref.isNull() || !ref.isAlive()) return;
				if (ref.get().getSkills().hasSkill("effects.bp_aug.cloak")) return;	// уже снова в маскировке
				self.restoreLayers(ref.get(), saved);
			}, null);
		}
	}

	function restoreLayers( _actor, _saved )
	{
		foreach (layer, saved in _saved)
		{
			if (!_actor.hasSprite(layer)) continue;
			local spr = _actor.getSprite(layer);
			if (spr == null) continue;
			spr.Color = saved.Color;
			spr.Alpha = saved.Alpha;
		}
		_actor.setDirty(true);
	}
});
