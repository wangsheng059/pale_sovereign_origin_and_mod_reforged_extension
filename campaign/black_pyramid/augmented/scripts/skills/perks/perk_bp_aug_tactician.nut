// =============================================================================
//  Tactician - perk.bp_aug.tactician
//  Tier 4 of pg.rf_swift (Swift Strikes perk group).
//
//  A "skill expression" passive. Stacks reward keeping the bro alive and clean:
//    - Every time an enemy attack MISSES this bro, stacks += 3   (dodge bonus)
//      — but ONLY if the bro's morale is Confident.
//    - Every time an enemy attack HITS  this bro, stacks -= 4   (penalty)
//      — counts every landed hit, including those absorbed by a shield.
//      — Math.max(0, ...) prevents stacks from going negative even if the
//        bro is hit before he has accumulated any.
//    - Both melee and ranged attacks count (the bro is reading the battlefield,
//      not just the swordsman in front of him).
//    - NOTE (1.6.5): a miss grants +3 stacks, a hit removes 4. The drain now
//      OUTPACES the gain on an even trade (+3 -4 = -1 net), so the bonus grows
//      only for a bro genuinely out-dodging the enemy. Break-even is ~57%
//      effective dodge (3 misses offset 4 hits): below it bleeds to zero,
//      above it climbs. Cap 40 stacks (+40%) -> ~14 clean dodges. Makes
//      Tactician a dodge-tank capstone: dead weight on a low-defence bro,
//      strong on a high-Melee-Defence monk.
//
//  Each stack = +1% of the bro's current weapon damage (both min and max).
//  Cap = +40% (40 stacks).
//  Formula: _properties.DamageRegularMin *= 1 + Stacks * 0.01
//           _properties.DamageRegularMax *= 1 + Stacks * 0.01
//
//  Stacks reset on:
//    - combat end (so the bonus doesn't carry into the next fight)
//    - morale falling below Confident (a man who loses his nerve loses the
//      tactical thread; the bonus represents calm calculation, not adrenaline)
//
//  Inspired by perk_legend_in_the_zone.nut from the Legends mod, but trimmed
//  down to a single, easier-to-read mechanic with the explicit Confident gate.
// =============================================================================

this.perk_bp_aug_tactician <- this.inherit("scripts/skills/skill", {
	m = {
		Stacks    = 0,
		MaxStacks = 40,
		BonusPerStack = 0.01    // 1% weapon damage per stack
	},

	function create()
	{
		this.m.ID          = "perk.bp_aug.tactician";
		this.m.Name        = "战术家";

                this.m.Description = "有些人只是战斗，而有些人真正精于战斗。你逐渐明白，两者的区别不在于肌肉，而在于头脑。剑尚未出鞘，你便已看穿对手的挥击。\n\n战斗中，当士气处于自信状态时，根据战局获得层数：每躲过一次敌方攻击（近战或远程）获得 +3 层；每被敌方攻击命中一次失去 4 层（层数不会低于 0）。\n\n每层使你所装备武器的最低和最高伤害各提高 1%，最多提高 40%。\n\n每次被命中损失的层数高于闪避所获得的层数，因此只有当你的闪避率超过约 57% 时，增益才会持续增长。此特技适合高防御闪避流；频繁挨打则会让层数逐渐归零。";

		this.m.Icon         = "ui/perks/BP_Augmenteds/perk_579.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_579_sw.png";
		this.m.Type         = ::Const.SkillType.Perk;
		this.m.Order        = ::Const.SkillOrder.Perk;
		this.m.IsActive     = false;
		this.m.IsStacking   = false;
		this.m.IsHidden     = false;
	}

	function getBonusPct()
	{
                // Returns the multiplier delta in percentage points (0..40).
		return this.m.Stacks;
	}

	function getTooltip()
	{
		local tooltip = this.skill.getTooltip();
		tooltip.push({
			id = 10, type = "text", icon = "ui/icons/regular_damage.png",
			text = "当前层数：[color=" + ::Const.UI.Color.PositiveValue + "]"
				+ this.m.Stacks + "[/color]层数：[color=" + ::Const.UI.Color.PositiveValue + "]+"
				+ this.getBonusPct() + "%[/color] 武器伤害"
		});
		return tooltip;
	}

	// Morale watchdog + damage application. Runs after every property tick
	// of the actor, so it stays in sync with any morale event from any
	// source (vanilla, Reforged, Hardened, or other mods).
	//
	// Why onAfterUpdate rather than onMoraleChange: morale-changing code in
	// other mods sometimes mutates the actor's state directly without
	// going through the proper hook chain. onAfterUpdate guarantees we
	// observe the change at the next property pass.
	function onAfterUpdate( _properties )
	{
		local actor = this.getContainer().getActor();
		if (actor != null && !actor.isNull()
		    && actor.getMoraleState() != ::Const.MoraleState.Confident
		    && this.m.Stacks > 0)
		{
			this.m.Stacks = 0;
		}

		if (this.m.Stacks <= 0) return;

		// Damage scaling: +1% of weapon's current damage per stack, applied
		// to both min and max so the entire damage range shifts up.
		// _properties.DamageRegularMin/Max already include the weapon's
		// base damage + any other perk modifiers that ran before us, so
		// the multiplication scales the bro's CURRENT effective damage —
		// exactly what the perk description promises.
		local mult = 1.0 + this.getBonusPct() * this.m.BonusPerStack;
		_properties.DamageRegularMin = ::Math.floor(_properties.DamageRegularMin * mult);
		_properties.DamageRegularMax = ::Math.floor(_properties.DamageRegularMax * mult);
	}

	// onMissed: fires on the actor that was the TARGET of a missed attack.
	// Only count it while at Confident morale — the bro has to be composed
	// to extract a lesson from the close call.
	function onMissed( _attacker, _skill )
	{
		if (_attacker == null || _skill == null) return;
		if (!_skill.isAttack()) return;

		local actor = this.getContainer().getActor();
		if (actor == null || actor.isNull()) return;
		if (actor.getMoraleState() != ::Const.MoraleState.Confident) return;

		this.m.Stacks = ::Math.min(this.m.MaxStacks, this.m.Stacks + 3);
	}

	// onBeforeDamageReceived: any incoming damage from an enemy attack
	// removes one stack. Per user spec, this includes hits absorbed by a
	// shield (any successful enemy attack that reaches us drops a stack).
	//
	// Math.max(0, ...) prevents stacks from going negative — even if the
	// bro is hit on turn 1 before he has accumulated any dodge, the floor
	// stays at 0. Without this guard a "deficit" could build up that the
	// player would have to dodge off before getting any benefit.
	function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
	{
		if (_attacker == null || _skill == null) return;
		if (!_skill.isAttack()) return;
		this.m.Stacks = ::Math.max(0, this.m.Stacks - 4);
	}

	// Reset stacks at the end of every combat so the bonus doesn't carry
	// into the next fight. Without this an actor who finished one battle
	// at 25 stacks would start the next already maxed out.
	function onCombatFinished()
	{
		this.skill.onCombatFinished();
		this.m.Stacks = 0;
	}

	// ----- Under-portrait status indicator --------------------------------
	// Attaches the visual indicator (effects.bp_aug.tactician_active) when the
	// perk is owned and detaches it when removed. The effect's own isHidden()
	// then shows/hides the icon each frame based on the current stack count.
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.tactician_active"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_tactician_active"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.tactician_active"))
		{
			container.removeByID("effects.bp_aug.tactician_active");
		}
	}
});
