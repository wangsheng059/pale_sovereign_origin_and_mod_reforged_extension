// =============================================================================
//  Energy of Qi - perk.bp_aug.qi_energy
//  Tier 7 of pg.bp_aug.martial_arts_master.
//  Locked behind perk.bp_aug.monk_training.
//
//  Effect (in Monk Stance): every melee hit deals bonus HP damage that bypasses
//  armor entirely. Bonus = floor(remStamina * R), where R is rolled per hit as
//  an integer percent in [18, 23]. Capped at +40 HP.
//
//  RemainingStamina = MaxFatigue - CurrentFatigue. The monk hits hardest when
//  fresh and weakens as he tires — must rest to regain power. Resolve is no
//  longer part of the formula (v1.5.46); it now feeds only Spiritual Armor.
//  This makes Stamina the centerpiece of a "monk-DPS" build and frees Resolve
//  for a "monk-defender" build (heavier on Spiritual Armor).
//
//  v1.5.48 — Coefficient retuned from 10–15% (v1.5.47) to 14–18%. The 1.5.47
//  pass undershot dagger-class parity; 1.5.48 brings sustained DPS to roughly
//  80–85% of a Nimble-dagger fighter, with stronger front-loading. Monk
//  remains the "burst-then-tire" twin of the dagger's "flat sustain".
//
//  Sample numbers (remStamina = S; bonus range = floor(S*0.14)..floor(S*0.18)):
//    Stamina 100, full (CurFat 0):       S=100   bonus 14..18
//    Stamina 100, mid-fight (50):        S=50    bonus  7..9
//    Stamina 100, exhausted:             S=0     bonus  0
//    Stamina 130, full:                  S=130   bonus 18..23
//    Stamina 170, full (Penitent-cap):   S=170   bonus 23..30 (cap kicks in)
//
//  Also grants the active skill Laying on Hands (attached via onAdded).
//  Uses setHitpoints() — proper death detection.
// =============================================================================

this.perk_bp_aug_qi_energy <- this.inherit("scripts/skills/skill", {
	m = {
		// v1.5.48 — Coefficients tuned to 0.14/0.18 (was 0.10/0.15 in 1.5.47,
		// 0.20/0.28 in 1.5.46). The 1.5.47 nerf undershot — per-turn output
		// was ~60% of a Nimble-dagger's sustained damage. Bringing the band
		// to 14–18% lands the monk's sustained DPS at roughly 80–85% of
		// dagger DPS, with stronger front-loading (Qi peaks at full Stamina,
		// dagger is flat). Fresh-strike average lands around 16 HP per hit
		// (Stamina 100), one or two below dagger's 25 — close enough to feel
		// comparable without being obviously stronger on turn 1.
		// MONK DPS BUFF (~+1/3): coeff 14-18% -> 18-23%, cap 30 -> 40,
		// Qi third-strike chance 10 -> 15 (below). Paired with Monastery
		// Training follow-up 45/70 -> 55/80. Raw ~x1.39, ~x1.33-1.36 after
		// the stamina-drain feedback. Cap raised in step so high-Stamina
		// (Penitent) monks actually receive the coefficient buff.
		CoefficientMin = 0.18,
		CoefficientMax = 0.23,
		BonusCap       = 40,

		// Random-target third strike (Qi-fueled chain follow-up):
		FollowUpChance     = 15,    // % chance the third strike fires after a basic unarmed attack
		FollowUpInProgress = false  // re-entrancy guard — set to true while we are firing the third strike
	},

	function create()
	{
		this.m.ID          = "perk.bp_aug.qi_energy";
		this.m.Name        = "气之能量";
		this.m.Description = "你已领悟万物体内流动的能量奥秘。每次出手都不再只是血肉相撞，而是释放积蓄的精神力量，让攻击穿透护甲。\n\n"
			+ "这股力量如同风中的烛火：身体越精力充沛，火焰就越明亮；疲劳越深，力量便越微弱。想要一击毙敌，就必须保持冷静与充沛体力。\n\n"
			+ "处于僧侣架势时，每次近战命中都会额外造成[color=" + ::Const.UI.Color.PositiveValue + "]无视护甲的生命值伤害[/color]，数值按剩余体力的[color=" + ::Const.UI.Color.PositiveValue + "]18–23%[/color]随机计算，最高额外造成[color=" + ::Const.UI.Color.PositiveValue + "]40[/color]点生命值伤害。体力越低，这项额外伤害也越低。气劲只有在身体平静、精力充沛时才能充分流动。\n\n"
			+ "僧院训练提供的徒手追击概率由55%提高至[color=" + ::Const.UI.Color.PositiveValue + "]80%[/color]。\n\n"
			+ "每次基础徒手攻击后，还有[color=" + ::Const.UI.Color.PositiveValue + "]15%[/color]概率对[color=" + ::Const.UI.Color.PositiveValue + "]随机相邻敌人[/color]（不包括原目标）追加第三次攻击。该次连击消耗疲劳，但不消耗行动点，命中率降低[color=" + ::Const.UI.Color.NegativeValue + "]10%[/color]。\n\n"
			+ "每次徒手攻击（包括追击）额外消耗[color=" + ::Const.UI.Color.NegativeValue + "]3[/color]点疲劳。\n\n"
			+ "同时获得主动技能[color=" + ::Const.UI.Color.PositiveValue + "]“抚慰之手”[/color]（每回合一次），可治疗盟友并移除中毒、流血和魅惑效果。\n\n"
			+ "处于该架势时，[color=" + ::Const.UI.Color.PositiveValue + "]矮小[/color]僧侣不会受到该特性带来的[color=" + ::Const.UI.Color.NegativeValue + "]10%[/color]近战伤害惩罚；气劲加持的拳击仍能发挥全部威力。";
		this.m.Icon         = "ui/perks/BP_Augmenteds/perk_572.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_572_sw.png";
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

	// Returns true when both the stance is held and the gate perk is owned.
	// Renamed from isActive() in 1.5.16 — see Spiritual Armor for the full
	// rationale. Short version: the override of isActive() on a Perk-Type
	// skill makes the engine treat it as an active combat skill and put its
	// icon on the action bar.
	function BP_isMonkPerkActive()
	{
		return this.isMonkStance()
			&& this.getContainer().hasSkill("perk.bp_aug.monk_training");
	}

	// Tooltip-facing helpers: the lower / upper bound for the bonus on the
	// current remaining Stamina. Both are capped at m.BonusCap. Resolve is
	// no longer part of the formula (v1.5.46).
	function getBonusDamageMin()
	{
		local actor = this.getContainer().getActor();
		local remStamina = ::Math.max(0, actor.getFatigueMax() - actor.getFatigue());
		return ::Math.min(this.m.BonusCap, ::Math.floor(remStamina.tofloat() * this.m.CoefficientMin));
	}

	function getBonusDamageMax()
	{
		local actor = this.getContainer().getActor();
		local remStamina = ::Math.max(0, actor.getFatigueMax() - actor.getFatigue());
		return ::Math.min(this.m.BonusCap, ::Math.floor(remStamina.tofloat() * this.m.CoefficientMax));
	}

	// Live roll used at the moment of a successful unarmed strike. Picks an
	// integer percentage in the [CoefficientMin*100, CoefficientMax*100] band
	// and computes the Qi bonus from remaining Stamina only.
	// v1.5.47: derived from m.Coefficient* instead of hardcoded literals so
	// future re-tunes only touch the m-table at the top of the file.
	function rollBonusDamage()
	{
		local actor = this.getContainer().getActor();
		local remStamina = ::Math.max(0, actor.getFatigueMax() - actor.getFatigue());
		local pctMin = ::Math.floor(this.m.CoefficientMin * 100);
		local pctMax = ::Math.floor(this.m.CoefficientMax * 100);
		local pct = ::Math.rand(pctMin, pctMax);
		local coeff = pct / 100.0;
		return ::Math.min(this.m.BonusCap, ::Math.floor(remStamina.tofloat() * coeff));
	}

	// Attach the Laying on Hands active skill while this perk is on the actor.
	// The active itself self-hides via isHidden() when the perk's stance check
	// isn't met, so no duplication of stance logic here.
	function onAdded()
	{
		this.getContainer().add(::new("scripts/skills/actives/bp_aug_laying_on_hands_skill"));
	}

	function onRemoved()
	{
		this.getContainer().removeByID("actives.bp_aug.laying_on_hands");
	}

	function getTooltip()
	{
		local tooltip = this.skill.getTooltip();

		tooltip.push({
			id = 11, type = "text", icon = "ui/icons/fatigue.png",
			text = "处于僧侣架势时，每次徒手攻击额外消耗[color=" + ::Const.UI.Color.NegativeValue + "]3[/color]点疲劳（后续连击拳也适用）。"
		});

		if (this.BP_isMonkPerkActive())
		{
			tooltip.push({
				id = 10, type = "text", icon = "ui/icons/injury.png",
				text = "当前每次近战命中额外造成[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ this.getBonusDamageMin() + " to +" + this.getBonusDamageMax()
					+ "[/color]点生命值伤害（按剩余耐力的18%至23%随机计算）"
			});
		}
		else if (!this.isMonkStance())
		{
			tooltip.push({
				id = 10, type = "hint", icon = "ui/icons/icon_locked.png",
				text = "未生效：需要进入僧侣架势。"
			});
		}
		else
		{
			tooltip.push({
				id = 10, type = "hint", icon = "ui/icons/icon_locked.png",
				text = "未生效：需要先解锁“修道院训练”特技。"
			});
		}
		return tooltip;
	}

	function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
	{
		if (_skill.isRanged()) return;
		if (_skill.getID() == "actives.bp_aug.monk_kick") return;   // the kick deals its own Qi damage
		if (!this.BP_isMonkPerkActive()) return;
		if (!_targetEntity.isAlive()) return;

		local bonus = this.rollBonusDamage();
		if (bonus <= 0) return;

		// Direct HP damage; Lorekeeper / Nine Lives / IsAbleToDie are respected
		// (earlier setHitpoints + kill() skipped them and killed through Nine Lives).
		::BP_applyDirectHPDamage(_targetEntity, bonus, this.getContainer().getActor(), null);
	}

	// Apply the +3 fatigue surcharge to the actor's Hand-to-Hand attack while
	// the perk is active (Monk Stance). Mirrors the canonical Reforged
	// pattern from perk_rf_finesse: walk the actor's actives in onAfterUpdate
	// and tweak the relevant m.FatigueCost values. Doing this on the perk
	// (rather than via a global getFatigueCost() hook on hand_to_hand) means:
	//  - Only actors who took Energy of Qi pay the surcharge — zombies,
	//    skeletons and other unarmed entities are not affected.
	//  - The boost is recomputed every property tick, so it tracks the
	//    actor's stance state automatically (light armor on -> surcharge off).
	//  - The UI tooltip and the actual fatigue deduction at use-time both
	//    go through the standard skill pathway, so the cost shown on the
	//    action bar matches the cost actually paid.
	//
	// onAfterUpdate runs after onUpdate of every skill on the container, so
	// any fatigue-cost modifiers set by other perks/effects in the same tick
	// have already landed by the time we add to FatigueCost.
	function onAfterUpdate( _properties )
	{
		if (!this.BP_isMonkPerkActive()) return;

		// v1.5.37 — cancel the Tiny trait's -10% MeleeDamageMult while in
		// Qi-fueled Monk Stance. Reforged's tiny_trait.onUpdate does
		//   _properties.MeleeDamageMult = oldMult * 0.9
		// (see mod_reforged/hooks/skills/traits/tiny_trait.nut). We undo it
		// by dividing back, so the Qi-fueled monk hits with full force.
		// onAfterUpdate is the correct phase: it fires AFTER every onUpdate,
		// so Reforged's *= 0.9 has already landed by the time we divide.
		// onUpdate ordering between traits and perks would be unreliable
		// (trait might fire after the perk if added later) — onAfterUpdate
		// avoids that race entirely.
		if (this.getContainer().hasSkill("trait.tiny"))
		{
			_properties.MeleeDamageMult /= 0.9;
		}

		foreach (skill in this.getContainer().getAllSkillsOfType(::Const.SkillType.Active))
		{
			if (skill.getID() == "actives.hand_to_hand")
			{
				skill.m.FatigueCost += 3;
			}
		}
	}

	// ------------------------------------------------------------------------
	// Random-target third strike (Qi-fueled chain).
	// ------------------------------------------------------------------------
	// Pattern adapted from Reforged perk_rf_whirling_death.
	// Walks tiles adjacent to the actor, drops the original target, allies and
	// empty/dead tiles, returns a random remaining enemy (or null).
	function chooseAdjacentEnemy( _skill, _originalTargetTile, _user )
	{
		local myTile = _user.getTile();
		local targets = [];

		foreach (tile in ::MSU.Tile.getNeighbors(myTile))
		{
			if (!tile.IsOccupiedByActor) continue;
			if (tile.isSameTileAs(_originalTargetTile)) continue;

			local entity = tile.getEntity();
			if (entity == null || ::MSU.isNull(entity) || !entity.isAlive()) continue;
			if (entity.isAlliedWith(_user)) continue;

			// Sanity check — make sure the skill itself accepts this tile as a
			// valid target. This catches edge cases like reach restrictions
			// or terrain modifiers we haven't thought of.
			if (!_skill.onVerifyTarget(myTile, tile)) continue;

			targets.push(entity);
		}

		return targets.len() == 0 ? null : ::MSU.Array.rand(targets);
	}

	function onAnySkillExecutedFully( _skill, _targetTile, _targetEntity, _forFree )
	{
		// Re-entrancy guard: when we fire the third strike via useForFree(),
		// it bubbles back through onAnySkillExecutedFully and we don't want
		// to chain a fourth, fifth, etc. strike. The _forFree check below
		// would already cover this, but the explicit guard is cheap and
		// makes intent clear.
		if (this.m.FollowUpInProgress)
		{
			this.m.FollowUpInProgress = false;
			return;
		}

		// Only react to the actor's own primary attack — never follow-ups
		// (they all carry _forFree = true). This is what stops Qi Energy
		// from chaining off the Monastery Training second strike.
		if (_forFree) return;

		// Stance + ID gating
		if (!this.BP_isMonkPerkActive()) return;

		local container = this.getContainer();
		local actor = container != null ? container.getActor() : null;
		if (actor == null || actor.isNull() || !actor.isAlive()) return;
		if (!::Tactical.TurnSequenceBar.isActiveEntity(actor)) return;

		if (_skill == null || !_skill.isAttack() || _skill.isRanged()) return;
		if (_skill.getID() != "actives.hand_to_hand") return;

		if (_targetEntity == null || ::MSU.isNull(_targetEntity)) return;

		// Roll the chain chance
		local roll = ::Math.rand(1, 100);
		local visible = !actor.isHiddenToPlayer() && _targetTile.IsVisibleForPlayer;

		if (roll > this.m.FollowUpChance)
		{
			return;
		}

		// Pick a random adjacent enemy (other than the one just hit)
		local nextTarget = this.chooseAdjacentEnemy(_skill, _targetTile, actor);
		if (nextTarget == null)
		{
			// Roll succeeded but nobody to hit — log a hint so the player
			// can see why the chain didn't fire.
			if (visible)
			{
				::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor)
					+ "：气之连击已触发判定，但周围没有可攻击的敌人 [气之能量，判定结果 "
					+ roll + "/" + this.m.FollowUpChance + "]");
			}
			return;
		}

		container.setBusy(true);
		local self = this;
		local tag = {
			Self         = self,
			Actor        = actor,
			Skill        = _skill,
			TargetEntity = nextTarget,
			TargetTile   = nextTarget.getTile(),
			Container    = container,
			Roll         = roll,
			Visible      = visible
		};

		// Mirror the 450ms delay used by Monastery Training so the strike
		// is visually distinct from the previous attacks. Compress to 1
		// virtual tick when the action is offscreen.
		::Time.scheduleEvent(::TimeUnit.Virtual,
			!actor.isHiddenToPlayer() || _targetTile.IsVisibleForPlayer ? 450 : 1,
			function( _t )
			{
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
						+ "借气劲一闪，追击" + ::Const.UI.getColorizedEntityName(_t.TargetEntity)
						+ "（气劲，掷出："
						+ _t.Roll + "/" + _t.Self.m.FollowUpChance + "）");
				}

				_t.Self.m.FollowUpInProgress = true;
				::Const.SkillCounter++;

				// Manual fatigue deduction — useForFree() bypasses both AP
				// and Fatigue costs. Pattern: Reforged perk_rf_rebuke:134.
				// getFatigueCost() at this point already includes the +3
				// surcharge from this perk's onAfterUpdate.
				_t.Actor.setFatigue(::Math.min(
					_t.Actor.getFatigueMax(),
					_t.Actor.getFatigue() + _t.Skill.getFatigueCost()
				));

				// -10% hit chance on the third strike (it's a wild swing at
				// a different opponent than the one you were focused on).
				// Save/restore pattern matches Monastery Training so the
				// penalty doesn't accumulate.
				local prevBonus = _t.Skill.m.HitChanceBonus;
				_t.Skill.m.HitChanceBonus -= 10;
				_t.Skill.useForFree(_t.TargetTile);
				_t.Skill.m.HitChanceBonus = prevBonus;

				_t.Container.setBusy(false);
			},
			tag);
	}
});
