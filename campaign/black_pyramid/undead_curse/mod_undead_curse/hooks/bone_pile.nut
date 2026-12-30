// Груды костей. На смене раунда (до того, как игра соберёт очередь нового раунда) возвращаем тех,
// кто пролежал весь следующий раунд: снятых с поля — обратно на поле (своя клетка или соседняя свободная;
// если места нет — ждут ещё раунд), и в очередь ходов; потом снимаем эффект — скелет встаёт.
::UndeadCurse.BonePiles <- {};

::UndeadCurse.findPileTile <- function( _x, _y )
{
	local tile = ::Tactical.getTile(_x, _y);
	if (tile.IsEmpty) return tile;
	for (local i = 0; i < 6; i++)
		if (tile.hasNextTile(i) && tile.getNextTile(i).IsEmpty) return tile.getNextTile(i);
	return null;
}

// Вернуть груду на поле. Возвращает false, если места нет.
::UndeadCurse.restorePile <- function( _pile, _addToTurnOrder )
{
	local actor = _pile.Actor;
	// An actor waiting for a knockback animation still occupies its original turn slot.
	if ("Pending" in _pile && _pile.Pending)
	{
		_pile.Pending = false;
		_pile.Stay = true;
		actor.restoreSpriteColors();
		::Tactical.getTile(_pile.X, _pile.Y).clear(::Const.Tactical.DetailFlag.SpecialOverlay);
	}
	actor.m.IsDying = false;   // removeFromMap пометил его «умирающим» — возвращаем в строй
	if (!_pile.Stay)
	{
		local tile = ::UndeadCurse.findPileTile(_pile.X, _pile.Y);
		if (tile == null) { ::UndeadCurse.logBones(actor.getName() + ": нет свободной клетки рядом с " + _pile.X + "," + _pile.Y + " — ждёт ещё раунд"); return false; }
		try { ::Tactical.getTile(_pile.X, _pile.Y).clear(::Const.Tactical.DetailFlag.SpecialOverlay); } catch (err) {}
		::Tactical.addEntityToMap(actor, tile.Coords.X, tile.Coords.Y);
		actor.restoreSpriteColors();   // при рассыпании спрайты погасили — возвращаем цвета
		::UndeadCurse.logBones(actor.getName() + ": возвращён на поле, клетка " + tile.Coords.X + "," + tile.Coords.Y + ", на карте = " + actor.isPlacedOnMap());
		if (_addToTurnOrder) ::Tactical.TurnSequenceBar.addEntity(actor);
	}
	actor.getSkills().removeByID("effects.uc_bone_pile");   // onRemoved -> riseFromGround
	return true;
}

::UndeadCurse.MH.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q) {
	q.initNextRound = @(__original) function()
	{
		local current = this.getCurrentRound();
		if (::UndeadCurse.BonePiles.len() > 0) ::UndeadCurse.logBones("смена раунда: текущий " + current + ", груд костей " + ::UndeadCurse.BonePiles.len());
		foreach (id, pile in clone ::UndeadCurse.BonePiles)
		{
			// isAlive() у снятого с поля врёт (IsDying), смотрим только, что объект жив вообще.
			if (::MSU.isNull(pile.Actor) || !pile.Actor.m.IsAlive) { ::UndeadCurse.logBones("груда " + id + ": объекта нет или мёртв — убираем"); delete ::UndeadCurse.BonePiles[id]; continue; }
			if (current < pile.StartRound + 1) continue;
			if (::UndeadCurse.restorePile(pile, true)) delete ::UndeadCurse.BonePiles[id];
		}
		return __original();
	}
});

// Бой кончился, пока скелет лежал, — ставим его обратно, чтобы он остался в результатах боя.
::UndeadCurse.MH.hook("scripts/states/tactical_state", function(q) {
	q.gatherBrothers = @(__original) function( _isVictory )
	{
		foreach (id, pile in ::UndeadCurse.BonePiles)
			if (!::MSU.isNull(pile.Actor) && pile.Actor.m.IsAlive) ::UndeadCurse.restorePile(pile, false);
		::UndeadCurse.BonePiles.clear();
		::UndeadCurse.InfectedCorpses.clear();
		foreach (bro in ::World.getPlayerRoster().getAll())
			if (bro.getFlags().has("uc.DeferredDeathUsed")) bro.getFlags().remove("uc.DeferredDeathUsed");   // раз за бой
		local ret = __original(_isVictory);
		// Выжившая после «смерти» нежить не получает травм мягких тканей (уши, нос, лёгкое...).
		foreach (bro in ::World.getPlayerRoster().getAll())
			if (bro.getSkills().hasSkill("effects.uc_form")) ::UndeadCurse.removeSoftInjuries(bro);
		return ret;
	}
});
