// Свои города дают больше контрактов, а их выполнение улучшает город.
::Conquest.HookMod.hook("scripts/contracts/contract_manager", function(q) {
	q.finishActiveContract = @(__original) function( _isCancelled = false )
	{
		local home = null;

		if (!_isCancelled && this.m.Active != null)
		{
			local h = this.m.Active.getHome();

			if (h != null && !h.isNull() && ::Conquest.isOwnedByPlayer(h.get()))
			{
				home = h.get();
			}
		}

		__original(_isCancelled);

		if (home != null)
		{
			::Conquest.onContractSuccess(home);
		}
	}
});

::Conquest.HookMod.hook("scripts/factions/settlement_faction", function(q) {
	q.isReadyForContract = @(__original) function()
	{
		if (this.m.Settlements.len() == 0 || !::Conquest.isOwnedByPlayer(this.m.Settlements[0]))
		{
			return __original();
		}

		local size = this.m.Settlements[0].getSize();
		this.m.MaxConcurrentContracts = size + 1;
		local delay = (5.0 - (size - 1)) * 0.5;
		return this.m.Contracts.len() < this.m.MaxConcurrentContracts && (this.m.LastContractTime == 0 || this.Time.getVirtualTimeF() > this.m.LastContractTime + this.World.getTime().SecondsPerDay * delay);
	}
});
