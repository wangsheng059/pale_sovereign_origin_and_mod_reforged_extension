// После загрузки сейва данные отряда уже прочитаны: ставим на свои поселения правильное знамя.
::Conquest.HookMod.hook("scripts/states/world_state", function(q) {
	q.onDeserialize = @(__original) function( _in )
	{
		__original(_in);
		::Conquest.syncBanners();
	}
});
