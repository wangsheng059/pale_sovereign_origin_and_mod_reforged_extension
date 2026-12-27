// Заразить труп — активка мумии из «Власти Могилы». Касание: соседняя клетка с трупом, без бойца на ней.
// Над трупом вьются мухи (кисти bust_flies_* роя шамана гоблинов, звук роя); в начале следующего хода мумии
// мухи пропадают и на клетке загорается облако миазм (складывается с миазмами самой мумии).
this.uc_infect_corpse_skill <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "actives.uc_infect_corpse";
		this.m.Name = ::UndeadCurse.L("Infect Corpse", "Заразить труп", "感染尸体");
		this.m.Description = ::UndeadCurse.L("The mummy touches a corpse and flies begin to swarm above it. At the start of the mummy's next turn a cloud of grave miasma rises from the carrion.", "Мумия касается трупа, и над ним начинают виться мухи. В начале следующего хода мумии над мертвечиной поднимается облако могильных миазм.", "木乃伊触碰一具尸体后，苍蝇便会在尸体上方盘旋。木乃伊下回合开始时，腐尸上会升起一团墓穴瘴气。");
		this.m.Icon = "skills/perk_598_active.png";
		this.m.IconDisabled = "skills/perk_598_active_sw.png";
		this.m.Overlay = "uc_infect_corpse_skill";
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.UtilityTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsTargetingActor = false;
		this.m.IsVisibleTileNeeded = false;
		this.m.IsStacking = false;
		this.m.IsAttack = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.ActionPointCost = ::UndeadCurse.Const.Mummy.InfectAPCost;
		this.m.FatigueCost = ::UndeadCurse.Const.Mummy.InfectFatigueCost;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
	}

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("Only a corpse on an adjacent tile. At the start of the mummy's next turn a miasma cloud rises from it for ", "Только труп на соседней клетке. В начале следующего хода мумии над ним поднимается облако миазм на ", "只能选择相邻格子上的尸体。木乃伊下回合开始时，尸体上方会升起一团瘴气，持续") + ::UndeadCurse.Const.Mummy.MiasmaRounds + ::UndeadCurse.L(" turns", " хода", " 回合") });
		return ret;
	}

	function isUsable()
	{
		if (this.getContainer() == null) return false;
		return this.skill.isUsable() && ::UndeadCurse.isDeathless(this.getContainer().getActor());
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
		return ::LocalBlackPyramid.usableCorpse(_targetTile) != null && _targetTile.IsEmpty && !::UndeadCurse.isInfectedTile(_targetTile);
	}

	function onUse( _user, _targetTile )
	{
		return ::UndeadCurse.infectCorpse(_user, _targetTile);
	}
});
