// «Призвать: <имя>» — навык, который «Мешок с костями» даёт из сумки скелета (item.addSkill, как ванильные предметы).
// Приспешник встаёт на свободной соседней клетке, мешок исчезает — слот сумки освобождается.
this.uc_summon_minion_skill <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "actives.uc_summon_minion";
		this.m.Name = ::UndeadCurse.L("Summon Minion", "Призвать приспешника", "召唤骷髅随从");
		this.m.Description = ::UndeadCurse.L("The skeleton unties the sack, and the bones gather themselves into a warrior on an adjacent tile.", "Скелет развязывает мешок, и кости сами собираются в воина на соседней клетке.", "骷髅解开袋子，骨骼自行拼合，在相邻格子上组成一名战士。");
		this.m.Icon = "skills/perk_619_active.png";
		this.m.IconDisabled = "skills/perk_619_active_sw.png";
		this.m.Overlay = "uc_summon_minions_skill";
		this.m.Type = ::Const.SkillType.Active;
		this.m.Order = ::Const.SkillOrder.UtilityTargeted;
		this.m.IsSerialized = false;
		this.m.IsActive = true;
		this.m.IsTargeted = true;
		this.m.IsTargetingActor = false;
		this.m.IsVisibleTileNeeded = false;
		this.m.IsStacking = true;
		this.m.IsAttack = false;
		this.m.IsIgnoredAsAOO = true;
		this.m.ActionPointCost = ::UndeadCurse.Const.Skeleton.SummonAPCost;
		this.m.FatigueCost = ::UndeadCurse.Const.Skeleton.SummonFatigueCost;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
	}

	function getActor() { local c = this.getContainer(); return c == null ? null : c.getActor(); }

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();
		local item = this.getItem();
		if (item != null)
			ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = item.getMinionName() + ::UndeadCurse.L(", level ", ", уровень ", "，等级 ") + item.getMinionTier() + ::UndeadCurse.L(" (battles: ", " (боёв: ", "（战斗次数：") + item.getMinionXP() + ")" });
		local actor = this.getActor();
		if (actor != null)
			ret.push({ id = 11, type = "text", icon = "ui/icons/special.png",
				text = ::UndeadCurse.L("Onto a free adjacent tile. Under control on the field: ", "На свободную соседнюю клетку. Под контролем на поле: ", "召唤至空闲的相邻格。当前战场上受控随从数量：") + ::UndeadCurse.getMinionsOnField(actor).len() + ::UndeadCurse.L(" of ", " из ", " / ") + ::UndeadCurse.getMinionLimit(actor) });
		return ret;
	}

	function isUsable()
	{
		if (this.getContainer() == null || this.getItem() == null || !::Tactical.isActive()) return false;
		local actor = this.getActor();
		return this.skill.isUsable() && ::UndeadCurse.getMinionsOnField(actor).len() < ::UndeadCurse.getMinionLimit(actor);
	}

	function onVerifyTarget( _originTile, _targetTile ) { return _targetTile.IsEmpty; }

	function onUse( _user, _targetTile )
	{
		local item = this.getItem();
		if (item == null) return false;
		local name = item.getMinionName(), xp = item.getMinionXP(), weapon = item.getMinionWeapon();
		item.removeSelf();   // как ванильные расходники сумки: предмет уходит, слот освобождается

		local tier = ::UndeadCurse.getMinionTier(xp);
		local e = ::UndeadCurse.spawnMinionEntity(_user, _targetTile, tier, name, xp);
		if (e == null) return false;
		::UndeadCurse.equipMinion(e, _user, tier, weapon);
		if (_targetTile.IsVisibleForPlayer)
		{
			foreach (p in ::Const.Tactical.RaiseUndeadParticles)
				::Tactical.spawnParticleEffect(true, p.Brushes, _targetTile, p.Delay, p.Quantity, p.LifeTimeQuantity, p.SpawnRate, p.Stages);
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + ::UndeadCurse.L(" summons a minion: ", " призывает приспешника: ", " 召唤了一名随从：") + name);
		}
		e.riseFromGround();
		e.getSkills().update();
		return true;
	}
});
