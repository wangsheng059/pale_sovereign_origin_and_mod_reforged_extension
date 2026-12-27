// Поднять мёртвого — врождённая активка скелета (v1: приспешники из трупов врагов).
// Основа — ванильный raise_undead и Tactical.Entities.onResurrect: снимаем труп с клетки, спавним скелета,
// отдаём ему оружие из вещей трупа (броню, шлем и щит кладём на землю как добычу — без дюпа).
// С Властью Могилы — ветхий круглый щит (если оружие не двуручное) и поведение телохранителя.
// Касание: только соседняя клетка. Только люди и человеческая нежить. Не работает со щитом.
// Павший брат: смерть откладывается до конца боя (hooks/fallen_raise.nut); поднятый — после боя выживает скелетом.
// «Мешки с костями» между боями и призыв из них — minions.nut и uc_summon_minion_skill.
this.uc_raise_dead_skill <- ::inherit("scripts/skills/skill", {
	m = {},
	function create()
	{
		this.m.ID = "actives.uc_raise_dead";
		this.m.Name = ::UndeadCurse.L("Raise the Dead", "Поднять мёртвого", "复起亡者");
		this.m.Description = ::UndeadCurse.L("With a touch, raises a skeleton from a corpse on an adjacent tile. It rises with the weapon it died with and fights for its creator.", "Касанием поднимает скелета из трупа на соседней клетке. Он встаёт с оружием, с которым погиб, и сражается на стороне создателя.", "触碰相邻格上的尸体，即可将其复起为骷髅。它会带着生前使用的武器起身，并为召唤者而战。");
		this.m.Icon = "skills/perk_600_active.png";
		this.m.IconDisabled = "skills/perk_600_active_sw.png";
		this.m.Overlay = "uc_raise_dead_skill";
		this.m.SoundOnHit = ::UndeadCurse.Const.FormSounds.uc_form_skeleton_effect.Resurrect;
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
		this.m.ActionPointCost = ::UndeadCurse.Const.Skeleton.RaiseAPCost;
		this.m.FatigueCost = ::UndeadCurse.Const.Skeleton.RaiseFatigueCost;
		this.m.MinRange = 1;
		this.m.MaxRange = 1;
	}

	function getActor() { local c = this.getContainer(); return c == null ? null : c.getActor(); }


	// Лимит — сколько скелет держит на поле одновременно (приспешники + поднятые братья). Сумка не в счёт.
	function getMinionLimit()
	{
		local actor = this.getActor();
		return actor == null ? 0 : ::UndeadCurse.getMinionLimit(actor);
	}

	function getActiveMinions()
	{
		local actor = this.getActor();
		return actor == null ? 0 : ::UndeadCurse.getMinionsOnField(actor).len();
	}

	// Человеческий труп или человеческая нежить; орки, гоблины и звери не подходят.
	function isRaisableCorpse( _tile )
	{
		if (_tile == null || !_tile.IsCorpseSpawned || !_tile.IsEmpty) return false;
		local corpse = _tile.Properties.get("Corpse");
		if (corpse == null || corpse.Custom == null || corpse.Type == null || corpse.Type == "") return false;
		if (("IsPlayer" in corpse) && corpse.IsPlayer) return false;   // братья поднимаются только как «павший брат»
		local t = corpse.Type.tolower();
		foreach (bad in ["orc", "goblin", "ghoul", "nachzehrer", "beast", "spider", "wolf", "unhold", "lindwurm", "hyena", "serpent"])
			if (t.find(bad) != null) return false;
		return t.find("zombie") != null || t.find("skeleton") != null || t.find("human") != null || t.find("draugr") != null;
	}

	function getGearProblem()
	{
		return ::UndeadCurse.getFormGearProblem(this.getActor(), "uc_form_skeleton_effect");
	}

	function getTooltip()
	{
		local ret = this.skill.getDefaultUtilityTooltip();
		ret.push({ id = 10, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("Only a corpse on an adjacent tile: humans and human undead. Orcs, goblins and beasts cannot be raised", "Только труп на соседней клетке: люди и человеческая нежить. Орков, гоблинов и зверей поднять нельзя", "目标必须是相邻格上的尸体：人类或人形亡灵。兽人、地精和野兽无法被复起。") });
		ret.push({ id = 13, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("A fallen brother can be raised on any turn: he rises as a skeleton, and if he survives to the end of the battle, he stays in the company. If destroyed, he can be raised again", "Павшего брата можно поднять в любой ход боя: он встаёт скелетом, и если доживёт до конца боя — останется в отряде. Разобьют — можно поднять снова", "阵亡的佣兵可在战斗的任意回合被复起：他会以骷髅形态重返战场。若存活至战斗结束，就会留在佣兵团中；若再次被摧毁，仍可重新复起。") });
		ret.push({ id = 11, type = "text", icon = "ui/icons/special.png",
			text = ::UndeadCurse.L("Under control on the field: ", "Под контролем на поле: ", "战场上受控单位：") + this.getActiveMinions() + ::UndeadCurse.L(" of ", " из ", " / ") + this.getMinionLimit() + ::UndeadCurse.L(" (minions and raised brothers; 1, +1 with Dominion of the Grave, +2 with Soul Harvest at 3 charges). Bags in the bag slots do not count toward the limit", " (приспешники и поднятые братья; 1, +1 с Властью Могилы, +2 с Жатвой душ при 3 зарядах). Мешки в сумке в лимит не входят", "（包括随从与复起的佣兵；基础上限为 1，拥有“墓穴统御”时 +1，灵魂收割达到 3 层充能时再 +2。背包栏中的袋子不计入上限。）") });
		local problem = this.getGearProblem();
		if (problem != "")
			ret.push({ id = 12, type = "text", icon = "ui/icons/warning.png", text = "[color=" + ::Const.UI.Color.NegativeValue + "]" + problem + "[/color]" });
		return ret;
	}

	// Лимит приспешников не мешает поднять павшего брата — проверка лимита в onVerifyTarget не нужна,
	// поэтому кнопка доступна, если есть хоть одна подходящая цель любого вида.
	function isUsable()
	{
		if (this.getContainer() == null) return false;
		if (!this.skill.isUsable() || this.getGearProblem() != "") return false;
		return this.getActiveMinions() < this.getMinionLimit();
	}

	function onVerifyTarget( _originTile, _targetTile )
	{
		return ::UndeadCurse.getPendingFallenAt(_targetTile) != null || this.isRaisableCorpse(_targetTile);
	}

	function onUse( _user, _targetTile )
	{
		if (_targetTile.IsVisibleForPlayer)
		{
			foreach (p in ::Const.Tactical.RaiseUndeadParticles)
				::Tactical.spawnParticleEffect(true, p.Brushes, _targetTile, p.Delay, p.Quantity, p.LifeTimeQuantity, p.SpawnRate, p.Stages);
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + ::UndeadCurse.L(" raises the dead", " поднимает мёртвого", " 复活了亡者"));
			::Sound.play(::MSU.Array.rand(this.m.SoundOnHit), ::Const.Sound.Volume.Skill * 1.2, _user.getPos());
		}
		local fallen = ::UndeadCurse.getPendingFallenAt(_targetTile);
		if (this.getActiveMinions() >= this.getMinionLimit()) return true;
		if (fallen != null) ::UndeadCurse.raiseFallen(_user, fallen, _targetTile);
		else this.spawnMinion(_user, _targetTile);
		return true;
	}

	function spawnMinion( _user, _tile )
	{
		local corpse = _tile.Properties.get("Corpse");

		// Труп мог готовиться встать сам (зомби: отложенный Tactical.Entities.resurrect, маркер Hardened над телом).
		// Помечаем его «использованным» — хук resurrect отменит такой подъём, — и убираем маркер с клетки.
		if (corpse != null) { if ("UC_Consumed" in corpse) corpse.UC_Consumed = true; else corpse.UC_Consumed <- true; }
		if (_tile.Properties.Effect == null) { try { ::Tactical.Entities.removeTileEffect(_tile); } catch (err) {} }

		// Снять труп с клетки так же, как это делает ванильный onResurrect.
		::Tactical.Entities.removeCorpse(_tile);
		_tile.clear(::Const.Tactical.DetailFlag.Corpse);
		_tile.Properties.remove("Corpse");
		_tile.Properties.remove("IsSpawningFlies");

		// Разбитый приспешник встаёт тем же скелетом, но на уровень ниже; мини-босс — со своим именем; остальные — из пула.
		local name = ::UndeadCurse.pickMinionName(), battles = 0;
		if (corpse != null && ("UC_Minion" in corpse)) { name = corpse.UC_Minion.Name; battles = corpse.UC_Minion.Battles; }
		else if (corpse != null && ("UC_ChampionName" in corpse)) name = corpse.UC_ChampionName;
		local level = ::UndeadCurse.getMinionTier(battles);
		local e = ::UndeadCurse.spawnMinionEntity(_user, _tile, level, name, battles);
		if (e == null) return;

		// Вещи трупа: оружие — приспешнику, всё остальное (броня, шлем, щит) — на землю как добыча.
		local items = e.getItems();
		items.clear();
		if (corpse.Items != null) corpse.Items.transferTo(items);
		// У большинства трупов людей вещи лежат на клетке как добыча — встаём сразу с оружием оттуда
		// (ванильный pickupMeleeWeaponAndShield, как у скелетов врагов при воскрешении), чтобы не тратить ход.
		if (items.getItemAtSlot(::Const.ItemSlot.Mainhand) == null)
		{
			try { e.pickupMeleeWeaponAndShield(_tile); } catch (err) { ::logWarning("[UC] подбор оружия при подъёме: " + err); }
		}
		foreach (slot in [::Const.ItemSlot.Body, ::Const.ItemSlot.Head, ::Const.ItemSlot.Offhand])
		{
			local item = items.getItemAtSlot(slot);
			if (item == null) continue;
			items.unequip(item);
			item.drop(_tile);
		}

		// Власть Могилы: ветхий круглый щит (ванильный wooden_shield_old; Hardened подменяет его характеристики сам) —
		// если оружие не двуручное; и поведение телохранителя (Reforged rf_bodyguard).
		if (_user.getSkills().hasSkill("perk.uc_dominion"))
		{
			local weapon = items.getItemAtSlot(::Const.ItemSlot.Mainhand);
			if (weapon == null || !weapon.isItemType(::Const.Items.ItemType.TwoHanded))
				items.equip(::new(::UndeadCurse.Const.Skeleton.MinionShield));

			local guard = ::new("scripts/skills/special/rf_bodyguard");
			e.getSkills().add(guard);
			guard.setVIP(_user);
		}

		// Без оружия приспешник подберёт его с земли, как это делают враги (ванильное поведение ai_pickup_weapon).
		try { e.getAIAgent().addBehavior(::new("scripts/ai/tactical/behaviors/ai_pickup_weapon")); }
		catch (err) { ::logWarning("[UC] приспешнику не добавилось поведение подбора оружия: " + err); }

		::UndeadCurse.applyMinionLevel(e, level);
		e.riseFromGround();
		e.getSkills().update();
		if (!e.isHiddenToPlayer())
			::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(e) + (battles > 0 ? ::UndeadCurse.L(" rises once more under its master's banner", " вновь встаёт под знамя хозяина", "再次在其主人的旗帜下起身") : ::UndeadCurse.L(" rises from the dead", " восстаёт из мёртвых", "从死亡中复起")));
	}
});
