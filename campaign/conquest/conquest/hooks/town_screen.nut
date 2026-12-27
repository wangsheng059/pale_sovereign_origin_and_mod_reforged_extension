// Кнопка в окне города: закрываем город и на следующем кадре открываем «Владение» или «Штурм».


::Conquest.HookMod.hook("scripts/entity/world/settlement", function(q) {
	q.getUIInformation = @(__original) function()
	{
		local ret = __original();
		if (!::Conquest.canTarget(this)) return ret;
		ret.ConquestOwned <- ::Conquest.isOwnedByPlayer(this);
		ret.ConquestLabel <- ::Conquest.T(ret.ConquestOwned ? "btn_manage" : "btn_assault");
		return ret;
	}
});

::Conquest.HookMod.hook("scripts/ui/screens/world/modules/world_town_screen/town_main_dialog_module", function(q) {
	q.onConquestButtonPressed <- function()
	{
		local town = ::World.State.getCurrentTown();

		if (town == null)
		{
			return;
		}

		if (!::Conquest.openSite(town, true)) return;
		this.m.Parent.onModuleClosed();
	}
});

::Conquest.HookMod.hook("scripts/states/world_state", function(q) {
	q.onUpdate = @(__original) function()
	{
		__original();

		if (::Conquest.PendingEvent != null && ::Conquest.isWorldFree() && !this.m.WorldTownScreen.isAnimating())
		{
			if (::Conquest.Window != null) ::Conquest.dispatchSite();
			else
			{
				local id = ::Conquest.PendingEvent;
				::Conquest.PendingEvent = null;
				::World.Events.fire(id, false);
			}
		}
		else if (::Conquest.PendingEvent == null && this.Time.getFrame() % 30 == 0)
		{
			if (!::Conquest.tryShowNotice())
			{
				::Conquest.tryShowTaxes();
			}
		}
	}
});
