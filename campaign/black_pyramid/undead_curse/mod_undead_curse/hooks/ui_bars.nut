// Полоски нежити в интерфейсе.
// Экран персонажа и панель хода: ХП нежити — зелёные, выносливость — красная (стиль ХП).
// Бинты мумии показываются на полосках брони тех частей, где нет железа, — обычным цветом брони.
// Над головой в бою полоски рисует движок (setOverlayValues): цвет там не меняется,
// но полоски брони у мумии показывают прочность бинтов.

::UndeadCurse.setUIValue <- function( _t, _key, _value )
{
	if (_key in _t) _t[_key] = _value; else _t[_key] <- _value;
}

::UndeadCurse.addBarFlags <- function( _entity, _target )
{
	if (_target == null || !_entity.getSkills().hasSkill("effects.uc_form")) return;
	::UndeadCurse.setUIValue(_target, "ucUndead", true);


	// Зеркало ХП: перед показом подтягиваем ХП к «пул − выносливость» (вне боя превью нет).
	if (!::Tactical.isActive() && _entity.getHitpoints() != ::Math.max(1, _entity.getHitpointsMax() - _entity.getFatigue()))
	{
		::UndeadCurse.syncHitpoints(_entity);
		::UndeadCurse.setUIValue(_target, "hitpoints", _entity.getHitpoints());
		::UndeadCurse.setUIValue(_target, "hitpointsMax", _entity.getHitpointsMax());
	}

	local mummy = ::UndeadCurse.getMummyForm(_entity);
	if (mummy == null) return;
	foreach (pair in [[::Const.BodyPart.Head, "armorHead", "ucWrapsHead"], [::Const.BodyPart.Body, "armorBody", "ucWrapsBody"]])
	{
		if (!mummy.isPartCovered(pair[0])) continue;
		::UndeadCurse.setUIValue(_target, pair[1], mummy.m.Shell[pair[0]]);
		::UndeadCurse.setUIValue(_target, pair[1] + "Max", mummy.getShellMax(pair[0]));
		::UndeadCurse.setUIValue(_target, pair[2], true);
	}
}

::UndeadCurse.MH.hook("scripts/ui/global/data_helper", function(q) {
	q.addStatsToUIData = @(__original) function( _entity, _target )
	{
		__original(_entity, _target);
		::UndeadCurse.addBarFlags(_entity, _target);
	}
});

::UndeadCurse.MH.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q) {
	q.convertEntityToUIData = @(__original) function( _entity, isLastEntity = false )
	{
		local result = __original(_entity, isLastEntity);
		::UndeadCurse.addBarFlags(_entity, result);
		return result;
	}
});

::UndeadCurse.MH.hook("scripts/entity/tactical/actor", function(q) {
	q.updateOverlay = @(__original) function()
	{
		__original();
		if (!this.isAlive() || !this.m.UC_IsDeathless) return;
		::UndeadCurse.hideMoraleIcon(this);   // флажок морали над головой мертвеца не показываем никогда
		local mummy = ::UndeadCurse.getMummyForm(this);
		if (mummy == null) return;

		local frac = function( _part )
		{
			if (mummy.isPartCovered(_part)) return mummy.m.Shell[_part].tofloat() / mummy.getShellMax(_part);
			local max = this.getArmorMax(_part);
			return max > 0 ? this.getArmor(_part).tofloat() / max : 0.0;
		}.bindenv(this);
		this.setOverlayValues(frac(::Const.BodyPart.Head), frac(::Const.BodyPart.Body), ::Math.minf(1.0, this.getHitpoints().tofloat() / this.getHitpointsMax()));
	}
});
