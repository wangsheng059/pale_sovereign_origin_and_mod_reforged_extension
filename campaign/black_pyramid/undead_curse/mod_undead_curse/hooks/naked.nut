// Reforged «Naked» (−50% решимости без брони тела) не действует на нежить в форме.
// Проверяем сам эффект формы, а не флаг актора: флаг может выставиться позже, чем Naked пересчитается.
// Хукаем все три точки (isEnabled, isHidden, onUpdate) — на случай, если другой мод переопределит одну из них
// без вызова оригинала.
::UndeadCurse.isUndeadForm <- function( _skill )
{
	local container = _skill.getContainer();
	return container != null && container.hasSkill("effects.uc_form");
}

::UndeadCurse.MH.hook("scripts/skills/special/rf_naked", function(q) {
	q.isEnabled = @(__original) function()
	{
		if (::UndeadCurse.isUndeadForm(this)) return false;
		return __original();
	}

	q.isHidden = @(__original) function()
	{
		if (::UndeadCurse.isUndeadForm(this)) return true;
		return __original();
	}

	q.onUpdate = @(__original) function( _properties )
	{
		if (::UndeadCurse.isUndeadForm(this)) return;
		return __original(_properties);
	}
});
