// Подъём павшего брата. По образцу ванильного выживания с увечьем (player.isReallyKilled):
// если брат погиб по-настоящему, а на поле есть свой скелет с «Поднять мёртвого», смерть откладывается —
// брат уходит в SurvivorRoster как «оглушённый», его труп лежит на клетке. Скелет может поднять его касанием
// в любой момент боя: на клетке встаёт хрупкий бессознательный скелет с именем брата (без брони и навыков, под ИИ).
// Если этот скелет доживёт до конца боя — брат выживает в форме скелета; если его разобьют или брата не подняли —
// в конце боя брат умирает по-настоящему (как ванилла поступает с выжившими при поражении).
// Скелета-брата без зарядов «Восстать из костей» другой скелет тоже может поднять (маленький, но забавный чит).

::UndeadCurse.PendingFallen <- {};   // ID брата -> { Bro, Round, X, Y, Fatality, Obituary, Raised }

::UndeadCurse.hasRaiserOnField <- function( _dying )
{
	foreach (e in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
		if (e != null && e.isAlive() && e.getID() != _dying.getID() && e.getSkills().hasSkill("actives.uc_raise_dead")) return true;
	return false;
}

::UndeadCurse.hasPendingFallen <- function()
{
	foreach (id, p in ::UndeadCurse.PendingFallen)
		if (!p.Raised && p.X >= 0) return true;
	return false;
}

::UndeadCurse.getPendingFallenAt <- function( _tile )
{
	if (_tile == null || !_tile.IsEmpty) return null;
	foreach (id, p in ::UndeadCurse.PendingFallen)
	{
		if (p.Raised || p.X != _tile.SquareCoords.X || p.Y != _tile.SquareCoords.Y) continue;
		if ("Corpse" in p && typeof p.Corpse == "table")
		{
			if (!_tile.Properties.has("Corpse") || _tile.Properties.get("Corpse") != p.Corpse
				|| ("UC_Consumed" in p.Corpse && p.Corpse.UC_Consumed)
				|| ("BGP_Consumed" in p.Corpse && p.Corpse.BGP_Consumed)) continue;
		}
		return p;
	}
	return null;
}

::UndeadCurse.raiseFallen <- function( _user, _p, _tile )
{
	if (_p == null || _p.Raised || ::UndeadCurse.getPendingFallenAt(_tile) != _p) return false;
	local corpse = _tile.Properties.get("Corpse");
	local e = ::LocalBlackPyramid.spawnSkeleton(_tile);
	if (e == null) return false;
	if (typeof corpse == "table") ::LocalBlackPyramid.consume(_tile, corpse);
	_p.Raised = true;
	_p.RaiserName = _user.getName();
	e.setFaction(::Const.Faction.PlayerAnimals);
	e.m.Name = _p.Bro.getName();
	e.getFlags().add("uc.FallenShell");
	e.getFlags().set("uc.MinionOwner", _user.getID());   // скелет брата — под контролем поднявшего, в лимите поля
	e.getFlags().set("uc.FallenOf", _p.Bro.getID());
	e.getItems().clear();
	try { e.getAIAgent().addBehavior(::new("scripts/ai/tactical/behaviors/ai_pickup_weapon")); } catch (err) {}
	e.riseFromGround();
	_p.Shell = ::MSU.asWeakTableRef(e);
	::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + ::UndeadCurse.L(" raises a fallen brother: ", " поднимает павшего брата: ", "复起了一名阵亡的弟兄：") + _p.Bro.getName()
		+ ::UndeadCurse.L(" rises as a mindless skeleton. If he survives to the end of the battle, he returns to the company", " встаёт бездумным скелетом. Если он доживёт до конца боя — вернётся в отряд", "以无意识骷髅的形态站起。若能存活到战斗结束，他便会回归佣兵团"));
	return true;
}

// Не поднятые — умирают по-настоящему, как в ванильном gatherBrothers при поражении.
// Снаряжение павшего, которого так и не подняли (или его скелет разбили).
// Пока смерть «отложена», брат числится выжившим, и ваниль НЕ роняет его вещи на
// поле, как при обычной смерти. Раньше bro.die() уносил их вместе с ним —
// оружие в руках (и всё прочее) просто исчезало. Теперь — как при обычной
// смерти: при победе вещи идут в трофеи боя (CombatResultLoot), при поражении
// теряются (ваниль при отступлении тоже не собирает добычу с поля).
// Учитывается isDroppedAsLoot(): что не падает при смерти, не падает и здесь.
::UndeadCurse.dropFallenGear <- function( _bro, _isVictory )
{
	if (!_isVictory) return;
	local items = _bro.getItems();
	local loot = null;
	try { loot = ::Tactical.CombatResultLoot; } catch (e) {}
	if (loot == null) return;
	local put = function( _it ) {
		try { if (_it.isDroppedAsLoot()) loot.add(_it); } catch (e) { ::logWarning("[UC] вещь павшего: " + e); }
	};
	foreach (slot in [::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand, ::Const.ItemSlot.Head, ::Const.ItemSlot.Body, ::Const.ItemSlot.Ammo, ::Const.ItemSlot.Accessory])
	{
		local it = items.getItemAtSlot(slot);
		if (it == null) continue;
		try { items.unequip(it); } catch (e) {}
		put(it);
	}
	foreach (it in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
	{
		if (it == null) continue;
		try { items.removeFromBag(it); } catch (e) {}
		put(it);
	}
};

::UndeadCurse.finalizeFallen <- function( _p, _isVictory = false )
{
	local bro = _p.Bro;
	try { ::UndeadCurse.dropFallenGear(bro, _isVictory); } catch (e) { ::logWarning("[UC] снаряжение павшего: " + e); }
	::Tactical.getSurvivorRoster().remove(bro);
	if (_p.Obituary != null) ::World.Statistics.addFallen(_p.Obituary);
	::World.getPlayerRoster().remove(bro);
	bro.die();
}

// Поднятые — после боя становятся скелетами со стандартной веткой нежити.
::UndeadCurse.convertRaisedFallen <- function( _bro )
{
	// Флаги — ДО формы скелета: её onAdded выдаёт активку uc_raise_dead только не-Risen'у,
	// поэтому uc.Risen должен стоять раньше, иначе у поднятого остаётся нерабочая «Поднять мёртвого».
	_bro.getFlags().set("uc.RisenFromDeath", true);   // событие «Вернувшийся» вместо обычного пробуждения
	_bro.getFlags().set("uc.Risen", true);            // навсегда: -50% опыта, не поднимает мёртвых, ветка урезана
	if (_bro.getFlags().has(::UndeadCurse.Const.FlagFormAwakening)) _bro.getFlags().remove(::UndeadCurse.Const.FlagFormAwakening);

	local skills = _bro.getSkills();
	if (!skills.hasSkill("trait.uc_sanguine_affliction"))
		skills.add(::new("scripts/skills/traits/uc_sanguine_affliction_trait"));
	if (!skills.hasSkill("perk.uc_form_skeleton"))
		skills.add(::new("scripts/skills/perks/perk_uc_form_skeleton"));   // сам вызовет превращение
	// Подстраховка: если активка всё же просочилась (форма уже была и т.п.) — Risen её не носит.
	if (::UndeadCurse.isRisen(_bro) && skills.hasSkill("actives.uc_raise_dead"))
		skills.removeByID("actives.uc_raise_dead");
	_bro.setFatigue(0);
	::UndeadCurse.syncHitpoints(_bro);
}

::UndeadCurse.MH.hook("scripts/entity/tactical/player", function(q) {
	q.isReallyKilled = @(__original) function( _fatalityType )
	{
		local really = __original(_fatalityType);
		if (!really) return false;
		if (::LocalBlackPyramid.isPaleBrother(this)) return really;
		if (_fatalityType != ::Const.FatalityType.None && _fatalityType != ::Const.FatalityType.Disemboweled) return true;
		if (this.isGuest() || ::Tactical.State.isScenarioMode() || ::Tactical.State.isAutoRetreat()) return true;
		// Мумия и некросавант скелетом не встают; скелет — только когда кончились заряды костей (иначе он и так встанет).
		if (this.getSkills().hasSkill("effects.uc_form"))
		{
			local flags = this.getFlags();
			if (!flags.has(::UndeadCurse.Const.FlagForm) || flags.get(::UndeadCurse.Const.FlagForm) != "uc_form_skeleton_effect") return true;
			local rise = this.getSkills().getSkillByID("effects.uc_rise_from_bones");
			if (rise != null && rise.hasCharge()) return true;
		}
		if (!::UndeadCurse.hasRaiserOnField(this)) return true;

		::Tactical.getSurvivorRoster().add(this);
		this.m.IsDying = false;
		::UndeadCurse.PendingFallen[this.getID()] <- { Bro = this, Round = ::Time.getRound(), X = -1, Y = -1, Fatality = _fatalityType, Obituary = null, Raised = false, Shell = null, RaiserName = "" };
		return false;
	}

	q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
	{
		__original(_killer, _skill, _tile, _fatalityType);
		if (!(this.getID() in ::UndeadCurse.PendingFallen)) return;
		local p = ::UndeadCurse.PendingFallen[this.getID()];
		if (_tile != null)
		{
			p.X = _tile.SquareCoords.X;
			p.Y = _tile.SquareCoords.Y;
			p.Corpse <- _tile.Properties.get("Corpse");
		}
		else { p.X = -1; p.Y = -1; p.Corpse <- null; }
		try { p.Obituary = this.getObituaryInfo(_skill, _killer, p.Fatality); } catch (err) {}
	}
});

::UndeadCurse.MH.hook("scripts/states/tactical_state", function(q) {
	q.gatherBrothers = @(__original) function( _isVictory )
	{
		local raised = [];
		foreach (id, p in ::UndeadCurse.PendingFallen)
		{
			local shellAlive = p.Raised && !::MSU.isNull(p.Shell) && p.Shell.isAlive();
			if (shellAlive)
			{
				p.Bro.getFlags().set("uc.RaisedBy", p.RaiserName);
				p.Bro.getFlags().set("uc.RaiserName", p.RaiserName);   // постоянно: для разговора «Что там»
				raised.push(p.Bro);
			}
			else ::UndeadCurse.finalizeFallen(p, _isVictory);
		}
		::UndeadCurse.PendingFallen.clear();

		::UndeadCurse.storeMinionsAfterBattle();   // выжившие приспешники — в «сумку» своего скелета

		__original(_isVictory);

		if (_isVictory)
			foreach (bro in raised)
				if (bro.isAlive()) ::UndeadCurse.convertRaisedFallen(bro);
	}
});

// Отложенное воскрешение (зомби, Reforged/Hardened) по трупу, который уже поднял скелет, — отменяем.
::UndeadCurse.MH.hook("scripts/entity/tactical/tactical_entity_manager", function(q) {
	q.resurrect = @(__original) function( _info, _delay = 0 )
	{
		if (typeof _info == "table" && ("UC_Consumed" in _info) && _info.UC_Consumed) return;
		return __original(_info, _delay);
	}
});

// Скелет брата разбили — брат снова «лежит» на месте его гибели, и его можно поднять ещё раз.
::UndeadCurse.MH.hook("scripts/entity/tactical/actor", function(q) {
	q.onDeath = @(__original) function( _killer, _skill, _tile, _fatalityType )
	{
		__original(_killer, _skill, _tile, _fatalityType);
		local flags = this.getFlags();
		if (!flags.has("uc.FallenShell") || !flags.has("uc.FallenOf")) return;
		local broID = flags.getAsInt("uc.FallenOf");
		if (!(broID in ::UndeadCurse.PendingFallen)) return;
		local p = ::UndeadCurse.PendingFallen[broID];
		p.Raised = false;
		p.Shell = null;
		if (_tile != null)
		{
			p.X = _tile.SquareCoords.X;
			p.Y = _tile.SquareCoords.Y;
			p.Corpse <- _tile.Properties.get("Corpse");
		}
		else { p.X = -1; p.Y = -1; p.Corpse <- null; }
		::Tactical.EventLog.log(this.getName() + ::UndeadCurse.L(" falls apart again. He can still be raised", " снова рассыпается. Его ещё можно поднять", "再次散架，但仍然可以被复起"));
	}
});
