// Найм в своём поселении дешевле.
::Conquest.HookMod.hook("scripts/entity/tactical/player", function(q) {
	q.getHiringCost = @(__original) function()
	{
		local cost = __original();

		if (("State" in ::World) && ::World.State != null && ("getCurrentTown" in ::World.State))
		{
			local town = ::World.State.getCurrentTown();

			if (town != null && ::Conquest.isOwnedByPlayer(town))
			{
				return ::Math.ceil(cost * ::Conquest.getHiringMult(town));
			}
		}

		return cost;
	}
});
