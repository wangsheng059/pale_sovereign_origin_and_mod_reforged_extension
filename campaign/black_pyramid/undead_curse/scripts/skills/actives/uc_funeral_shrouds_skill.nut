// Погребальные Пелены — врождённая активка мумии. Стойка: включить за ОД, выключить бесплатно.
// Условие: без брони и без шлема — пелены накладываются прямо на бинты.
this.uc_funeral_shrouds_skill <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "actives.uc_funeral_shrouds";
		this.m.Name = ::UndeadCurse.L("Funeral Shrouds", "Погребальные Пелены", "殡葬裹布");
		this.m.Description = ::UndeadCurse.L("The mummy draws its magic-soaked wraps tighter and stands still as a statue in a tomb.", "Мумия плотнее стягивает пропитанные магией бинты и застывает, как изваяние в гробнице.", "木乃伊将浸透魔力的绷带缠得更紧，随后如墓中的雕像般一动不动。");
		this.m.Icon = "skills/perk_607_active.png";
		this.m.IconDisabled = "skills/perk_607_active_sw.png";
		this.m.Overlay = "uc_funeral_shrouds_skill";
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.UtilityTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = false;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.ActionPointCost = ::UndeadCurse.Const.Mummy.ShroudsAPCost;
		this.m.FatigueCost = 0;
		this.m.MinRange = 0;
		this.m.MaxRange = 0;
	}

	function isActiveStance()
	{
		local c = this.getContainer();
		return c != null && c.hasSkill("effects.uc_funeral_shrouds");
	}

	function getGearProblem()
	{
		return ::UndeadCurse.getFormGearProblem(this.getContainer().getActor(), "uc_form_mummy_effect");
	}

	function getActionPointCost()
	{
		return this.isActiveStance() ? 0 : this.m.ActionPointCost;   // выключить — бесплатно
	}

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();
		local c = ::UndeadCurse.Const.Mummy;
		ret.push({ id = 9, type = "text", icon = "ui/icons/fatigue.png",
			text = ::UndeadCurse.L("While the stance is active, restores [color=", "Пока стойка включена, в конце хода восстанавливает [color=", "姿态生效期间，在回合结束时恢复[color=") + ::Const.UI.Color.PositiveValue + "]" + ::Math.round(::UndeadCurse.Const.Mummy.ShroudsRestorePct * 100) + ::UndeadCurse.L("%[/color] of its pool at the end of the turn, or [color=", "%[/color] пула, а если мумия пропустила ход — [color=", "%[/color]的绷带储备；若木乃伊跳过本回合，则恢复[color=") + ::Const.UI.Color.PositiveValue + "]" + ::Math.round((::UndeadCurse.Const.Mummy.ShroudsRestorePct + ::UndeadCurse.Const.Mummy.ShroudsSkipBonusPct) * 100) + ::UndeadCurse.L("%[/color] if the mummy skipped its turn. This is the mummy's only way to heal", "%[/color]. У мумии это единственный способ отхилиться", "%[/color]。这是木乃伊唯一的治疗方式。") });
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("While the stance is active, Mummy Wraps mend even on turns with an attack (at half speed)", "Пока стойка включена, Бинты Мумии восстанавливаются и в ходы с атакой (вдвое медленнее)", "姿态生效期间，即使本回合发动攻击，木乃伊绷带也会恢复（速度减半）。") });
		ret.push({ id = 11, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("While the wraps are whole, the mummy cannot be moved: no knockback or pull", "При целых бинтах мумию не сдвинуть с места: нельзя оттолкнуть или притянуть", "只要绷带完好，木乃伊就不会被移动：击退和拉拽均无效。") });
		ret.push({ id = 15, type = "text", icon = "ui/icons/special.png", text = ::UndeadCurse.L("Only without armor and helmet: the shrouds are wound straight over the wraps", "Только без брони и без шлема: пелены накладываются прямо на бинты", "仅在未穿护甲且未戴头盔时可用：裹布直接缠在木乃伊绷带外。") });
		ret.push({ id = 12, type = "text", icon = "ui/icons/action_points.png",
			text = ::UndeadCurse.L("Cost: [color=", "Цена: [color=", "代价：[color=") + ::Const.UI.Color.NegativeValue + "]+" + c.ShroudsMoveAPCost + ::UndeadCurse.L("[/color] AP per tile moved and [color=", "[/color] ОД за клетку пути и [color=", "[/color]行动点/移动一格；每回合额外消耗[color=") + ::Const.UI.Color.NegativeValue + "]-" + c.ShroudsAPPenalty + ::UndeadCurse.L("[/color] AP per turn", "[/color] ОД за ход", "[/color]行动点") });
		if (this.isActiveStance())
			ret.push({ id = 13, type = "hint", icon = "ui/icons/special.png", text = ::UndeadCurse.L("The stance is active. Click to end it (free)", "Стойка включена. Нажмите, чтобы выключить (бесплатно)", "姿态已启用。点击即可结束（免费）。") });
		local problem = this.getGearProblem();
		if (problem != "")
			ret.push({ id = 14, type = "text", icon = "ui/icons/warning.png", text = "[color=" + ::Const.UI.Color.NegativeValue + "]" + problem + "[/color]" });
		return ret;
	}

	function isUsable()
	{
		if (this.getContainer() == null) return false;
		if (!this.skill.isUsable()) return false;
		return this.isActiveStance() || this.getGearProblem() == "";
	}

	function onUse( _user, _targetTile )
	{
		if (this.isActiveStance())
			this.getContainer().removeByID("effects.uc_funeral_shrouds");
		else
			this.getContainer().add(::new("scripts/skills/effects/uc_funeral_shrouds_effect"));
		return true;
	}
});
