// =============================================================================
//  Monastery Training - perk.bp_aug.monk_training
//  Tier 3 of pg.bp_aug.martial_arts_master, the gate perk for the whole branch.
//
//  Active when actor is in MONK STANCE:
//    - body armor max condition <= 20  (or no body armor at all)
//    - helmet     max condition <= 30  (or no helmet at all)
//    - mainhand slot empty (no weapon)
//    - offhand   slot empty (no shield, net, banner, grenade)
//
//  Effect: +9% of REMAINING stamina (Fatigue max - current) as Melee Defense
//          +6% of current Initiative as Ranged Defense
//
//  Resolve no longer drives MT defenses; it feeds Spiritual Armor exclusively.
//  This forces the player to choose a stat focus (Stamina-tank, Resolve-
//  defender, balanced) rather than stacking one stat to win everything.
//  The Stamina-based MD decays through a fight as the monk tires —
//  Recover / Fast Adaptation / Brawny become tactically meaningful.
//
//  Plus: every basic unarmed attack has a 55% chance to follow up with another
//        unarmed strike (80% if Energy of Qi is also taken). Each follow-up
//        also has a 15% chance to leave the target dazed.
//
//  Reach: baseline 1 in Monk Stance (matching vanilla hand_to_hand), plus
//         +1 per landed unarmed strike up to +5 stacks (max effective Reach 6).
//         Miss resets the stack to 0. The Monk Stance assignment also pins
//         the baseline at 1, ignoring race modifiers (Tiny -1, Huge +1) — so
//         a Tiny monk doesn't drop to 0 reach in stance.
//
//  v1.5.49 — Follow-up retuned 40/60 → 45/70 (Q: feels closer to dagger
//  parity). Description text corrected: previous versions claimed "baseline
//  2" but the actual in-game effective reach with 0 stacks is 1 (vanilla
//  hand_to_hand). The code (_properties.Reach = 1 + ReachStacks) was always
//  doing the right thing — the description/comments overstated the effect.
//
//  v1.5.47 — Follow-up dialed back from 50/75 to 40/60 and reach cap from
//  +10 to +5. The combined effect of "fires almost twice" + "huge reach"
//  was front-loading too much damage relative to a dagger-class fighter
//  (the design twin: Nimble + Stamina-sensitive HP damage). See changelog
//  in Energy of Qi for the matching coefficient nerf.
//
//  At 110 Stamina, 130 Initiative (typical late, fresh) -> +9 MD, +7 RD.
//  After heavy combat at 50 remaining Stamina -> +4 MD.
// =============================================================================

this.perk_bp_aug_monk_training <- this.inherit("scripts/skills/skill", {
	m = {
		// v1.5.46 — defenses retuned for the new "monk philosophy": Resolve
		// drives Spiritual Armor only, Stamina drives MD + Qi damage,
		// Initiative drives RD. This forces actual stat choices on the
		// player (defender vs DPS vs leader) instead of "stack Resolve and
		// everything works".
		StaminaCoeff    = 0.09,   // 9% of REMAINING stamina -> Melee Defense (1.6.7: was 0.07)
		InitiativeCoeff = 0.06,   // 6% of current Initiative -> Ranged Defense (1.5.47: was 0.07)
		FollowUpInProgress = false,   // guard flag to prevent infinite chains
		DazeChance         = 15,      // % chance the follow-up dazes the target
		// v1.5.34 — accumulating Reach bonus from successful punches.
		//   * Each landed basic unarmed attack (regular OR follow-up) while
		//     in Monk Stance adds +1 to ReachStacks, up to ReachStackCap.
		//   * A missed punch wipes ReachStacks back to 0.
		//   * ReachStacks persist across enemy turns and reset at the start
		//     of the monk's own next turn.
		//   * Combat end also resets ReachStacks.
		ReachStacks    = 0,
		ReachStackCap  = 5
	},

	function create()
	{
		this.m.ID          = "perk.bp_aug.monk_training";
		this.m.Name        = "修道院训练";
		this.m.Description = "\"我的血肉是神殿，我的双拳便是支柱。\"\n\n"
			+ "多年抄写布满尘埃的古老手稿，磨硬了你的指节；"
			+ "无数个静默冥想的时辰，则教会你将精神的力量"
			+ "凝聚于指尖。僧侣何必挥舞会生锈的钢铁，"
			+ "或终会腐朽的木头？你终于明白，"
			+ "人的身体才是唯一真正需要的武器——一件完美的造物，"
			+ "仿佛由天而赐。\n\n"
			+ "如今，当你将誓言的全部力量灌入一拳，砸向"
			+ "某个趾高气扬的佣兵下颌，或将拳头轰进"
			+ "兽人的肋骨时，随之而来的声响，比任何"
			+ "教堂钟声都更悦耳。\n\n"
			+ "处于僧侣架势时——身体护甲不高于[color=" + ::Const.UI.Color.PositiveValue + "]20[/color]，"
			+ "头盔护甲不高于[color=" + ::Const.UI.Color.PositiveValue + "]30[/color]，且"
			+ "[color=" + ::Const.UI.Color.PositiveValue + "]双手均为空[/color]：\n"
			+ " - 获得相当于剩余疲劳值[color=" + ::Const.UI.Color.PositiveValue + "]9%[/color]的近战防御。"
			+ "战斗中越疲惫，防御加成也会随之降低。\n"
			+ " - 获得相当于当前主动值[color=" + ::Const.UI.Color.PositiveValue + "]6%[/color]的远程防御。\n"
			+ " - 每次基础徒手攻击都有[color=" + ::Const.UI.Color.PositiveValue + "]55%[/color]概率"
			+ "立即追加一次徒手攻击"
			+ "（拥有气之能量时提升至[color=" + ::Const.UI.Color.PositiveValue + "]80%[/color]）。"
			+ "追加攻击的命中率[color=" + ::Const.UI.Color.NegativeValue + "]降低5%[/color]。\n"
			+ " - 每次追加的徒手攻击都有[color=" + ::Const.UI.Color.PositiveValue + "]15%[/color]概率"
			+ "使目标陷入晕眩。\n"
			+ " - 僧侣架势下，基础触及距离固定为[color=" + ::Const.UI.Color.PositiveValue + "]1[/color]"
			+ "（忽略微型体型-1、巨型体型+1及其他修正，最低始终为1）。\n"
			+ " - 每次徒手攻击命中（包括普通攻击和追加攻击）都会额外增加[color="
			+ ::Const.UI.Color.PositiveValue + "]+1触及距离[/color]，叠加于基础值之上，"
			+ "最多叠加[color=" + ::Const.UI.Color.PositiveValue + "]+5[/color]（实际触及距离最高为6）。"
			+ "攻击未命中则加成清零。叠加效果会跨越敌方回合保留，并在你下一回合开始时或战斗结束时重置。\n\n"
			+ "此外，立下修道誓言后，未穿护甲战斗时不再承受"
			+ "[color=" + ::Const.UI.Color.PositiveValue + "]裸身惩罚[/color]：对"
			+ "受过训练的僧侣而言，赤裸的血肉代表修行，而非弱点。";
		this.m.Icon         = "ui/perks/BP_Augmenteds/perk_569.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_569_sw.png";
		this.m.Type         = ::Const.SkillType.Perk;
		this.m.Order        = ::Const.SkillOrder.Perk;
		this.m.IsActive     = false;
		this.m.IsStacking   = false;
		this.m.IsHidden     = false;
	}

function isMonkStance()
{
    local container = this.getContainer();
    if (container == null) return false;

    local actor = container.getActor();
    if (actor == null || actor.isNull()) return false;

    local items = actor.getItems();
    if (items == null) return false;

    local body = items.getItemAtSlot(::Const.ItemSlot.Body);
    if (body != null && body.getConditionMax() > 20) return false;

    local head = items.getItemAtSlot(::Const.ItemSlot.Head);
    if (head != null && head.getConditionMax() > 30) return false;

    if (items.getItemAtSlot(::Const.ItemSlot.Mainhand) != null) return false;
    if (items.getItemAtSlot(::Const.ItemSlot.Offhand)  != null) return false;

    return true;
}

	function getRemainingStamina( _actor )
	{
		// Available "energy reserve": max fatigue minus current fatigue used.
		// Never negative (defensive — if some effect pushes current fatigue
		// above max, we still floor at 0).
		return ::Math.max(0, _actor.getFatigueMax() - _actor.getFatigue());
	}

	function getMeleeDefenseBonus()
	{
		if (!this.isMonkStance()) return 0;
		return ::Math.floor(this.getRemainingStamina(this.getContainer().getActor()) * this.m.StaminaCoeff);
	}

	function getRangedDefenseBonus()
	{
		if (!this.isMonkStance()) return 0;
		return ::Math.floor(this.getContainer().getActor().getInitiative() * this.m.InitiativeCoeff);
	}

	function getTooltip()
	{
		local tooltip = this.skill.getTooltip();
		if (this.isMonkStance())
		{
			tooltip.push({
				id = 10, type = "text", icon = "ui/icons/melee_defense.png",
				text = "当前提供[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ this.getMeleeDefenseBonus() + "[/color]点近战防御（由剩余疲劳值转化）"
			});
			tooltip.push({
				id = 11, type = "text", icon = "ui/icons/ranged_defense.png",
				text = "当前提供[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ this.getRangedDefenseBonus() + "[/color]点远程防御（由主动值转化）"
			});
		}
		else
		{
			tooltip.push({
				id = 10, type = "hint", icon = "ui/icons/icon_locked.png",
				text = "未生效：需要进入僧侣架势（身体护甲低于20、头盔护甲低于30，且双手为空）"
			});
		}
		if (this.isMonkStance())
		{
			if (this.m.ReachStacks > 0)
			{
				tooltip.push({
					id = 13, type = "text", icon = "ui/icons/rf_reach.png",
					text = "命中拳击获得的触及距离加成：[color=" + ::Const.UI.Color.PositiveValue
						+ "]+" + this.m.ReachStacks + "[/color] / +" + this.m.ReachStackCap
				});
			}
		}
		return tooltip;
	}

	function onUpdate( _properties )
	{
		if (!this.isMonkStance()) return;
		local actor = this.getContainer().getActor();
		_properties.MeleeDefense  += ::Math.floor(this.getRemainingStamina(actor) * this.m.StaminaCoeff);
		_properties.RangedDefense += ::Math.floor(actor.getInitiative()           * this.m.InitiativeCoeff);

		// v1.5.46 — pin Reach in Monk Stance to 1 + accumulated ReachStacks.
		//
		// In BB, _properties.Reach is the effective Reach for unarmed combat
		// (hand_to_hand uses the actor's _properties.Reach rather than its
		// own skill.m.Reach). By assigning _properties.Reach = 1 + ReachStacks
		// we OVERWRITE any prior modifier set by other onUpdate hooks
		// (Tiny -1, Huge +1, future reach perks). Result:
		//   effective reach in stance = 1 + ReachStacks
		//   (baseline 1 with 0 stacks; max 6 at cap +5)
		// This guarantees a Tiny monk still reaches at 1 in stance instead
		// of dropping to 0, and stacks build on top of that floor.
		//
		// Earlier 1.5.28 attempts using `_properties.Reach += 1` could fail
		// to overwrite negative race modifiers reliably. The assignment fixes
		// that — the assignment-form is the correct pattern.
		_properties.Reach = 1 + this.m.ReachStacks;

		// Note: we used to multiply BraveryMult by 2.0 here to cancel the
		// rf_naked penalty. Since 1.5.20 we hook rf_naked.isEnabled() in the
		// preload so it returns false on actors with this perk -- the penalty
		// is never applied at all, so there's nothing to cancel here. The
		// compensation has been removed; doing it now would *double* Resolve,
		// which we definitely do not want.
	}

	// -------------------------------------------------------------------------
	//  v1.5.34 — Reach accumulation from fist hits.
	//
	//  Each landed basic unarmed attack while in Monk Stance adds +1 to the
	//  ReachStacks counter, up to ReachStackCap. A miss wipes it back to 0.
	//  The stacks survive enemy turns and reset at the start of the monk's
	//  own next turn (and on combat end).
	// -------------------------------------------------------------------------

	// Re-used from the follow-up logic below — same predicate.
	function isBasicUnarmedAttack( _skill, _actor )
	{
		if (_skill == null || !_skill.isAttack() || _skill.isRanged()) return false;
		if (_skill.getItem() != null) return false;
		if (!("m" in _skill) || !("IsWeaponSkill" in _skill.m) || !_skill.m.IsWeaponSkill) return false;
		return _actor.getMainhandItem() == null
		    && _actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand) == null;
	}

	function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
	{
		this.skill.onTargetHit(_skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor);
		local actor = this.getContainer().getActor();
		if (actor == null || ::MSU.isNull(actor)) return;
		if (!this.isMonkStance()) return;
		if (!this.isBasicUnarmedAttack(_skill, actor)) return;
		if (this.m.ReachStacks >= this.m.ReachStackCap) return;

		this.m.ReachStacks++;
		this.getContainer().update();
		actor.setDirty(true);

		if (::Tactical != null && ::Tactical.EventLog != null && !actor.isHiddenToPlayer())
		{
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor)
				+ "获得[color=" + ::Const.UI.Color.PositiveValue + "]+1点触及距离[/color]（总计+"
				+ this.m.ReachStacks + ") [寺院修行]");
		}
	}

	function onTargetMissed( _skill, _targetEntity )
	{
		this.skill.onTargetMissed(_skill, _targetEntity);
		local actor = this.getContainer().getActor();
		if (actor == null || ::MSU.isNull(actor)) return;
		if (!this.isMonkStance()) return;
		if (!this.isBasicUnarmedAttack(_skill, actor)) return;
		if (this.m.ReachStacks <= 0) return;

		local lost = this.m.ReachStacks;
		this.m.ReachStacks = 0;
		this.getContainer().update();
		actor.setDirty(true);

		if (::Tactical != null && ::Tactical.EventLog != null && !actor.isHiddenToPlayer())
		{
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor)
				+ "攻击未命中，[color=" + ::Const.UI.Color.NegativeValue + "]失去"
				+ lost + "点触及距离[/color] [寺院修行]");
		}
	}

	// Start of the monk's own turn: reset stacks. They DO persist through
	// enemy turns, so this is the only per-turn wipe; we deliberately do
	// NOT clear them on onTurnEnd.
	function onTurnStart()
	{
		this.skill.onTurnStart();
		if (this.m.ReachStacks > 0)
		{
			this.m.ReachStacks = 0;
			this.getContainer().update();
			local actor = this.getContainer().getActor();
			if (actor != null && !::MSU.isNull(actor)) actor.setDirty(true);
		}
	}

	function onCombatFinished()
	{
		this.skill.onCombatFinished();
		this.m.ReachStacks = 0;
	}

	// ----- Monk Stance under-portrait icon ---------------------------------
	// The Monk Stance status effect (effects.bp_aug.monk_stance) is attached
	// permanently the moment Monastery Training is owned and detached when
	// the perk is removed. Its visibility is then controlled dynamically by
	// its own isHidden() method, which the UI polls every render frame —
	// so the icon appears the instant the bro removes a heavy helmet or
	// drops a weapon (rf_naked pattern). No tick delay, no add/remove churn.
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.monk_stance"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_monk_stance"));
		}
		// Monk's Kick (hidden outside the Monk Stance by its own isHidden)
		if (container != null && !container.hasSkill("actives.bp_aug.monk_kick"))
		{
			container.add(::new("scripts/skills/actives/bp_aug_monk_kick_skill"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.monk_stance"))
		{
			container.removeByID("effects.bp_aug.monk_stance");
		}
		if (container != null && container.hasSkill("actives.bp_aug.monk_kick"))
		{
			container.removeByID("actives.bp_aug.monk_kick");
		}
	}

	// ---------------------------------------------------------------------
	// Unarmed follow-up
	// ---------------------------------------------------------------------
	// Tells if `_skill` is the actor's basic unarmed attack.
	//
	// Reforged's vanilla unarmed strike is `actives.hand_to_hand` (confirmed
	// from in-combat log in 1.5.21). We accept that ID directly. As a
	// fallback we also accept any actor-level (item-less) attack skill that
	// is melee — this keeps us forward-compatible with other mods that might
	// add their own basic unarmed strikes (e.g. custom martial-arts mods).
	//
	// We do NOT check m.IsWeaponSkill: under Reforged that flag is unreliable
	// for the vanilla unarmed strike (sometimes set, sometimes not), and was
	// the reason an earlier version of this perk silently never triggered.
	function isBasicUnarmedAttack( _skill, _actor )
	{
		if (_skill == null || !_skill.isAttack() || _skill.isRanged()) return false;

		local items = _actor.getItems();
		if (items == null) return false;
		if (items.getItemAtSlot(::Const.ItemSlot.Mainhand) != null) return false;
		if (items.getItemAtSlot(::Const.ItemSlot.Offhand)  != null) return false;

		// Skill must not be tied to an item (because there isn't one).
		if (_skill.getItem() != null) return false;

		// Canonical Reforged ID for the unarmed strike.
		local id = _skill.getID();
		if (id == "actives.hand_to_hand") return true;

		// Defensive fallback: a melee attack skill living directly on the
		// actor (no item) with both hands empty is by definition the
		// unarmed strike. We can't really get here for any "special" skill
		// because specials still belong to items or perks (and perks are
		// not attacks).
		return true;
	}

	// After a basic unarmed attack lands, roll the follow-up chance and, on
	// success, schedule a deferred replay of the same skill via useForFree().
	// The chance is 55% baseline, raised to 80% if the actor also owns
	// Energy of Qi. Each follow-up additionally has a flat 15% chance to
	// daze the target.
	function onAnySkillExecutedFully( _skill, _targetTile, _targetEntity, _forFree )
	{
		// Don't chain off ourselves -- prevents infinite follow-up loops.
		if (this.m.FollowUpInProgress)
		{
			this.m.FollowUpInProgress = false;
			return;
		}
		if (_forFree) return;

		local container = this.getContainer();
		if (container == null) return;

		local actor = container.getActor();
		if (actor == null || actor.isNull() || !actor.isAlive()) return;
		if (!::Tactical.TurnSequenceBar.isActiveEntity(actor)) return;

		if (_targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive()) return;

		// Stance check: need to be in monk stance for the follow-up to fire.
		if (!this.isMonkStance()) return;

		// Must be a basic unarmed attack -- not a special.
		if (!this.isBasicUnarmedAttack(_skill, actor)) return;

		// Two-Weapon Fighter ALSO listens for unarmed strikes (it has its own
		// brawler-mode follow-up at 100%). To avoid both perks firing on the
		// same swing, we yield to it: if the actor has Two-Weapon Fighter,
		// let TWF handle the follow-up and bail out here.
		if (container.hasSkill("perk.bp_aug.two_weapon_fighter")) return;

		local chance = container.hasSkill("perk.bp_aug.qi_energy") ? 80 : 55;
		local roll = ::Math.rand(1, 100);
		local visible = !actor.isHiddenToPlayer() && _targetTile.IsVisibleForPlayer;

		if (roll > chance)
		{
			if (visible)
			{
				::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor)
					+ " — 徒手追击未触发[寺院修行，判定结果 "
					+ roll + "/" + chance + "]");
			}
			return;
		}

		container.setBusy(true);

		local self = this;
		local tag = {
			Self         = self,
			Actor        = actor,
			Skill        = _skill,
			TargetEntity = _targetEntity,
			TargetTile   = _targetTile,
			Container    = container,
			DazeChance   = self.m.DazeChance,
			Chance       = chance,
			Roll         = roll,
			Visible      = visible
		};

		::Time.scheduleEvent(::TimeUnit.Virtual,
			!actor.isHiddenToPlayer() || _targetTile.IsVisibleForPlayer ? 450 : 1,
			function( _t ) {
				if (::MSU.isNull(_t.Actor) || !_t.Actor.isAlive() || _t.Actor.isDying()
				    || ::MSU.isNull(_t.TargetEntity) || !_t.TargetEntity.isAlive() || _t.TargetEntity.isDying()
				    || ::MSU.isNull(_t.Skill) || _t.Skill.isGarbage() || ::MSU.isNull(_t.Skill.getContainer()))
				{
					if (!::MSU.isNull(_t.Container)) _t.Container.setBusy(false);
					return;
				}
				// Not while the blow before still knocks him away: a man killed in flight takes the whole game down.
				if (_t.Skill.RF_isExecuting() || ::Tactical.getNavigator().isTravelling(_t.TargetEntity) || ::Tactical.getNavigator().isTravelling(_t.Actor))
				{
					local waits = ("Waits" in _t) ? _t.Waits + 1 : 1;
					_t.Waits <- waits;
					if (waits > 600)
					{
						if (!::MSU.isNull(_t.Container)) _t.Container.setBusy(false);
						return;
					}
					::Time.scheduleEvent(::TimeUnit.Virtual, 1, ::callee(), _t);
					return;
				}
				if (!_t.Actor.isPlacedOnMap() || !_t.TargetEntity.isPlacedOnMap() || _t.TargetTile == null
				    || _t.TargetEntity.getTile().ID != _t.TargetTile.ID || !_t.Skill.isUsable() || !_t.Skill.verifyTargetAndRange(_t.TargetTile, _t.Actor.getTile()))
				{
					if (!::MSU.isNull(_t.Container)) _t.Container.setBusy(false);
					return;
				}

				if (_t.Visible)
				{
					::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_t.Actor)
						+ "再次使用技能：" + _t.Skill.getName()
						+ " [寺院修行，判定结果 " + _t.Roll + "/" + _t.Chance + "]");
				}

				_t.Self.m.FollowUpInProgress = true;
				::Const.SkillCounter++;

				// useForFree() bypasses both AP and Fatigue costs. The
				// description promises an AP-free strike that still costs
				// fatigue, so we deduct the fatigue manually before firing.
				// Pattern lifted from Reforged perk_rf_rebuke:134. The cost
				// returned by getFatigueCost() reflects m.FatigueCost (with
				// the +5 Qi Energy surcharge already applied via that perk's
				// onAfterUpdate) and m.FatigueCostMult.
				_t.Actor.setFatigue(::Math.min(
					_t.Actor.getFatigueMax(),
					_t.Actor.getFatigue() + _t.Skill.getFatigueCost()
				));

				// -5% hit chance on the follow-up strike. We save the
				// previous bonus and restore it after the strike so the
				// penalty doesn't accumulate across turns/multiple follow-
				// ups (the perk_rf_fencer pattern uses += and -= directly,
				// not a save/restore, but our follow-up fires through a
				// scheduled callback so we need the round-trip to make
				// sure the strike actually leaves the bonus where it found
				// it). 5 is the perk's HitChancePenalty (set in m).
				local prevBonus = _t.Skill.m.HitChanceBonus;
				_t.Skill.m.HitChanceBonus -= 5;
				_t.Skill.useForFree(_t.TargetTile);
				_t.Skill.m.HitChanceBonus = prevBonus;

				_t.Container.setBusy(false);

				// Daze roll happens AFTER the follow-up hit lands, mirroring
				// TWF's florentine daze mechanic.
				if (_t.DazeChance > 0
				    && !::MSU.isNull(_t.TargetEntity)
				    && _t.TargetEntity.isAlive()
				    && !_t.TargetEntity.isDying()
				    && ::Math.rand(1, 100) <= _t.DazeChance)
				{
					local props = _t.TargetEntity.getCurrentProperties();
					if (!props.IsImmuneToDaze && !_t.TargetEntity.getSkills().hasSkill("effects.dazed"))
					{
						local effect = ::new("scripts/skills/effects/dazed_effect");
						_t.TargetEntity.getSkills().add(effect);
						effect.setTurns(1);
						if (_t.Visible)
						{
							::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_t.Actor)
								+ "使" + ::Const.UI.getColorizedEntityName(_t.TargetEntity) + "陷入晕眩");
						}
					}
				}
			},
			tag);
	}
});
