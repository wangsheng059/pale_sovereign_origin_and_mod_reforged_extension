// =============================================================================
//  Body Fortress — perk.bp_aug.body_fortress
//
//  Sheer mass and vitality dampen blows that bleed through armor. The bigger
//  and healthier the brother, the more raw HP damage he soaks BEFORE it
//  registers on his bar — addresses the "tank in plate, still gets knifed
//  through armor" problem.
//
//  Effect: while the perk is owned, reduce post-armor HP damage by a
//  percentage equal to (currentHP * Coefficient), capped at CapPct.
//
//  Channel: DamageReceivedHitpointsMult (same property used by Spiritual
//  Armor for its HP-only branch; multiplicative with all other reductions).
//
//  Sample values with the default tuning (Coefficient = 0.0014, Cap = 0.20):
//    Current HP  reduction
//    -----------------------------
//      40         5.6%  (wounded, low protection)
//      70         9.8%  (typical bro)
//      90        12.6%
//     100        14.0%
//     120        16.8%
//     140        19.6%  (heavy frame, near cap)
//     143+       20.0%  (cap)
//
//  Note: scaling uses CURRENT HP, not max — a wounded tank loses absorption
//  as he bleeds. This is intentional: heavy bros are dangerous when fresh
//  and become vulnerable as the fight grinds on.
// =============================================================================

this.perk_bp_aug_body_fortress <- this.inherit("scripts/skills/skill", {
	m = {
		// 0.14% reduction per 1 current HP, capped at 20%.
		// At HP 143+ the cap is reached.
		Coefficient = 0.0014,
		CapPct      = 0.20,
	},

	function create()
	{
		this.m.ID                 = "perk.bp_aug.body_fortress";
		this.m.Name               = "肉体堡垒";
		this.m.Description        = "强健的体魄会削弱穿透身体护甲的伤害。每点当前生命值使穿透护甲的生命伤害降低[color=" + ::Const.UI.Color.PositiveValue + "]0.14%[/color]，最高减免[color=" + ::Const.UI.Color.PositiveValue + "]20%[/color]（143点生命值时达到上限）。\n\n"
            + "效果依据[color=" + ::Const.UI.Color.PositiveValue + "]当前[/color]生命值而非最大生命值计算；受伤后减伤也会降低。\n\n"
            + "示例：70生命值减伤10%，100为14%，120为17%，140为20%。\n\n"
            + "与其他伤害减免以乘算方式叠加。";
		this.m.Icon               = "ui/perks/BP_Augmenteds/perk_574.png";
		this.m.IconDisabled       = "ui/perks/BP_Augmenteds/perk_574_sw.png";
		this.m.Type               = ::Const.SkillType.Perk;
		this.m.Order              = ::Const.SkillOrder.Perk;
		this.m.IsActive           = false;
		this.m.IsStacking         = false;
		this.m.IsHidden           = false;
	}

	// -------------------------------------------------------------------------
	// Current reduction as a [0..CapPct] float, based on the actor's current
	// HP. Returns 0 if the actor or container is not yet wired up (defensive
	// for early lifecycle hooks).
	// -------------------------------------------------------------------------
	function getReduction()
	{
		local container = this.getContainer();
		if (container == null) return 0.0;
		local actor = container.getActor();
		if (actor == null || ::MSU.isNull(actor)) return 0.0;

		// .tofloat() forces float multiplication. Without it, `int * 0.0014`
		// can collapse to 0 in some Squirrel paths (the same trap that hit
		// Spiritual Armor in v1.5.18). Belt-and-suspenders.
		local hp = actor.getHitpoints().tofloat();
		local r = hp * this.m.Coefficient;
		if (r > this.m.CapPct) r = this.m.CapPct;
		return r;
	}

	// -------------------------------------------------------------------------
	// Dampens HP damage on every recompute. DamageReceivedHitpointsMult is
	// multiplicative, so stacks correctly with Spiritual Armor / warded /
	// other reductions: each shaves its own slice of the remaining damage.
	// -------------------------------------------------------------------------
	function onUpdate( _properties )
	{
		local r = this.getReduction();
		if (r <= 0.0) return;
		// CRASH FIX (v1.5.85): DamageReceivedHitpointsMult is NOT present in
		// every _properties table. During unlockPerk -> skills.update() (and in
		// minimal property tables built by frostbound/onDamageReceived paths)
		// the field can be absent, and indexing it throws
		// "the index 'DamageReceivedHitpointsMult' does not exist", which aborts
		// unlockPerk with "Invalid data result" — the perk-point is consumed but
		// the perk never sticks. This was the real cause of the Body Fortress
		// "spends point, doesn't apply" bug (NOT the tree row or the gate).
		// perk_bp_aug_spiritual_armor already guards the identical access this
		// way; mirror it here.
		if (!("DamageReceivedHitpointsMult" in _properties)) return;
		_properties.DamageReceivedHitpointsMult *= (1.0 - r);
	}

	// -------------------------------------------------------------------------
	// Tooltip: append a live "currently absorbing X%" line so the player can
	// see the value change as the bro takes damage during a fight.
	// -------------------------------------------------------------------------
	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		local r = this.getReduction();
		local pct = (r * 100.0 + 0.5).tointeger();   // round to nearest int
		ret.push({
			id = 10,
			type = "text",
			icon = "ui/icons/regular_damage.png",
			text = "当前吸收穿透护甲的生命值伤害：[color=" + ::Const.UI.Color.PositiveValue + "]"
				+ pct + "%[/color]（减伤随当前生命值变化，143点生命值时达到20%上限）。"
		});
		return ret;
	}

	// ----- Under-portrait status indicator --------------------------------
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.body_fortress_active"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_body_fortress_active"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.body_fortress_active"))
		{
			container.removeByID("effects.bp_aug.body_fortress_active");
		}
	}
});
