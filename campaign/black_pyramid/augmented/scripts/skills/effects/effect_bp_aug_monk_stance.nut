// =============================================================================
//  Monk Stance status effect — effects.bp_aug.monk_stance
//
//  Visual indicator under the bro's portrait whenever:
//    * the actor owns Monastery Training (the gate perk for the Martial Arts
//      Master branch), AND
//    * the actor is in Monk Stance:
//         - body armor of max condition <= 20  (or no body armor)
//         - helmet     of max condition <= 30  (or no helmet)
//         - mainhand slot empty
//         - offhand   slot empty
//      Accessories (amulets, etc.) are NOT checked and never break the stance.
//
//  Visibility model (mirrors Reforged's `rf_naked`):
//    The effect is permanently attached the moment Monastery Training is
//    added to the actor (in monk_training.onAdded). Visibility is governed
//    by the overridden `isHidden()` METHOD, which the engine queries every
//    UI render frame. As soon as the player removes a heavy helmet, drops
//    a weapon, etc., `isHidden()` returns false and the icon appears
//    instantly — no tick delay, no add/remove churn, no missed events.
//
//  The tooltip dynamically lists each Martial Arts Master perk the actor
//  currently has, with its current numeric bonus.
// =============================================================================

this.effect_bp_aug_monk_stance <- this.inherit("scripts/skills/skill", {
	m = {},

	function create()
	{
		this.m.ID    = "effects.bp_aug.monk_stance";
		this.m.Name  = "僧侣架势";
		this.m.Icon  = "ui/perks/BP_Augmenteds/perk_569.png";
		this.m.IconMini = "perk_bp_monastery_training_mini";
		this.m.Overlay = "perk_bp_monastery_training";
		this.m.Type  = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.Perk;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = false;
		this.m.IsSerialized = false;          // re-attached on load by perk
		// NOTE: do NOT set m.IsHidden — we override the isHidden() method,
		// which the UI queries every frame (rf_naked pattern). Setting the
		// field would short-circuit the dynamic check.
	}

	// --------------------------------------------------------------------- //
	//  Stance check                                                         //
	// --------------------------------------------------------------------- //
	//
	//  Only the four slots that matter for the Monk Stance fantasy are
	//  inspected: body armor, helmet, mainhand, offhand. Anything else the
	//  bro is wearing (necklace, accessory, bag contents) is irrelevant.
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

	function hasPerk( _id )
	{
		local container = this.getContainer();
		if (container == null) return false;
		return container.hasSkill(_id);
	}

	function findPerk( _id )
	{
		local container = this.getContainer();
		if (container == null) return null;
		foreach (s in container.m.Skills)
		{
			if (s == null) continue;
			if (s.isGarbage()) continue;
			if (s.getID() == _id) return s;
		}
		return null;
	}

	// --------------------------------------------------------------------- //
	//  Dynamic visibility — UI calls this every frame.                      //
	// --------------------------------------------------------------------- //
	function isHidden()
	{
		// Sanity: if the gate perk is somehow gone (perk reset, etc.) hide.
		if (!this.hasPerk("perk.bp_aug.monk_training")) return true;
		// Hide unless conditions are currently met.
		return !this.isMonkStance();
	}

	// --------------------------------------------------------------------- //
	//  Tooltip — dynamically lists active monk perks and their bonuses.     //
	// --------------------------------------------------------------------- //
	function getDescription()
	{
		return "该角色处于僧侣架势：身体护甲和头盔必须轻便或不穿戴，且双手均为空。\n\n该角色拥有的所有武术大师特技目前均已生效。";
	}

	function getTooltip()
	{
		local tooltip = [
			{ id = 1, type = "title",       text = this.getName() },
			{ id = 2, type = "description", text = this.getDescription() }
		];

		// Monastery Training (always owned if this effect is attached).
		if (this.hasPerk("perk.bp_aug.monk_training"))
		{
			local p = this.findPerk("perk.bp_aug.monk_training");
			local md = (p != null && "getMeleeDefenseBonus" in p)  ? p.getMeleeDefenseBonus()  : 0;
			local rd = (p != null && "getRangedDefenseBonus" in p) ? p.getRangedDefenseBonus() : 0;
			tooltip.push({
				id = 10, type = "text", icon = "ui/icons/melee_defense.png",
				text = "寺院训练：[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ md + "[/color] 点近战防御，[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ rd + "[/color] 点远程防御"
			});

			// Unarmed follow-up info: chance is 75% with Energy of Qi, 50% without,
			// but yielded entirely if Two-Weapon Fighter is also held.
			if (!this.hasPerk("perk.bp_aug.two_weapon_fighter"))
			{
				local fchance = this.hasPerk("perk.bp_aug.qi_energy") ? 75 : 50;
				tooltip.push({
					id = 14, type = "text", icon = "ui/icons/regular_damage.png",
					text = "徒手追加攻击：[color=" + ::Const.UI.Color.PositiveValue + "]"
						+ fchance + "%[/color] 概率再次攻击；后续攻击有[color="
						+ ::Const.UI.Color.PositiveValue + "]15%[/color] 概率使目标恍惚"
				});
			}

			// v1.5.46 — baseline Reach line. Always 2 effective in Monk Stance:
			// 1 from the hand_to_hand skill itself, +1 from monk_training's
			// onUpdate override of _properties.Reach.
			tooltip.push({
				id = 13, type = "text", icon = "ui/icons/rf_reach.png",
				text = "寺院训练：[color=" + ::Const.UI.Color.PositiveValue + "]触及距离+1[/color]。处于架势时有效触及距离为2（攻击本身提供1，架势额外提供1；不计矮小、巨大及其他修正）"
			});

			// v1.5.34 — current accumulated Reach bonus, if any.
			local rs = (p != null && "m" in p && "ReachStacks" in p.m) ? p.m.ReachStacks : 0;
			if (rs > 0)
			{
				local cap = (p != null && "m" in p && "ReachStackCap" in p.m) ? p.m.ReachStackCap : 10;
				tooltip.push({
					id = 15, type = "text", icon = "ui/icons/rf_reach.png",
					text = "拳击距离：[color=" + ::Const.UI.Color.PositiveValue + "]+"
						+ rs + "[/color] / +" + cap + "（攻击未命中或进入下一回合时重置）"
				});
			}
		}

		// Ghost Step.
		if (this.hasPerk("perk.bp_aug.ghost_step"))
		{
			local p = this.findPerk("perk.bp_aug.ghost_step");
			local bonus = (p != null && "getDefenseBonus" in p) ? p.getDefenseBonus() : 0;
			tooltip.push({
				id = 11, type = "text", icon = "ui/icons/special.png",
				text = "幽灵步：旋身/步法消耗 [color=" + ::Const.UI.Color.PositiveValue
					+ "]0点疲劳，2点行动点[/color]；[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ bonus + "[/color] 点近战/远程防御"
			});
		}

		// Spiritual Armor.
		if (this.hasPerk("perk.bp_aug.spiritual_armor"))
		{
			local p = this.findPerk("perk.bp_aug.spiritual_armor");
			local pct = 0;
			if (p != null && "getReduction" in p) pct = (p.getReduction() * 100).tointeger();
			tooltip.push({
				id = 12, type = "text", icon = "ui/icons/damage_received.png",
				text = "灵性护甲：受到的伤害降低 [color="
					+ ::Const.UI.Color.PositiveValue + "]" + pct + "%[/color]"
			});
		}

		// Energy of Qi.
		if (this.hasPerk("perk.bp_aug.qi_energy"))
		{
			local p = this.findPerk("perk.bp_aug.qi_energy");
			local lo = 0, hi = 0;
			if (p != null && "getBonusDamageMin" in p) lo = p.getBonusDamageMin();
			if (p != null && "getBonusDamageMax" in p) hi = p.getBonusDamageMax();
			tooltip.push({
				id = 13, type = "text", icon = "ui/icons/regular_damage.png",
				text = "气之能量：[color=" + ::Const.UI.Color.PositiveValue + "]+"
					+ lo + " 至 +" + hi + "[/color] 点额外生命值伤害（每次命中随机为10%–14%，无视护甲）"
			});
		}

		return tooltip;
	}
});
