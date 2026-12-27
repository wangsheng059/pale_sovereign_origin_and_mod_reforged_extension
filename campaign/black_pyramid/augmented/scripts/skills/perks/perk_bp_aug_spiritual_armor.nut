// =============================================================================
//  Spiritual Armor - perk.bp_aug.spiritual_armor
//  Tier 6 of pg.bp_aug.martial_arts_master.
//  Locked behind perk.bp_aug.monk_training.
//
//  Effect (in Monk Stance): reduce incoming HP damage based on current Resolve.
//  Linear scaling — 0.55% reduction per 1 Resolve, capped at 80%.
//
//    Resolve  50  -> 27% reduction
//    Resolve 100  -> 55% reduction
//    Resolve 120  -> 66% reduction (typical late-game)
//    Resolve 146+ -> 80% reduction (cap)
//
//  Uses DamageReceivedHitpointsMult — the same channel as Nimble. The two
//  perks multiply on HP damage. Armor damage is NOT reduced by this perk;
//  cloth on a monk wears at full rate (intentional: the monk's "armor" is
//  the spirit, not the cloth).
// =============================================================================

this.perk_bp_aug_spiritual_armor <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID          = "perk.bp_aug.spiritual_armor";
		this.m.Name        = "灵性护甲";
		this.m.Description = "“坚定的精神，才是更好的盾牌。”\n\n"
			+ "肉体不过是灵魂暂居的容器，但经年累月的苦难让这具容器变得出奇坚韧。数十年的斋戒与严苛苦修并非徒劳。那位半盲的老院长曾因你在诵读诗篇时稍有差错，便年复一年地鞭打你；如今，敌人的匕首刺来，也不过像友人轻拍肩膀。你学会了让心智脱离受苦的肉身。刀刃划破皮肤时，你只会想起那座没有暖炉的修道院里寒冷的冬天，并明白：自己曾经承受过更糟的苦难。\n\n"
			+ "周遭的世界不过虚妄：垂死者的哀嚎、未曾清洗的身体散发的恶臭。而你的内心只有被遗弃的牢房般的寂静，以及晨祷的回声。战友看到血腥战场时惊慌失措，你却只是温顺地叹息，想起世间万物终将消逝。\n\n"
			+ "无论是亡灵凄厉的尖啸、萦绕古老墓园的幽魂，还是兽人的咆哮，都无法扰乱你的平静。你看着斧头朝自己的头颅飞来，神情淡然，就像当年通宵守夜时，面对耳边嗡嗡飞过的苍蝇一样。\n\n"
			+ "处于僧侣架势时，受到的[color=" + ::Const.UI.Color.PositiveValue + "]生命值伤害[/color]会根据当前决心降低：每点决心降低[color=" + ::Const.UI.Color.PositiveValue + "]0.55%[/color]，最高减免[color=" + ::Const.UI.Color.PositiveValue + "]80%[/color]。";
		this.m.Icon         = "ui/perks/BP_Augmenteds/perk_571.png";
		this.m.IconDisabled = "ui/perks/BP_Augmenteds/perk_571_sw.png";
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
	// Renamed from isActive() in 1.5.16 because that name shadows the base
	// Skill.isActive() method — if our override returned true, the engine
	// considered the perk an active combat skill and put its icon on the
	// action bar (and Hardened tagged it as "Tags: Non-Attack" in the
	// tooltip). With a unique name we avoid the conflict entirely while
	// preserving the helper's purpose.
	function BP_isMonkPerkActive()
	{
		return this.isMonkStance()
			&& this.getContainer().hasSkill("perk.bp_aug.monk_training");
	}

	function getReduction()
	{
		// Defensive: container/actor can be missing during the perk-pick preview
		// (the perk is shown standalone, not on a real bro), in which case
		// getBravery() returns 0 and we'd show a misleading "0%".
		local container = this.getContainer();
		if (container == null) return 0;
		local actor = container.getActor();
		if (actor == null || actor.isNull()) return 0;

		// 1.5.18: force float math. Earlier versions used `resolve * 0.0062`
		// where resolve is an integer. In some Squirrel builds an integer
		// multiplied by a float literal can be truncated back to an integer
		// (e.g. 83 * 0.0062 evaluates as 0 instead of 0.5146), which then
		// causes Math.min(cap, 0) = 0 and a tooltip reading "0%". Calling
		// .tofloat() on resolve forces the multiplication to stay in float
		// arithmetic and produces the correct ratio.
		// History of (rate, cap, channel):
		//   1.5.0-1.5.42  (0.005,  0.95, TotalMult)
		//   1.5.43        (0.008,  0.95, TotalMult)
		//   1.5.44        (0.0065, 0.95, TotalMult)
		//   1.5.45        (0.0062, 0.85, TotalMult)
		//   1.5.46        (0.0040, 0.85, TotalMult)
		//   1.5.47        (0.0040, 0.60, HitpointsMult)
		//   1.6.4        (0.0050, 0.60, HitpointsMult) — survivability buff
		//   1.6.5        (0.0055, 0.70, HitpointsMult) — cap raised to 70%
		//   1.6.6 (here)  (0.0055, 0.80, HitpointsMult) — cap raised to 80% (~145 Resolve)
		// 1.5.47: cap lowered from 85% to 60% — at realistic player Resolve
		// (120–140, peaks at 160) the old 85% cap was never reached anyway;
		// the new cap defends against future Resolve bursts (origins, items)
		// without touching the current balance band. Also moved off
		// DamageReceivedTotalMult onto DamageReceivedHitpointsMult so cloth
		// armor on a monk takes full armor damage (it lives as long as it
		// should, no longer protected by the spirit). HP damage stacking
		// with Nimble is unchanged (both on HitpointsMult, both multiply).
		local resolve = actor.getBravery().tofloat();
		local reduction = resolve * 0.0055;
		if (reduction > 0.80) reduction = 0.80;
		return reduction;
	}

	function getTooltip()
	{
		local tooltip = this.skill.getTooltip();

		// Only show the live damage-reduction line when:
		//  (1) the perk is currently active (Monk Stance + Monastery Training), AND
		//  (2) we have a real actor with non-zero Resolve.
		// In the perk-pick preview, container/actor may be missing and Resolve
		// reads as 0 — showing "Currently absorbing 0%" makes the perk look
		// broken. Suppress the line in that case.
		local container = this.getContainer();
		local actorReady = false;
		if (container != null)
		{
			local actor = container.getActor();
			if (actor != null && !actor.isNull() && actor.getBravery() > 0)
			{
				actorReady = true;
			}
		}

		if (this.BP_isMonkPerkActive() && actorReady)
		{
			local pct = ::Math.floor(this.getReduction() * 100);
			tooltip.push({
				id = 10, type = "text", icon = "ui/icons/regular_damage.png",
				text = "当前吸收[color=" + ::Const.UI.Color.PositiveValue + "]"
					+ pct + "%[/color]的所有来袭生命值伤害"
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

function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
{
    if (!this.BP_isMonkPerkActive()) return;
    // Guard: frostbound and similar effects call onDamageReceived directly
    // with a minimal properties table that doesn't contain HitpointsMult.
    if (!("DamageReceivedHitpointsMult" in _properties)) return;
    _properties.DamageReceivedHitpointsMult *= (1.0 - this.getReduction());
}

	// ----- Under-portrait status indicator --------------------------------
	function onAdded()
	{
		this.skill.onAdded();
		local container = this.getContainer();
		if (container != null && !container.hasSkill("effects.bp_aug.spiritual_armor_active"))
		{
			container.add(::new("scripts/skills/effects/effect_bp_aug_spiritual_armor_active"));
		}
	}

	function onRemoved()
	{
		this.skill.onRemoved();
		local container = this.getContainer();
		if (container != null && container.hasSkill("effects.bp_aug.spiritual_armor_active"))
		{
			container.removeByID("effects.bp_aug.spiritual_armor_active");
		}
	}

});
