// Восстать из костей — пассивка скелета, видна как статус на брате, пока есть заряд.
// Заряды: в броне или шлеме — 1, без брони и шлема — 2, без брони и шлема с Некротическим резонансом — 3.
// В бою число зарядов фиксируется в начале боя; вне боя тултип пересчитывает его по текущему снаряжению.
// Nine Lives работает независимо.
// После срабатывания — эффект «Груда костей» (uc_bone_pile_effect): лежит раунд, не цель, без ZoC.
this.uc_rise_from_bones_effect <- ::inherit("scripts/skills/skill", {
	m = {
		Charges = 1,
		MaxThisBattle = 1,
		UnarmoredThisBattle = false,
	},
	function create()
	{
		this.m.ID = "effects.uc_rise_from_bones";
		this.m.Name = ::UndeadCurse.L("Rise from the Bones", "Восстать из костей", "骸骨重生");
		this.m.Description = ::UndeadCurse.L("For these bones, death is only a short rest. When it dies, the skeleton collapses and rises again.", "Смерть для этих костей — лишь короткий отдых. После полной смерти скелет рассыпается и снова встаёт.", "对这副骸骨而言，死亡不过是短暂的休息。倒下后，骷髅会散落成骨堆，随后再次站起。");
		this.m.Icon = "ui/perks/perk_596.png";
		this.m.IconMini = ::UndeadCurse.Const.MiniIcons.RiseFromBones;   // кисть из атласа мода
		this.m.Type = ::Const.SkillType.StatusEffect;
		this.m.Order = ::Const.SkillOrder.VeryLast;
		this.m.IsSerialized = false;
		this.m.IsActive = false;
		this.m.IsStacking = false;
		this.m.IsRemovedAfterBattle = false;
	}

	function getActorSafe()
	{
		local c = this.getContainer();
		return c == null ? null : c.getActor();
	}

	function hasResonance()
	{
		local c = this.getContainer();
		return c != null && c.hasSkill(::UndeadCurse.Const.PerkResonance);
	}

	// В броне — 1 заряд (Резонанс не помогает); без брони и шлема — 2, с Некротическим резонансом — 3.
	function getMaxCharges()
	{
		local c = ::UndeadCurse.Const.Skeleton;
		local actor = this.getActorSafe();
		if (actor == null) return c.RiseCharges;
		if (!::UndeadCurse.isFullyUnarmored(actor)) return c.RiseCharges;
		return c.RiseChargesUnarmored + (this.hasResonance() ? 1 : 0);
	}

	// Сколько зарядов сейчас: в бою — оставшиеся (посчитаны в начале боя), вне боя — по текущему снаряжению.
	function getCharges()
	{
		return ::Tactical.isActive() ? this.m.Charges : this.getMaxCharges();
	}

	function hasCharge() { return this.m.Charges > 0; }

	function isHidden() { return this.getCharges() <= 0; }

	function getTooltip()
	{
		local ret = this.skill.getTooltip();
		local actor = this.getActorSafe();
		local inBattle = ::Tactical.isActive();
		local good = ::Const.UI.Color.PositiveValue, bad = ::Const.UI.Color.NegativeValue;
		local c = ::UndeadCurse.Const.Skeleton;
		local charges = this.getCharges();
		local max = inBattle ? this.m.MaxThisBattle : this.getMaxCharges();

		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
			text = (inBattle ? ::UndeadCurse.L("Charges left this battle: [color=", "Осталось зарядов в этом бою: [color=", "本场战斗剩余次数：[color=")
			                 : ::UndeadCurse.L("Charges per battle: [color=", "Зарядов на бой: [color=", "每场战斗次数：[color="))
				+ (charges > 0 ? good : bad) + "]" + charges + "[/color]" + (inBattle ? ::UndeadCurse.L(" of ", " из ", " / ") + max : "") });

		// Откуда взялось число: броня и перк — по снаряжению на начало боя (в бою) или текущему (вне боя).
		local unarmored = inBattle ? this.m.UnarmoredThisBattle : (actor != null && ::UndeadCurse.isFullyUnarmored(actor));
		if (unarmored)
			ret.push({ id = 11, type = "text", icon = "ui/icons/armor_body.png",
				text = ::UndeadCurse.L("No armor and no helmet: [color=", "Без брони и шлема: [color=", "未穿护甲且未戴头盔：[color=") + good + "]" + c.RiseChargesUnarmored + "[/color]" + ::UndeadCurse.L(" charge(s)", " заряд(а)", " 次") });
		else
			ret.push({ id = 11, type = "text", icon = "ui/icons/armor_body.png",
				text = ::UndeadCurse.L("In armor or a helmet: [color=", "В броне или шлеме: [color=", "穿戴护甲或头盔：[color=") + bad + "]" + c.RiseCharges + "[/color]"
					+ ::UndeadCurse.L(" charge. Without armor and helmet — ", " заряд. Без брони и шлема — ", " 次。未穿护甲且未戴头盔时为 ") + c.RiseChargesUnarmored });

		if (this.hasResonance())
			ret.push({ id = 12, type = "text", icon = "ui/perks/perk_601.png",
				text = unarmored
					? ::UndeadCurse.L("Necrotic Resonance: [color=", "Некротический резонанс: [color=", "死灵共鸣：[color=") + good + "]+1[/color]"
					: ::UndeadCurse.L("Necrotic Resonance: [color=", "Некротический резонанс: [color=", "死灵共鸣：[color=") + bad + ::UndeadCurse.L("]does not work in armor or a helmet[/color]", "]не действует в броне или шлеме[/color]", "]穿戴护甲或头盔时不生效[/color]") });

		ret.push({ id = 13, type = "text", icon = "ui/icons/fatigue.png",
			text = ::UndeadCurse.L("After a killing blow it lies as a pile of bones for a round, then rises with [color=", "После смертельного удара раунд лежит грудой костей и встаёт с [color=", "受到致命一击后，它会以骨堆形态倒地一回合，随后以[color=")
				+ good + "]" + ::Math.round(c.RisePoolPct * 100) + "%[/color]" + ::UndeadCurse.L(" of its pool", " пула", "的生命池") });

		if (inBattle)
			ret.push({ id = 14, type = "text", icon = "ui/icons/warning.png",
				text = ::UndeadCurse.L("Charges are counted at the start of battle: taking armor off mid-battle does not add any", "Заряды считаются в начале боя: если снять броню посреди боя, их не прибавится", "次数在战斗开始时确定：战斗中途脱下护甲不会增加次数") });
		return ret;
	}

	// Запоминаем, с чем скелет вошёл в бой, — чтобы тултип в бою объяснял именно эти заряды.
	function resetCharges()
	{
		this.m.Charges = this.getMaxCharges();
		this.m.MaxThisBattle = this.m.Charges;
		local actor = this.getActorSafe();
		this.m.UnarmoredThisBattle = actor != null && ::UndeadCurse.isFullyUnarmored(actor);
	}

	function consume() { this.m.Charges = ::Math.max(0, this.m.Charges - 1); }

	function onAdded() { this.resetCharges(); }
	function onCombatStarted() { this.resetCharges(); }
	function onCombatFinished() { this.resetCharges(); }
});
