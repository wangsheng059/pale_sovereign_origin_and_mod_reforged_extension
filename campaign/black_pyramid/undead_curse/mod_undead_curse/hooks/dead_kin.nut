// «Свой среди мёртвых»: враги-нежить считают брата-мертвеца своим, пока он не атакует.
// По образцу маскировки Augmenteds (Master of Disguise): хук isAlliedWith в обе стороны, без обращения к клеткам
// (это падает мимо try/catch в середине атаки/смерти); активный боец сам видит врагов врагами, иначе не сможет ударить.
// Некроманты, скелеты-жрецы, личи (библиотекарь) и вампир-лорд Reforged видят мертвецов насквозь и раскрывают весь
// отряд до конца боя, даже если сами потом погибнут.

::UndeadCurse.Disguise <- { SquadRevealed = false, Revealed = {} };

::UndeadCurse.Const.Revealers <- ["necromancer", "skeleton_priest", "skeleton_lich", "rf_vampire_lord"];

::UndeadCurse.resetDisguise <- function()
{
	::UndeadCurse.Disguise.SquadRevealed = false;
	::UndeadCurse.Disguise.Revealed.clear();
}

::UndeadCurse.isRevealer <- function( _a )
{
	foreach (cls in ::UndeadCurse.Const.Revealers)
		if (::MSU.isKindOf(_a, cls)) return true;
	return false;
}

// Есть ли среди врагов «видящий» — тогда раскрыт весь отряд, до конца боя.
::UndeadCurse.checkRevealers <- function()
{
	if (::UndeadCurse.Disguise.SquadRevealed || !::Tactical.isActive()) return;
	foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
	{
		if (a == null || !a.isAlive() || a.getFaction() == ::Const.Faction.Player || a.getFaction() == ::Const.Faction.PlayerAnimals) continue;
		if (!::UndeadCurse.isRevealer(a)) continue;
		::UndeadCurse.Disguise.SquadRevealed = true;
		::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(a) + ::UndeadCurse.L(" sees through the dead — the undead will no longer take them for their own", " видит мертвецов насквозь — нежить больше не примет их за своих", "看穿了亡者的伪装——不死者将不再把他们当作同类"));
		return;
	}
}

::UndeadCurse.revealBro <- function( _bro )
{
	if (_bro.getID() in ::UndeadCurse.Disguise.Revealed) return;
	::UndeadCurse.Disguise.Revealed[_bro.getID()] <- true;
	if (!_bro.isHiddenToPlayer() && ::UndeadCurse.hasDisguiseTargets())
		::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_bro) + ::UndeadCurse.L(" attacks — the undead no longer count him as one of their own", " нападает — нежить больше не считает его своим", "发动攻击——不死者不再把他视为同类"));
}

::UndeadCurse.isDisguised <- function( _bro )
{
	return ::Tactical.isActive() && _bro.m.UC_IsDeathless && !::UndeadCurse.Disguise.SquadRevealed && !(_bro.getID() in ::UndeadCurse.Disguise.Revealed);
}

::UndeadCurse.hasDisguiseTargets <- function()
{
	foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
		if (a != null && a.isAlive() && a.getFlags().has("undead") && a.getFaction() != ::Const.Faction.Player && a.getFaction() != ::Const.Faction.PlayerAnimals) return true;
	return false;
}

::UndeadCurse.MH.hook("scripts/entity/tactical/actor", function(q) {
	q.isAlliedWith = @(__original) function( _other )
	{
		local allied = __original(_other);
		if (allied) return true;
		try
		{
			if (_other == null || ::MSU.isNull(_other) || !::Tactical.isActive()) return false;
			local seq = ::Tactical.TurnSequenceBar;
			// мертвец ↔ вражеская нежить, в обе стороны; на своём ходу мертвец видит врагов врагами
			if (::UndeadCurse.isDisguised(this) && _other.getFlags().has("undead") && !seq.isActiveEntity(this)) return true;
			if ((::UndeadCurse.isDeathless(_other) && ::UndeadCurse.isDisguised(_other)) && this.getFlags().has("undead") && !seq.isActiveEntity(_other)) return true;
		}
		catch (err) {}
		return false;
	}
});

::UndeadCurse.MH.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q) {
	q.initNextRound = @(__original) function()
	{
		::UndeadCurse.checkRevealers();
		return __original();
	}
});

::UndeadCurse.MH.hook("scripts/states/tactical_state", function(q) {
	q.gatherBrothers = @(__original) function( _isVictory )
	{
		::UndeadCurse.resetDisguise();
		return __original(_isVictory);
	}
});
