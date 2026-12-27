::mods_hookExactClass("entity/world/location", function ( o )
{
	local onSpawned = o.onSpawned;
	o.onSpawned = function()
	{
		return ::Stronghold.withoutBases(this.World.EntityManager.get(), onSpawned, [this]);
	}
})
