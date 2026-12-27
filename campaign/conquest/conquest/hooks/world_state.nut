// После загрузки сейва данные отряда уже прочитаны: ставим на свои поселения правильное знамя.
::Conquest.HookMod.hook("scripts/states/world_state", function(q) {
	q.startNewCampaign = @(__original) function( ... )
	{
		::Conquest.clearSession();
		local args = [this];
		args.extend(vargv);
		return __original.acall(args);
	}
	q.onDeserialize = @(__original) function( _in )
	{
		::Conquest.clearSession();
		__original(_in);
		foreach (s in ::World.EntityManager.getSettlements())
			if (s.getFlags().has("FH_TransferStep")) ::Conquest.afterOwnerChanged(s);
		::Conquest.syncBanners();
	}
});

::Conquest.HookMod.hook("scripts/events/event_manager", function(q) {
	q.onRetreatedFromCombat = @(__original) function( _combatID )
	{
		local r = ::Conquest.Battle;
		if (r != null && r.CombatID == _combatID) r.Retreat <- true;
		return __original(_combatID);
	}
});
