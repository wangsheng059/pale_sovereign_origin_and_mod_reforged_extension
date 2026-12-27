// Ctrl+K рядом с поселением: чужое — окно штурма, своё — управление владением. Клавишу можно сменить в настройках MSU.
::Conquest.Mod.Keybinds.addSQKeybind("assault", "ctrl+k", ::MSU.Key.State.World, function()
{
	if (this.m.MenuStack.hasBacksteps() || this.m.CombatProperties != null || this.m.LastEnteredTown != null || ::World.Events.m.ActiveEvent != null)
	{
		return;
	}

	local s = ::Conquest.getNearbySettlement();

	if (s == null)
	{
		::logInfo("[Conquest] рядом нет поселения");
		return;
	}

	::Conquest.Target = ::WeakTableRef(s);
	::World.Events.fire(::Conquest.getEventFor(s), false);
	return true;
}, "攻打 / 管理附近的定居点 (Assault / manage nearby settlement)");

// Отладка (включается в настройках MSU): Ctrl+Shift+M добавляет 100 000 крон.
::Conquest.Mod.Keybinds.addSQKeybind("debugMoney", "ctrl+shift+m", ::MSU.Key.State.World, function()
{
	if (!::Conquest.isDebug())
	{
		return;
	}

	::World.Assets.addMoney(100000);
	this.updateTopbarAssets();
	::logInfo("[Conquest] отладка: +100000 крон");
	return true;
}, "调试：+100 000 克朗 / Debug: +100 000");

// Отладка (включается в настройках MSU): Ctrl+Shift+S у своего города сразу начинает осаду.
::Conquest.Mod.Keybinds.addSQKeybind("debugSiege", "ctrl+shift+s", ::MSU.Key.State.World, function()
{
	local s = ::Conquest.getNearbySettlement();

	if (!::Conquest.isDebug() || s == null || !::Conquest.isOwnedByPlayer(s) || ::Conquest.isBesieged(s))
	{
		return;
	}

	local f = ::Conquest.findAvenger(s);

	if (f != null)
	{
		::Conquest.startSiege(s, f);
	}

	return true;
}, "调试：围城 / Debug: siege");
