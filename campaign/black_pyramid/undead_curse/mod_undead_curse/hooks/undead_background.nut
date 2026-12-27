// Hardened дописывает в тултип любого фона счётчик зелий («Overdosed on Drugs: N»). У нежити он лишний — убираем.
// hookTree Hardened оборачивает getTooltip всех наследников character_background; наш мод грузится после Hardened,
// поэтому эта обёртка внешняя и видит уже готовый список. Без Hardened строки просто нет — фильтр ничего не делает.
::UndeadCurse.MH.hookTree("scripts/skills/backgrounds/uc_undead_background", function(q) {
	q.getTooltip = @(__original) function()
	{
		return __original().filter(@(_, _e) !("text" in _e) || typeof _e.text != "string" || _e.text.find("Overdosed on Drugs") == null);
	}
});
