// Нежить в форме не тильтует: проверки морали её не касаются (окружение, рог культистов, гибель союзников),
// мораль всегда «Ignore» — белый флажок не поднимается и бегства нет.
::UndeadCurse.MH.hook("scripts/entity/tactical/actor", function(q) {
	q.checkMorale = @(__original) function( ... )
	{
		if (this.m.UC_IsDeathless) return;
		vargv.insert(0, this);
		return __original.acall(vargv);
	}

	// Мораль нежити всегда «Ignore», значок морали над бойцом (флажок) скрыт.
	q.setMoraleState = @(__original) function( _s )
	{
		if (!this.m.UC_IsDeathless) return __original(_s);
		__original(::Const.MoraleState.Ignore);
		::UndeadCurse.hideMoraleIcon(this);
	}
});

// Иммунитет к колдовству ведьмы: очарование, проклятье (hex) и сон нельзя наложить на нежить в форме.
foreach (script in ["scripts/skills/actives/charm_skill", "scripts/skills/actives/hex_skill", "scripts/skills/actives/sleep_skill"])
{
	::UndeadCurse.MH.hook(script, function(q) {
		q.onVerifyTarget = @(__original) function( _originTile, _targetTile )
		{
			if (_targetTile != null && _targetTile.IsOccupiedByActor && ::UndeadCurse.isDeathless(_targetTile.getEntity())) return false;
			return __original(_originTile, _targetTile);
		}
	});
}

::UndeadCurse.hideMoraleIcon <- function( _actor )
{
	if (_actor.hasSprite("morale")) _actor.getSprite("morale").Visible = false;
}

// Статус морали (ванильный special.morale_check; Hardened даёт ему тултип «Unbreakable» с белым флажком) у нежити
// скрыт: мораль мертвеца всегда «вне морали», а это и так объяснено в тултипе трейта формы.
::UndeadCurse.MH.hook("scripts/skills/special/morale_check", function(q) {
	q.isHidden = @(__original) function()
	{
		local c = this.getContainer();
		if (c != null && ::UndeadCurse.isDeathless(c.getActor())) return true;
		return __original();
	}
});

// Вторая линия защиты от ведьмы и альпа: даже если ИИ применит навык в обход onVerifyTarget,
// очарование, проклятье (hex_slave) и сон на нежить в форме просто не ложатся.
::UndeadCurse.Const.UndeadImmuneEffects <- ["effects.charmed", "effects.sleeping", "effects.hex_slave"];

::UndeadCurse.MH.hook("scripts/skills/skill_container", function(q) {
	q.add = @(__original) function( _skill, _order = 0 )
	{
		if (_skill != null)
		{
			local actor = this.getActor();
			if (actor != null && ::UndeadCurse.isDeathless(actor) && ::UndeadCurse.Const.UndeadImmuneEffects.find(_skill.getID()) != null)
			{
				if (!actor.isHiddenToPlayer() && ::Tactical.isActive())
					::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + ::UndeadCurse.L(" is dead. Witchcraft holds no power over him", " — мертвец. Колдовство над ним не властно", "已死，巫术对他毫无作用"));
				return;
			}
		}
		return __original(_skill, _order);
	}
});
